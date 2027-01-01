import SwiftUI
import Photos
import WiFiAware
import MWDATCore
import MWDATCamera

enum CaptureMode: String, CaseIterable {
    case preview = "미리보기", full = "고해상도"

    var handsFreeTitle: String { self == .preview ? tr("빠른 촬영") : tr("고해상도") }
}

// Shared with just the measurement for this shot. No frames or device identifiers.
@MainActor @Observable final class PreviewHold {
    enum End {
        case reused, expired, interrupted, closed
        var label: String {
            switch self {
            case .reused: tr("다음 촬영에 재사용")
            case .expired: tr("대기 시간 만료")
            case .interrupted: tr("미리보기 중단")
            case .closed: tr("카메라 닫힘")
            }
        }
    }
    private let began = ContinuousClock.now
    private(set) var end: End?
    private(set) var seconds: Double?
    private(set) var recovered = false
    func resumed() { recovered = true }
    func finish(_ reason: End) {
        guard end == nil else { return }
        seconds = began.duration(to: .now) / .seconds(1)
        end = reason
    }
}

struct Shot: Identifiable {
    let id = UUID()
    let image: UIImage
    let data: Data
    let elapsed: Double
    let simulated: Bool
    var reusedConnection = false
    var usedPrewarm = false
    var dimensions: String {
        "\(Int(image.size.width * image.scale)) × \(Int(image.size.height * image.scale))"
    }
}

// DAT reports pairing, but doesn't identify the network used for a photo.
// Keep the user's choice separate from the SDK result, including cancellation.
struct CameraPairing: Equatable {
    enum Choice: String {
        case none = "없음", aware = "Wi-Fi Aware", hotspot = "안경 핫스팟"
    }

    enum Stage: String {
        case idle = "대기", waiting = "요청 대기", disabled = "사용 안 함", noRequest = "새 요청 없음"
        case prompt = "코드 확인 필요", confirming = "확인 중", cancelling = "취소 요청"
        case paired = "완료", failed = "실패", cancelled = "취소", unknown = "미확인", stopped = "중단"
    }

    var stage: Stage = .idle
    private(set) var choice: Choice = .none
    var confirming: Bool { stage == .confirming || stage == .cancelling }

    mutating func choose(aware: Bool) {
        guard stage == .prompt else { return }
        choice = aware ? .aware : .hotspot
        stage = aware ? .confirming : .cancelling
    }

    mutating func stop() {
        if stage == .prompt || confirming || stage == .waiting { stage = .stopped }
    }

    var summary: String {
        if choice == .hotspot { return tr("핫스팟 선택") }
        switch stage {
        case .paired, .failed, .cancelled, .unknown, .stopped: return tr("Aware 페어링 ") + tr(stage.rawValue)
        case .noRequest: return tr("새 페어링 요청 없음")
        case .disabled: return tr("Aware 사용 안 함")
        default: return tr(stage.rawValue)
        }
    }

    var measurementLabel: String {
        switch choice {
        case .none: return tr("Aware 페어링 ") + tr(stage.rawValue)
        case .aware: return tr("Wi-Fi Aware 선택 · 페어링 ") + tr(stage.rawValue)
        case .hotspot: return tr("핫스팟 선택 · Aware 페어링 ") + tr(stage.rawValue)
        }
    }
}

struct Measurement: Identifiable {
    let id = UUID()
    let mode: CaptureMode
    let time: Double?
    let bytes: Int
    let pairing: CameraPairing
    let network: String
}

