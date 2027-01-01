import SwiftUI
import UserNotifications
import WebKit

extension Color {
    static let ink = Color(uiColor: .label)
    static let paper = Color(uiColor: .systemBackground)
    static let detail = Color(uiColor: UIColor { traits in
        if traits.accessibilityContrast == .high { return .label }
        return UIColor(white: traits.userInterfaceStyle == .dark ? 0.71 : 0.38, alpha: 1)
    })
    static let surface = Color(uiColor: UIColor { traits in
        if traits.accessibilityContrast == .high { return .secondarySystemBackground }
        return traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.105, green: 0.105, blue: 0.115, alpha: 1)
            : UIColor(red: 0.955, green: 0.955, blue: 0.966, alpha: 1)
    })

    // System green works on a switch. Small status text needs more contrast.
    static let readyText = Color(uiColor: UIColor { traits in
        if traits.accessibilityContrast == .high { return .label }
        return traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.37, green: 0.84, blue: 0.49, alpha: 1)
            : UIColor(red: 0.08, green: 0.43, blue: 0.20, alpha: 1)
    })
}

struct ToolbarIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 20, weight: .regular))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(Color.ink)
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

struct ControlLabel: View {
    static let textInset: CGFloat = 36
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body).dynamicTypeSize(...DynamicTypeSize.xLarge)
                .frame(width: Self.textInset - 12).accessibilityHidden(true)
            Text(title).font(.body.weight(.medium))
        }.foregroundStyle(Color.ink)
    }
}

