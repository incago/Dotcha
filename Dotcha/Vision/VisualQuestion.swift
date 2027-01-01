import UIKit
import Observation
import ImageIO
import UniformTypeIdentifiers
import MWDATCore

struct WebTiming: Decodable {
    let auth, profile, transfer: Double
    let parallel: Bool
    var overlap: Double? = nil
    struct Detail: Decodable {
        let headers, body, validation: Double
        var beforeRequest, firstByte: Double?
    }
    var detail: Detail? = nil
}
struct RoomPhoto: Decodable {
    let room, file: String
    var timing: WebTiming? = nil
}
struct PhotoReceipt: Decodable {
    let room, id: String
    let confirmed: Bool
    var timing: WebTiming? = nil
}
struct UnknownPhotoReceipt: Error {}
struct PhotoReply: Decodable { let text: String?; let linked: Bool? }

@MainActor protocol VisualTransport: AnyObject {
    func primePhotoLookup(_ dot: PersonalDot, id: UUID, expires: Date)
    func upload(_ jpeg: Data, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> RoomPhoto
    func submit(_ photo: RoomPhoto, question: String, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> PhotoReceipt
    func reply(after receipt: PhotoReceipt, from dot: PersonalDot, id: UUID) async throws -> PhotoReply
    func cancelPhoto(_ id: UUID)
}

extension VisualTransport {
    func primePhotoLookup(_ dot: PersonalDot, id: UUID, expires: Date) {}
}

@MainActor @Observable final class VisualQuestion {
    // Only keep stage and time in memory, never microphone data or transcripts.
    struct RecognitionEvent: Identifiable {
        enum Stage: String {
            case listening = "핸즈프리 듣기 시작"
            case empty = "최종 문장 없음 · 다시 듣기"
            case incomplete = "‘안경으로 확인해 줘’ 앞부분만 인식"
            case ignored = "음성 인식 완료 · 촬영 명령 불일치"
            case confirm = "확인 대기"
            case capture = "촬영 명령 인식 · 한 장 요청"
            case shutter = "안경 촬영 버튼 · 한 장 요청"
            case shutterPaused = "안경 세션 일시 정지 · 버튼 전송 중지"
            case shutterLost = "촬영 버튼 연결 실패 · 음성으로 요청하세요"
            case shutterReady = "안경 촬영 버튼 준비 완료"
            case shutterIgnored = "버튼 입력 · 준비 또는 전송 중이라 촬영 안 함"
            case received = "안경 사진 수신"
            case sent = "Dot 메시지 접수"
            case failed = "음성 인식 중단"
        }
        let id = UUID()
        let time = Date.now
        let stage: Stage
    }
    private(set) var recognitionEvents: [RecognitionEvent] = []

    private func note(_ stage: RecognitionEvent.Stage) {
        switch stage {
        case .capture, .shutter, .received, .sent, .shutterIgnored: break // Detailed stages recorded separately.
        default: metrics.diagnostics.record(.recognition(stage))
        }
        recognitionEvents.insert(RecognitionEvent(stage: stage), at: 0)
        if recognitionEvents.count > 6 { recognitionEvents.removeLast() }
    }

    enum Phase: Equatable {
        case ready, listening, clarify, capturing, review, uploading, posting, waiting, delivered, failed
    }

    private(set) var phase = Phase.ready
    private(set) var photo: Shot?
    private(set) var destination: PersonalDot?
    private(set) var status = ""
    private(set) var reply: PhotoReply?
    private(set) var arrival: Double?
    private(set) var delivered: Double?
    private(set) var elapsed: Double?
    private(set) var attachmentConfirmed = false
    static var checkReceipt: String { tr("메시지 접수 미확인 · 다시 보내기 전에 Dot 채팅을 확인하세요.") }
    private var interruptedPost = false
    var needsReceiptCheck: Bool { phase == .posting || interruptedPost }
    var receiptLabel: String {
        attachmentConfirmed ? tr("메시지 접수 · 사진 첨부 확인") : tr("메시지 접수 · 사진 첨부 미확인")
    }
    var recoveryDetail: String? {
        if delivered != nil { return receiptLabel }
        return status.isEmpty ? nil : status
    }
    let metrics = SessionMetrics()
    private(set) var handsFree = false {
        didSet {
            guard oldValue != handsFree else { return }
            metrics.diagnostics.record(.handsFree(handsFree))
            if handsFree { metrics.change(to: .handsFree) }
            else if metrics.mode == .handsFree { metrics.change(to: .voice) }
        }
    }
    private(set) var automatic: RemoteHandsFree?
    @ObservationIgnored private var handsFreeGlassesID: String?
    @ObservationIgnored private var previewOwner: UUID?
    private var validCamera: Bool {
        guard handsFree else { return true }
        guard let camera, camera.registered, let handsFreeGlassesID else { return false }
        return camera.glassesID == handsFreeGlassesID && camera.glassesLinked != false &&
            camera.glassesWorn != false && automatic?.valid != false
    }

    func validateGlasses() {
        if !validCamera { stopHandsFree(tr("안경 연결이 바뀌어 핸즈프리를 껐습니다.")) }
    }

    private enum ListenerState { case idle, starting, listening }
    private var listenerState = ListenerState.idle
    var armed: Bool { listenerState == .listening }
    private(set) var pendingQuestion: String?
    @ObservationIgnored private var confirmUntil: ContinuousClock.Instant?
    private(set) var sentCount = 0
    private(set) var question = ""

    // A text field can commit marked text as it disappears. Keep late edits and
    // button events tied to the photo the user actually reviewed.
    func updateQuestion(_ text: String, for shotID: UUID) {
        guard phase == .review, photo?.id == shotID else { return }
        question = text
    }

    func discardReview(_ shotID: UUID) {
        guard phase == .review, photo?.id == shotID else { return }
        cancel()
    }

    func sendReview(_ shotID: UUID) {
        guard phase == .review, photo?.id == shotID else { return }
        send()
    }

    var questionIssue: String? {
        guard phase == .review else { return nil }
        let text = trimmed
        if text.isEmpty { return tr("사진과 함께 보낼 질문을 입력하세요.") }
        // Match the UTF-16 limit used when posting the message.
        if text.utf16.count > 2000 { return tr("질문이 너무 길어요. 내용을 줄여 주세요.") }
        return nil
    }
    var canSend: Bool {
        phase == .review && photo != nil && questionIssue == nil
    }
    private var trimmed: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }
    @ObservationIgnored private var token = UUID()
    @ObservationIgnored private var start = ContinuousClock.now
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var transport: (any VisualTransport)?
    @ObservationIgnored private weak var remoteGrant: RemoteHandsFree?
    @ObservationIgnored private weak var camera: CameraModel?
    @ObservationIgnored private let speech: any CommandListener
    @ObservationIgnored private let continuous: any CommandListener
    @ObservationIgnored private let sounds: any HandsFreeCuePlaying
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private let requestLimit: Duration
    @ObservationIgnored private let confirmationLimit: Duration
    @ObservationIgnored private let pollDelay: Duration

    init(pollDelay: Duration = .seconds(3), confirmationLimit: Duration = .seconds(10),
         speech: any CommandListener = KoreanListener(),
         continuous: any CommandListener = KoreanListener(handsFree: true),
         sounds: any HandsFreeCuePlaying = HandsFreeSounds(),
         requestLimit: Duration = .seconds(30)) {
        self.pollDelay = pollDelay
        self.confirmationLimit = confirmationLimit
        self.speech = speech
        self.continuous = continuous
        self.sounds = sounds
        self.requestLimit = requestLimit
        metrics.shutterSettingChanged = { [weak self] in
            guard let self else { return }
            if handsFree && !metrics.sendWithShutter { metrics.diagnostics.record(.disabled) }
            syncShutter()
        }
    }

    func clearDiagnostics() {
        recognitionEvents.removeAll()
        metrics.diagnostics.clear()
    }

    func prepareCall() {
        recognitionEvents.removeAll()
        metrics.diagnostics.begin()
    }

    func begin(_ dot: PersonalDot, on service: any VisualTransport, remoteGrant: RemoteHandsFree? = nil,
               continuingCall: Bool = false) {
        end()
        if !continuingCall { prepareCall() }
        self.remoteGrant = remoteGrant
        destination = dot
        transport = service
    }

    func end() {
        metrics.endCall()
        cancel()
        remoteGrant = nil
        destination = nil
        transport = nil
    }

    func cancel(_ message: String = "") {
        if handsFree { camera?.stopListeningForShutter() }
        automatic = nil
        previewOwner = nil
        handsFreeGlassesID = nil
        handsFree = false
        sentCount = 0
        sounds.stop()
        resetRequest(message)
    }

    private func resetRequest(_ message: String = "", preservingPreview: Bool = false) {
        interruptedPost = false
        metrics.finishPhoto(failed: !message.isEmpty)
        let old = token
        token = UUID()
        listenerState = .idle
        pendingQuestion = nil
        confirmUntil = nil
        deadline?.cancel()
        deadline = nil
        continuous.stop()
        task?.cancel()
        task = nil
        speech.stop()
        if [.capturing, .review, .uploading, .posting, .waiting].contains(phase) { transport?.cancelPhoto(old) }
        if !(handsFree && camera?.buttonOnly == true) &&
            (!preservingPreview || (camera?.phase != .holding && camera?.preparingFirstPhoto != true)) {
            camera?.cancelDotPhoto()
        }
        camera = nil
        photo = nil
        question = ""
        reply = nil
        attachmentConfirmed = false
        arrival = nil
        delivered = nil
        elapsed = nil
        phase = .ready
        status = message
    }

    func background() {
        guard !handsFree else { return }
        switch phase {
        case .review:
            cancel(tr("앱을 벗어나 사진 질문을 취소했어요. 사진과 질문은 보내지 않았어요."))
        case .listening, .clarify, .capturing:
            cancel(tr("앱이 배경으로 전환되어 사진 요청을 취소했습니다."))
        case .uploading, .posting:
            interruptRequest()
        case .waiting:
            finishWaiting()
        default: break
        }
    }

    func pauseForRecovery() {
        camera?.stopListeningForShutter()
        camera?.releasePreview()
        if handsFree && phase == .ready {
            // Preserve consent only while still on the original route in this live call.
            token = UUID()
            listenerState = .idle
            task?.cancel()
            continuous.stop()
            pendingQuestion = nil
            confirmUntil = nil
            deadline?.cancel()
            deadline = nil
            sounds.stop()
            return
        }

        interruptRequest()
    }

    func interruptRequest() {
        let message: String
        switch phase {
        case .ready, .delivered, .failed:
            return
        case .waiting:
            // We already have a receipt. Only stop polling for the optional text reply.
            finishWaiting()
            return
        case .posting:
            message = Self.checkReceipt
        case .uploading:
            message = tr("사진 업로드를 중단했어요. 질문은 보내지 않았어요.")
        case .review:
            message = tr("사진과 질문은 보내지 않았어요.")
        case .listening, .clarify, .capturing:
            message = tr("사진 요청을 취소했어요. 사진은 보내지 않았어요.")
        }
        let wasPosting = phase == .posting
        metrics.finishPhoto()
        if handsFree { disarmHandsFree(tr("핸즈프리를 껐어요. ") + message) }
        else { cancel(message) }
        interruptedPost = wasPosting
    }

    func resumeAfterRecovery() {
        guard handsFree, let camera, camera.registered, !camera.active, validCamera else {
            if handsFree { stopHandsFree(tr("복구 후 안경 연결을 다시 확인하세요.")) }
            return
        }
        arm(announceReady: true)
    }

    func muted() {
        if handsFree { stopHandsFree(tr("음소거로 핸즈프리를 껐습니다.")); return }
        if phase == .listening || phase == .clarify { cancel(tr("음소거로 음성 요청을 취소했습니다.")) }
    }

    func startHandsFree(_ camera: CameraModel, bluetooth: Bool, muted: Bool,
                        automatic grant: RemoteHandsFree? = nil) {
        if let grant {
            guard grant === remoteGrant, let destination, grant.valid, grant.camera === camera,
                  grant.target == SavedDot(destination) else { grant.revoke(); return }
        }
        guard !handsFree, destination != nil, phase == .ready, bluetooth, !muted,
              camera.registered, let glassesID = camera.glassesID, !camera.active, !camera.backgrounded || grant != nil else {
            grant?.revoke()
            return
        }
        cancel()
        handsFreeGlassesID = glassesID
        previewOwner = UUID()
        metrics.camera = camera
        handsFree = true
        if !metrics.sendWithShutter { metrics.diagnostics.record(.disabled) }
        automatic = grant
        self.camera = camera
        arm(announceReady: true, initialStart: true)
    }

    // Button and voice opt-outs also apply to future remote calls.
    func stopHandsFree() {
        guard handsFree else { return }
        remoteGrant?.turnOff()
        stopHandsFree(tr("핸즈프리를 껐습니다."))
    }

    func stopHandsFree(_ message: String) {
        guard handsFree else { return }
        let wasPosting = phase == .posting
        if wasPosting { metrics.finishPhoto() }
        disarmHandsFree(wasPosting ? message + " " + Self.checkReceipt : message)
        interruptedPost = wasPosting
    }

    private func disarmHandsFree(_ message: String) {
        remoteGrant?.revoke()
        cancel(message)
        sounds.play(.stopped)
    }

    private func syncShutter() {
        guard handsFree, let camera else { return }
        guard metrics.sendWithShutter else {
            if camera.shutter.status != .off { camera.stopListeningForShutter() }
            return
        }
        guard phase == .ready, armed, validCamera, let owner = previewOwner, let glasses = handsFreeGlassesID else { return }
        if camera.shutter.status == .off {
            camera.shutter.enable(onPress: { [weak self] in
                self?.pressedShutter(owner)
            }, resume: { [weak self] in
                guard let self, self.previewOwner == owner else { return }
                self.syncShutter()
            }, observe: { [weak self] event in
                guard let self, self.previewOwner == owner else { return }
                self.metrics.diagnostics.record(event)
            }, onStatus: { [weak self] status in
                guard let self, self.previewOwner == owner else { return }
                switch status {
                case .paused: self.note(.shutterPaused)
                case .unavailable: self.note(.shutterLost)
                case .ready: self.note(.shutterReady)
                case .connecting: self.metrics.diagnostics.record(.connecting)
                case .off: break
                }
            })
        }
        if !camera.active, camera.glassesLinked == true, !camera.registering, !camera.reviewing {
            camera.shutter.resumeAfterPause()
        }
        camera.listenForShutter(glasses: glasses)
    }

    func reconnectShutter() {
        guard handsFree, armed, phase == .ready, metrics.sendWithShutter, validCamera,
              let camera, camera.glassesLinked == true, !camera.backgrounded,
              camera.shutter.status == .paused || camera.shutter.status == .unavailable else { return }
        metrics.diagnostics.record(.manualRetry)
        camera.stopListeningForShutter()
        camera.releasePreview()
        syncShutter()
    }

    // The readiness indicator and the hardware press must agree, including
    // during handovers where the SDK still reports the old button as ready.
    var shutterReady: Bool {
        guard handsFree, armed, phase == .ready, metrics.sendWithShutter,
              destination != nil, validCamera, let camera, !camera.simulated,
              camera.glassesLinked == true, camera.shutter.status == .ready else { return false }
        return camera.matchesRequestedGlasses(camera.session?.deviceId)
    }

    private func pressedShutter(_ owner: UUID) {
        guard owner == previewOwner, handsFree, metrics.sendWithShutter else { return }
        guard armed, phase == .ready else {
            metrics.diagnostics.record(.ignored(phase == .ready ? .preparing : .busy))
            note(.shutterIgnored)
            return
        }
        guard shutterReady, let camera else {
            metrics.diagnostics.record(.ignored(.connection))
            return
        }
        camera.shutter.acceptedPress()
        // A single press consents to one photo and a fixed prompt only.
        // Never append ambient speech or a pending voice confirmation.
        beginCapture(camera, prompt: tr("사진에서 보이는 내용을 한국어로 짧게 설명해 줘."),
                     immediate: true, fromShutter: true)
    }

    private func arm(announceReady: Bool = false, initialStart: Bool = false) {
        guard handsFree, phase == .ready, listenerState == .idle else { return }
        guard validCamera else { stopHandsFree(tr("안경 연결이 바뀌어 핸즈프리를 껐습니다.")); return }
        guard let camera else { stopHandsFree(tr("안경 연결을 확인하세요.")); return }
        token = UUID()
        let id = token
        listenerState = .starting
        // Authorization can be asynchronous. Announce only a live microphone,
        // once per activation or recovery, never after routine recognition restarts.
        continuous.listen(onReady: { [weak self] in
            guard let self, token == id, handsFree, listenerState == .starting else { return }
            guard validCamera else { stopHandsFree(tr("안경 연결이 바뀌어 핸즈프리를 껐습니다.")); return }
            listenerState = .listening
            if announceReady {
                note(.listening)
                sounds.play(.ready)
            }
            // Only after consent and a live listener. Recognition restarts
            // and reconnects must never reopen a preview the user closed.
            if initialStart, metrics.quickCapture, metrics.keepCameraOpen, metrics.prepareCameraOnStart,
               let glasses = handsFreeGlassesID, let owner = previewOwner {
                camera.prepareFirstPhoto(glasses: glasses, owner: owner)
            }
            syncShutter()
        }) { [weak self, weak camera] result in
            guard let self, let camera, handsFree, listenerState != .idle, token == id else { return }
            guard validCamera else { stopHandsFree(tr("안경 연결이 바뀌어 핸즈프리를 껐습니다.")); return }
            listenerState = .idle
            continuous.stop()
            switch result {
            case .failure(let error):
                note(.failed)
                stopHandsFree(error.message)
            case .success(let text):
                handleHandsFree(text, camera: camera)
            }
        }
    }

    private var commands: CommandLanguage { .current }

    private func handleHandsFree(_ text: String, camera: CameraModel) {
        guard !text.isEmpty else {
            note(.empty)
            if pendingQuestion != nil { dismissConfirmation() }
            else { rearm(after: .milliseconds(120)) }
            return
        }
        let name = destination?.name
        if commands.turnsOffHandsFree(text, name: name) {
            stopHandsFree()
            return
        }
        let command = commands.classify(text, name: name, handsFree: true)
        if let pendingQuestion, let confirmUntil {
            // A confirmation is valid for only the next utterance of this call.
            if ContinuousClock.now < confirmUntil, commands.confirmsPhoto(text, name: name) {
                beginCapture(camera, prompt: pendingQuestion, immediate: true)
            } else if command == .capture {
                beginCapture(camera, prompt: text, immediate: true)
            } else {
                dismissConfirmation()
            }
            return
        }
        switch command {
        case .capture:
            beginCapture(camera, prompt: text, immediate: true)
        case .confirm:
            note(.confirm)
            pendingQuestion = text
            let until = ContinuousClock.now + confirmationLimit
            confirmUntil = until
            sounds.play(.confirm)
            deadline = Task { [weak self] in
                do { try await Task.sleep(until: until, clock: .continuous) } catch { return }
                guard let self, confirmUntil == until else { return }
                dismissConfirmation()
            }
            rearm(after: .milliseconds(120))
        case .ignore:
            note(commands.unfinishedPrimary(text) ? .incomplete : .ignored)
            rearm(after: .milliseconds(120))
        }
    }

    func dismissConfirmation() {
        guard handsFree, pendingQuestion != nil else { return }
        pendingQuestion = nil
        confirmUntil = nil
        deadline?.cancel()
        deadline = nil
        token = UUID()
        listenerState = .idle
        continuous.stop()
        task?.cancel()
        rearm(after: .milliseconds(120))
    }

    private func rearm(after delay: Duration) {
        let id = token
        task = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, token == id else { return }
            arm()
        }
    }

