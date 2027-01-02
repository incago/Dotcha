import AVFoundation
import UIKit
import MediaPlayer
import CryptoKit
import Observation
import Speech

enum RemoteInput: String, Sendable {
    case next = "다음 곡", previous = "이전 곡", toggle = "재생 / 일시 정지"
    case pause = "일시 정지", play = "재생", stop = "정지"

    enum Effect { case start, end, repeatToggle, disarm, ignore }

    func effect(live: Bool, waiting: Bool, sameDevice: Bool, otherAudio: Bool, unlimited: Bool = false) -> Effect {
        if live {
            return [.pause, .toggle, .stop].contains(self) ? .end : .ignore
        }
        guard waiting else { return .ignore }
        guard sameDevice, !otherAudio || (unlimited && self == .next) else { return .disarm }
        switch self {
        case .next: return .start
        case .previous: return .repeatToggle
        case .stop, .pause, .toggle, .play: return .disarm
        }
    }
}

enum StandbyMode {
    case continuous, once

    static let initial = Self.continuous

    func afterCall(fromRemote: Bool) -> Self? {
        // Only a remote dial consumes a one-shot reservation.
        fromRemote && self == .once ? nil : self
    }
}

enum StandbyLength: Int, CaseIterable {
    case ten = 10, thirty = 30, sixty = 60, unlimited = -1
    var duration: Duration? { self == .unlimited ? nil : .seconds(rawValue * 60) }
}

// HFP can still be the current route after the call ends. Require two consecutive
// observations of the original media port before playing the single ready cue.
struct StandbyRecovery {
    struct Port: Equatable {
        let uid, name: String
    }
    enum Decision: Equatable { case busy, activate, waitForRoute, settling, ready }
    let expected: Port
    private var matched = false

    mutating func observe(otherAudio: Bool, activated: Bool, output: Port?) -> Decision {
        guard !otherAudio else { matched = false; return .busy }
        guard activated else { matched = false; return .activate }
        guard output == expected else { matched = false; return .waitForRoute }
        if matched { return .ready }
        matched = true
        return .settling
    }
}

// Only resume a user's still-active standby interval on the identical media route.
// Bluetooth can restore standby, but must never start a call or capture a photo.
struct StandbyReturn {
    enum Decision { case wait, restore, cancel }
    let port: StandbyRecovery.Port
    let originalDeadline: ContinuousClock.Instant?

    func decide(current: StandbyRecovery.Port?, otherAudio: Bool, now: ContinuousClock.Instant) -> Decision {
        if let originalDeadline, now >= originalDeadline { return .cancel }
        return !otherAudio && current == port ? .restore : .wait
    }
}

