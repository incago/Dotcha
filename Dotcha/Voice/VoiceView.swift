import SwiftUI
import WebKit
import AVFoundation

struct LoginPage: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor @Observable final class VoiceAccount {
    var browser = DotBrowser()
    let remote: GlassesRemote
    @ObservationIgnored var deviceChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        remote = GlassesRemote(defaults: defaults)
    }
    var call = DotCall()
    @ObservationIgnored weak var camera: CameraModel?
    var request: VoiceRequest?
    var notice: String?
    var selected: PersonalDot? {
        didSet {
            if selected != nil, request == nil || request?.action == .open {
                remote.requestStandby()
            }
        }
    }
    var connectedName: String? {
        guard !browser.needsLogin, let name = selected?.name.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return name
    }
    var callLabel: String {
        connectedName.map { tr("%@에게 전화하기", $0) } ?? tr("통화 시작")
    }
    var busy = false
    // Only the destination crosses a sign-in round trip. Never keep a retry payload.
    private var pendingReceipt: SavedDot?

    func select(_ dot: PersonalDot?) {
        guard !call.busy, dot == nil || !browser.needsLogin else { return }
        if dot == nil || (selected != nil && selected.map(SavedDot.init) != dot.map(SavedDot.init)) {
            remote.handsFreePreference.clear()
        }
        remote.forgetRecovery()
        remote.disarm()
        replaceCall(from: selected, to: dot)
        selected = dot
        do { try SavedDot.save(dot) }
        catch { notice = tr("단축어용 Dot 정보를 저장할 수 없습니다.") }
    }

    func replaceCall(from previous: PersonalDot?, to next: PersonalDot?) {
        guard !call.busy else { return }
        if let previous {
            pendingReceipt = call.unconfirmedPhoto ? SavedDot(previous) : nil
        }
        let restore = next.map { SavedDot($0) == pendingReceipt } ?? false
        if next != nil { pendingReceipt = nil }
        call = DotCall(unconfirmedPhoto: restore)
        bindMetrics()
    }

    private func bindMetrics() {
        remote.metrics = call.visual.metrics
        call.visual.metrics.camera = camera
    }

    func wireRemote(_ camera: CameraModel) {
        self.camera = camera
        remote.camera = camera
        remote.currentDot = { [weak self] in
            guard let self, !browser.needsLogin else { return nil }
            return selected
        }
        camera.glassesChanged = { [weak self] in
            guard let self else { return }
            call.validateGlasses()
            if let deviceChanged { deviceChanged() } else { refreshRemote() }
        }
        bindMetrics()
        remote.start = { [weak self] device in
            guard let self else { return }
            guard let selected, !busy, !call.busy, request == nil,
                  let camera = self.camera, !camera.active, !camera.registering, !camera.reviewing,
                  camera.issue == nil else { remote.suspendStandby(); return }
            placeCall(selected, device: device)
        }
        remote.end = { [weak self] in self?.call.end() }
    }

    // The SDK and iOS can report wear and audio changes in either order.
    func refreshRemote() {
        guard let camera, selected != nil, !browser.needsLogin, !call.busy else { return }
        if remote.armed {
            remote.validateRoute()
            return
        }
        guard !busy, request == nil, !camera.active, !camera.registering, !camera.reviewing else { return }
        if remote.pendingReturn != nil { remote.validateRoute() }
        else if remote.waitingForOutput { remote.armIfReady(camera) }
    }

    func preparePageRestore(saved: SavedDot?) -> Bool {
        guard browser.lostPage, let selected, SavedDot(selected) == saved,
              remote.enabled, !remote.manuallyDisabled, !busy, !call.busy, request == nil else { return false }
        remote.suspendStandby()
        self.selected = nil
        browser.discardPage()
        return true
    }

    func placeCall(_ dot: PersonalDot, device: String? = nil, shortcut: Bool = false) {
        guard !call.busy else { return }
        guard !browser.needsLogin else { remote.disarm(); return }
        notice = nil
        #if DEBUG && targetEnvironment(simulator)
        if let camera, camera.simulated, browser.web == nil {
            call.previewCall(dot, camera: camera, photo: false, fromRemote: device != nil)
            return
        }
        #endif
        guard browser.web != nil else { return }
        let transition = remote.prepareForCall(fromRemote: device != nil)
        if device != nil && transition == nil { return }
        call.start(dot, on: browser, bluetoothName: device,
                   fromBackground: UIApplication.shared.applicationState != .active,
                   shortcut: shortcut, remoteGrant: transition?.grant, afterCall: transition?.restore)
    }

    func launch(_ intent: VoiceRequest) async {
        guard !busy, !call.busy, request == intent else { request = nil; return }
        busy = true
        notice = nil
        defer { busy = false; request = nil }
        do {
            // A home tap is valid only for the visible Dot, never a restored session.
            if case .homeCall(let dot) = intent.action {
                guard selected == dot, UIApplication.shared.applicationState == .active else { return }
            }
            while UIApplication.shared.applicationState != .active {
                try checkRequest(intent)
                try await Task.sleep(for: .milliseconds(100))
            }
            if selected == nil {
                guard let previous = SavedDot.load() else {
                    notice = tr("먼저 ChatGPT에 로그인하고 내 Dot을 불러오세요.")
                    return
                }
                guard browser.web == nil else {
                    notice = tr("내 Dot을 다시 불러온 다음 단축어를 실행하세요.")
                    return
                }
                let available = try await dotsForRestore(intent)
                try checkRequest(intent)
                guard let match = available.first(where: { SavedDot($0) == previous }) else {
                    throw VoiceFailure(tr("이전에 연결한 Dot이 없습니다. 계정을 확인하세요."))
                }
                browser.locked = true
                selected = match
            }
            try checkRequest(intent)
            guard let selected, !browser.needsLogin, UIApplication.shared.applicationState == .active else { return }
            switch intent.action {
            case .open: break
            case .call: placeCall(selected, shortcut: true)
            case .homeCall:
                call.refreshMicrophoneAccess(.current)
                guard !call.denied else { return }
                placeCall(selected)
            }
        } catch {
            notice = (error as? VoiceFailure)?.message ?? tr("연결이 중단됐어요. 다시 시도하세요.")
        }
    }

    private func dotsForRestore(_ intent: VoiceRequest) async throws -> [PersonalDot] {
        #if DEBUG && targetEnvironment(simulator)
        if camera?.simulated == true || SavedDot.isRelaunchTest {
            if ProcessInfo.processInfo.arguments.contains("-mockDifferentDot") {
                return [PersonalDot(workspace: "other", id: "one", thread: "DEMO01", name: tr("루나"))]
            }
            return [.demo]
        }
        #endif
        browser.open()
        while browser.loading {
            try checkRequest(intent)
            try await Task.sleep(for: .milliseconds(100))
        }
        try checkRequest(intent)
        return try await browser.list()
    }

    private func checkRequest(_ intent: VoiceRequest) throws {
        guard request == intent, !Task.isCancelled, ContinuousClock.now < intent.deadline else {
            throw CancellationError()
        }
    }

    static func destination(_ candidates: [PersonalDot], saved: SavedDot?) -> PersonalDot? {
        guard let first = candidates.first else { return nil }
        if candidates.allSatisfy({ SavedDot($0) == SavedDot(first) }) { return first }
        guard let saved else { return nil }
        return candidates.first { SavedDot($0) == saved }
    }

    func findAfterSignIn() {
        guard selected == nil, request == nil, !call.busy, browser.issue == nil else { return }
        find()
    }

    func find() {
        guard !busy, !browser.loading, browser.origin == "chatgpt.com", !browser.locked else { return }
        busy = true
        notice = nil
        browser.issue = nil
        Task {
            defer { busy = false }
            do {
                let candidates = try await browser.list()
                guard let dot = Self.destination(candidates, saved: SavedDot.load()) else {
                    throw VoiceFailure(tr("내 Dot을 확인할 수 없습니다. 계정을 확인하세요."))
                }
                browser.locked = true
                select(dot)
            } catch {
                browser.issue = (error as? VoiceFailure)?.message ?? tr("내 Dot을 확인할 수 없습니다. 계정을 확인하세요.")
            }
        }
    }

    func reset(clear: Bool) {
        // A remote call can start while the account menu or its confirmation is visible.
        guard !call.busy, !busy else { return }
        notice = nil
        select(nil)
        browser.locked = false
        if clear {
            pendingReceipt = nil
            busy = true
            Task {
                await browser.clear()
                do { try VoiceJournal().save([]) }
                catch { browser.issue = tr("기기에 남은 미종료 통화 식별자를 지우지 못했습니다.") }
                busy = false
            }
        } else {
            browser.open()
        }
    }
}