    func listen(camera: CameraModel, sendOnce: Bool) {
        guard !handsFree, destination != nil, phase == .ready else { return }
        cancel()
        let id = token
        phase = .listening
        speech.listen(onReady: {}) { [weak self, weak camera] result in
            guard let self, let camera, token == id, phase == .listening else { return }
            switch result {
            case .failure(let error): cancel(error.message)
            case .success(let text): interpret(text, camera: camera, sendOnce: sendOnce)
            }
        }
    }

    private func interpret(_ text: String, camera: CameraModel, sendOnce: Bool) {
        switch commands.classify(text, name: destination?.name) {
        case .ignore: cancel(tr("명확한 촬영 요청이 없어 사진을 찍지 않았습니다."))
        case .capture:
            phase = .ready
            capture(camera, prompt: text, sendOnce: sendOnce)
        case .confirm:
            question = text
            phase = .clarify
            let id = token
            let timeout = confirmationLimit
            task = Task { [weak self] in
                do { try await Task.sleep(for: timeout) } catch { return }
                guard let self, token == id, phase == .clarify else { return }
                cancel(tr("확인 시간이 지나 촬영하지 않았습니다."))
            }
        }
    }

    func capture(_ camera: CameraModel, prompt: String = tr("사진에서 보이는 내용을 한국어로 짧게 설명해 줘."), sendOnce: Bool = false) {
        guard !handsFree, destination != nil, phase == .ready || phase == .clarify else { return }
        let immediate = sendOnce && phase == .ready && commands.classify(prompt, name: destination?.name) == .capture
        beginCapture(camera, prompt: prompt, immediate: immediate)
    }

