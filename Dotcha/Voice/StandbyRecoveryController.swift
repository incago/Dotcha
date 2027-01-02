import AVFoundation
import Combine
import Observation
import UIKit
import UserNotifications

// Only event types and timestamps go into this local, bounded history.
@MainActor @Observable final class StandbyLog {
    enum Source: String, Codable {
        case glasses, audio, shortcut
        var label: String {
            switch self {
            case .glasses: tr("안경 상태 변경")
            case .audio: tr("오디오 변경")
            case .shortcut: tr("안경 자동 연결")
            }
        }
    }

    enum Result: String, Codable {
        case ready, disabled, skipped, waiting, unregistered, notWorn, output, different, music, microphone, unlock, login, audio
        var label: String {
            switch self {
            case .ready: tr("리모컨 대기")
            case .disabled: tr("직접 끈 상태")
            case .skipped: tr("복구할 상시 대기 없음")
            case .waiting: tr("안경 연결 대기")
            case .unregistered: tr("안경 등록 필요")
            case .notWorn: tr("안경 착용 대기")
            case .output: tr("안경 오디오 연결 대기")
            case .different: tr("이전 안경과 출력이 다릅니다.")
            case .music: tr("다른 오디오가 재생 중입니다.")
            case .microphone: tr("마이크 권한을 확인하세요.")
            case .unlock: tr("잠금을 풀고 앱을 열어 주세요.")
            case .login: tr("Dot 연결을 확인하세요.")
            case .audio: tr("대기음을 시작하지 못했습니다.")
            }
        }

        var needsAttention: Bool {
            switch self {
            case .output, .microphone, .unlock, .login, .audio: true
            default: false
            }
        }
    }

    struct Entry: Codable, Identifiable {
        let id: UUID
        let date: Date
        let source: Source
        let background: Bool
        let result: Result
    }

    // A shortcut can also be run manually. Its outcome does not prove that a
    // Bluetooth automation is installed, or that the remote is still armed.
    enum ShortcutStatus: Equatable {
        case unknown, ready, failed, deferred

        var label: String {
            switch self {
            case .unknown: tr("단축어 실행 기록 없음")
            case .ready: tr("최근 복구 성공")
            case .failed: tr("최근 복구 실패")
            case .deferred: tr("최근 복구 보류")
            }
        }
    }

    var shortcutStatus: ShortcutStatus {
        guard let result = lastShortcut?.result else { return .unknown }
        if result == .ready { return .ready }
        return result.needsAttention ? .failed : .deferred
    }

    private let defaults: UserDefaults
    private let key = "standbyHistory.v1"
    private let shortcutKey = "lastStandbyShortcut.v1"
    private(set) var lastShortcut: Entry?
    private let alertID = "standbyRecovery"
    private(set) var entries: [Entry]
    private var lastAlert: Date?
    private var alertTask: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        entries = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        // Carry forward the most recent shortcut from builds that kept only the history.
        lastShortcut = defaults.data(forKey: shortcutKey).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
            ?? entries.filter { $0.source == .shortcut }.max { $0.date < $1.date }
        lastAlert = defaults.object(forKey: alertID) as? Date
    }

    func record(_ source: Source, _ result: Result, background: Bool, at date: Date = .now) {
        if let last = entries.first, last.source == source, last.result == result,
           last.background == background, date.timeIntervalSince(last.date) < 2 { return }
        let entry = Entry(id: UUID(), date: date, source: source, background: background, result: result)
        if source == .shortcut, date >= (lastShortcut?.date ?? .distantPast) { lastShortcut = entry }
        if let lastShortcut, defaults.data(forKey: shortcutKey) == nil || source == .shortcut {
            defaults.set(try? JSONEncoder().encode(lastShortcut), forKey: shortcutKey)
        }
        entries.insert(entry, at: 0)
        entries = Array(entries.prefix(20))
        defaults.set(try? JSONEncoder().encode(entries), forKey: key)
    }

    func clear() {
        entries.removeAll()
        lastShortcut = nil
        defaults.removeObject(forKey: shortcutKey)
        defaults.removeObject(forKey: key)
    }

    func shouldAlert(_ result: Result, background: Bool, at date: Date = .now) -> Bool {
        result.needsAttention && background && (lastAlert.map { date.timeIntervalSince($0) >= 900 } ?? true)
    }

    func alertIfNeeded(_ result: Result) async {
        guard shouldAlert(result, background: UIApplication.shared.applicationState == .background),
              alertTask == nil else { return }
        let center = UNUserNotificationCenter.current()
        let task = Task { @MainActor in
            let status = await center.notificationSettings().authorizationStatus
            guard !Task.isCancelled, status == .authorized || status == .provisional,
                  UIApplication.shared.applicationState == .background else { return }
            let content = UNMutableNotificationContent()
            content.title = AppIdentity.name
            content.body = tr("안경 리모컨을 복구하지 못했어요. 앱을 열어 연결 상태를 확인하세요.")
            let request = UNNotificationRequest(identifier: alertID, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false))
            do {
                try await center.add(request)
                if Task.isCancelled { center.removePendingNotificationRequests(withIdentifiers: [alertID]); return }
                lastAlert = .now
                defaults.set(lastAlert, forKey: alertID)
            } catch { return }
        }
        alertTask = task
        await task.value
        alertTask = nil
    }

    func dismissAlert() {
        alertTask?.cancel()
        guard lastAlert != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [alertID])
        center.removeDeliveredNotifications(withIdentifiers: [alertID])
    }
}