// The remote and call lifecycle outlive the full-screen call controls.
struct VoiceSessionEvents: ViewModifier {
    let account: VoiceAccount
    let camera: CameraModel
    @Environment(\.scenePhase) private var scenePhase
    private var call: DotCall { account.call }
    private var remote: GlassesRemote { account.remote }

    private var canArm: Bool {
        remote.enabled && !remote.requestingMicrophone && scenePhase == .active && account.selected != nil &&
        !account.browser.needsLogin && !account.busy && account.request == nil && !call.busy &&
        !camera.active && !camera.registering && !camera.reviewing &&
        (camera.simulated || (camera.glassesLinked == true && camera.deviceName != nil))
    }

    func body(content: Content) -> some View {
        content.onAppear { account.wireRemote(camera) }
        .onChange(of: canArm, initial: true) { _, ready in
            if ready { account.refreshRemote() }
        }
        .onChange(of: account.browser.needsLogin) { _, expired in
            if expired && account.browser.needsLogin {
                if account.browser.lostPage && !call.busy { remote.suspendStandby() }
                else { remote.disarm() }
                if call.busy { call.end(tr("ChatGPT에 다시 로그인하세요.")) }
            }
        }
        .onChange(of: camera.glassesID) { _, _ in validateGlasses() }
        .onChange(of: camera.registered) { _, _ in validateGlasses() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                if account.request?.action != .open { account.request = nil }
                call.background()
            } else if phase == .active {
                call.foreground()
                remote.checkAutomaticPermissions()
                if remote.enabled, !call.busy, !account.busy, account.request == nil {
                    camera.refreshStandbyDevice(renewListener: !remote.armed)
                }
                account.refreshRemote()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                if call.busy {
                    call.visual.metrics.diagnostics.record(.interrupted)
                    call.end(tr("다른 앱이 오디오를 사용해 통화를 종료했습니다."))
                }
                else if remote.unlimitedStandby { remote.validateRoute() }
                else { remote.suspendStandby() }
            } else {
                account.refreshRemote()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if call.phase == .live && note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                call.visual.metrics.diagnostics.record(.disconnected)
                call.end(tr("오디오 기기 연결이 끊겨 통화를 종료했습니다."))
            } else if call.phase == .live {
                call.updateRoute(notified: true)
            }
        }
    }

    private func validateGlasses() {
        account.refreshRemote()
        call.validateGlasses()
    }
}

struct VoiceView: View {
    let account: VoiceAccount
    let camera: CameraModel
    private var call: DotCall { account.call }
    private var remote: GlassesRemote { account.remote }
    @FocusState private var editingQuestion: Bool
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Sheet: String, Identifiable {
        case settings, metrics, history
        var id: String { rawValue }
    }
    @State private var sheet: Sheet?
    @State private var confirmClearCalls = false
    @AppStorage("compactHints") private var compactHints = false
    @State private var confirmClear = false
    @State private var confirmAutomatic = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    private var browser: DotBrowser { account.browser }
    private var restoring: Bool { account.request?.action == .open && account.busy }
    private enum AccessStep { case login, microphone }

    private var accessStep: AccessStep? {
        guard !call.busy else { return nil }
        if browser.needsLogin { return .login }
        return call.denied ? .microphone : nil
    }

    private func refreshMicrophone() {
        guard account.selected != nil, !call.busy else { return }
        call.refreshMicrophoneAccess(.current)
        if call.denied && remote.enabled { remote.disarm() }
    }

    private func reopenLogin() {
        #if DEBUG && targetEnvironment(simulator)
        if camera.simulated, ProcessInfo.processInfo.arguments.contains("-previewLogin") {
            if case .ready(let dot) = fixture { account.replaceCall(from: dot, to: nil) }
            browser.previewLoginExpired(false)
            previewLoginPage()
            return
        }
        #endif
        account.reset(clear: false)
    }