@MainActor @Observable
final class CameraModel {
    // Only the last stage survives an interrupted process. Never store a
    // transcript, photo, account, device identifier or pairing information.
    enum DotPhotoStage: String {
        case permission = "카메라 권한", connecting = "안경 연결", camera = "카메라 연결"
        case firstFrame = "첫 화면 대기 중"
        case shutter = "촬영 요청", receiving = "사진 수신 중", received = "안경 사진 수신"
        case closing = "카메라 연결 종료 중"
        case upload = "사진 업로드", post = "메시지 전송", accepted = "메시지 접수"
    }
    var lastPhotoStage: DotPhotoStage? {
        UserDefaults.standard.string(forKey: "lastDotPhotoStage").flatMap(DotPhotoStage.init)
    }
    func recordDotStage(_ stage: DotPhotoStage) {
        guard !simulated else { return }
        UserDefaults.standard.set(stage.rawValue, forKey: "lastDotPhotoStage")
    }
    enum Phase { case idle, permission, starting, ready, shooting, holding, buttonStandby }
    var phase = Phase.idle
    var mode = CaptureMode.preview
    var registered = false
    var registering = false
    var deviceName: String?
    var glassesBattery: Int?
    var glassesLinked: Bool?
    var wearState = DonState.unknown
    var hingesClosed = false
    var glassesWorn: Bool? {
        if hingesClosed || wearState == .doffed { return false }
        return wearState == .donned ? true : nil
    }
    @ObservationIgnored var glassesChanged: (() -> Void)?
    @ObservationIgnored var deviceListener: (any AnyListenerToken)?
    @ObservationIgnored var deviceGeneration = UUID()
    var glassesID: String?
    enum CameraPermission: String {
        case unchecked = "확인 전", allowed = "허용", denied = "거부", simulated = "모의 허용"
    }
    var cameraPermission: CameraPermission = .unchecked
    var pairing = CameraPairing()
    var code: String?
    var issue: String?
    var preview: UIImage?
    var latest: Shot?
    var reviewing = false
    var saving = false
    var savedID: UUID?
    var progress = 0.0
    var startup: Double?
    var measurements = [Measurement]()
    var network = NetworkStatus()
    var simulated = false
    var configured = false

    @ObservationIgnored var selector: AutoDeviceSelector?
    @ObservationIgnored var session: DeviceSession?
    @ObservationIgnored private var closingSession: DeviceSession?
    @ObservationIgnored var camera: MWDATCamera.Camera?
    @ObservationIgnored var pairingHandle: WiFiAwarePairingHandle?
    @ObservationIgnored var listeners: [any AnyListenerToken] = []
    @ObservationIgnored var observers: [Task<Void, Never>] = []
    @ObservationIgnored var sessionTasks: [Task<Void, Never>] = []
    @ObservationIgnored var timeout: Task<Void, Never>?
    @ObservationIgnored var generation = UUID()
    @ObservationIgnored var startTime = Date()
    @ObservationIgnored var shotTime = ContinuousClock.now
    @ObservationIgnored var backgrounded = false
    @ObservationIgnored private var forDot: ((Result<Shot, VoiceFailure>) -> Void)?
    @ObservationIgnored private var allowBackgroundShot = false
    @ObservationIgnored private(set) var requestedGlassesID: String?
    @ObservationIgnored private var previousMode: CaptureMode?
    @ObservationIgnored private var holdOwner: UUID?
    @ObservationIgnored private var holdTimer: Task<Void, Never>?
    @ObservationIgnored private var reusedConnection = false
    @ObservationIgnored private var usedPrewarm = false
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored var recoveryGrace: Duration = .milliseconds(1200)
    private(set) var checkingPreview = false
    private(set) var currentHold: PreviewHold?
    @ObservationIgnored private var onPreviewShutter: (() -> Void)?
    @ObservationIgnored var previewShotListener: (any AnyListenerToken)?
    @ObservationIgnored var previewShotID = UUID()
    @ObservationIgnored var holdDuration: Duration = .seconds(60)
    private(set) var holdUntil: ContinuousClock.Instant?
    // True while opening or holding the first preview without a shutter request.
    private(set) var preparingFirstPhoto = false
    let shutter = GlassesShutter()
    private(set) var buttonOnly = false
    var takingDotPhoto: Bool { forDot != nil }
    var dotCameraActive: Bool { buttonOnly || preparingFirstPhoto || takingDotPhoto || phase == .holding }
    var mayUseCamera: Bool { !backgrounded || (dotCameraActive && allowBackgroundShot) }

    func listenForShutter(glasses: String) {
        guard shutter.status == .connecting, !simulated, registered, !reviewing, !registering,
              glassesLinked == true, glassesWorn != false, glassesID == glasses, !glasses.isEmpty else { return }
        if active {
            if dotCameraActive, requestedGlassesID == glasses, let session, matchesRequestedGlasses(session.deviceId) {
                shutter.attach(to: session)
            }
            return
        }
        buttonOnly = true
        allowBackgroundShot = true
        requestedGlassesID = glasses
        start()
    }

    func stopListeningForShutter() {
        shutter.disable(session: buttonOnly ? nil : session)
        if buttonOnly { stop() }
    }