struct CameraView: View {
    @Bindable var model: CameraModel
    @State private var offlineDemo = false
    @State private var preferences = false
    @State private var diagnostics = false
    @State private var voice = false
    @State private var connecting = false
    @State private var hasSavedDot = SavedDot.load() != nil
    @State private var checkedStartup = false
    @Environment(\.scenePhase) private var scenePhase
    let account: VoiceAccount
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(spacing: 16) {
            header
            if connecting && !voice {
                homeConnection
            } else if model.active {
                cameraWorkspace
            } else {
                home
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color.paper.ignoresSafeArea())
        .background {
            if !connecting, !voice, account.selected != nil || restoring, let web = account.browser.web {
                LoginPage(view: web).id(ObjectIdentifier(web)).frame(width: 1, height: 1).opacity(0).accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .tint(.ink)
        .accessibilityHidden(voice)
        .fullScreenCover(isPresented: $offlineDemo, onDismiss: showOngoingCall) {
            OfflineDemo()
        }
        .modifier(VoiceSessionEvents(account: account, camera: model))
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, !checkedStartup else { return }
            checkedStartup = true
            hasSavedDot = SavedDot.load() != nil
            guard hasSavedDot, VoiceLaunch.shared.pending == nil, !voice, !connecting,
                  !account.busy, account.request == nil, account.selected == nil,
                  account.browser.web == nil else { return }
            restoreDot()
        }
        .onChange(of: account.browser.lostPage && scenePhase == .active && !connecting &&
                  model.glassesLinked == true && model.glassesWorn != false && !account.call.busy && !account.busy) { _, ready in
            guard ready, VoiceLaunch.shared.pending == nil,
                  account.preparePageRestore(saved: SavedDot.load()) else { return }
            if voice { account.request = VoiceRequest(action: .open) }
            else { restoreDot() }
        }
        .onChange(of: account.selected) { _, dot in
            if dot != nil { connecting = false }
            hasSavedDot = SavedDot.load() != nil
        }
        .onChange(of: voice) { _, presented in
            if !presented { hasSavedDot = SavedDot.load() != nil }
        }
        .onChange(of: account.call.busy) { _, started in
            guard started, !voice else { return }
            if offlineDemo { offlineDemo = false; return }
            if preferences || diagnostics {
                preferences = false
                diagnostics = false
            } else {
                voice = true
            }
        }
        .onChange(of: account.remote.armed && scenePhase == .active) { _, active in
            if active && !model.simulated {
                Task { try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
            guard account.remote.armed || account.remote.pendingReturn != nil else { return }
            let content = UNMutableNotificationContent()
            content.title = AppIdentity.name
            content.body = tr("안경 리모컨 대기가 종료됐어요. 앱을 다시 열고 백그라운드에 유지해 주세요.")
            let request = UNNotificationRequest(identifier: "remoteStopped", content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
        }
        .task(id: VoiceLaunch.shared.pending?.id) {
            let launch = VoiceLaunch.shared
            guard let request = launch.pending else { return }
            // A shortcut may arrive just after the home screen started restoring the same Dot.
            while (UIApplication.shared.applicationState != .active || restoring) && ContinuousClock.now < request.deadline {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard !Task.isCancelled, launch.pending == request else { return }
            launch.pending = nil
            guard ContinuousClock.now < request.deadline, !model.active, !model.registering,
                  !model.reviewing, !diagnostics, !preferences, model.issue == nil, !account.busy,
                  !account.call.busy, account.request == nil else { return }
            connecting = false
            account.request = request
            voice = true
        }
        .sheet(isPresented: $preferences, onDismiss: showOngoingCall) {
            PreferencesView(account: account)
        }
        .sheet(isPresented: $diagnostics, onDismiss: showOngoingCall) { Diagnostics(model: model) }
        .fullScreenCover(isPresented: $voice) { VoiceView(account: account, camera: model) }
        .fullScreenCover(isPresented: $model.reviewing) {
            if let shot = model.latest { PhotoReview(shot: shot, model: model) }
        }
        .onChange(of: model.code) { _, code in if code != nil { diagnostics = false } }
        .sheet(isPresented: Binding(get: { model.code != nil }, set: { _ in })) {
            PairingSheet(model: model).presentationDetents([.large]).interactiveDismissDisabled()
        }
        .alert(tr("연결 안내"), isPresented: Binding(get: { model.issue != nil && !model.reviewing && !diagnostics },
                                            set: { if !$0 { model.issue = nil } })) {
            Button(tr("설정 열기")) { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            Button(tr("닫기"), role: .cancel) { }
        } message: { Text(model.issue ?? "") }
        .modifier(CallIconSync(account: account, hasSavedDot: hasSavedDot))
    }

    private var header: some View {
        HStack(spacing: 6) {
            if connecting {
                Button {
                    account.browser.web?.endEditing(true)
                    connecting = false
                } label: { ToolbarIcon(symbol: "chevron.left") }
                    .disabled(account.busy).accessibilityLabel(tr("닫기"))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(AppIdentity.name)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .tracking(-0.9).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if !model.active && !connecting {
                    Text(verbatim: AppIdentity.slogan)
                        .font(.footnote).foregroundStyle(Color.detail)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Spacer(minLength: 0)
            if !connecting {
                Button { diagnostics = true } label: { ToolbarIcon(symbol: "eyeglasses") }
                    .accessibilityLabel(tr("연결 진단"))
            }
            Button { preferences = true } label: { ToolbarIcon(symbol: "gearshape") }
                .accessibilityLabel(tr("사용 설정")).accessibilityIdentifier("preferences")
        }.buttonStyle(.plain)
    }

    private func showOngoingCall() {
        if account.call.busy { voice = true }
    }

    private var cameraStatus: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(model.canShoot ? Color.green : .secondary).frame(width: 7, height: 7)
                Text(model.message).font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("cameraStatus")
                Spacer(minLength: 0)
                Text(tr(model.mode.rawValue)).font(.footnote).foregroundStyle(Color.detail)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            Text(model.connectionSummary).font(.caption).foregroundStyle(Color.detail)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("cameraConnection")
        }
    }

    private var opensDialer: Bool {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-mockDialer") || args.contains("-previewLogin") { return true }
        #endif
        return account.selected != nil && !account.browser.needsLogin
    }

    private var homeAction: String {
        if opensDialer, account.selected != nil { return account.callLabel }
        if opensDialer { return tr("Dot 통화 열기") }
        if account.browser.needsLogin { return tr("ChatGPT 다시 로그인") }
        if hasSavedDot || account.browser.origin == "chatgpt.com" { return tr("내 Dot 불러오기") }
        return tr("ChatGPT 로그인 열기")
    }

    private var restoring: Bool { !voice && account.request?.action == .open }

    private func restoreDot() {
        let request = VoiceRequest(action: .open)
        account.request = request
        Task { await account.launch(request) }
    }

    private func connect() {
        if opensDialer {
            if let dot = account.selected {
                account.request = VoiceRequest(action: .homeCall(dot))
            }
            voice = true
            return
        }
        connecting = true
        account.notice = nil
        let browser = account.browser
        #if DEBUG && targetEnvironment(simulator)
        if model.simulated { return }
        #endif
        if browser.needsLogin {
            account.reset(clear: false)
        } else if hasSavedDot && browser.web == nil {
            restoreDot()
        } else if browser.web == nil {
            browser.open()
        } else if browser.origin == "chatgpt.com" {
            account.find()
        }
    }

    @ViewBuilder private var homeConnection: some View {
        let browser = account.browser
        if account.request != nil {
            if let web = browser.web {
                LoginPage(view: web).id(ObjectIdentifier(web)).frame(height: 1).opacity(0).accessibilityHidden(true).allowsHitTesting(false)
            }
            Spacer()
            ProgressView(tr("최근 Dot 확인 중"))
            Button(tr("취소")) { account.request = nil }
            Spacer()
        } else if let web = browser.web {
            LoginFrame(presented: true, origin: browser.origin, loading: browser.loading,
                       busy: account.busy, issue: browser.issue ?? account.notice,
                       retry: { account.notice = nil; browser.open() },
                       fetch: account.find, dismissKeyboard: { web.endEditing(true) }) {
                LoginPage(view: web).id(ObjectIdentifier(web))
            }
            .onChange(of: browser.signInReturnCount) {
                if scenePhase == .active && !preferences { account.findAfterSignIn() }
            }
        } else {
            #if DEBUG && targetEnvironment(simulator)
            LoginFrame(presented: true, origin: "chatgpt.com", loading: false, busy: false,
                       issue: nil, retry: {}, fetch: {
                if SavedDot.isRelaunchTest { account.select(.demo) }
                else { account.selected = .demo }
            }, dismissKeyboard: {}) {
                Text(tr("시뮬레이터 · 계정 연결 없이 화면 테스트"))
            }
            #else
            Spacer()
            Button(tr("다시 열기")) { browser.open() }.buttonStyle(Primary())
            #endif
        }
    }

    private var needsCameraSetup: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if model.simulated && ProcessInfo.processInfo.arguments.contains("-previewMetaSetup") { return true }
        #endif
        return !model.registered && !model.simulated
    }

    private var cameraWorkspace: some View {
        GeometryReader { proxy in
            let layout = WorkspaceLayout(proxy: proxy)
            if layout == .single {
                VStack(spacing: 16) {
                    Finder(model: model)
                    cameraStatus
                    controls
                }
            } else {
                WorkspacePanes {
                    Finder(model: model)
                } secondary: {
                    VStack(spacing: 20) {
                        ScrollView {
                            VStack(spacing: 20) {
                                GlassesStatus(model: model)
                                cameraStatus
                            }.padding(16).background(Color.surface, in: RoundedRectangle(cornerRadius: 22))
                        }.defaultScrollAnchor(.center, for: .alignment)
                        controls
                    }
                }
            }
        }
    }

    private var home: some View {
        let ready = opensDialer && account.selected != nil
        return GeometryReader { proxy in
            let layout = WorkspaceLayout(proxy: proxy)
            if layout == .single {
                VStack(spacing: 16) {
                    homeOverview(ready: ready, split: false)
                    homeNotice(ready: ready)
                    demoButton(ready: ready)
                    homeButtons(ready: ready)
                }
            } else {
                WorkspacePanes {
                    VStack(spacing: 12) {
                        homeOverview(ready: ready, split: true)
                        homeButtons(ready: ready)
                    }
                } secondary: {
                    ScrollView {
                        VStack(spacing: 18) {
                            if !needsCameraSetup || model.registering {
                                GlassesStatus(model: model)
                            }
                            equipment(ready: ready)
                            demoButton(ready: ready)
                        }.frame(maxWidth: .infinity)
                    }.defaultScrollAnchor(.center, for: .alignment)
                }
            }
        }
    }

    private func homeOverview(ready: Bool, split: Bool) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    Spacer(minLength: 12)
                    homeIdentity(height: proxy.size.height)
                    if split {
                        homeNotice(ready: ready)
                    } else if !needsCameraSetup || model.registering {
                        GlassesStatus(model: model)
                    }
                    Spacer(minLength: 20)
                    if !split { equipment(ready: ready) }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }.scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private func homeIdentity(height: CGFloat) -> some View {
        DotAvatar(size: textSize.isAccessibilitySize ? 96 : min(248, max(126, height * 0.38)))
            .padding(.bottom, 4)
        VStack(spacing: 6) {
            Text(account.browser.needsLogin ? tr("ChatGPT 연결 확인") : account.connectedName ?? tr("내 Dot과 통화하기"))
                .font(.title.bold()).privacySensitive()
            Text(homeSubtitle)
                .privacySensitive()
                .font(.subheadline).foregroundStyle(Color.detail)
        }.multilineTextAlignment(.center)
    }

    private func equipment(ready: Bool) -> some View {
        VStack(spacing: 0) {
            if ready {
                homeRemote
                Divider().padding(.leading, ControlLabel.textInset)
            }
            if !needsCameraSetup {
                controls
            } else {
                GlassesSetup(usesChannel: MetaCallback.usesChannel || model.simulated, registering: model.registering) {
                    if model.simulated {
                        ControlLabel(title: tr("Meta AI에서 안경 등록"), symbol: "arrow.up.right")
                    } else {
                        cameraButton.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private func homeNotice(ready: Bool) -> some View {
        if !ready, !restoring, let issue = account.browser.issue ?? account.notice {
            Text(issue).font(.footnote).foregroundStyle(Color.detail).multilineTextAlignment(.center)
        } else if !opensDialer && account.browser.web == nil && !hasSavedDot {
            Text(tr("%@는 ChatGPT에 연결하는 비공식 앱입니다.", AppIdentity.name))
                .font(.footnote).foregroundStyle(Color.detail).multilineTextAlignment(.center)
        }
        if ready && model.glassesLinked != true && !model.simulated {
            Text(tr("안경 연결 전에는 iPhone에서 소리가 날 수 있어요."))
                .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Color.detail)
        }
    }

    @ViewBuilder private func demoButton(ready: Bool) -> some View {
        if !ready && !restoring && !account.call.busy && !account.busy {
            Button { offlineDemo = true } label: {
                Label(tr("로그인 없이 데모 체험"), systemImage: "play.circle")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.accessibilityIdentifier("offlineDemo")
        }
    }

    private func homeButtons(ready: Bool) -> some View {
        HStack(spacing: 12) {
            if restoring {
                ProgressView(tr("최근 Dot 확인 중")).frame(maxWidth: .infinity, minHeight: 56)
            } else {
                Button(action: connect) {
                    Label(homeAction, systemImage: ready ? "phone.fill" : "person.crop.circle")
                        .privacySensitive().lineLimit(2).minimumScaleFactor(0.8)
                }.buttonStyle(Primary()).accessibilityIdentifier("dotVoice")
            }
            if ready {
                Button { voice = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.title3)
                        .frame(width: 56, height: 56).background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).accessibilityLabel(tr("통화 옵션")).accessibilityIdentifier("callOptions")
            }
        }
        .disabled(scenePhase != .active || model.registering || account.busy || account.call.busy || account.request != nil)
    }

    private var homeSubtitle: String {
        if account.browser.needsLogin { return tr("ChatGPT에 로그인한 뒤 내 Dot을 불러오세요.") }
        if needsCameraSetup { return tr("안경 없이도 iPhone으로 통화할 수 있어요.") }
        return tr("안경으로 보고, %@에게 물어보세요.", account.connectedName ?? "Dot")
    }

    private var homeRemote: some View {
        let remote = account.remote
        return VStack(alignment: .leading, spacing: 6) {
            RemoteSwitch(remote: remote, showDuration: true).accessibilityIdentifier("homeRemote")
            Group {
                if remote.armed {
                    Text(tr("안경 두 번 탭 또는 제어 센터의 ‘다음 곡’으로 발신"))
                } else if remote.waitingForOutput || remote.pendingReturn != nil {
                    Text(remote.standbyHint)
                } else if !remote.message.isEmpty {
                    Text(remote.message)
                }
            }
            .padding(.leading, textSize.isAccessibilitySize ? 0 : ControlLabel.textInset)
        }
        .font(.footnote).foregroundStyle(Color.detail)
        .padding(.top, 13).padding(.bottom, 14)
        .disabled(account.busy || account.call.busy || scenePhase != .active)
    }

    private var cameraButton: some View {
        Button {
            if model.registered { model.start() } else { Task { await model.register() } }
        } label: {
            ControlLabel(title: model.registered ? tr("카메라 연결") : tr("Meta AI에서 안경 등록"),
                         symbol: model.registered ? "camera" : "arrow.up.right")
                .frame(minHeight: 44)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.disabled(model.registering).accessibilityIdentifier("start")
    }

    private var modeMenu: some View {
        Menu {
            Picker(tr("촬영 방식"), selection: $model.mode) {
                ForEach(CaptureMode.allCases, id: \.self) { Text(tr($0.rawValue)) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(tr(model.mode.rawValue))
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }.font(.subheadline).foregroundStyle(Color.detail).frame(minHeight: 44)
        }.accessibilityLabel(tr("촬영 방식")).accessibilityValue(tr(model.mode.rawValue))
            .accessibilityIdentifier("captureMode")
    }

    @ViewBuilder var controls: some View {
        if model.active {
            HStack {
                thumbnail
                Spacer()
                Button { model.capture() } label: {
                    ZStack {
                        Circle().stroke(Color.ink, lineWidth: 3)
                        Circle().fill(model.canShoot ? Color.ink : .ink.opacity(0.18)).padding(6)
                        if model.phase == .shooting || model.phase == .starting || model.phase == .permission {
                            ProgressView().tint(.ink)
                        }
                    }.frame(width: 76,height: 76)
                }.disabled(!model.canShoot).accessibilityLabel(tr("안경으로 촬영")).accessibilityIdentifier("shutter")
                Spacer()
                Button { model.stop() } label: {
                    Image(systemName: "stop.fill").font(.system(size: 19)).foregroundStyle(.primary)
                        .frame(width: 52,height: 52).background(Color.surface, in: Circle())
                }.accessibilityLabel(tr("연결 중단")).accessibilityIdentifier("stop")
            }.padding(.horizontal, 12)
        } else {
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if model.latest != nil { thumbnail }
                cameraButton
                if model.registered { modeMenu }
            }.padding(.vertical, 8)
                .buttonStyle(.plain)
        }
    }

    var thumbnail: some View {
        Button { model.reviewing = true } label: {
            Group {
                if let shot = model.latest {
                    Image(uiImage: shot.image).resizable().scaledToFill()
                } else { Image(systemName: "photo").foregroundStyle(.secondary) }
            }.frame(width: 52,height: 52).background(Color.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }.disabled(model.latest == nil || model.phase != .ready && model.active)
            .accessibilityLabel(tr("최근 사진"))
    }
}

private struct GlassesSetup<Register: View>: View {
    let usesChannel: Bool
    let registering: Bool
    @ViewBuilder let register: () -> Register
    @State private var expanded = false

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack {
                ControlLabel(title: tr("안경 카메라 설정 · 선택"), symbol: "eyeglasses")
                Spacer(minLength: 6)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Color.detail)
            }.frame(minHeight: 54).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(registering)
        .accessibilityIdentifier("glassesSetup")
        .accessibilityValue(expanded ? tr("펼쳐짐") : tr("접힘"))
        if expanded {
            VStack(alignment: .leading, spacing: 6) {
                if usesChannel {
                    Text(tr("안경 카메라에만 Meta 초대가 필요해요. 초대를 수락한 뒤 등록하세요."))
                    Link(destination: URL(string: "https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform")!) {
                        Label(tr("Meta 베타 신청"), systemImage: "arrow.up.right")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }.foregroundStyle(Color.ink).accessibilityIdentifier("metaBeta")
                } else {
                    Text(tr("Meta AI 앱에서 안경을 연결하고\n개발자 모드를 켜 주세요."))
                }
                Divider()
                register()
            }.font(.footnote).foregroundStyle(Color.detail).padding(.bottom, 8)
        }
    }
}

private struct PairingSheet: View {
    let model: CameraModel
    @Environment(\.dynamicTypeSize) private var textSize
    private var hotspot: Bool { model.pairing.choice == .hotspot }
    private var hint: String {
        if hotspot { return tr("iPhone이 안경 핫스팟에 연결할지 물으면 허용하세요.") }
        if model.pairing.confirming { return tr("iPhone이 요청하면 이 코드를 입력하세요.") }
        return tr("계속을 누른 뒤 iPhone이 요청하면 이 코드를 입력하세요.")
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(tr("안경 연결")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { model.stop() } label: { ToolbarIcon(symbol: "xmark") }
                    .accessibilityLabel(tr("연결 중단")).accessibilityIdentifier("cancelPairing")
            }
            ScrollView {
                VStack(spacing: 16) {
                    DotAvatar(size: textSize.isAccessibilitySize ? 72 : 120)
                    Text(hotspot ? tr("안경 핫스팟") : "Wi-Fi Aware").font(.title2.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.75)
                    if !hotspot {
                        Text(model.code ?? "")
                            .font(.system(size: 38, weight: .semibold, design: .monospaced))
                            .tracking(6).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 20).padding(.vertical, 12)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
                            .privacySensitive().accessibilityIdentifier("pairingCode")
                    }
                    Text(hint)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("pairingHint")
                }
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 8)
            }.defaultScrollAnchor(.center, for: .alignment)
            if model.pairing.confirming {
                ProgressView(tr("연결 중")).frame(minHeight: 56)
            } else {
                Button(tr("계속")) { model.respondToPairing(confirm: true) }.buttonStyle(Primary())
                    .accessibilityIdentifier("confirmPairing")
                Button { model.respondToPairing(confirm: false) } label: {
                    Text(tr("안경 핫스팟 사용")).font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.accessibilityHint(tr("현재 Wi-Fi 연결이 바뀔 수 있습니다."))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16).tint(.ink)
        .background(Color.paper.ignoresSafeArea())
    }
}

struct Primary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).padding(.horizontal, 12).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 56)
            .multilineTextAlignment(.center).foregroundStyle(Color.paper)
            .background(Color.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.40)
    }
}

private struct Finder: View {
    let model: CameraModel
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RadialGradient(colors: [Color(white: 0.21), Color(white: 0.085)],
                               center: .center, startRadius: 0, endRadius: proxy.size.height * 0.65)
                if let image = model.preview {
                    Image(uiImage: image).resizable().scaledToFit().privacySensitive()
                        .accessibilityLabel(tr("안경 미리보기"))
                }
                VStack {
                    HStack {
                        Label(model.deviceName ?? "Ray-Ban Meta", systemImage: "eyeglasses")
                            .lineLimit(1).padding(.horizontal,12).padding(.vertical,8)
                            .background(.black.opacity(0.5), in: Capsule())
                        Spacer()
                        if model.preview != nil && !model.simulated {
                            Text("LIVE").foregroundStyle(.black)
                                .padding(.horizontal,10).padding(.vertical,6).background(.white, in: Capsule())
                        }
                    }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    if model.preview == nil {
                        ScrollView {
                            VStack(spacing: 14) {
                                Image(systemName: "camera.viewfinder")
                                    .font(.system(size: 44, weight: .light)).accessibilityHidden(true)
                                Text(hint).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                                if model.phase == .shooting && model.progress > 0 {
                                    ProgressView(value: model.progress).tint(Color.ink)
                                }
                            }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
                                .padding(.horizontal, 8)
                        }.defaultScrollAnchor(.center, for: .alignment)
                    } else { Spacer() }
                    if let time = model.startup {
                        Text(String(format: tr("준비 %.2f초"), time)).monospacedDigit()
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .padding(8).background(.black.opacity(0.55),in: Capsule())
                    }
                }.padding(16).font(.caption.bold())
            }
            .environment(\.colorScheme, .dark)
            .frame(width: proxy.size.width,height: proxy.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.12)))
        }
    }
    var hint: String {
        if model.simulated && model.mode == .full { return tr("미리보기 없이 모의 사진 한 장을 받습니다.") }
        if model.simulated { return tr("테스트 패턴으로 촬영과 수신을 연습합니다.") }
        if !model.registered {
            return MetaCallback.usesChannel
                ? tr("Meta 테스트 초대를 수락하고 Meta AI 앱에서 안경을 연결하세요.")
                : tr("Meta AI 앱에서 안경을 연결하고\n개발자 모드를 켜 주세요.")
        }
        if model.phase == .starting { return tr("안경을 착용하고 Wi-Fi 연결을 허용하세요.") }
        if model.mode == .full { return tr("미리보기 없이 안경에서 사진 한 장을 받습니다.") }
        return tr("연결하면 안경 카메라의 실시간 화면이 여기에 표시됩니다.")
    }
}