    private func openMicrophoneSettings() {
        #if DEBUG && targetEnvironment(simulator)
        if camera.simulated, ProcessInfo.processInfo.arguments.contains("-previewLogin"),
           ProcessInfo.processInfo.arguments.contains("-mockDenied") {
            call.refreshMicrophoneAccess(.granted)
            return
        }
        #endif
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private var title: String {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-mockDialer") { return tr("Dot 통화") }
        switch fixture {
        case .welcome: break
        case .offline, .page: return tr("ChatGPT 로그인")
        case .ready: return tr("Dot 통화")
        }
        #endif
        if let name = account.connectedName { return tr("%@ 통화", name) }
        if account.selected != nil { return tr("Dot 통화") }
        if browser.web != nil && !restoring { return tr("ChatGPT 로그인") }
        return AppIdentity.name
    }

    #if DEBUG && targetEnvironment(simulator)
    @State private var fixture: LoginFixture = .welcome
    @State private var previewPage: WKWebView?
    private enum LoginFixture { case welcome, offline, page, ready(PersonalDot) }
    private let demo = PersonalDot(workspace: "demo", id: "demo", thread: "demo", name: tr("테스트 Dot"))
    private let demoChoice = PersonalDot(workspace: "demo", id: "one", thread: "DEMO01", name: tr("루나"))
    @ViewBuilder private var mockRemote: some View {
        let args = ProcessInfo.processInfo.arguments
        if camera.simulated, args.contains("-mockDialer") {
            if !call.busy, args.contains("-mockRemoteStart") {
                Button(tr("모의 발신")) { call.previewCall(demo, camera: camera, photo: false) }
                    .buttonStyle(.borderedProminent).padding().accessibilityIdentifier("mockRemoteStart")
            } else if call.phase == .live, args.contains("-mockCallLoss") {
                Button(tr("모의 단절")) { call.previewInterruption(disconnected: args.contains("-mockRouteChange")) }
                    .buttonStyle(.borderedProminent).padding().accessibilityIdentifier("mockCallLoss")
            }
        }
    }
    #endif

    @ViewBuilder private func sheetContent(_ page: Sheet) -> some View {
        switch page {
        case .settings: PreferencesView(account: account)
        case .metrics: MetricsView(call: call, remote: remote, metrics: call.visual.metrics)
        case .history: historyList
        }
    }

    private var sideTitle: Bool { widthClass == .regular || heightClass == .compact }

    var body: some View {
        VStack(spacing: editingQuestion || sideTitle ? 4 : 16) {
            HStack {
                if !call.busy {
                    Button { dismiss() } label: { ToolbarIcon(symbol: "xmark") }
                        .accessibilityLabel(tr("닫기")).disabled(account.busy)
                } else if !sideTitle && (editingQuestion || call.phase == .live) {
                    Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                }
                if !sideTitle { Spacer() }
                if call.phase == .live, let since = call.since {
                    Text(since, style: .timer).font(.headline).monospacedDigit()
                        .foregroundStyle(Color.detail).fixedSize()
                } else {
                    Text(title).privacySensitive().font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                if editingQuestion {
                    Button { editingQuestion = false } label: { ToolbarIcon(symbol: "checkmark") }
                        .accessibilityLabel(tr("질문 편집 완료"))
                } else if call.phase == .live {
                    Button { sheet = .metrics } label: { ToolbarIcon(symbol: "ellipsis") }
                        .accessibilityIdentifier("voiceMetrics")
                        .accessibilityLabel(tr("속도와 배터리"))
                        .accessibilityHint(tr("통화 연결과 음성·버튼 진단 보기"))
                        .disabled(call.reconnecting)
                } else if !call.busy {
                    Menu {
                        Button(tr("사용 설정"), systemImage: "gearshape") { sheet = .settings }
                        if accessStep == .microphone {
                            Button(tr("속도와 배터리"), systemImage: "chart.bar.xaxis") { sheet = .metrics }
                            if !call.recent.isEmpty {
                                Button(tr("최근 통화"), systemImage: "clock") { sheet = .history }
                            }
                        }
                        Button(tr("ChatGPT 다시 열기"), systemImage: "arrow.clockwise", action: reopenLogin)
                        Button(tr("연결 해제"), systemImage: "person.crop.circle.badge.minus", role: .destructive) {
                            confirmClear = true
                        }
                    } label: {
                        ToolbarIcon(symbol: "ellipsis")
                    }.disabled(account.busy).accessibilityLabel(tr("계정 설정"))
                }
            }.frame(minHeight: 44).padding(.top, sideTitle ? 0 : 12)
            if let notice = account.notice, browser.issue == nil { warning(notice) }
            if let view = browser.web {
                ZStack {
                    // Keep the original WebKit session mounted while connected.
                    LoginFrame(presented: account.selected == nil && !restoring,
                               origin: browser.origin, loading: browser.loading, busy: account.busy,
                               issue: browser.issue, retry: { account.notice = nil; browser.open() },
                               fetch: account.find, dismissKeyboard: { view.endEditing(true) }) {
                        LoginPage(view: view).id(ObjectIdentifier(view))
                    }
                    .onChange(of: browser.signInReturnCount) {
                        if scenePhase == .active && sheet == nil { account.findAfterSignIn() }
                    }
                    if restoring {
                        VStack(spacing: 18) {
                            DotAvatar(size: 108)
                            ProgressView(tr("최근 Dot 확인 중"))
                            Button(tr("취소")) { account.request = nil }.buttonStyle(.bordered)
                        }
                    } else if let dot = account.selected {
                        connectedContent(dot)
                    }
                }
            } else {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-previewLogin") {
                    loginPreview
                } else if ProcessInfo.processInfo.arguments.contains("-mockDialer") {
                    dialer(demo).onAppear {
                        if ProcessInfo.processInfo.arguments.contains("-previewPhotoQuestion") {
                            call.previewCall(demo, camera: camera, photo: true)
                        } else if ProcessInfo.processInfo.arguments.contains("-mockCallLoss") {
                            call.previewCall(demo, camera: camera, photo: false)
                        }
                    }
                } else if let dot = account.selected { connectedContent(dot) }
                else { intro }
                #else
                intro
                #endif
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
        .background(Color.paper.ignoresSafeArea())
        .tint(.ink)
        .interactiveDismissDisabled()
        .sheet(item: $sheet) { page in
            sheetContent(page)
                #if DEBUG && targetEnvironment(simulator)
                .overlay(alignment: .bottomTrailing) { mockRemote }
                #endif
        }
        .onChange(of: call.busy) { _, started in
            guard started else { return }
            confirmClear = false
            confirmClearCalls = false
            confirmAutomatic = false
            sheet = nil
        }
        // A sheet opened during a healthy call should not cover an interruption.
        .onChange(of: call.reconnecting) { _, recovering in
            if recovering, sheet == .metrics { sheet = nil }
        }
        .onChange(of: call.issue) { _, issue in
            if issue != nil, sheet == .metrics { sheet = nil }
        }
        .onChange(of: call.recent.isEmpty) { _, empty in
            if empty, sheet == .history {
                confirmClearCalls = false
                sheet = nil
            }
        }
        .confirmationDialog(tr("이 앱의 ChatGPT 로그인과 Dot 연결 정보, 종료 대기 중인 통화 기록을 지웁니다."),
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button(tr("연결 해제"), role: .destructive) {
                account.reset(clear: true)
            }
        }
        .onAppear {
            account.wireRemote(camera)
            #if DEBUG && targetEnvironment(simulator)
            if camera.simulated, ProcessInfo.processInfo.arguments.contains("-previewLogin") {
                if ProcessInfo.processInfo.arguments.contains("-mockPostExpiry") {
                    fixture = .ready(demoChoice)
                    call.previewCall(demoChoice, camera: camera, photo: true, expireOnPost: browser)
                } else if ProcessInfo.processInfo.arguments.contains("-mockExpired") {
                    fixture = .ready(demo)
                    browser.previewLoginExpired(true)
                } else if ProcessInfo.processInfo.arguments.contains("-mockDenied") {
                    fixture = .ready(demo)
                    call.refreshMicrophoneAccess(.denied)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-mockMetrics") {
                call.visual.metrics.previewPhotoHistory()
            }
            if ProcessInfo.processInfo.arguments.contains("-mockCallHistory") {
                call.previewCallHistory()
            }
            #endif
            if !camera.simulated, account.request == nil, account.selected == nil, browser.web == nil,
               !account.busy, SavedDot.load() != nil {
                account.request = VoiceRequest(action: .open)
            }
        }
        .onChange(of: browser.needsLogin) { _, expired in
            if expired {
                sheet = nil
                confirmClearCalls = false
                confirmAutomatic = false
            }
        }
        .onChange(of: account.selected, initial: true) { _, _ in refreshMicrophone() }
        .onChange(of: call.denied) { _, denied in
            if denied { sheet = nil }
        }
        .onChange(of: VoiceLaunch.shared.pending) { _, pending in
            guard let pending else { return }
            VoiceLaunch.shared.pending = nil
            guard !account.busy, !call.busy, sheet != .settings, sheet != .metrics, account.request == nil else { return }
            account.request = pending
        }
        .task(id: account.request) {
            if let request = account.request {
                account.wireRemote(camera)
                await account.launch(request)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { editingQuestion = false }
            if phase == .active { refreshMicrophone() }
        }
    }

    @ViewBuilder private var intro: some View {
        ScrollView {
            VStack(spacing: 20) {
                DotAvatar(size: 146).padding(.top, 8)
                VStack(spacing: 9) {
                    Text(tr("내 Dot 연결하기")).font(.title.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(tr("평소 대화하던 Dot을 불러올게요."))
                        .foregroundStyle(.secondary)
                }.multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 20) {
                    introRow("person.crop.circle", tr("기존 계정으로 시작"), tr("지금 사용하는 ChatGPT 구독의 한도가 적용돼요."))
                    introRow("lock", tr("이 기기에 로그인 유지"), tr("오른쪽 위 메뉴에서 언제든 연결을 해제할 수 있어요."))
                    introRow("mic", tr("통화할 때만 음성 전송"), tr("핸즈프리를 켜면 말로 사진 한 장을 바로 보낼 수 있어요."))
                }.padding(.vertical, 8)
                if let issue = browser.issue { warning(issue) }
            }.padding(.horizontal, 6)
        }
        VStack(spacing: 12) {
            Text(tr("%@는 ChatGPT에 연결하는 비공식 앱입니다.", AppIdentity.name))
                .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-previewLogin") {
                    fixture = .offline
                    return
                }
                #endif
                account.notice = nil
                browser.open()
            } label: {
                Text(tr("ChatGPT 로그인 열기"))
            }.buttonStyle(Primary()).disabled(account.busy)
        }
    }

    private func introRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).frame(width: 26, height: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    #if DEBUG && targetEnvironment(simulator)
    // Isolated UI previews. No website, credentials, account persistence or outgoing call.
    @ViewBuilder private var loginPreview: some View {
        switch fixture {
        case .welcome: intro
        case .offline, .page:
            let offline = if case .offline = fixture { true } else { false }
            LoginFrame(presented: true, origin: offline ? "" : "chatgpt.com", loading: false, busy: false,
                       issue: offline ? tr("인터넷 연결을 확인하고 다시 시도하세요.") : nil,
                       retry: previewLoginPage, fetch: {
                           let dot = ProcessInfo.processInfo.arguments.contains("-previewLoginInput")
                               ? PersonalDot(workspace: "demo", id: "one", thread: "DEMO01",
                                             name: tr("주말 여행을 함께 계획하는 나의 긴 이름의 Dot"))
                               : demoChoice
                           account.replaceCall(from: nil, to: dot)
                           fixture = .ready(dot)
                       },
                       dismissKeyboard: { previewPage?.endEditing(true) }) {
                if let previewPage {
                    LoginPage(view: previewPage)
                } else {
                    Text(tr("시뮬레이터 · 계정 연결 없이 화면 테스트"))
                        .font(.footnote).foregroundStyle(.secondary).padding(12)
                }
            }
        case .ready(let dot): connectedContent(dot)
        }
    }

    // Exercise the same WKWebView focus and keyboard lifecycle as the login frame.
    private func previewLoginPage() {
        if ProcessInfo.processInfo.arguments.contains("-previewLoginInput") {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = false
            let page = WKWebView(frame: .zero, configuration: configuration)
            page.loadHTMLString("""
                <!doctype html><html lang="\(CommandLanguage.current.rawValue)"><head>
                <meta name="viewport" content="width=device-width,initial-scale=1">
                <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
                <style>
                :root { color-scheme: light dark }
                body { font: -apple-system-body; padding: 12px }
                input { font: inherit; padding: 8px; width: 100%; box-sizing: border-box }
                </style></head><body>
                <p>\(tr("시뮬레이터 · 계정 연결 없이 화면 테스트"))</p>
                <input aria-label="\(tr("키보드 표시 테스트"))" placeholder="\(tr("키보드 표시 테스트"))" autocomplete="off">
                </body></html>
                """, baseURL: nil)
            previewPage = page
        }
        fixture = .page
    }
    #endif

    @ViewBuilder private func connectedContent(_ dot: PersonalDot) -> some View {
        if let accessStep {
            accessRecovery(accessStep)
        } else {
            dialer(dot)
        }
    }

    private func accessRecovery(_ step: AccessStep) -> some View {
        let login = step == .login
        let expiredPost = login && call.unconfirmedPhoto
        let action = login ? tr("ChatGPT 다시 로그인") : tr("마이크 설정 열기")
        return VStack(spacing: 16) {
            ScrollView {
                VStack(spacing: 16) {
                    DotAvatar(size: textSize.isAccessibilitySize ? 94 : 138)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: login ? "lock.fill" : "mic.slash.fill")
                                .font(.system(size: 17, weight: .medium))
                                .frame(width: 38, height: 38).background(Color.surface, in: Circle())
                                .overlay(Circle().stroke(Color.paper, lineWidth: 3)).accessibilityHidden(true)
                        }
                    Text(expiredPost ? tr("메시지 접수 미확인") : (login ? tr("다시 연결해 주세요") : tr("마이크 권한이 필요해요")))
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if call.unconfirmedPhoto && !login {
                        Text(VisualQuestion.checkReceipt).font(.footnote.weight(.medium))
                            .padding(12).background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
                    }
                    Group {
                        if expiredPost {
                            Text(tr("다시 보내기 전에 ChatGPT에 로그인해 Dot 채팅을 확인하세요."))
                        } else if login {
                            Text(tr("ChatGPT에 로그인한 뒤 내 Dot을 불러오세요."))
                        } else {
                            Text(tr("설정에서 %@의 마이크를 켜 주세요.", AppIdentity.name))
                        }
                    }.font(.subheadline).foregroundStyle(.primary.opacity(0.72))
                }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 12)
            }.defaultScrollAnchor(.center, for: .alignment)
            Button {
                if login { reopenLogin() } else { openMicrophoneSettings() }
            } label: {
                ViewThatFits(in: .horizontal) {
                    Text(action).fixedSize()
                    Text(login ? tr("다시 로그인") : tr("설정 열기"))
                }
            }.buttonStyle(Primary()).accessibilityLabel(action)
                .disabled(scenePhase != .active || account.busy)
        }
    }