@MainActor @Observable final class GlassesRemote {
    struct CallTransition {
        let grant: RemoteHandsFree?
        let restore: @MainActor () async -> Void
    }
    private(set) var pendingReturn: StandbyReturn?
    private(set) var mode: StandbyMode?
    var armed: Bool { mode != nil }
    private(set) var waitingForOutput = false
    private(set) var waitingForPlaybackToEnd = false
    var standbyWaitLabel: String {
        if camera?.glassesLinked == true && camera?.glassesWorn == false { return tr("안경 착용 대기") }
        return waitingForPlaybackToEnd ? tr("안경 오디오 연결 대기") : tr("안경 연결 대기")
    }
    var standbyHint: String {
        if waitingForPlaybackToEnd { return tr("다른 앱의 재생을 멈추고 돌아오면 대기를 다시 시도합니다.") }
        if pendingReturn != nil || camera?.glassesWorn == false {
            return tr("같은 안경을 다시 착용하고 오디오 출력이 연결되면 대기를 재개합니다.")
        }
        return tr("안경을 연결하고 제어 센터에서 오디오 출력을 안경으로 선택하세요.")
    }
    private(set) var requestingMicrophone = false
    var enabled: Bool { armed || waitingForOutput || pendingReturn != nil }
    var repeating: Bool { mode == .continuous }
    private(set) var lastEvent = ""
    private(set) var device = ""
    private(set) var message = ""
    private(set) var returnStatus = ""
    let recoveryLog: StandbyLog
    let handsFreePreference: HandsFreePreference
    @ObservationIgnored var currentDot: (() -> PersonalDot?)?
    private let defaults: UserDefaults
    private var disabledKey: String {
        #if DEBUG && targetEnvironment(simulator)
        if let id = ProcessInfo.processInfo.environment["DOTCHA_RELAUNCH_TEST"] {
            return "remoteDisabled." + id
        }
        #endif
        return "remoteDisabled"
    }
    var manuallyDisabled: Bool { defaults.bool(forKey: disabledKey) }
    var standbyLength: StandbyLength {
        didSet { defaults.set(standbyLength.rawValue, forKey: "standbyMinutes") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recoveryLog = StandbyLog(defaults: defaults)
        handsFreePreference = HandsFreePreference(defaults: defaults)
        standbyLength = StandbyLength(rawValue: defaults.integer(forKey: "standbyMinutes")) ?? .unlimited
    }

    private(set) var expiresAt: Date?
    private(set) var automatic: RemoteHandsFree?
    var autoEnabled: Bool { automatic?.valid == true }
    @ObservationIgnored private var targets: [(MPRemoteCommand, Any, Bool)] = []
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var expiration: Task<Void, Never>?
    @ObservationIgnored private var cue: Task<Void, Never>?
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    var unlimitedStandby: Bool { armed && !duringCall && deadline == nil }
    private var expired: Bool { deadline.map { ContinuousClock.now >= $0 } ?? false }
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var duringCall = false
    @ObservationIgnored private var ownsAudio = false
    @ObservationIgnored private var routeID = ""
    @ObservationIgnored weak var camera: CameraModel?
    @ObservationIgnored private var boundGlassesID: String?
    private var sameGlassesAvailable: Bool {
        guard let camera else { return true }
        guard camera.glassesWorn != false else { return false }
        guard let boundGlassesID else { return camera.glassesLinked != false }
        return camera.registered && camera.glassesLinked == true && camera.glassesID == boundGlassesID
    }
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored private var simulated = false
    #endif
    @ObservationIgnored weak var metrics: SessionMetrics?
    @ObservationIgnored var start: ((String) -> Void)?
    @ObservationIgnored var end: (() -> Void)?

    private var session: AVAudioSession { .sharedInstance() }
    private var output: AVAudioSessionPortDescription? {
        guard let port = session.currentRoute.outputs.first,
              [.bluetoothA2DP, .bluetoothHFP].contains(port.portType) else { return nil }
        return port
    }

    private var mediaPort: StandbyRecovery.Port? {
        #if DEBUG && targetEnvironment(simulator)
        if simulated { return .init(uid: "demo", name: tr("모의 안경")) }
        #endif
        return output.map { StandbyRecovery.Port(uid: $0.uid, name: $0.portName) }
    }

    private var otherAudio: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if simulated { return false }
        #endif
        return session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint
    }

    // Only the remote switch changes the stored preference.
    func setEnabledByUser(_ value: Bool) {
        defaults.set(!value, forKey: disabledKey)
        if !value { handsFreePreference.clear(); forgetRecovery(); disarm(); return }
        if let camera, camera.registered {
            requestStandby()
            armIfReady(camera)
        } else { arm() }
    }

    // A cold background launch must match both the SDK device and the Bluetooth route.
    // Keep only a fingerprint. No device names, account identifiers or grants are persisted.
    private var recoveryKey: String { disabledKey + ".standbyRoute" }
    private func fingerprint(_ uid: String) -> Data? {
        guard let id = camera?.glassesID, !id.isEmpty, !uid.isEmpty else { return nil }
        return Data(SHA256.hash(data: Data((id + "\0" + uid).utf8)))
    }

    var hasRecoveryRoute: Bool { defaults.data(forKey: recoveryKey) != nil }

    func forgetRecovery() {
        defaults.removeObject(forKey: recoveryKey)
        recoveryLog.dismissAlert()
    }

    private func rememberRoute() {
        if repeating && deadline == nil {
            defaults.set(fingerprint(routeID), forKey: recoveryKey)
        } else { defaults.removeObject(forKey: recoveryKey) }
        recoveryLog.dismissAlert()
    }

    // Do not turn expired timers or consumed one-shot reservations into unlimited standby.
    var allowsBackgroundRestore: Bool {
        if manuallyDisabled || duringCall || standbyLength != .unlimited { return false }
        if armed { return repeating && !expired && deadline == nil }
        if let pendingReturn { return pendingReturn.originalDeadline == nil }
        return waitingForOutput || hasRecoveryRoute
    }