    func prepareFirstPhoto(glasses: String, owner: UUID) {
        guard registered, !active, !reviewing, !registering, glassesLinked == true,
              glassesWorn != false, glassesID == glasses, !glasses.isEmpty else { return }
        previousMode = mode
        mode = .preview
        requestedGlassesID = glasses
        allowBackgroundShot = true
        holdOwner = owner
        preparingFirstPhoto = true
        let token = generation
        // Bound startup separately from the 60s idle period. A real request
        // that joins startup gets its normal hands-free deadline.
        sessionTasks.append(Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, generation == token, preparingFirstPhoto, phase != .holding else { return }
            releasePreview()
        })
        start()
    }

    private var previewEligible: Bool {
        guard registered, mode == .preview, let requestedGlassesID, glassesID == requestedGlassesID,
              glassesLinked != false, glassesWorn != false, code == nil else { return false }
        #if DEBUG
        if simulated { return true }
        #endif
        return session?.state == .started &&
            matchesRequestedGlasses(session?.deviceId)
    }

    private var livePreviewState: StreamState {
        #if DEBUG
        if simulated { return checkingPreview ? .starting : .streaming }
        #endif
        return camera?.stream.state ?? .stopped
    }

    // Read live state, not the queued publisher event. Only tolerate a brief
    // renegotiation on this exact session. Never start another stream here.
    func checkHeldStream(_ state: StreamState) {
        guard phase == .holding else { return }
        guard let until = holdUntil, .now < until else { releasePreview(.expired); return }
        // A device pause can make previewEligible false before the stream callback.
        if state == .paused || session?.state == .paused { shutter.interrupted(paused: true) }
        guard previewEligible else { releasePreview(.interrupted); return }
        switch state {
        case .streaming:
            guard checkingPreview else { return }
            if takingDotPhoto { captureHeldPreview() }
            else {
                currentHold?.resumed()
                cancelRecovery()
            }
        case .waitingForDevice, .starting:
            guard !checkingPreview else { return }
            checkingPreview = true
            let grace = recoveryGrace
            let token = generation
            recovery = Task { [weak self] in
                do { try await Task.sleep(for: grace) } catch { return }
                guard let self, !Task.isCancelled, generation == token, phase == .holding,
                      holdUntil == until, checkingPreview else { return }
                if camera?.stream.state == .streaming { checkHeldStream(.streaming) }
                else { releasePreview(.interrupted) }
            }
        case .paused, .stopping, .stopped:
            releasePreview(.interrupted)
        }
    }

    private func cancelRecovery() {
        recovery?.cancel()
        recovery = nil
        checkingPreview = false
    }

    private func captureHeldPreview() {
        if checkingPreview { currentHold?.resumed() }
        clearHoldTimer(.reused)
        usedPrewarm = preparingFirstPhoto
        preparingFirstPhoto = false
        reusedConnection = true
        phase = .ready
        capture()
    }

    // A hold belongs to one hands-free activation, never to the next call.
    // An expired connection is closed even if iOS delayed the timer while locked.
    private func holdPreview() -> Bool {
        guard holdOwner != nil, previewEligible else { return false }
        let state = livePreviewState
        guard state == .streaming || state == .starting || state == .waitingForDevice else { return false }
        currentHold = PreviewHold()
        let until = ContinuousClock.now + holdDuration
        holdUntil = until
        phase = .holding
        holdTimer = Task { [weak self] in
            do { try await Task.sleep(until: until, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled, holdUntil == until else { return }
            releasePreview(.expired)
        }
        if state != .streaming { checkHeldStream(state) }
        return phase == .holding
    }

    func releasePreview(_ reason: PreviewHold.End = .closed) {
        // Turning off retention during a requested shot lets that one shot finish.
        holdOwner = nil
        if preparingFirstPhoto || phase == .holding {
            currentHold?.finish(reason)
            stop(dotError: tr("미리보기가 중단됐어요. 다시 연결하세요."))
            shutter.resume?()
        }
    }

    private func clearHoldTimer(_ reason: PreviewHold.End = .closed) {
        cancelRecovery()
        currentHold?.finish(reason)
        currentHold = nil
        holdTimer?.cancel()
        holdTimer = nil
        holdUntil = nil
    }

    func takeDotPhoto(allowBackground: Bool = false, glasses: String? = nil, captureMode: CaptureMode = .full,
                      keepFor owner: UUID? = nil, onPreviewShutter: (() -> Void)? = nil,
                      _ completion: @escaping (Result<Shot, VoiceFailure>) -> Void) {
        guard !takingDotPhoto else {
            completion(.failure(VoiceFailure(tr("안경 연결을 확인하세요."))))
            return
        }
        let eligible = allowBackground && captureMode == .preview && glasses != nil
        if buttonOnly {
            guard allowBackground, glasses == requestedGlassesID, glasses == glassesID, registered,
                  glassesLinked == true, glassesWorn != false, !registering, !reviewing else {
                completion(.failure(VoiceFailure(tr("안경 연결을 확인하세요."))))
                return
            }
            self.onPreviewShutter = eligible ? onPreviewShutter : nil
            buttonOnly = false
            previousMode = mode
            mode = captureMode
            holdOwner = eligible ? owner : nil
            forDot = completion
            // If the device session is still starting, its .started event
            // will attach the camera. Otherwise promote it in place.
            if phase == .buttonStandby {
                guard let session, session.state == .started else {
                    fail(tr("안경 연결을 확인하세요."))
                    return
                }
                phase = .starting
                startTime = Date()
                do { try attachCamera(session, generation) }
                catch { fail(tr("안경 연결을 확인하세요.")) }
            }
            return
        }
        if preparingFirstPhoto || phase == .holding {
            guard eligible, owner != nil, owner == holdOwner, glasses == requestedGlassesID,
                  !registering, !reviewing, registered, glassesID == glasses,
                  glassesLinked != false, glassesWorn != false, mode == .preview, code == nil else {
                releasePreview()
                completion(.failure(VoiceFailure(tr("안경 연결을 확인하세요."))))
                return
            }
            if preparingFirstPhoto && (phase == .permission || phase == .starting) {
                // The command arrived before the first frame. Use the existing
                // opening session and let markReady issue the only shutter.
                self.onPreviewShutter = onPreviewShutter
                preparingFirstPhoto = false
                forDot = completion
                recordDotStage(.firstFrame)
                return
            }
            if let until = holdUntil, ContinuousClock.now < until, previewEligible {
                let state = livePreviewState
                if state == .streaming || state == .starting || state == .waitingForDevice {
                    self.onPreviewShutter = onPreviewShutter
                    forDot = completion
                    if state == .streaming { captureHeldPreview() }
                    else { checkHeldStream(state) }
                    return
                }
            }
            let expired = holdUntil.map { ContinuousClock.now >= $0 } ?? false
            releasePreview(expired ? .expired : .interrupted)
        }
        guard registered, !active, !backgrounded || allowBackground, !reviewing, !registering else {
            completion(.failure(VoiceFailure(tr("안경 등록과 연결 상태를 확인한 뒤 앱을 열고 다시 시도하세요."))))
            return
        }
        self.onPreviewShutter = eligible ? onPreviewShutter : nil
        previousMode = mode
        holdOwner = eligible ? owner : nil
        reusedConnection = false
        requestedGlassesID = glasses
        allowBackgroundShot = allowBackground
        forDot = completion
        recordDotStage(.permission)
        mode = captureMode
        start()
    }

    // DAT stops asynchronously. A later request must not overlap a previous
    // Wi-Fi connection's teardown, even after the UI has returned to idle.
    func waitForCameraRelease() async throws {
        guard let previous = closingSession else { return }
        let start = ContinuousClock.now
        while let delay = try Self.releasePollDelay(previous.state, elapsed: start.duration(to: .now)) {
            try await Task.sleep(for: delay)
        }
        if closingSession === previous { closingSession = nil }
    }

    static func releasePollDelay(_ state: DeviceSessionState, elapsed: Duration) throws -> Duration? {
        if state == .stopped { return nil }
        // Give an already stopping session time to drain. A stuck active session
        // still fails at four seconds. Never proceed merely because time passed.
        let limit: Duration = state == .stopping ? .seconds(8) : .seconds(4)
        guard elapsed < limit else {
            throw VoiceFailure(tr("이전 카메라 연결이 종료되지 않았어요. 잠시 후 다시 시도하세요."))
        }
        return elapsed < .milliseconds(100) ? .milliseconds(20) : .milliseconds(80)
    }

    func matchesRequestedGlasses(_ sessionID: String?) -> Bool {
        guard let requestedGlassesID else { return true }
        return requestedGlassesID == sessionID && requestedGlassesID == glassesID &&
            requestedGlassesID == selector?.activeDevice && glassesLinked != false && glassesWorn != false
    }

    func cancelDotPhoto() {
        if dotCameraActive { stop() }
    }

    let awareBuild = Bundle.main.object(forInfoDictionaryKey: "WiFiAwareServices") != nil
    let supportsAware = WACapabilities.supportedFeatures.contains(.wifiAware)
    var policy: String { awareBuild ? tr("Wi-Fi Aware 우선") : tr("SoftAP 비교") }
    var connectionSummary: String {
        guard simulated else { return pairing.summary }
        if pairing.stage == .paired { return tr("모의 페어링 완료") }
        return tr("모의 ") + pairing.summary
    }
    var active: Bool { phase != .idle }
    var canShoot: Bool { phase == .ready && code == nil && !reviewing && mayUseCamera }
    var message: String {
        switch phase {
        case .idle: registering ? tr("Meta AI에서 등록을 완료하세요") : (registered ? tr("카메라 대기 중") : tr("안경 등록 필요"))
        case .permission: tr("카메라 권한 확인 중")
        case .starting: tr("카메라 연결 중")
        case .ready: tr("촬영 가능")
        case .shooting: tr("사진 수신 중")
        case .holding: tr("카메라 연결 유지 중")
        case .buttonStandby: shutter.status.label
        }
    }

    func start() {
        guard !active, mayUseCamera, registered else { return }
        issue = nil
        startup = nil
        pairing = CameraPairing(stage: awareBuild && supportsAware ? .waiting : .disabled)
        phase = .permission
        let token = generation
        #if DEBUG
        if simulated {
            cameraPermission = .simulated
            phase = .starting
            if dotCameraActive {
                pairing.stage = .noRequest
                startTime = Date()
                markReady()
                return
            }
            pairing.stage = .prompt
            code = "123456"
            armTimeout(60, tr("모의 페어링 시간이 지났어요."))
            return
        }
        #endif
        requestCamera(token)
    }

    func markReady() {
        guard phase == .starting else { return }
        // A first frame can arrive while the user is still entering a code.
        if code == nil { timeout?.cancel() }
        startup = Date().timeIntervalSince(startTime)
        if pairing.stage == .waiting { pairing.stage = .noRequest }
        if preparingFirstPhoto {
            if !holdPreview() { stop() }
            return
        }
        phase = .ready
        if takingDotPhoto && canShoot { capture() }
    }

    func respondToPairing(confirm: Bool) {
        guard code != nil, pairing.stage == .prompt else { return }
        #if DEBUG
        if simulated {
            code = nil
            pairing.choose(aware: confirm)
            pairing.stage = confirm ? .paired : .cancelled
            startTime = Date()
            preview = mode == .preview ? Self.example() : nil
            markReady()
            return
        }
        #endif
        guard let handle = pairingHandle else { return }
        // iOS asks for this code after confirm(). Keep it visible until DAT finishes.
        pairing.choose(aware: confirm)
        if confirm { handle.confirm() } else { handle.cancel() }
    }

    func capture() {
        guard canShoot else { return }
        issue = nil
        phase = .shooting
        progress = 0
        shotTime = .now
        let token = generation
        armTimeout(60, tr("사진을 받지 못했어요. 다시 연결해 주세요."))
        #if DEBUG
        if simulated {
            let request = previewShotID
            sessionTasks.append(Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard token == generation, request == previewShotID else { return }
                receive(Self.example().jpegData(compressionQuality: 0.95) ?? Data(), token)
            })
            return
        }
        #endif
        guard let camera else { fail(tr("카메라에 다시 연결해 주세요.")); return }
        guard matchesRequestedGlasses(session?.deviceId) else {
            fail(tr("리모컨에 연결한 안경이 바뀌었습니다."))
            return
        }
        if takingDotPhoto { recordDotStage(.shutter) }
        switch mode {
        case .preview:
            if takingDotPhoto { listenForPreviewShot(camera.stream, token) }
            if !camera.stream.capturePhoto(format: .jpeg) {
                fail(tr("안경에서 촬영을 시작하지 못했어요. 착용 상태를 확인하세요."))
            } else {
                onPreviewShutter?()
                onPreviewShutter = nil
            }
        case .full: camera.photo.capturePhoto(resolution: .full, quality: .high)
        }
    }

    func receive(_ data: Data, _ token: UUID) {
        guard token == generation, phase == .shooting else { return }
        if takingDotPhoto { recordDotStage(.received) }
        let elapsed = shotTime.duration(to: .now) / .seconds(1)
        guard let image = UIImage(data: data), image.size.width > 0 else {
            fail(tr("수신한 사진을 열 수 없어요. 다시 촬영해 주세요."))
            return
        }
        timeout?.cancel()
        let shot = Shot(image: image, data: data, elapsed: elapsed, simulated: simulated,
                        reusedConnection: reusedConnection, usedPrewarm: usedPrewarm)
        record(elapsed, data.count)
        if let completion = forDot {
            forDot = nil
            clearPreviewShotListener()
            if !holdPreview() {
                if allowBackgroundShot { recordDotStage(.closing) }
                stop()
            }
            completion(.success(shot))
            return
        }
        latest = shot
        phase = .ready
        reviewing = true
    }

    func record(_ seconds: Double?, _ count: Int) {
        measurements.insert(.init(mode: mode, time: seconds, bytes: count,
                                  pairing: pairing, network: network.label), at: 0)
        if measurements.count > 100 { measurements.removeLast() }
    }

    func armTimeout(_ seconds: Int, _ text: String) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.fail(text)
        }
    }

    func fail(_ text: String) {
        currentHold?.finish(.interrupted)
        if dotCameraActive { shutter.interrupted() }
        if phase == .shooting { record(nil, 0) }
        if dotCameraActive { stop(dotError: text); return }
        stop()
        issue = text
    }

    func stop(dotError: String = tr("촬영을 취소했습니다.")) {
        generation = UUID()
        onPreviewShutter = nil
        shutter.detach()
        buttonOnly = false
        preparingFirstPhoto = false
        clearHoldTimer()
        holdOwner = nil
        reusedConnection = false
        usedPrewarm = false
        clearPreviewShotListener()
        timeout?.cancel()
        sessionTasks.forEach { $0.cancel() }
        sessionTasks.removeAll()
        let old = listeners
        listeners.removeAll()
        Task { for token in old { await token.cancel() } }
        // End the owning session once. Don't concurrently stop the photo,
        // camera capability, and session that share the same transport.
        if let session {
            switch session.state {
            case .idle, .stopped: break
            case .stopping: closingSession = session
            case .starting, .started, .paused:
                closingSession = session
                session.stop()
            }
        }
        camera = nil
        session = nil
        pairingHandle?.cancel()
        pairingHandle = nil
        pairing.stop()
        code = nil
        preview = nil
        phase = .idle
        if let previousMode { mode = previousMode; self.previousMode = nil }
        let pending = forDot
        forDot = nil
        allowBackgroundShot = false
        requestedGlassesID = nil
        pending?(.failure(VoiceFailure(dotError)))
    }

    func save() async {
        guard let shot = latest, !saving, savedID != shot.id else { return }
        saving = true
        defer { saving = false }
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            issue = tr("설정에서 %@의 사진 추가 권한을 허용하세요.", AppIdentity.name)
            return
        }
        let bytes = shot.data
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: bytes, options: nil)
            }
            savedID = shot.id
        } catch { issue = tr("저장하지 못했어요. 사진 접근 권한과 저장 공간을 확인하세요.") }
    }

    #if DEBUG
    func useDemo(_ enabled: Bool) {
        stop()
        clearDeviceListener()
        glassesID = nil
        simulated = enabled
        issue = nil
        latest = nil
        measurements = []
        registering = false
        cameraPermission = .unchecked
        pairing = CameraPairing()
        if enabled {
            registered = true
            deviceName = tr("모의 안경")
        } else {
            registered = false
            deviceName = nil
            configure()
        }
    }

    // A local test card. Never presented as a real glasses capture.
    static func example() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200), format: format).image { ctx in
            let colors: [UIColor] = [.systemIndigo,.systemBlue,.systemTeal,.systemMint,.systemYellow,.systemOrange]
            for (i, color) in colors.enumerated() {
                color.setFill()
                ctx.fill(CGRect(x: i * 150, y: 0, width: 150, height: 1200))
            }
            UIColor.black.withAlphaComponent(0.8).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 155, y: 305, width: 590, height: 590))
            for (text,y,sz) in [(AppIdentity.name,510,74),(tr("모의 촬영"),625,44)] {
                let style: [NSAttributedString.Key:Any] = [.font:UIFont.boldSystemFont(ofSize:CGFloat(sz)),.foregroundColor:UIColor.white]
                let w = (text as NSString).size(withAttributes:style).width
                (text as NSString).draw(at: CGPoint(x:(900-w)/2,y:CGFloat(y)),withAttributes:style)
            }
        }
    }
    #endif
}