    private func dialer(_ dot: PersonalDot) -> some View {
        GeometryReader { proxy in
            let layout = WorkspaceLayout(proxy: proxy)
            if layout == .single {
                VStack(spacing: editingQuestion ? 6 : 18) {
                    if call.phase == .live && proxy.size.height > 200 {
                        avatar(dot, compact: editingQuestion || call.reconnecting ||
                               call.visual.phase == .review || proxy.size.height < 530)
                    }
                    activity(dot, split: false)
                    callControls(dot, split: false)
                }
            } else {
                WorkspacePanes {
                    VStack(spacing: 12) {
                        ScrollView {
                            VStack(spacing: 16) {
                                if call.phase == .live {
                                    avatar(dot, compact: editingQuestion || proxy.size.height < 350)
                                    GlassesStatus(model: camera)
                                    audioRoute
                                } else {
                                    dialerIdentity(dot)
                                }
                            }.frame(maxWidth: .infinity)
                        }.defaultScrollAnchor(.center, for: .alignment)
                        callControls(dot, split: true)
                    }
                } secondary: {
                    activity(dot, split: true)
                }
            }
        }
        // The portrait and wide avatars share one activity monitor. A departing
        // pane must not disable the monitor for the incoming one.
        .onChange(of: [avatarVisible, reduceMotion], initial: true) {
            call.showAvatar(avatarVisible, animateMic: !reduceMotion)
        }
        .onDisappear { call.showAvatar(false) }
    }