    private func beginCapture(_ camera: CameraModel, prompt: String, immediate: Bool, fromShutter: Bool = false) {
        let owner = handsFree && metrics.quickCapture && metrics.keepCameraOpen ? previewOwner : nil
        resetRequest(preservingPreview: owner != nil)
        start = .now
        question = prompt
        phase = .capturing
        let id = token
        self.camera = camera
        var captureMode = CaptureMode.full
        if handsFree {
            captureMode = metrics.startPhoto(at: start, background: camera.backgrounded, fromShutter: fromShutter)
            note(fromShutter ? .shutter : .capture)
            sounds.play(.capture)
            let limit = requestLimit
            deadline = Task { [weak self] in
                do { try await Task.sleep(for: limit) } catch { return }
                guard let self, token == id else { return }
                let step = phase == .capturing ? tr("안경 촬영") : tr("Dot 전송")
                stopHandsFree(step + tr(" 시간이 지났어요. 잠금을 풀고 연결 상태를 확인하세요."))
            }
        }
        camera.takeDotPhoto(allowBackground: handsFree, glasses: handsFreeGlassesID,
                            captureMode: captureMode, keepFor: owner, onPreviewShutter: { [weak self] in
            guard let self, token == id, phase == .capturing, handsFree, validCamera,
                  let dot = destination, immediate else { return }
            let remaining = requestLimit - start.duration(to: .now)
            guard remaining > .zero else { return }
            transport?.primePhotoLookup(dot, id: id, expires: .now.addingTimeInterval(remaining / .seconds(1)))
        }) { [weak self] result in
            guard let self, token == id, phase == .capturing else { return }
            if !handsFree { self.camera = nil }
            switch result {
            case .failure(let error):
                if handsFree { stopHandsFree(error.message) } else { cancel(error.message) }
            case .success(let shot):
                if handsFree && shot.simulated { stopHandsFree(tr("모의 사진은 자동으로 보내지 않습니다.")); return }
                if handsFree { note(.received) }
                let seconds = start.duration(to: .now) / .seconds(1)
                arrival = seconds
                if handsFree {
                    metrics.received(seconds, shutterToPhone: shot.elapsed, reusedConnection: shot.reusedConnection,
                                     usedPrewarm: shot.usedPrewarm, hold: self.camera?.currentHold)
                }
                photo = shot
                phase = .review
                if immediate && !shot.simulated { send() }
            }
        }
    }