    func recoveryObstacle(cold: Bool) -> StandbyLog.Result? {
        guard let camera, camera.registered else { return .unregistered }
        guard camera.glassesLinked == true else { return .waiting }
        guard camera.glassesWorn != false else { return .notWorn }
        guard let port = mediaPort else { return .output }
        if cold || (!armed && pendingReturn == nil && hasRecoveryRoute) {
            guard let saved = defaults.data(forKey: recoveryKey),
                  saved == fingerprint(port.uid) else { return .different }
        } else if !sameGlassesAvailable || (pendingReturn.map { $0.port != port } ?? false) {
            return .different
        }
        #if DEBUG && targetEnvironment(simulator)
        if camera.simulated { return nil }
        #endif
        if pendingReturn == nil && !armed {
            guard let name = camera.deviceName, Self.matchesGlasses(name, output: port.name) else { return .different }
        }
        if otherAudio { return .music }
        if AVAudioApplication.shared.recordPermission != .granted { return .microphone }
        return nil
    }

    func requestStandby() {
        guard !manuallyDisabled, !armed, pendingReturn == nil else { return }
        checkAutomaticPermissions()
        message = ""
        waitingForOutput = true
    }

    static func matchesGlasses(_ name: String, output: String) -> Bool {
        // The SDK may show only the four-character identifier at the end of the Bluetooth name.
        let id = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let route = output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !id.isEmpty && (id == route || (id.count == 4 && route.hasSuffix(" " + id)))
    }

    func armIfReady(_ camera: CameraModel) {
        guard waitingForOutput, !requestingMicrophone, camera.glassesWorn != false,
              camera.glassesLinked != false else { return }
        #if DEBUG && targetEnvironment(simulator)
        if camera.simulated {
            simulated = true
            arm()
            return
        }
        #endif
        waitingForPlaybackToEnd = false
        guard camera.glassesLinked == true, let name = camera.deviceName, let port = mediaPort,
              Self.matchesGlasses(name, output: port.name) else { return }
        if otherAudio {
            waitingForPlaybackToEnd = true
            return
        }
        if AVAudioApplication.shared.recordPermission == .undetermined {
            guard !camera.backgrounded, UIApplication.shared.applicationState == .active else { return }
            requestingMicrophone = true
            Task {
                _ = await AVAudioApplication.requestRecordPermission()
                requestingMicrophone = false
            }
            return
        }
        arm(expected: port)
    }

    func enableAutomatic(for dot: PersonalDot, camera: CameraModel) {
        validateRoute()
        guard armed, !duringCall, !camera.backgrounded, currentDot?() == dot,
              UIApplication.shared.applicationState == .active else { return }
        guard hasHandsFreePermissions else {
            message = tr("먼저 앱 통화에서 핸즈프리를 켜고 음성 인식을 허용하세요.")
            return
        }
        guard let grant = handsFreePreference.grant(dot: dot, camera: camera, mediaUID: routeID,
                                                   device: device, userConfirmed: true) else {
            message = tr("등록한 안경을 착용하고 Meta AI 연결을 확인한 뒤 다시 켜세요.")
            return
        }
        automatic = grant
        message = ""
        publish(rate: player?.isPlaying == true ? 1 : 0)
    }