    private var avatarVisible: Bool { call.phase == .live && scenePhase == .active && sheet == nil }

    private func avatar(_ dot: PersonalDot, compact: Bool) -> some View {
        CallAvatar(call: call, name: dot.name, visible: avatarVisible, compact: compact)
            .accessibilityIdentifier("callAvatar")
    }

    private var audioRoute: some View {
        Label(call.bluetooth ? tr("Bluetooth 통화 오디오") : tr("iPhone 통화 오디오"), systemImage: "speaker.wave.2")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private func activity(_ dot: PersonalDot, split: Bool) -> some View {
        GeometryReader { pane in
            let previewHeight = split ? min(360, max(115, pane.size.height - 242))
                                      : min(175, max(85, pane.size.height - 258))
            scrollableActivity(dot, split: split, previewHeight: previewHeight)
        }
    }

    private func scrollableActivity(_ dot: PersonalDot, split: Bool, previewHeight: CGFloat) -> some View {
        ScrollViewReader { proxy in
            dialerContent(dot, split: split, previewHeight: previewHeight)
                .onAppear {
                    if editingQuestion { proxy.scrollTo(VisualPanel.Anchor.question, anchor: .center) }
                }
                .onChange(of: call.busy) { _, started in
                    if started { proxy.scrollTo("dialerTop", anchor: .top) }
                }
                .onChange(of: call.issue) { _, issue in
                    if issue != nil {
                        proxy.scrollTo(textSize.isAccessibilitySize ? "callIssue" : "dialerTop", anchor: .top)
                    }
                }
                .onChange(of: editingQuestion) { _, editing in
                    if editing { proxy.scrollTo(VisualPanel.Anchor.question, anchor: .center) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    // Keyboard avoidance may show just the caret, leaving other lines under the call controls.
                    if editingQuestion { proxy.scrollTo(VisualPanel.Anchor.question, anchor: .center) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                    // With stacked actions the send button may be only partly
                    // visible when the focused field returns to its normal size.
                    if !editingQuestion && textSize >= .xxLarge && call.visual.phase == .review &&
                        scenePhase == .active && !call.reconnecting {
                        proxy.scrollTo(VisualPanel.Anchor.panel, anchor: .bottom)
                    }
                }
                .onChange(of: call.visual.phase) { previous, phase in
                    // The review panel itself can disappear during network recovery.
                    if phase != .review { editingQuestion = false }
                    if phase == .waiting || phase == .failed || (phase == .delivered && previous != .waiting)
                        || (phase == .ready && !call.visual.status.isEmpty) {
                        proxy.scrollTo(VisualPanel.Anchor.panel, anchor: .top)
                    }
                }
                .onChange(of: call.reconnecting) { _, recovering in
                    if recovering || call.visual.recoveryDetail != nil {
                        proxy.scrollTo(VisualPanel.Anchor.panel, anchor: .top)
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active, call.visual.phase == .ready, !call.visual.status.isEmpty {
                        proxy.scrollTo(VisualPanel.Anchor.panel, anchor: .top)
                    }
                }
        }
    }

    @ViewBuilder private func callControls(_ dot: PersonalDot, split: Bool) -> some View {
        if call.busy {
            let controlSize: CGFloat = editingQuestion ? 52 : (split ? 64 : 72)
            HStack(spacing: 36) {
                if call.phase == .live {
                    Button { call.toggleMute() } label: {
                        Image(systemName: call.muted ? "mic.slash.fill" : "mic.fill").font(.title2)
                            .foregroundStyle(call.muted ? Color.paper : Color.ink).frame(width: controlSize, height: controlSize)
                            .background(call.muted ? Color.ink : Color.surface, in: Circle())
                    }.disabled(call.pendingMute != nil)
                        .accessibilityLabel(call.muted ? tr("음소거 해제") : tr("음소거"))
                        .accessibilityValue(call.pendingMute == nil ? "" : tr("시스템 확인 중"))
                }
                Button { call.end() } label: {
                    Image(systemName: "phone.down.fill").font(.title2).foregroundStyle(.white)
                        .frame(width: controlSize, height: controlSize).background(.red, in: Circle())
                }.disabled(call.phase == .ending).accessibilityLabel(tr("통화 종료"))
            }.padding(.bottom, editingQuestion || split ? 0 : 20)
        } else {
            if remote.autoEnabled || camera.glassesLinked != true {
                Text(remote.autoEnabled ? tr("자동 시작은 리모컨 발신에만 적용됩니다.") : tr("안경 연결 전에는 iPhone에서 소리가 날 수 있어요."))
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            Button { account.placeCall(dot) } label: {
                Label(account.callLabel, systemImage: "phone.fill")
                    .privacySensitive().lineLimit(2).minimumScaleFactor(0.8)
            }.buttonStyle(Primary()).accessibilityIdentifier("callFromOptions")
                .disabled(scenePhase != .active || account.busy || browser.needsLogin || account.selected == nil || browser.web == nil)
        }
    }

    private func dialerIdentity(_ dot: PersonalDot) -> some View {
        let large = textSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            if !large || call.busy { DotAvatar(size: large ? 68 : 102) }
            VStack(alignment: large ? .center : .leading, spacing: 6) {
                Text(dot.name).font(.title2.bold()).privacySensitive()
                HStack(spacing: 6) {
                    if call.busy { ProgressView().controlSize(.small) }
                    Text(tr(call.phase.rawValue))
                }.font(.subheadline).foregroundStyle(call.busy ? Color.ink : .secondary)
                GlassesStatus(model: camera)
            }.multilineTextAlignment(large ? .center : .leading)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, large ? 0 : 10)
    }

    private func dialerContent(_ dot: PersonalDot, split: Bool, previewHeight: CGFloat) -> some View {
        let showReceipt = !call.busy && call.unconfirmedPhoto
        return ScrollView {
            VStack(spacing: 18) {
                if showReceipt, let issue = call.issue {
                    callIssue(issue)
                }
                if !split {
                    if call.phase == .live { GlassesStatus(model: camera) }
                    else { dialerIdentity(dot) }
                }
                if call.reconnecting {
                    recoveryNotice.id(VisualPanel.Anchor.panel)
                } else if call.phase == .live, call.visual.destination == dot {
                    VisualPanel(call: call, camera: camera, dot: dot, editing: $editingQuestion, previewHeight: previewHeight)
                        // Disabling a focused multiline field during deactivation can
                        // loop in UIKit's keyboard dismissal. Gate review buttons separately.
                        .disabled(scenePhase != .active && call.visual.phase != .review)
                        .allowsHitTesting(scenePhase == .active)
                        .id(VisualPanel.Anchor.panel)
                }
                if !split && call.phase == .live { audioRoute }
                if !showReceipt, let issue = call.issue { callIssue(issue) }
                if !call.busy && !browser.needsLogin {
                    remoteControls.disabled(account.busy)
                }
                if !call.busy, remote.armed, !remote.returnStatus.isEmpty {
                    Text(remote.returnStatus).font(.footnote).foregroundStyle(.secondary)
                }
                if !call.busy {
                    Button { sheet = .metrics } label: {
                        HStack {
                            ControlLabel(title: tr("속도와 배터리"), symbol: "chart.bar")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                        }.padding(.horizontal, 18).frame(minHeight: 48).contentShape(Rectangle())
                    }.accessibilityIdentifier("voiceMetrics")
                    if !call.recent.isEmpty { history }
                }
            }.frame(maxWidth: .infinity).id("dialerTop")
        }
        .accessibilityIdentifier("callActivity")
        .defaultScrollAnchor(!split ? .top : .center, for: .alignment)
        .scrollDismissesKeyboard(.interactively)
    }

    private func callIssue(_ issue: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange).accessibilityHidden(true)
            Text(issue).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
        .id("callIssue")
    }

    private var recoveryNotice: some View {
        VStack(spacing: 10) {
            if let detail = call.visual.recoveryDetail {
                Text(detail).font(.subheadline)
                Divider()
            }
            if !textSize.isAccessibilitySize { ProgressView().accessibilityHidden(true) }
            Text(tr("마이크와 촬영을 잠시 멈췄어요.")).font(.subheadline.weight(.medium))
            Group {
                if call.pendingMute != nil {
                    Text(tr("음소거 변경을 확인하고 있어요."))
                } else if call.muted {
                    Text(tr("연결 후에도 음소거가 유지돼요."))
                } else {
                    Text(tr("다시 연결되면 마이크가 켜져요."))
                }
            }.font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(16).background(Color.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    private var history: some View {
        let connected = call.recent.filter { $0.latency != nil }.count
        return Button { sheet = .history } label: {
            HStack {
                ViewThatFits(in: .horizontal) {
                    Text(tr("최근 통화 · 연결 %@ / %@", connected, call.recent.count)).fixedSize()
                    VStack(alignment: .leading) {
                        Text(tr("최근 통화"))
                        Text(tr("연결 %@ / %@", connected, call.recent.count)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
        }.accessibilityIdentifier("callHistory")
    }

    private var historyList: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(call.recent) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            CallTimingLabel(item: item)
                            Text((item.hfp ? "HFP · " : "") + (item.cleanEnd ? tr("종료") : tr("확인 필요")))
                                .foregroundStyle(.secondary)
                            if item.autoRequested {
                                Label(item.autoStarted ? tr("핸즈프리 자동 시작") : tr("자동 시작 미확인"),
                                      systemImage: item.autoStarted ? "eyeglasses" : "exclamationmark.triangle")
                            }
                        }.font(.subheadline).accessibilityElement(children: .combine)
                    }
                } footer: {
                    Text(tr("배경 전환은 통화 중 앱이 배경으로 이동했다는 뜻이에요. 화면 잠금 여부는 알 수 없어요."))
                }
                Button(tr("최근 통화 지우기"), role: .destructive) { confirmClearCalls = true }
                    .alert(tr("최근 통화 기록만 지울까요?"), isPresented: $confirmClearCalls) {
                        Button(tr("통화 기록 지우기"), role: .destructive) { call.clearHistory() }
                        Button(tr("취소"), role: .cancel) {}
                    } message: {
                        Text(tr("사진 질문과 배터리 기록은 유지돼요."))
                    }
            }
            .navigationTitle(tr("최근 통화"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("완료")) { sheet = nil } }
        }.tint(.ink)
    }

    private var remoteControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            RemoteSwitch(remote: remote).accessibilityIdentifier("glassesRemote")
            if remote.waitingForOutput || remote.pendingReturn != nil { Text(remote.standbyHint) }
            if !remote.message.isEmpty { warning(remote.message) }
            if remote.armed {
                let stacked = textSize.isAccessibilitySize || remote.expiresAt != nil
                let layout = stacked
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(remote.device + (remote.repeating ? tr(" · 연속 대기") : tr(" · 한 번만"))).privacySensitive()
                    if !stacked { Spacer(minLength: 0) }
                    if let end = remote.expiresAt {
                        HStack(spacing: 6) {
                            Text(tr("남은 대기 시간"))
                            Text(timerInterval: Date.now...max(Date.now, end), countsDown: true)
                                .monospacedDigit().multilineTextAlignment(.trailing)
                                .frame(minWidth: 60)
                        }.accessibilityElement(children: .combine)
                    } else {
                        Text(tr("상시 대기"))
                    }
                }
                .foregroundStyle(Color.readyText)
                .padding(.leading, textSize.isAccessibilitySize ? 0 : ControlLabel.textInset)
                Divider().padding(.vertical, 4)
                Toggle(isOn: Binding(get: { remote.autoEnabled }, set: { value in
                    if value { confirmAutomatic = true } else { remote.disableAutomatic() }
                })) {
                    ControlLabel(title: tr("핸즈프리 자동 시작"), symbol: "waveform")
                }.tint(.green).disabled(scenePhase != .active)
                if remote.autoEnabled {
                    Text(tr("같은 안경과 Dot에 자동 시작이 저장됐어요. 안내음 세 번 뒤 “%@”라고 말하면 한 장을 바로 보냅니다.", CommandLanguage.current.primary))
                        .foregroundStyle(.secondary)
                }
                Text(tr("잠금 중에도 안경으로 전화하려면 앱을 완전히 종료하지 마세요."))
                Text(tr("두 번 탭하면 발신하고 세 번 탭하면 연속 대기와 한 번만 모드를 전환합니다. 제어 센터의 다음 곡 버튼도 전화를 겁니다."))
            } else if let pending = remote.pendingReturn {
                if pending.originalDeadline == nil { Label(tr("상시 대기"), systemImage: "infinity") }
            } else {
                StandbyLengthPicker(remote: remote).pickerStyle(.segmented)
                if remote.standbyLength == .unlimited { StandbyNotice() }
                Text(compactHints || remote.waitingForOutput ? tr("대기 중 마이크와 카메라는 꺼져 있어요.") : tr("켜면 안경을 두 번 탭해 전화할 수 있어요. 대기 중에는 마이크와 카메라가 꺼져 있어요."))
            }
            if !remote.autoEnabled, remote.handsFreePreference.saved != nil {
                Text(tr("허용한 안경과 Dot이 다시 연결되면 핸즈프리 자동 시작이 켜집니다."))
                Button(tr("저장된 자동 시작 해제")) { remote.disableAutomatic() }
            }
        }.font(.footnote).foregroundStyle(Color.detail).lineSpacing(2).padding(18)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 22))
            .onChange(of: remote.armed) { _, armed in if !armed { confirmAutomatic = false } }
            .onChange(of: camera.glassesID) { _, _ in confirmAutomatic = false }
            .onChange(of: account.selected) { _, _ in confirmAutomatic = false }
            .confirmationDialog(tr("리모컨 발신 시 핸즈프리 자동 시작"), isPresented: $confirmAutomatic,
                                titleVisibility: .visible) {
                Button(tr("이 안경과 Dot에 계속 허용")) {
                    guard scenePhase == .active, !call.busy, let dot = account.selected else { return }
                    remote.enableAutomatic(for: dot, camera: camera)
                }
                Button(tr("취소"), role: .cancel) {}
            } message: {
                Text(tr("‘%@’에서 두 번 탭하거나 제어 센터의 다음 곡을 누르면 %@에 전화합니다. 잠금 중에도 ‘안경으로’ 또는 ‘안경 카메라로’ 명확히 요청하면 바로, ‘이거 뭐야?’는 확인음 뒤 ‘찍어 줘’라고 답하면 사진 한 장과 처음 질문을 해당 대화로 보냅니다. 주변 목소리도 인식될 수 있습니다. 이 안경과 같은 대화에 한해 재착용하거나 앱을 다시 열어도 허용이 유지됩니다. 리모컨을 직접 끄거나 통화 중 음소거 또는 핸즈프리 끄기를 선택하면 해제됩니다.", remote.device, account.selected?.name ?? "Dot"))
            }
    }

    private func warning(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.orange).multilineTextAlignment(.center)
    }
}