// The app intent can run without a SwiftUI scene. Share the real camera, account,
// and remote command handlers with the UI, including on a cold background launch.
@MainActor final class StandbyRecoveryController {
    static let shared = StandbyRecoveryController(camera: CameraModel(), account: VoiceAccount())
    let camera: CameraModel
    let account: VoiceAccount
    private var remote: GlassesRemote { account.remote }
    private var awaitingColdConnection = false
    private var subscriptions = Set<AnyCancellable>()
    private var attempt: Task<StandbyLog.Result, Never>?
    private let refreshDevice: @MainActor (CameraModel, Bool) -> Void
    private var idle: Bool {
        !account.busy && !account.call.busy && account.request == nil && VoiceLaunch.shared.pending == nil &&
        !camera.active && !camera.registering && !camera.reviewing
    }

    init(camera: CameraModel, account: VoiceAccount,
         refreshDevice: @escaping @MainActor (CameraModel, Bool) -> Void = {
             $0.refreshStandbyDevice(renewListener: $1)
         }) {
        self.camera = camera
        self.account = account
        self.refreshDevice = refreshDevice
        account.wireRemote(camera)
        account.deviceChanged = { [weak self] in self?.changed(.glasses) }
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .merge(with: center.publisher(for: AVAudioSession.silenceSecondaryAudioHintNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if reason == AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue {
                    let previous = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
                    let uid = previous?.outputs.first?.uid
                    Task { [weak self] in await self?.audioDeviceAvailable(previousOutput: uid) }
                } else {
                    self?.changed(.audio)
                }
            }
            .store(in: &subscriptions)
    }

    func audioDeviceAvailable(previousOutput: String?) async {
        // Bluetooth may return before DAT reports that the glasses are back.
        // Do not let a cached disconnected/doffed state suppress this wake.
        guard idle, remote.enabled || awaitingColdConnection, remote.allowsBackgroundRestore else {
            changed(.audio)
            return
        }
        if remote.armed {
            remote.validateRoute()
            // A missed disconnect can leave the old command handlers marked active.
            if let previousOutput { remote.suspendForCommandRefresh(previousOutput: previousOutput) }
        }
        await run(.audio)
    }

    private func changed(_ source: StandbyLog.Source) {
        guard !account.call.busy else { return }
        let background = UIApplication.shared.applicationState == .background
        // The link can arrive after Shortcuts has returned. Retry on the actual
        // event only, and only for the previous, still-enabled reservation.
        if awaitingColdConnection && account.selected == nil && background {
            if idle, attempt == nil, camera.glassesLinked == true, camera.glassesWorn != false,
               remote.allowsBackgroundRestore {
                Task { [weak self] in await self?.run(source) }
            }
            return
        }
        guard remote.enabled else { return }
        if account.browser.lostPage { remote.suspendStandby() }
        let wasArmed = remote.armed
        // Immediately revoke stale routes and hands-free grants even during a retry.
        if wasArmed || camera.glassesWorn == false || camera.glassesLinked != true {
            account.refreshRemote()
            if wasArmed && remote.pendingReturn != nil {
                remote.recoveryLog.record(source, remote.recoveryObstacle(cold: false) ?? .waiting, background: background)
            }
            if remote.armed || camera.glassesWorn == false || camera.glassesLinked != true { return }
        }
        guard attempt == nil, idle else { return }
        guard background, remote.allowsBackgroundRestore else {
            account.refreshRemote()
            if remote.armed { remote.recoveryLog.record(source, .ready, background: background) }
            return
        }
        // The SDK sometimes reports a link before iOS switches its audio output.
        Task { [weak self] in await self?.run(source) }
    }

    func restoreFromShortcut() async {
        await run(.shortcut)
    }

    private func run(_ source: StandbyLog.Source) async {
        let background = UIApplication.shared.applicationState == .background
        let date = Date.now
        let log = remote.recoveryLog
        if let attempt {
            if source == .shortcut {
                let result = await attempt.value
                log.record(source, result, background: background, at: date)
            }
            return
        }
        guard idle, remote.allowsBackgroundRestore else {
            if source == .shortcut {
                log.record(source, remote.manuallyDisabled ? .disabled : .skipped, background: background)
            }
            return
        }
        let job = Task { await recover(source) }
        attempt = job
        let result = await withTaskCancellationHandler {
            await job.value
        } onCancel: { job.cancel() }
        attempt = nil
        awaitingColdConnection = account.selected == nil && remote.hasRecoveryRoute &&
            [.waiting, .unregistered, .notWorn, .music, .different, .output].contains(result)
        log.record(source, result, background: background, at: date)
        guard background, !camera.simulated, idle, remote.allowsBackgroundRestore,
              !remote.armed, camera.glassesWorn != false else { return }
        await log.alertIfNeeded(result)
    }

    private func recover(_ source: StandbyLog.Source) async -> StandbyLog.Result {
        let cold = account.selected == nil
        if cold && !remote.hasRecoveryRoute { return .skipped }
        if !camera.configured && !camera.simulated {
            camera.backgrounded = UIApplication.shared.applicationState == .background
            camera.configure()
        }
        // Bound the work to a single wake. Never keep a timer running while away.
        let deadline = ContinuousClock.now + .seconds(6)
        var result = StandbyLog.Result.waiting
        var retries = 0
        var firstRead = true
        repeat {
            guard idle, !Task.isCancelled, remote.allowsBackgroundRestore else {
                return remote.manuallyDisabled ? .disabled : .skipped
            }
            refreshDevice(camera, firstRead)
            firstRead = false
            if account.browser.lostPage { remote.suspendStandby() }
            if remote.armed { remote.validateRoute() }
            if let obstacle = remote.recoveryObstacle(cold: cold && account.selected == nil) {
                result = obstacle
                if obstacle == .microphone || obstacle == .music { break }
            } else {
                if account.selected == nil || account.browser.needsLogin {
                    if let failure = await reloadDot(until: deadline) { return failure }
                }
                guard idle, !Task.isCancelled, remote.allowsBackgroundRestore,
                      account.selected != nil, !account.browser.needsLogin else { return .skipped }
                if source == .shortcut { remote.suspendForCommandRefresh() }
                if !remote.enabled { remote.requestStandby() }
                account.refreshRemote()
                if remote.armed { return .ready }
                result = .audio
                retries += 1
                if retries >= 2 { break }
            }
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return .skipped }
        } while ContinuousClock.now < deadline
        return result
    }