    private var hasHandsFreePermissions: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized &&
        AVAudioApplication.shared.recordPermission == .granted
    }

    func checkAutomaticPermissions() {
        if handsFreePreference.saved != nil && !hasHandsFreePermissions {
            disableAutomatic()
        }
    }

    // Called only for a live standby route. An old grant cannot authorize a new session.
    private func syncAutomatic() {
        guard armed, !duringCall, !manuallyDisabled else { return }
        checkAutomaticPermissions()
        let before = automatic
        if handsFreePreference.saved == nil || !sameGlassesAvailable || mediaPort?.uid != routeID {
            automatic = nil
        } else if let camera, let dot = currentDot?() {
            if before?.matches(dot, device: device) == true && before?.mediaUID == routeID { return }
            automatic = handsFreePreference.grant(dot: dot, camera: camera, mediaUID: routeID, device: device)
        } else {
            automatic = nil
        }
        if before !== automatic {
            before?.revoke()
            publish(rate: player?.isPlaying == true ? 1 : 0)
        }
    }

    func disableAutomatic() {
        handsFreePreference.clear()
        automatic?.revoke()
        automatic = nil
        if armed && !duringCall { publish(rate: player?.isPlaying == true ? 1 : 0) }
    }

    func arm(expected: StandbyRecovery.Port? = nil) {
        guard !armed, !duringCall, !manuallyDisabled else { return }
        boundGlassesID = camera?.glassesID
        waitingForOutput = false
        waitingForPlaybackToEnd = false
        if pendingReturn != nil { disarm() }
        returnStatus = ""
        message = ""
        #if DEBUG && targetEnvironment(simulator)
        if simulated {
            routeID = "demo"
            device = tr("모의 안경")
            mode = .initial
            deadline = standbyLength.duration.map { ContinuousClock.now + $0 }
            expiresAt = standbyLength.duration.map { Date.now.addingTimeInterval($0 / .seconds(1)) }
            rememberRoute()
            return
        }
        #endif
        guard AVAudioApplication.shared.recordPermission == .granted else {
            message = tr("먼저 앱에서 통화를 시작해 마이크 권한을 허용하세요.")
            return
        }
        guard !otherAudio else {
            message = tr("다른 앱의 재생이 끝난 뒤 리모컨을 켜세요.")
            return
        }
        do {
            try activatePlayback()
            guard let route = mediaPort, expected == nil || expected == route else {
                throw VoiceFailure(tr("제어 센터에서 안경을 오디오 출력으로 선택한 뒤 다시 켜세요."))
            }
            try playReady(route, mode: .initial)
        } catch {
            if let expected {
                waitForReturn(to: expected, until: standbyLength.duration.map { .now + $0 })
                message = failureMessage(error)
            } else { disarm(failureMessage(error)) }
        }
    }

    private func activatePlayback() throws {
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        ownsAudio = true
    }

    private func failureMessage(_ error: Error) -> String {
        if let error = error as? VoiceFailure { return error.message }
        return tr("재생 오디오를 준비하지 못했습니다. (iOS %@)", (error as NSError).code)
    }

    private func playReady(_ route: StandbyRecovery.Port, mode: StandbyMode, resuming pending: StandbyReturn? = nil) throws {
        guard let url = Bundle.main.url(forResource: "RemoteReady", withExtension: "wav") else {
            throw VoiceFailure(tr("리모컨 안내음을 찾지 못했습니다."))
        }
        device = route.name
        routeID = route.uid
        player = try AVAudioPlayer(contentsOf: url)
        player?.volume = defaults.bool(forKey: "quietStandby") ? 0.45 : 1
        guard player?.play() == true else { throw VoiceFailure(tr("리모컨 안내음을 재생하지 못했습니다.")) }
        self.mode = mode
        metrics?.change(to: .standby)
        syncAutomatic()
        let center = MPRemoteCommandCenter.shared()
        observe(center.nextTrackCommand, .next)
        observe(center.previousTrackCommand, .previous)
        observe(center.togglePlayPauseCommand, .toggle)
        observe(center.pauseCommand, .pause)
        observe(center.playCommand, .play)
        observe(center.stopCommand, .stop)
        publish(rate: 1)
        // A single audible ready cue. No silent playback or microphone use while waiting.
        cue = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(850))
            guard !Task.isCancelled, let self, armed, !duringCall else { return }
            publish(rate: 0)
            releaseAudio()
        }
        if let pending {
            deadline = pending.originalDeadline
        } else {
            deadline = standbyLength.duration.map { ContinuousClock.now + $0 }
        }
        rememberRoute()
        guard let deadline else {
            expiresAt = nil
            return
        }
        expiresAt = Date.now.addingTimeInterval(max(0, ContinuousClock.now.duration(to: deadline) / .seconds(1)))
        let limit = deadline
        expiration = Task { [weak self] in
            do { try await Task.sleep(until: limit, clock: .continuous) } catch { return }
            guard !Task.isCancelled else { return }
            self?.disarm(tr("리모컨 대기 시간이 지났습니다."))
        }
    }

    private func recover(_ expected: StandbyRecovery.Port, mode: StandbyMode) async {
        let token = generation
        let start = ContinuousClock.now
        let limit = start + .seconds(7)
        var recovery = StandbyRecovery(expected: expected)
        var reason = tr("안경의 재생 오디오가 준비되지 않았습니다.")
        returnStatus = tr("재생 오디오 대기")
        var tries = 0
        while ContinuousClock.now < limit {
            guard token == generation, !armed, !Task.isCancelled else { return }
            guard AVAudioApplication.shared.recordPermission == .granted else {
                reason = tr("마이크 권한을 확인하세요.")
                break
            }
            let port = sameGlassesAvailable ? mediaPort : nil
            let state = recovery.observe(otherAudio: otherAudio, activated: ownsAudio, output: port)
            do {
                switch state {
                case .busy:
                    // A brief competing audio hint is common during a route transition.
                    // Never claim playback while another app is playing.
                    if ownsAudio { releaseAudio() }
                    reason = tr("다른 오디오가 재생 중입니다.")
                case .activate:
                    tries += 1
                    try activatePlayback()
                    reason = tr("안경의 재생 경로로 전환되지 않았습니다.")
                case .waitForRoute:
                    reason = port == nil ? tr("Bluetooth 출력을 찾지 못했습니다.") : tr("이전 안경의 재생 경로로 돌아오지 않았습니다.")
                case .settling:
                    reason = tr("안경 오디오가 안정되지 않았습니다.")
                case .ready:
                    try playReady(expected, mode: mode)
                    let seconds = start.duration(to: .now) / .seconds(1)
                    returnStatus = String(format: tr("대기 복귀 · %.1f초 · 오디오 활성화 %d회"), seconds, tries)
                    return
                }
            } catch {
                reason = failureMessage(error)
                releaseAudio()
            }
            do { try await Task.sleep(for: state == .activate || state == .busy ? .milliseconds(350) : .milliseconds(150)) }
            catch { break }
        }
        guard token == generation else { return }
        returnStatus = tr("복귀 실패 · 오디오 활성화 %@회", tries)
        if mode == .continuous, AVAudioApplication.shared.recordPermission == .granted {
            waitForReturn(to: expected, until: standbyLength.duration.map { .now + $0 })
        } else {
            disarm(reason + tr(" 안경 출력을 확인한 뒤 리모컨을 켜세요."))
        }
    }

    private func publish(rate: Double) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: repeating ? tr("Dot 통화 · 연속 대기") : tr("Dot 통화 · 다음 곡으로 발신"),
            MPMediaItemPropertyArtist: autoEnabled ? tr("%@ · 핸즈프리 자동 시작", AppIdentity.name) : AppIdentity.name,
            MPNowPlayingInfoPropertyPlaybackRate: rate
        ]
    }

    private func observe(_ command: MPRemoteCommand, _ input: RemoteInput) {
        let token = generation
        let old = command.isEnabled
        command.isEnabled = true
        let target = command.addTarget(handler: { @Sendable [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.receive(input)
            }
            return .success
        })
        targets.append((command, target, old))
    }

    private func receive(_ input: RemoteInput) {
        guard armed else { return }
        lastEvent = tr(input.rawValue)
        if duringCall { metrics?.diagnostics.record(.media(input)) }
        if !duringCall && expired { disarm(tr("리모컨 대기 시간이 지났습니다.")); return }
        let effect = input.effect(live: duringCall, waiting: armed, sameDevice: sameGlassesAvailable && output?.uid == routeID,
                                  otherAudio: otherAudio, unlimited: unlimitedStandby)
        switch effect {
        case .start: start?(device)
        case .end: end?()
        case .repeatToggle:
            mode = repeating ? .once : .continuous
            rememberRoute()
            publish(rate: 0)
        case .disarm:
            // Auto-pause can arrive just before the SDK reports that the glasses came off.
            if repeating { suspendStandby() }
            else { disarm(tr("리모컨 대기를 해제했습니다.")) }
        case .ignore: break
        }
    }

    private func waitForReturn(to port: StandbyRecovery.Port, until limit: ContinuousClock.Instant?) {
        disarm()
        pendingReturn = StandbyReturn(port: port, originalDeadline: limit)
        // Unlimited standby is event-driven, with no timer or audio session while away.
        guard let limit else { return }
        let token = generation
        expiration = Task { [weak self] in
            do { try await Task.sleep(until: limit, clock: .continuous) } catch { return }
            guard let self, generation == token, pendingReturn != nil else { return }
            disarm(tr("리모컨 대기 시간이 지났습니다."))
        }
    }

    func suspendStandby() {
        guard armed, !duringCall else { return }
        guard repeating, !expired else {
            disarm(tr("오디오 경로 또는 대기 상태가 바뀌어 리모컨을 껐습니다."))
            return
        }
        waitForReturn(to: .init(uid: routeID, name: device), until: deadline)
    }

    // iOS can stop delivering media commands while our local mode still says
    // armed. Reuse the normal return path and its exact device/route checks.
    func suspendForCommandRefresh(previousOutput: String? = nil) {
        guard armed, allowsBackgroundRestore, previousOutput != routeID, player == nil, sameGlassesAvailable,
              mediaPort == StandbyRecovery.Port(uid: routeID, name: device) else { return }
        suspendStandby()
    }

    func validateRoute() {
        guard !duringCall else { return }
        if let pending = pendingReturn {
            let port = sameGlassesAvailable ? mediaPort : nil
            let busy = otherAudio
            switch pending.decide(current: port, otherAudio: busy, now: .now) {
            case .wait:
                waitingForPlaybackToEnd = busy && port == pending.port
            case .cancel:
                disarm(tr("리모컨 대기 시간이 지났습니다."))
            case .restore:
                resume(pending)
            }
            return
        }
        guard armed else { return }
        if expired || !sameGlassesAvailable || mediaPort?.uid != routeID || (otherAudio && !unlimitedStandby) {
            suspendStandby()
        } else {
            syncAutomatic()
        }
    }

    private func resume(_ pending: StandbyReturn) {
        guard !manuallyDisabled else { disarm(); return }
        #if DEBUG && targetEnvironment(simulator)
        if simulated {
            disarm()
            mode = .continuous
            deadline = pending.originalDeadline
            rememberRoute()
            returnStatus = tr("안경 다시 연결됨")
            return
        }
        #endif
        guard AVAudioApplication.shared.recordPermission == .granted else {
            disarm(tr("마이크 권한을 확인하세요."))
            return
        }
        do {
            try activatePlayback()
            guard sameGlassesAvailable,
                  pending.decide(current: mediaPort, otherAudio: otherAudio, now: .now) == .restore else {
                releaseAudio()
                return
            }
            expiration?.cancel()
            pendingReturn = nil
            waitingForPlaybackToEnd = false
            message = ""
            try playReady(pending.port, mode: .continuous, resuming: pending)
            returnStatus = tr("안경 다시 연결됨")
        } catch {
            // iOS may decline activation while locked. Retry on the next device/foreground event.
            waitForReturn(to: pending.port, until: pending.originalDeadline)
            message = failureMessage(error)
        }
    }

    func prepareForCall(fromRemote: Bool) -> CallTransition? {
        guard let mode, !duringCall else { return nil }
        guard !expired else { disarm(); return nil }
        syncAutomatic()
        if metrics?.mode == .standby { metrics?.change(to: nil) }
        let restore = mode.afterCall(fromRemote: fromRemote)
        let previous = StandbyRecovery.Port(uid: routeID, name: device)
        returnStatus = ""
        let grant = fromRemote ? automatic : nil
        if !fromRemote { automatic?.revoke() }
        automatic = nil
        expiresAt = nil
        if fromRemote {
            // Keep the media hang-up commands for calls placed from the glasses.
            duringCall = true
            releaseAudio()
            expiration?.cancel()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        } else {
            // Let CallKit own audio while the app or Shortcuts places the call.
            disarm()
        }
        let token = generation
        return CallTransition(grant: grant) { [weak self] in
            grant?.revoke()
            guard let self, token == generation else { return }
            if duringCall { disarm() }
            guard let restore else {
                returnStatus = tr("한 번만 모드 종료")
                return
            }
            await recover(previous, mode: restore)
        }
    }

    private func releaseAudio() {
        cue?.cancel()
        player?.stop()
        player = nil
        if ownsAudio {
            try? session.setActive(false)
            ownsAudio = false
        }
    }

    func disarm(_ reason: String = "") {
        waitingForOutput = false
        waitingForPlaybackToEnd = false
        pendingReturn = nil
        if metrics?.mode == .standby { metrics?.change(to: nil) }
        automatic?.revoke()
        automatic = nil
        expiresAt = nil
        generation = UUID()
        expiration?.cancel()
        expiration = nil
        releaseAudio()
        for (command, target, previous) in targets {
            command.removeTarget(target)
            command.isEnabled = previous
        }
        if !targets.isEmpty { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
        targets.removeAll()
        mode = nil
        duringCall = false
        message = reason
    }
}
