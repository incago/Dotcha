import AVFoundation
import Observation
import UIKit

// Store only unfinished call references, so recovery can never stop another Dot's call.
struct PendingVoice: Codable, Equatable {
    let workspace, dotID, callID: String
    init(_ dot: PersonalDot, _ id: String) {
        workspace = dot.workspace
        dotID = dot.id
        callID = id
    }
}

struct VoiceJournal {
    var file = URL.applicationSupportDirectory.appending(path: "PendingVoice.json")

    func read() throws -> [PendingVoice] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([PendingVoice].self, from: Data(contentsOf: file))
    }

    func save(_ items: [PendingVoice]) throws {
        if items.isEmpty {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // A call can end while locked. No credentials, SDP, or conversation content here.
        try JSONEncoder().encode(items).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = file
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try url.setResourceValues(settings)
    }
}

struct CallAudioRoute {
    let input, output: String
    let bluetooth: Bool
    let ports: [String]

    static func current() -> Self {
        let route = AVAudioSession.sharedInstance().currentRoute
        return Self(input: route.inputs.first?.portName ?? tr("확인 중"), output: route.outputs.first?.portName ?? tr("확인 중"),
                    bluetooth: route.inputs.first?.portType == .bluetoothHFP && route.outputs.first?.portType == .bluetoothHFP,
                    ports: route.inputs.map(\.uid) + route.outputs.map(\.uid))
    }

    static func select(_ device: String) throws {
        let session = AVAudioSession.sharedInstance()
        guard let port = session.availableInputs?.first(where: {
            $0.portType == .bluetoothHFP && $0.portName == device
        }) else { throw VoiceFailure(tr("선택한 Bluetooth 기기의 통화 마이크를 찾을 수 없습니다.")) }
        try session.setPreferredInput(port)
    }
}

struct IncomingAudioDetector {
    private var quiet = false
    private var elevated = 0

    // Require silence followed by two samples above threshold. Never infer spoken content.
    mutating func observe(_ level: Double?) -> Bool {
        guard let level, level.isFinite, (0...1).contains(level) else { elevated = 0; return false }
        if level < 0.008 { quiet = true }
        elevated = quiet && level >= 0.02 ? elevated + 1 : 0
        if elevated < 2 { return false }
        quiet = false
        elevated = 0
        return true
    }
}

@MainActor @Observable final class DotCall {
    let visual: VisualQuestion
    struct Attempt: Identifiable {
        let id: UUID
        let source: String
        let latency, audioReady, firstOutput, estimatedAudio: Double?
        let recoveries: Int
        let background, startedInBackground, hfp, cleanEnd: Bool
        let autoRequested, autoStarted: Bool
    }
    private(set) var recent: [Attempt] = []
    private(set) var source = ""
    enum Phase: String {
        case recovering = "이전 통화 정리 중"
        case system = "iOS 통화 준비 중"
        case idle = "통화 대기", permission = "마이크 확인 중", preparing = "오디오 준비 중"
        case creating = "Dot에 연결 중", attaching = "Dot 응답 대기 중", negotiating = "음성 연결 중"
        case live = "통화 중", ending = "통화 종료 중"
    }
    private(set) var phase = Phase.idle
    private(set) var muted = false
    private(set) var pendingMute: Bool?
    var canListen: Bool { phase == .live && !muted && !reconnecting }
    private(set) var since: Date?
    private(set) var latency: Double?
    private(set) var reconnecting = false
    private(set) var recoveries = 0
    private(set) var estimatedAudio: Double?
    @ObservationIgnored private var detector = IncomingAudioDetector()
    @ObservationIgnored private var observingPhoto: UUID?
    @ObservationIgnored private var sampling: UUID?
    @ObservationIgnored private var activity = ConversationActivity()
    @ObservationIgnored private var avatarSession: UUID?
    @ObservationIgnored private var animateMicrophone = false
    private(set) var expression = CallExpression.listening(0)