struct LoginFrame<Page: View>: View {
    let presented: Bool
    let origin: String
    let loading, busy: Bool
    let issue: String?
    let retry, fetch, dismissKeyboard: () -> Void
    @ViewBuilder let page: () -> Page
    @State private var keyboardVisible = false
    @Environment(\.scenePhase) private var scenePhase

    private func finishEditing() {
        dismissKeyboard()
        keyboardVisible = false
    }

    private var offline: Bool { !loading && origin.isEmpty && issue != nil }
    private var ready: Bool { !loading && origin == "chatgpt.com" }
    private var hint: String {
        if busy { return tr("연결된 Dot을 확인하고 있어요.") }
        if loading { return tr("로그인 페이지를 여는 중이에요.") }
        if ready { return tr("로그인 후 자동으로 연결되지 않으면 아래 버튼을 누르세요.") }
        return tr("로그인을 마치고 ChatGPT로 돌아오세요.")
    }

    private var signInPage: some View {
        VStack(spacing: keyboardVisible ? 6 : 12) {
            if !offline {
                HStack(spacing: 10) {
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "globe").font(.system(size: 18)).accessibilityHidden(true)
                    }
                    Text(origin.isEmpty ? tr("페이지 여는 중") : origin)
                        .font(.subheadline.weight(.medium)).lineLimit(2).minimumScaleFactor(0.75)
                    Spacer(minLength: 6)
                    if keyboardVisible {
                        Button(action: dismissKeyboard) {
                            Text(tr("완료")).font(.subheadline.weight(.semibold))
                                .lineLimit(1).fixedSize().padding(.horizontal, 8)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel(tr("키보드 닫기"))
                        .accessibilityHint(ready ? tr("아래에 내 Dot 불러오기 버튼이 나타납니다.") : "")
                    } else {
                        Button(action: retry) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 18, weight: .medium))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.disabled(busy).accessibilityLabel(tr("다시 열기"))
                    }
                }.padding(.leading, 14).padding(.trailing, 4).background(Color.surface, in: Capsule())
            }
            ZStack {
                page().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(offline ? 0 : 1).accessibilityHidden(offline).allowsHitTesting(!offline && !busy)
                if offline {
                    ScrollView {
                        VStack(spacing: 18) {
                            DotAvatar(size: 116)
                            Text(tr("로그인 페이지를 열 수 없어요")).font(.title3.weight(.semibold))
                            Text(issue ?? "").foregroundStyle(.secondary)
                        }.padding(.vertical, 18).frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    }.defaultScrollAnchor(.center, for: .alignment)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }

    @ViewBuilder private var signInActions: some View {
        if offline {
            Button(tr("다시 열기"), action: retry).buttonStyle(Primary())
        } else if !keyboardVisible {
            if let issue {
                Label(issue, systemImage: "exclamationmark.circle").font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(hint).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button(action: fetch) {
                HStack {
                    if busy { ProgressView().tint(.paper).controlSize(.small) }
                    Text(busy ? tr("불러오는 중…") : tr("내 Dot 불러오기"))
                }
            }.buttonStyle(Primary()).disabled(busy || !ready)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let fold = WorkspaceLayout.division(in: proxy)
            let wide = WorkspaceLayout.resolve(size: proxy.size, division: fold) == .columns
            // Switch axes in place so WebKit retains the page and focused input.
            let layout = wide ? AnyLayout(HStackLayout(spacing: (fold?.width ?? 0) + 24))
                              : AnyLayout(VStackLayout(spacing: keyboardVisible ? 0 : 12))
            layout {
                signInPage.frame(width: wide ? (fold?.minX ?? proxy.size.width / 2) - 12 : nil)
                if wide {
                    ScrollView {
                        VStack(spacing: 16) {
                            if !offline {
                                DotAvatar(size: min(160, proxy.size.height * 0.3))
                                Text(tr("ChatGPT 연결 확인")).font(.title2.bold())
                            }
                            signInActions
                        }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    }.defaultScrollAnchor(.center, for: .alignment)
                } else if !keyboardVisible || offline {
                    VStack(spacing: 12) { signInActions }
                }
            }
        }
        // Keep the same web view mounted behind the dialer, but don't respond to
        // its photo editor's keyboard or leave the sign-in form in the background.
        .allowsHitTesting(presented && !busy && scenePhase == .active)
        .accessibilityHidden(!presented || scenePhase == .background)
        .overlay {
            if presented && scenePhase == .background {
                ZStack {
                    Color.paper
                    DotAvatar(size: 108)
                }.accessibilityHidden(true)
            }
        }
        .opacity(presented ? 1 : 0)
        .onChange(of: presented) { _, visible in
            if !visible { finishEditing() }
        }
        // Let WebKit restore focus when returning with a sign-in code. The
        // keyboard notifications, not scene activation, determine which action fits.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            guard presented, scenePhase != .background, !offline, !busy,
                  note.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool != false else { return }
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onChange(of: issue) { _, message in
            if message != nil && keyboardVisible { finishEditing() }
        }
    }
}