private struct PhotoReview: View {
    let shot: Shot
    @Bindable var model: CameraModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(shot.simulated ? tr("모의 촬영") : tr("사진 수신 완료"))
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: { ToolbarIcon(symbol: "xmark") }
                    .accessibilityLabel(tr("닫기")).accessibilityIdentifier("closeReview")
            }
            GeometryReader { proxy in
                let layout = WorkspaceLayout(proxy: proxy)
                if layout == .single {
                    VStack(spacing: 16) {
                        photo
                        saveControls
                    }
                } else {
                    WorkspacePanes {
                        photo
                    } secondary: {
                        ScrollView {
                            VStack(spacing: 22) { saveControls }
                        }.defaultScrollAnchor(.center, for: .alignment)
                    }
                }
            }
        }
        .padding(20).tint(.ink).background(Color.paper.ignoresSafeArea())
        .alert(tr("안내"), isPresented: Binding(get:{ model.issue != nil }, set:{ if !$0 { model.issue = nil } })) {
            Button(tr("확인"),role:.cancel) {}
        } message: { Text(model.issue ?? "") }
    }

    private var photo: some View {
        Image(uiImage: shot.image).resizable().scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 20)).privacySensitive()
            .accessibilityLabel(tr("수신한 사진")).accessibilityIdentifier("receivedPhoto")
            .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var saveControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                Text(shot.dimensions)
                transferDetails
            }.fixedSize()
            VStack(spacing: 6) {
                Text(shot.dimensions)
                transferDetails
            }
        }
        .font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        .fixedSize(horizontal: false, vertical: true)
        let saved = model.savedID == shot.id
        Button {
            Task { await model.save() }
        } label: {
            if saved {
                Label(tr("저장 완료"), systemImage: "checkmark")
            } else {
                ViewThatFits(in: .horizontal) {
                    Label(tr("사진 보관함에 저장"), systemImage: "square.and.arrow.down").fixedSize()
                    Label(tr("사진 저장"), systemImage: "square.and.arrow.down")
                }
            }
        }.buttonStyle(Primary()).disabled(model.saving || saved)
            .accessibilityLabel(saved ? tr("저장 완료") : tr("사진 보관함에 저장"))
    }

    private var transferDetails: some View {
        HStack(spacing: 16) {
            Text(ByteCountFormatter.string(fromByteCount: Int64(shot.data.count), countStyle: .file))
                .accessibilityIdentifier("photoBytes")
            Text(String(format: tr("%.2f초"), shot.elapsed)).foregroundStyle(Color.ink)
                .accessibilityIdentifier("photoElapsed")
        }
    }
}