    // A new renderer may use the saved website session, but must never replace a
    // login in progress, select another Dot, or weaken the saved file's protection.
    private func reloadDot(until deadline: ContinuousClock.Instant) async -> StandbyLog.Result? {
        let current = account.browser
        let previous = account.selected
        guard current.lostPage || (current.web == nil && !current.needsLogin && previous == nil) else { return .login }
        guard let saved = SavedDot.load() else {
            return UIApplication.shared.isProtectedDataAvailable ? .login : .unlock
        }
        if let previous, SavedDot(previous) != saved { return .login }
        let probe = DotBrowser()
        probe.open()
        defer { if account.browser !== probe { probe.discardPage() } }
        while probe.loading && ContinuousClock.now < deadline && idle {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return .skipped }
        }
        guard idle, !Task.isCancelled, remote.allowsBackgroundRestore else { return .skipped }
        guard !probe.loading, ContinuousClock.now < deadline else { return .login }

        // WebKit can suspend JavaScript without completing its callback. End the
        // wait at our deadline and ignore any late page result.
        let (results, continuation) = AsyncStream<PersonalDot>.makeStream()
        let lookup = Task {
            defer { continuation.finish() }
            if let match = try? await probe.list().first(where: { SavedDot($0) == saved }) {
                continuation.yield(match)
            }
        }
        let timeout = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            continuation.finish()
        }
        defer { lookup.cancel(); timeout.cancel() }
        var iterator = results.makeAsyncIterator()
        let match = await iterator.next()
        guard idle, !Task.isCancelled, remote.allowsBackgroundRestore, account.browser === current,
              account.selected == previous, current.lostPage || current.web == nil else { return .skipped }
        guard let match, ContinuousClock.now < deadline, !probe.needsLogin, SavedDot.load() == saved else { return .login }
        if let issue = remote.recoveryObstacle(cold: previous == nil) { return issue }
        probe.locked = true
        account.browser = probe
        account.selected = match
        return nil
    }
}