    // Downsample and orient before decoding a full-size camera image on the UI thread.
    // Encode just the pixels, never the source metadata dictionary.
    struct EncodedPhoto: Sendable {
        let data: Data
        let savedBytes: Int
    }

    @concurrent static func jpeg(_ data: Data, size: SessionMetrics.Size = .standard,
                                 optimize: Bool = false) async -> EncodedPhoto? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: size.pixels]
        guard !Task.isCancelled, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        func encode(progressive: Bool) -> Data? {
            let output = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: size.quality]
            if progressive {
                properties[kCGImagePropertyJFIFDictionary] = [kCGImagePropertyJFIFIsProgressive: true]
            }
            CGImageDestinationAddImage(dest, image, properties as CFDictionary)
            return CGImageDestinationFinalize(dest) ? output as Data : nil
        }
        guard let baseline = encode(progressive: false) else { return nil }
        // Both encodings start from the same oriented pixels. Skip extra CPU for small
        // uploads and never send a larger file if ImageIO ignores the progressive hint.
        if optimize, baseline.count >= 96 * 1024, !Task.isCancelled,
           let smaller = encode(progressive: true), smaller.count < baseline.count {
            return EncodedPhoto(data: smaller, savedBytes: baseline.count - smaller.count)
        }
        return EncodedPhoto(data: baseline, savedBytes: 0)
    }

    func send() {
        guard canSend, let photo, let dot = destination, let transport else { return }
        let data = photo.data
        let id = token
        let text = trimmed
        let remaining = requestLimit - start.duration(to: .now)
        let expires = handsFree ? Date.now.addingTimeInterval(remaining / .seconds(1)) : nil
        let optimize = handsFree
        let size = handsFree ? (metrics.photos.first?.size ?? .standard) : .standard
        phase = .uploading
        self.photo = nil
        question = ""
        task = Task { [weak self] in
            let encoded = await Self.jpeg(data, size: size, optimize: optimize)
            guard let self, token == id, !Task.isCancelled else { return }
            guard validCamera else { stopHandsFree(tr("안경 연결이 바뀌어 전송을 중단했습니다.")); return }
            guard let encoded, encoded.data.count <= 4_500_000 else {
                let error = tr("사진을 전송용 JPEG로 변환하지 못했습니다.")
                if handsFree { stopHandsFree(error) } else { cancel(error) }
                return
            }
            let jpeg = encoded.data
            if handsFree {
                metrics.prepared(start.duration(to: .now) / .seconds(1), bytes: jpeg.count, savedBytes: encoded.savedBytes)
            }
            var preparing = true
            do {
                // Wait only for teardown already underway. A held preview is
                // fully connected and needs no additional Wi-Fi negotiation.
                if let camera {
                    try await camera.waitForCameraRelease()
                    guard token == id, !Task.isCancelled else { return }
                }
                guard validCamera else { stopHandsFree(tr("안경 연결이 바뀌어 전송을 중단했습니다.")); return }
                guard !handsFree || start.duration(to: .now) < requestLimit else {
                    stopHandsFree(tr("전송 준비가 만료됐어요. 안경을 확인하고 다시 요청하세요."))
                    return
                }
                // Upload validates the current session and destination before writing.
                // A separate session lookup here would repeat that same request.
                if handsFree { metrics.beginUpload(after: start.duration(to: .now) / .seconds(1)) }
                preparing = false
                camera?.recordDotStage(.upload)
                let file = try await transport.upload(jpeg, to: dot, id: id, expires: expires)
                guard token == id, !Task.isCancelled else { return }
                guard validCamera else { stopHandsFree(tr("안경 연결이 바뀌어 전송을 중단했습니다.")); return }
                if handsFree { metrics.uploaded(start.duration(to: .now) / .seconds(1), timing: file.timing) }
                phase = .posting
                camera?.recordDotStage(.post)
                let receipt = try await transport.submit(file, question: text, to: dot, id: id, expires: expires)
                guard token == id, !Task.isCancelled else { return }
                guard receipt.room == file.room, !receipt.id.isEmpty else {
                    throw UnknownPhotoReceipt()
                }
                let seconds = start.duration(to: .now) / .seconds(1)
                delivered = seconds
                attachmentConfirmed = receipt.confirmed
                if handsFree {
                    deadline?.cancel()
                    deadline = nil
                    metrics.accepted(seconds, confirmed: receipt.confirmed, timing: receipt.timing)
                    sentCount += 1
                    camera?.recordDotStage(.accepted)
                    note(.sent)
                    sounds.play(.sent)
                    // The call carries the answer. Don't wait for a text reply before listening again.
                    phase = .ready
                    rearm(after: .milliseconds(900))
                    return
                }
                phase = .waiting
                for index in 0..<10 {
                    try await Task.sleep(for: index == 0 ? min(pollDelay, .seconds(1)) : pollDelay)
                    guard token == id, !Task.isCancelled else { return }
                    let result = try await transport.reply(after: receipt, from: dot, id: id)
                    guard token == id, !Task.isCancelled else { return }
                    if let text = result.text, !text.isEmpty {
                        elapsed = start.duration(to: .now) / .seconds(1)
                        reply = result
                        phase = .delivered
                        return
                    }
                }
                finishWaiting()
            } catch {
                guard token == id, !Task.isCancelled else { return }
                if phase == .waiting { finishWaiting(); return }
                if phase == .posting, error is UnknownPhotoReceipt { interruptRequest(); return }
                let step = phase == .posting ? tr("사진 업로드 완료 · 메시지 전송") : (preparing ? tr("전송 준비") : tr("사진 업로드"))
                let detail = (error as? VoiceFailure)?.message ?? tr("Dot 채팅에서 도착 여부를 확인하세요.")
                if handsFree { disarmHandsFree(step + " · " + detail); return }
                status = step + " · " + detail
                phase = .failed
            }
        }
    }

    func finishWaiting() {
        guard phase == .waiting else { return }
        transport?.cancelPhoto(token)
        token = UUID()
        task?.cancel()
        task = nil
        phase = .delivered
        status = tr("새 텍스트는 확인하지 못했어요. 음성 답변은 통화에서 확인하세요.")
    }
}