// This walkthrough has no reference to the camera, microphone, login or call services.
private struct OfflineDemo: View {
    private enum Step { case ready, live, review, answer }
    @State private var step = Step.ready
    @State private var muted = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var expression: CallExpression {
        if step == .answer { return .speaking(0.6) }
        return muted ? .muted : .listening(0.35)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(tr("오프라인 데모")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(tr("닫기")) { dismiss() }.frame(minHeight: 44).accessibilityIdentifier("demoClose")
            }
            GeometryReader { proxy in
                let wide = WorkspaceLayout(proxy: proxy) == .columns
                if wide {
                    WorkspacePanes {
                        VStack(spacing: 12) {
                            ScrollView {
                                VStack(spacing: 18) { portrait }
                                    .frame(maxWidth: .infinity)
                            }.defaultScrollAnchor(.center, for: .alignment)
                            callButtons
                        }
                    } secondary: {
                        demoContent(showPortrait: false)
                    }
                } else {
                    VStack(spacing: 12) {
                        demoContent(showPortrait: true)
                        callButtons
                    }
                }
            }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color.paper.ignoresSafeArea()).tint(.ink)
    }

    @ViewBuilder private var portrait: some View {
        if step == .ready {
            DotAvatar(size: 160)
            Text(tr("안경으로 보고, %@에게 물어보세요.", "Dot")).font(.title2.bold())
        } else {
            CallPortrait(name: "Dot", state: expression, animate: !reduceMotion && scenePhase == .active,
                         compactLayout: step != .live)
        }
    }

    private func demoContent(showPortrait: Bool) -> some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 18) {
                    if showPortrait { portrait }
                    example
                    Text(tr("예시 화면입니다. 마이크와 카메라를 사용하지 않고 외부로 전송하지 않아요."))
                        .font(.subheadline).foregroundStyle(Color.detail)
                }.frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment)
            actions
        }
    }

    @ViewBuilder private var example: some View {
        if step == .review || step == .answer {
            ZStack {
                LinearGradient(colors: [.indigo.opacity(0.24), .cyan.opacity(0.12)],
                               startPoint: .top, endPoint: .bottom)
                Image(systemName: "sun.max.fill").font(.title).foregroundStyle(.orange)
                    .offset(x: 74, y: -56)
                Image(systemName: "bicycle").font(.system(size: 78, weight: .medium))
                    .foregroundStyle(Color.indigo).offset(y: 18)
            }
            .frame(height: 184).clipShape(RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("햇빛 아래 보라색 자전거가 있어요."))
            Text(tr("무엇이 보여요?")).font(.headline)
            if step == .answer {
                Text(tr("햇빛 아래 보라색 자전거가 있어요."))
                    .padding().background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
                    .accessibilityIdentifier("demoAnswer")
            }
        }
    }

    @ViewBuilder private var callButtons: some View {
        if step != .ready {
            HStack(spacing: 30) {
                Button { muted.toggle() } label: {
                    Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
                        .frame(width: 62, height: 62).background(Color.surface, in: Circle())
                }
                .accessibilityLabel(muted ? tr("음소거 해제") : tr("음소거"))
                .accessibilityIdentifier("demoMute")
                Button { dismiss() } label: {
                    Image(systemName: "phone.down.fill").foregroundStyle(.white)
                        .frame(width: 62, height: 62).background(.red, in: Circle())
                }
                .accessibilityLabel(tr("데모 종료")).accessibilityIdentifier("demoEnd")
            }.font(.title2).frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var actions: some View {
        switch step {
        case .ready:
            Button { step = .live } label: { Label(tr("데모 통화 시작"), systemImage: "phone.fill") }
                .buttonStyle(Primary()).accessibilityIdentifier("demoStart")
        case .live:
            Button { step = .review } label: { Label(tr("한 장 촬영"), systemImage: "camera.fill") }
                .buttonStyle(Primary()).accessibilityIdentifier("demoPhoto")
        case .review:
            Button(tr("예시 답변 보기")) { step = .answer }
                .buttonStyle(Primary()).accessibilityIdentifier("demoAsk")
            Button(tr("취소")) { step = .live }.frame(minHeight: 44)
        case .answer:
            Button(tr("다시 체험하기")) { muted = false; step = .live }
                .buttonStyle(Primary()).accessibilityIdentifier("demoAgain")
        }
    }
}