    func showAvatar(_ visible: Bool, animateMic: Bool = true) {
        animateMicrophone = visible && animateMic
        avatarSession = visible && phase == .live ? UUID() : nil
        resetActivity()
    }

    private func resetActivity() {
        activity = ConversationActivity()
        updateExpression()
    }

    private func updateExpression() {
        let next: CallExpression = reconnecting ? .recovering : activity.expression(at: .now, muted: muted)
        if expression != next { expression = next }
    }

    @ObservationIgnored private let recoveryLimit: Duration
    private(set) var firstOutput: Double?
    private(set) var audioReady: Double?
    private(set) var continuedInBackground = false
    private(set) var lastControl = ""
    private(set) var returnStatus = ""
    private(set) var serverStatus = ""
    private(set) var bluetooth = false
    private(set) var autoStarted = false
    private(set) var route = ""
    private var callFailure: String?
    private(set) var unconfirmedPhoto = false
    var issue: String? {
        guard unconfirmedPhoto else { return callFailure }
        return [VisualQuestion.checkReceipt, callFailure].compactMap { $0 }.joined(separator: "\n")
    }
    private(set) var denied = false
    enum MicrophoneAccess {
        case granted, denied, undetermined

        @MainActor static var current: Self {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: .granted
            case .denied: .denied
            default: .undetermined
            }
        }
    }

    // Reading the setting after a return must never prompt or resume a call.
    func refreshMicrophoneAccess(_ access: MicrophoneAccess) {
        guard !busy else { return }
        denied = access == .denied
    }
    var busy: Bool { phase != .idle }
    @ObservationIgnored private var media: (any VoiceMedia)?
    @ObservationIgnored private var phone: (any PhoneSession)?
    @ObservationIgnored private let makePhone: () -> any PhoneSession
    @ObservationIgnored private var requiredBluetooth: String?
    @ObservationIgnored private var grant: RemoteHandsFree?
    @ObservationIgnored private var startedInBackground = false
    @ObservationIgnored private let currentRoute: () -> CallAudioRoute
    @ObservationIgnored private let selectInput: (String) throws -> Void
    @ObservationIgnored private var hfpRoute: [String]?
    @ObservationIgnored private var backgrounded = false
    @ObservationIgnored private var attempt = UUID()
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private let journal: VoiceJournal
    @ObservationIgnored private let permission: () async -> MicrophoneAccess
    @ObservationIgnored private let makeMedia: () throws -> any VoiceMedia
    @ObservationIgnored private let stopBudget: Duration
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var previewingCall = false
    #endif

    init(journal: VoiceJournal = VoiceJournal(),
         unconfirmedPhoto: Bool = false,
         stopBudget: Duration = .milliseconds(1250),
         recoveryLimit: Duration = .seconds(8),
         visual: VisualQuestion = VisualQuestion(),
         currentRoute: @escaping () -> CallAudioRoute = CallAudioRoute.current,
         selectInput: @escaping (String) throws -> Void = CallAudioRoute.select,
         permission: @escaping () async -> MicrophoneAccess = {
             let access = MicrophoneAccess.current
             guard access == .undetermined, UIApplication.shared.applicationState == .active else { return access }
             return await AVAudioApplication.requestRecordPermission() ? .granted : .denied
         },
         makePhone: @escaping () -> any PhoneSession = { SystemPhone() },
         makeMedia: @escaping () throws -> any VoiceMedia = { try VoicePeer() }) {
        self.journal = journal
        self.unconfirmedPhoto = unconfirmedPhoto
        self.stopBudget = stopBudget
        self.recoveryLimit = recoveryLimit
        self.visual = visual
        self.currentRoute = currentRoute
        self.selectInput = selectInput
        self.permission = permission
        self.makeMedia = makeMedia
        self.makePhone = makePhone
    }

    func start(_ dot: PersonalDot, on signal: any DotSignaling, bluetoothName: String? = nil,
               fromBackground: Bool = false, shortcut: Bool = false,
               remoteGrant: RemoteHandsFree? = nil,
               afterCall: (@MainActor () async -> Void)? = nil) {
        guard !busy else { return }
        attempt = UUID()
        visual.prepareCall()
        requiredBluetooth = bluetoothName
        grant = remoteGrant
        if let remoteGrant, remoteGrant.target != SavedDot(dot) { remoteGrant.revoke() }
        autoStarted = false
        startedInBackground = fromBackground
        hfpRoute = nil
        source = bluetoothName != nil ? tr("리모컨") : (shortcut ? tr("단축어") : tr("앱"))
        backgrounded = fromBackground
        bluetooth = false
        audioReady = nil
        firstOutput = nil
        reconnecting = false
        recoveries = 0
        estimatedAudio = nil
        pendingMute = nil
        sampling = nil
        observingPhoto = nil
        detector = IncomingAudioDetector()
        continuedInBackground = false
        lastControl = ""
        returnStatus = ""
        serverStatus = ""
        callFailure = nil
        unconfirmedPhoto = false
        denied = false
        muted = false
        latency = nil
        phase = .permission
        if backgrounded { protectTransition() }
        let start = ContinuousClock.now
        Task {
            await run(dot, signal, start, restoring: afterCall != nil)
            grant = nil
            // Keep background execution until remote restoration finishes, including when locked.
            await afterCall?()
            finishBackgroundTask()
            phase = .idle
        }
    }

    func toggleMute() {
        guard phase == .live, pendingMute == nil, let phone else { return }
        let requested = !muted
        pendingMute = requested
        // Close both audio paths before requesting CallKit. Only its callback can reopen them.
        if requested { applyMute(true) }
        phone.requestMute(requested)
    }

    private func applyMute(_ value: Bool) {
        muted = value
        activity.silenceMic()
        updateExpression()
        if phase == .live { media?.mute(value || reconnecting) }
        if value { grant?.turnOff(); visual.muted() }
    }

    func end(_ reason: String? = nil) {
        guard busy, phase != .ending else { return }
        if reason != nil || phase != .live { grant?.revoke() }
        phase = .ending
        pendingMute = nil
        reconnecting = false
        showAvatar(false)
        sampling = nil
        if backgrounded { protectTransition() }
        // A normal hangup can interrupt a post too. Retain only the uncertainty
        // flag before visual.end() clears the image, question and request state.
        unconfirmedPhoto = visual.needsReceiptCheck
        callFailure = reason
        // Stop capture synchronously even if create or attach has yet to return.
        media?.close()
        media = nil
        visual.end()
        visual.metrics.diagnostics.end()
        phone?.finish(failed: reason != nil)
        since = nil
        route = ""
        #if DEBUG && targetEnvironment(simulator)
        if previewingCall { previewingCall = false; phase = .idle }
        #endif
    }

    func background() {
        backgrounded = true
        showAvatar(false)
        visual.background()
        guard busy else { return }
        if phase == .live { continuedInBackground = true; return }
        protectTransition()
    }

    func foreground() {
        backgrounded = false
        finishBackgroundTask()
    }

    private func protectTransition() {
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Dot call transition") { [weak self] in
                if self?.phase != .live { self?.end(tr("잠금을 풀고 다시 연결하세요.")) }
                self?.finishBackgroundTask()
            }
        }
    }

    private func finishBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    private static var routeChangeMessage: String { tr("Bluetooth 연결이 바뀌어 통화를 종료했어요.") }

    func updateRoute(notified: Bool = false) {
        guard phase == .live else { return }
        let current = currentRoute()
        let input = current.input, output = current.output, ports = current.ports
        if route.isEmpty || bluetooth != current.bluetooth {
            visual.metrics.diagnostics.record(.audio(bluetooth: current.bluetooth))
        }
        if bluetooth != current.bluetooth { bluetooth = current.bluetooth }
        let missingRequestedDevice = requiredBluetooth.map { !bluetooth || output != $0 || input != $0 } ?? false
        let changed = missingRequestedDevice || (hfpRoute != nil && hfpRoute != ports)
        if notified || changed { visual.metrics.diagnostics.record(.routeChanged) }
        if changed {
            end(Self.routeChangeMessage)
            return
        }
        if bluetooth { hfpRoute = ports }
        let description = tr("마이크 · %@\n출력 · %@", input, output)
        if route != description { route = description }
        validateGlasses()
    }

    func validateGlasses() {
        visual.validateGlasses()
        if let grant, !grant.valid { grant.revoke() }
    }

    private func pauseForRecovery() {
        reconnecting = true
        resetActivity()
        sampling = nil
        detector = IncomingAudioDetector()
        visual.pauseForRecovery()
    }

    func clearHistory() {
        guard !busy else { return }
        recent = []
        visual.clearDiagnostics()
    }

    private func check() throws {
        if phase == .ending { throw CancellationError() }
    }

    private func run(_ dot: PersonalDot, _ signal: any DotSignaling, _ start: ContinuousClock.Instant,
                     restoring: Bool) async {
        var allocated: PendingVoice?
        var entries = [PendingVoice]()
        var conflicts = [PendingVoice]()
        do {
            try check()
            let access = await permission()
            try check()
            switch access {
            case .granted: break
            case .undetermined:
                throw VoiceFailure(tr("iPhone 잠금을 풀고 앱에서 마이크 접근을 허용하세요."))
            case .denied:
                denied = true
                end()
                throw CancellationError()
            }
            phase = .recovering
            entries = try journal.read()
            for previous in entries where previous.workspace == dot.workspace && previous.dotID == dot.id {
                do {
                    try await signal.stop(dot, id: previous.callID)
                } catch is VoiceStopConflict {
                    // Keep the pending ID until the server accepts this user-initiated call.
                    // Only the stop endpoint can take this path. Never retry create or attach.
                    try check()
                    conflicts.append(previous)
                    serverStatus = tr("이전 통화 종료 요청 409 · 새 발신 확인 중")
                    continue
                }
                entries.removeAll { $0 == previous }
                try journal.save(entries)
                serverStatus = tr("이전 통화 정리 완료")
                try check()
            }
            phase = .system
            let phone = makePhone()
            self.phone = phone
            let token = attempt
            phone.onEnd = { [weak self] reason in
                guard let self, attempt == token, busy, phase != .ending else { return }
                visual.metrics.diagnostics.record(self.phone?.audioInterrupted == true ? .interrupted : .systemEnd)
                lastControl = tr("시스템 통화 종료")
                end(reason)
            }
            phone.onMute = { [weak self] value in
                guard let self, attempt == token, busy, phase != .ending else { return }
                // A delayed unmute must not override a newer local request to mute.
                if pendingMute == true && !value { return }
                pendingMute = nil
                visual.metrics.diagnostics.record(.muted(value))
                applyMute(value)
                lastControl = value ? tr("음소거") : tr("음소거 해제")
            }
            try await phone.activate()
            try check()
            audioReady = start.duration(to: .now) / .seconds(1)
            if let requiredBluetooth { try selectInput(requiredBluetooth) }
            phase = .preparing
            let peer = try makeMedia()
            media = peer
            let offer = try await peer.offer()
            try check()
            phase = .creating
            let reply = try await signal.create(dot, offer: offer)
            let pending = PendingVoice(dot, reply.id)
            allocated = pending
            if !entries.contains(pending) { entries.append(pending) }
            try journal.save(entries)
            try check()
            phase = .attaching
            try await peer.accept(reply.answer)
            try check()
            try await signal.attach(dot, id: reply.id)
            try check()
            if !conflicts.isEmpty {
                entries.removeAll { $0 != pending && conflicts.contains($0) }
                try journal.save(entries)
                serverStatus = tr("이전 통화 종료 요청 409 · 새 발신 접수")
            }
            phase = .negotiating
            let deadline = ContinuousClock.now + .seconds(25)
            while !peer.connected {
                try check()
                guard !peer.failed, ContinuousClock.now < deadline else {
                    throw VoiceFailure(tr("음성 연결이 되지 않았습니다. 다른 Wi-Fi나 셀룰러에서 시도하세요."))
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            try check()
            phase = .live
            updateRoute()
            try check()
            let liveAt = ContinuousClock.now
            peer.onOutputStart = { [weak self] time in
                guard let self, self.attempt == token, self.phase == .live, !self.reconnecting, time >= liveAt else { return }
                if self.firstOutput == nil { self.firstOutput = start.duration(to: time) / .seconds(1) }
                self.visual.metrics.outputStarted(at: time)
                if self.avatarSession != nil, !self.backgrounded {
                    self.activity.started(at: time)
                    self.updateExpression()
                }
            }
            peer.startAudio(muted: muted)
            if let service = signal as? any VisualTransport {
                visual.begin(dot, on: service, remoteGrant: grant, continuingCall: true)
            }
            visual.metrics.diagnostics.record(.connected)
            phone.connected()
            if backgrounded { continuedInBackground = true }
            finishBackgroundTask()
            since = Date()
            latency = Double(start.duration(to: .now) / .milliseconds(1)) / 1000
            visual.metrics.change(to: .voice)
            // Give CallKit/WebRTC a moment to settle before sharing the HFP input with Speech.
            let readyAt = ContinuousClock.now + .milliseconds(600)
            var pendingAutomatic = requiredBluetooth == nil ? nil : grant
            var lostAt: ContinuousClock.Instant?
            while phase == .live {
                guard !peer.failed else { throw VoiceFailure(tr("음성 연결이 끊겼습니다.")) }
                updateRoute()
                try check()
                let now = ContinuousClock.now
                if let lostAt, lostAt.duration(to: now) >= recoveryLimit {
                    throw VoiceFailure(tr("네트워크 복구 시간이 지났습니다. 연결을 확인한 뒤 다시 전화하세요."))
                }
                if !peer.connected {
                    if lostAt == nil {
                        lostAt = now
                        peer.mute(true)
                        pauseForRecovery()
                    }
                    try await Task.sleep(for: .milliseconds(200))
                    continue
                }
                if lostAt != nil {
                    lostAt = nil
                    reconnecting = false
                    resetActivity()
                    recoveries += 1
                    peer.mute(muted)
                    if canListen { visual.resumeAfterRecovery() }
                }
                sampleLevel(peer, start: start, liveAt: liveAt)
                if let reservation = pendingAutomatic, ContinuousClock.now >= readyAt {
                    pendingAutomatic = nil
                    if reservation.matches(dot, device: requiredBluetooth), canListen, bluetooth,
                       let camera = reservation.camera, visual.destination == dot,
                       visual.phase == .ready, !visual.handsFree {
                        visual.startHandsFree(camera, bluetooth: true, muted: false, automatic: reservation)
                        autoStarted = visual.automatic === reservation && visual.armed
                    }
                    if !autoStarted { reservation.revoke() }
                }
                try await Task.sleep(for: .milliseconds(300))
            }
        } catch {
            if phase != .ending {
                if !conflicts.isEmpty && allocated == nil {
                    serverStatus = tr("이전 통화 종료 요청 409 · 기록 유지")
                }
                let message = (error as? VoiceFailure)?.message ?? tr("오류가 발생했습니다. 다시 시도하세요.")
                end(phase == .live ? message : "\(tr(phase.rawValue)) · \(message)")
            }
        }
        end()
        if restoring { returnStatus = tr("통화 오디오 해제 대기") }
        let audioLimit = ContinuousClock.now + .milliseconds(2300)
        if let allocated {
            do {
                let confirmed = try await stopServer(dot, signal, allocated, bounded: restoring)
                if confirmed {
                    entries.removeAll { $0 == allocated }
                    try journal.save(entries)
                } else {
                    // The existing journal is checked before the next call can open its microphone.
                    serverStatus = tr("서버 종료 응답 대기 · 다음 발신 전에 다시 확인합니다.")
                }
            } catch is VoiceStopConflict {
                serverStatus = tr("통화 종료 요청 409 · 다음 발신 때 다시 확인합니다.")
            } catch {
                grant?.revoke()
                serverStatus = tr("서버 종료 미확인 · 다음 통화 전에 다시 정리합니다.")
                if callFailure == nil { callFailure = tr("통화 종료 응답을 확인하지 못했습니다.") }
            }
        }
        if restoring {
            while phone?.releasingAudio == true && ContinuousClock.now < audioLimit {
                try? await Task.sleep(for: .milliseconds(50))
            }
            returnStatus = phone?.releasingAudio == true ? tr("통화 오디오 해제 지연") : tr("통화 오디오 정리 완료")
        }
        phone = nil
        recent.insert(Attempt(id: attempt, source: source, latency: latency, audioReady: audioReady,
                              firstOutput: firstOutput, estimatedAudio: estimatedAudio, recoveries: recoveries, background: continuedInBackground,
                              startedInBackground: startedInBackground, hfp: bluetooth,
                              cleanEnd: callFailure == nil && latency != nil && !entries.contains(where: { $0 == allocated }),
                              autoRequested: requiredBluetooth != nil && grant != nil, autoStarted: autoStarted), at: 0)
        if recent.count > 10 { recent.removeLast() }
    }

    private func sampleLevel(_ peer: any VoiceMedia, start: ContinuousClock.Instant, liveAt: ContinuousClock.Instant) {
        let metrics = visual.metrics
        let photo = metrics.pendingAudio
        let needFirst = firstOutput == nil && estimatedAudio == nil && liveAt.duration(to: .now) < .seconds(15)
        let session = backgrounded ? nil : avatarSession
        if session != nil { updateExpression() }
        let measuring = needFirst || photo != nil
        guard sampling == nil, measuring || session != nil else { return }
        if observingPhoto != photo {
            observingPhoto = photo
            detector = IncomingAudioDetector()
        }
        let request = UUID()
        sampling = request
        peer.sampleLevels(includeMicrophone: session != nil && animateMicrophone && !muted) { [weak self] levels in
            guard let self, sampling == request else { return }
            sampling = nil
            guard phase == .live, !reconnecting else { return }
            let time = ContinuousClock.now
            if let session, avatarSession == session {
                activity.observe(levels, at: time)
                if muted || !animateMicrophone { activity.silenceMic() }
                updateExpression()
            }
            guard measuring, metrics.pendingAudio == photo, detector.observe(levels.incoming) else { return }
            if needFirst && firstOutput == nil { estimatedAudio = start.duration(to: time) / .seconds(1) }
            if let photo { metrics.estimatedAudio(at: time, photo: photo) }
        }
    }

    // A suspended web view may not even run its JS timeout. Only the owning call
    // mutates the journal. A late response cannot clear a subsequent call's entry.
    private func stopServer(_ dot: PersonalDot, _ signal: any DotSignaling, _ pending: PendingVoice,
                            bounded: Bool) async throws -> Bool {
        let id = pending.callID
        guard bounded else { try await signal.stop(dot, id: id); return true }
        let owner = attempt
        let (results, sender) = AsyncThrowingStream<Bool, Error>.makeStream()
        Task { @MainActor [weak self] in
            do {
                try await signal.stop(dot, id: id)
                if case .terminated = sender.yield(true), let self, attempt == owner {
                    // The standby deadline is local. A later server acknowledgement still
                    // counts, unless another call has taken ownership of the journal.
                    var current = try journal.read()
                    if current.contains(pending) {
                        current.removeAll { $0 == pending }
                        try journal.save(current)
                        serverStatus = tr("서버 종료 확인 완료")
                    }
                }
                sender.finish()
            } catch { sender.finish(throwing: error) }
        }
        let budget = stopBudget
        let timeout = Task {
            do { try await Task.sleep(for: budget) } catch { return }
            sender.finish()
        }
        defer { timeout.cancel() }
        for try await confirmed in results { return confirmed }
        return false
    }
}

#if DEBUG && targetEnvironment(simulator)
// Isolated UI fixture. No CallKit, recording, credentials or network transport.
extension DotCall {
    func previewInterruption(disconnected: Bool) {
        guard previewingCall, phase == .live, !reconnecting else { return }
        if disconnected { end(Self.routeChangeMessage) }
        else { pauseForRecovery() }
    }

    func previewCallHistory() {
        guard !busy, recent.isEmpty, visual.metrics.mode == nil else { return }
        recent = [
            Attempt(id: UUID(), source: tr("리모컨"), latency: 12.48, audioReady: 1.3,
                    firstOutput: nil, estimatedAudio: 15.3, recoveries: 1, background: true,
                    startedInBackground: true, hfp: true, cleanEnd: true, autoRequested: true, autoStarted: true),
            Attempt(id: UUID(), source: tr("단축어"), latency: nil, audioReady: 1.2,
                    firstOutput: nil, estimatedAudio: nil, recoveries: 0, background: true,
                    startedInBackground: false, hfp: false, cleanEnd: false, autoRequested: false, autoStarted: false)
        ]
        let metrics = visual.metrics
        let now = ContinuousClock.now
        if ProcessInfo.processInfo.arguments.contains("-mockDiagnostics") {
            let log = metrics.diagnostics
            log.begin()
            log.record(.connected)
            log.record(.handsFree(true))
            log.record(.request(button: true))
            log.record(.received)
            log.record(.uploading)
            log.record(.ignored(.busy))
            log.record(.uploaded)
            log.record(.result(.attached))
            log.end()
        }
        metrics.change(to: .standby, at: now - .seconds(10952), reading: .init(
            phone: .init(82, charging: false), glasses: nil, device: nil))
        metrics.change(to: .voice, at: now - .seconds(7352), reading: .init(
            phone: .init(89, charging: true), glasses: .init(100, charging: nil), device: "demo"))
        metrics.change(to: .handsFree, at: now - .seconds(3752), reading: .init(
            phone: .init(100, charging: false), glasses: .init(87, charging: false), device: "demo"))
        metrics.change(to: nil, at: now, reading: .init(
            phone: .init(93, charging: false), glasses: .init(74, charging: false), device: "demo"))
    }

    func previewCall(_ dot: PersonalDot, camera: CameraModel, photo: Bool, expireOnPost: DotBrowser? = nil, fromRemote: Bool? = nil) {
        guard !busy, camera.simulated, dot.workspace == "demo" else { return }
        previewingCall = true
        callFailure = nil
        unconfirmedPhoto = false
        bluetooth = fromRemote ?? !photo
        source = bluetooth ? tr("리모컨") : tr("앱")
        phase = .live
        since = Date()
        applyMute(true)
        visual.begin(dot, on: PreviewPhotoRoom(expireOnPost: expireOnPost))
        if photo { visual.capture(camera, prompt: tr("사진에 어떤 색이 보이나요?")) }
    }
}

@MainActor private final class PreviewPhotoRoom: VisualTransport {
    weak var expireOnPost: DotBrowser?
    init(expireOnPost: DotBrowser?) { self.expireOnPost = expireOnPost }

    func upload(_ jpeg: Data, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> RoomPhoto {
        RoomPhoto(room: "preview", file: "test-card")
    }
    func submit(_ photo: RoomPhoto, question: String, to dot: PersonalDot, id: UUID, expires: Date?) async throws -> PhotoReceipt {
        if let expireOnPost {
            expireOnPost.previewLoginExpired(true)
            throw UnknownPhotoReceipt()
        }
        return PhotoReceipt(room: photo.room, id: "preview", confirmed: true)
    }
    func reply(after receipt: PhotoReceipt, from dot: PersonalDot, id: UUID) async throws -> PhotoReply {
        PhotoReply(text: tr("모의 전송을 확인했어요."), linked: true)
    }
    func cancelPhoto(_ id: UUID) {}
}
#endif
