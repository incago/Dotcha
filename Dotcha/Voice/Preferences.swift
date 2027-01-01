import AppIntents
import SwiftUI

enum CueVolume: Int, CaseIterable {
    case soft, regular, clear
    var title: String {
        switch self { case .soft: tr("작게"); case .regular: tr("보통"); case .clear: tr("크게") }
    }
    var gain: Float {
        switch self { case .soft: 0.18; case .regular: 0.35; case .clear: 0.65 }
    }
    static var selected: Self {
        let saved = UserDefaults.standard.object(forKey: "cueVolume") as? Int
        return saved.flatMap(Self.init(rawValue:)) ?? .regular
    }
}

extension StandbyLength {
    var title: String { self == .unlimited ? tr("상시 대기") : tr("%@분", rawValue) }
}

struct RemoteSwitch: View {
    let remote: GlassesRemote
    var showDuration = false
    var body: some View {
        Toggle(isOn: Binding(get: { remote.enabled }, set: remote.setEnabledByUser)) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { title }.fixedSize()
                VStack(alignment: .leading, spacing: 4) { title }
            }
        }.tint(.green)
    }

    @ViewBuilder private var title: some View {
        ControlLabel(title: tr("안경 리모컨"), symbol: "eyeglasses")
        if !remote.enabled {
            Text(tr("사용 안 함")).font(.footnote).foregroundStyle(Color.detail)
        } else if showDuration {
            if remote.armed {
                Text(remote.unlimitedStandby ? tr("상시 대기") : tr("통화 대기"))
                    .font(.footnote.weight(.medium)).foregroundStyle(Color.readyText)
            } else {
                Text(remote.waitingForPlaybackToEnd ? tr("안경 오디오 연결 대기") : tr("안경 연결 대기"))
                    .font(.footnote).foregroundStyle(Color.detail)
            }
        }
    }
}

struct StandbyLengthPicker: View {
    @Bindable var remote: GlassesRemote
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("대기 시간")).font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(StandbyLength.allCases, id: \.self) { length in
                    let selected = length == remote.standbyLength
                    if length != StandbyLength.allCases.first { Divider() }
                    Button { remote.standbyLength = length } label: {
                        HStack {
                            Text(length.title)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true)
                            }
                        }.font(.body).foregroundStyle(Color.ink)
                            .padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("standbyMinutes\(length.rawValue)")
                }
            }
        } else {
            Picker(tr("대기 시간"), selection: $remote.standbyLength) {
                ForEach(StandbyLength.allCases, id: \.self) { length in
                    Text(length.title).tag(length)
                }
            }
        }
    }
}

struct QuickCaptureOptions: View {
    @Bindable var metrics: SessionMetrics

    var body: some View {
        option($metrics.quickCapture, tr("빠른 촬영"), "bolt.fill",
               tr("미리보기로 빠르게 찍어요. 작은 글씨는 끄고 촬영하세요."))
            .accessibilityIdentifier("handsFreeQuickCapture")
        if metrics.quickCapture {
            option($metrics.keepCameraOpen, tr("카메라 연결 유지"), "video",
                   tr("촬영 후 60초간 잠금 중에도 미리보기를 유지해요. 영상은 저장하거나 Dot에 보내지 않아요. 배터리 사용이 늘어요."))
                .accessibilityIdentifier("handsFreeKeepCameraOpen")
            if metrics.keepCameraOpen {
                option($metrics.prepareCameraOnStart, tr("첫 촬영 미리 준비"), "camera.badge.clock",
                       tr("핸즈프리 시작 시 잠금 중에도 카메라를 열고 60초간 대기해요. 요청할 때만 찍어요."))
                    .accessibilityIdentifier("handsFreePrepareCameraOnStart")
            }
        }
        option($metrics.sendWithShutter, tr("안경 촬영 버튼으로 바로 전송"), "camera.fill",
               tr("실험 기능 · 핸즈프리 통화 중 안경 위 버튼을 짧게 한 번 누르면 잠금 중에도 사진 한 장과 설명 요청을 현재 Dot에 바로 보내요."))
            .accessibilityIdentifier("handsFreeSendWithShutter")
    }

    private func option(_ enabled: Binding<Bool>, _ title: String, _ symbol: String, _ hint: String) -> some View {
        Toggle(isOn: enabled) {
            Label {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.body.weight(.medium))
                    Text(hint).font(.footnote).foregroundStyle(Color.detail)
                }.fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Color.ink)
            }
        }.tint(.green).padding(.vertical, 3)
    }
}

struct PhotoSizePicker: View {
    @Binding var selection: SessionMetrics.Size
    let segmented: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                if !segmented {
                    Text(tr("사진 전송")).font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(SessionMetrics.Size.allCases, id: \.self) { size in
                    if size != SessionMetrics.Size.allCases.first { Divider() }
                    option(size)
                }
            }
        } else {
            let picker = Picker(tr("사진 전송"), selection: $selection) {
                ForEach(SessionMetrics.Size.allCases, id: \.self) { size in
                    Text("\(tr(size.rawValue)) · \(size.pixels)px").tag(size)
                }
            }
            if segmented { picker.pickerStyle(.segmented) }
            else { picker }
        }
    }

    private func option(_ size: SessionMetrics.Size) -> some View {
        let selected = selection == size
        let pixels = Text("\(size.pixels)px").font(.subheadline).foregroundStyle(.secondary)
        return Button { selection = size } label: {
            HStack {
                ViewThatFits(in: .horizontal) {
                    if textSize < .accessibility3 {
                        HStack(spacing: 12) { Text(tr(size.rawValue)); pixels }.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) { Text(tr(size.rawValue)); pixels }
                }
                Spacer(minLength: 4)
                Image(systemName: "checkmark").font(.body.weight(.semibold))
                    .opacity(selected ? 1 : 0).accessibilityHidden(true)
            }
            .font(.body).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("%@, 긴 변 최대 %@픽셀", tr(size.rawValue), size.pixels))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("photoSize\(size.pixels)")
    }
}

private struct AutomationGuide: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                VStack(spacing: 8) {
                    DotAvatar(size: 104)
                    Text(tr("안경 자동 연결")).font(.title2.bold())
                    Text(tr("안경이 Bluetooth에 다시 연결되면 앱을 열지 않고 상시 대기를 복구합니다."))
                        .font(.subheadline).foregroundStyle(Color.detail)
                }.multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 16) {
                    step(1, tr("자동화 추가"), tr("단축어 앱에서 ‘자동화’를 열고 + 버튼을 누르세요."))
                    Divider().padding(.leading, 36)
                    step(2, tr("내 안경 선택"), tr("Bluetooth에서 안경과 ‘연결될 때’를 선택하세요. ‘즉시 실행’을 선택하거나 ‘실행 전에 확인’을 끄세요."))
                    Divider().padding(.leading, 36)
                    step(3, tr("동작 추가"), tr("Dotcha의 ‘%@’을 추가하고 저장하세요. ‘%@’를 선택하면 전화가 걸립니다.", tr("안경 자동 연결"), tr("Dot에 전화")))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ShortcutsLink()
                    .shortcutsLinkStyle(.automatic)
                    .accessibilityIdentifier("openShortcuts")
                Text(tr("이미 자동화가 있다면 연결 조건은 그대로 두고 동작만 ‘%@’로 바꾸세요.", tr("안경 자동 연결")))
                    .font(.footnote).foregroundStyle(Color.detail)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
        .background(Color.paper.ignoresSafeArea())
        .navigationTitle(tr("단축어 자동화 설정"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number, format: .number)
                .font(.system(.headline, design: .rounded)).monospacedDigit()
                .frame(minWidth: 24).foregroundStyle(Color.detail)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(Color.detail)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct AutomationSection: View {
    let log: StandbyLog

    @ViewBuilder private var statusIcon: some View {
        switch log.shortcutStatus {
        case .unknown: Image(systemName: "clock").foregroundStyle(.secondary)
        case .ready: Image(systemName: "checkmark.circle").foregroundStyle(Color.readyText)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .deferred: Image(systemName: "pause.circle").foregroundStyle(.secondary)
        }
    }

    var body: some View {
        Section {
            NavigationLink {
                AutomationGuide()
            } label: {
                Label(tr("단축어 자동화 설정"), systemImage: "square.stack.3d.up")
            }.accessibilityIdentifier("automationSetup")
            NavigationLink {
                StandbyHistoryView(log: log)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("리모컨 복구 기록"))
                        Text(log.shortcutStatus.label).font(.subheadline).foregroundStyle(.secondary)
                        if let entry = log.lastShortcut {
                            if entry.result != .ready {
                                Text(entry.result.label).font(.footnote).foregroundStyle(.secondary)
                            }
                            Text(entry.date, format: .dateTime.month().day().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                } icon: { statusIcon }
            }.accessibilityIdentifier("standbyHistory")
        } header: { Text(tr("안경 자동 연결")) }
    }
}

private struct StandbyHistoryView: View {
    let log: StandbyLog

    var body: some View {
        List {
            Section {
                Text(tr("단축어 앱에서 Bluetooth로 안경에 연결될 때 ‘%@’을 즉시 실행하도록 설정하세요.", tr("안경 자동 연결")))
                    .font(.subheadline)
            }
            Section {
                if log.entries.isEmpty {
                    Text(tr("아직 복구 기록이 없습니다.")).foregroundStyle(.secondary)
                }
                ForEach(log.entries) { entry in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.result.label).font(.headline)
                        Text(entry.source.label + (entry.background ? tr(" · 백그라운드") : ""))
                        Text(entry.date, format: .dateTime.month().day().hour().minute().second())
                            .monospacedDigit()
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
            } header: { Text(tr("최근 20건")) } footer: {
                Text(tr("설정 화면에는 마지막 단축어 실행 결과가 표시됩니다. 직접 실행한 경우도 포함되며 자동화 등록 여부는 확인할 수 없습니다."))
            }
            if !log.entries.isEmpty || log.lastShortcut != nil {
                Button(tr("기록 지우기"), role: .destructive) { log.clear() }
            }
        }.navigationTitle(tr("리모컨 복구 기록"))
    }
}

private struct LanguageSettings: View {
    private let language = AppLanguage.shared

    var body: some View {
        List {
            Section {
                option(nil)
                ForEach(CommandLanguage.allCases, id: \.self) { option($0) }
            } footer: {
                Text(tr("화면과 촬영 명령에 적용돼요. ChatGPT와 Meta AI의 언어는 별도로 설정하세요."))
            }
            Section(tr("촬영 명령 예시")) {
                Text(verbatim: CommandLanguage.current.primary)
                    .accessibilityIdentifier("commandExample")
            }
        }
        .navigationTitle(tr("언어"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func option(_ value: CommandLanguage?) -> some View {
        let selected = language.selection == value
        return Button {
            language.select(value)
        } label: {
            HStack {
                if let value {
                    Text(verbatim: value.nativeName)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("iPhone 설정 따르기"))
                        Text(verbatim: CommandLanguage.system.nativeName).font(.footnote).foregroundStyle(Color.detail)
                    }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
            }.frame(minHeight: 36).contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("language-" + (value?.rawValue ?? "system"))
    }
}

private struct AppearanceSettings: View {
    @AppStorage("syncCallIcon") private var syncIcon = false
    @Environment(\.iconChangeFailed) private var iconChangeFailed
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Section {
            NavigationLink {
                LanguageSettings()
            } label: {
                LabeledContent {
                    Text(AppLanguage.shared.selection?.nativeName ?? tr("iPhone 설정 따르기"))
                } label: {
                    Label(tr("언어"), systemImage: "globe")
                }
            }.accessibilityIdentifier("appLanguage")
            if UIApplication.shared.supportsAlternateIcons {
                Toggle(isOn: $syncIcon) {
                    HStack(spacing: 12) {
                        if !textSize.isAccessibilitySize {
                            Image("DotWink").resizable().scaledToFit().frame(width: 30, height: 30)
                                .background(Color(red: 12/255, green: 13/255, blue: 18/255),
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("홈 화면 아이콘 동기화"))
                            Text(tr("Dot과 통화할 준비가 되면 홈 화면에서도 윙크해요."))
                                .font(.footnote).foregroundStyle(Color.detail).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.tint(.green).accessibilityIdentifier("syncCallIcon")
                if iconChangeFailed {
                    Text(tr("아이콘을 바꾸지 못했어요. 앱을 다시 열면 재시도해요."))
                        .font(.footnote).foregroundStyle(Color.detail)
                }
            }
        }
    }
}

struct PreferencesView: View {
    let account: VoiceAccount
    private var remote: GlassesRemote { account.remote }
    @State private var confirmDisconnect = false
    @State private var showMetrics = false
    @AppStorage("cueVolume") private var volume = CueVolume.regular.rawValue
    @AppStorage("quietStandby") private var quietStandby = false
    @AppStorage("compactHints") private var compactHints = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            @Bindable var metrics = account.call.visual.metrics
            Form {
                AppearanceSettings()
                if let name = account.connectedName {
                    Section(tr("계정 설정")) {
                        DisclosureGroup {
                            Button(tr("연결 해제"), role: .destructive) { confirmDisconnect = true }
                                .disabled(account.busy || account.call.busy || account.request != nil)
                        } label: {
                            Label(name, systemImage: "person.crop.circle").privacySensitive()
                        }
                    }
                }
                Section {
                    StandbyLengthPicker(remote: remote)
                    if remote.standbyLength == .unlimited { StandbyNotice() }
                    Toggle(tr("대기 안내음 작게"), isOn: $quietStandby).tint(.green)
                } header: { Text(tr("안경 리모컨")) } footer: {
                    Text(tr("다음 대기부터 적용됩니다. 리모컨을 직접 끄면 재착용하거나 앱을 다시 열어도 꺼져 있습니다. 핸즈프리 자동 시작은 별도로 허용하세요."))
                }
                AutomationSection(log: remote.recoveryLog)
                Section {
                    QuickCaptureOptions(metrics: metrics)
                    PhotoSizePicker(selection: $metrics.size, segmented: false)
                } header: { Text(tr("핸즈프리 사진")) }
                Section {
                    Picker(tr("통화 중 안내음"), selection: $volume) {
                        ForEach(CueVolume.allCases, id: \.rawValue) { v in Text(v.title).tag(v.rawValue) }
                    }
                    Toggle(tr("간단한 사용 안내"), isOn: $compactHints).tint(.green)
                } header: { Text(tr("통화 설정")) } footer: {
                    Text(tr("안내음 크기는 %@에서 재생하는 소리에만 적용됩니다. 안경의 촬영 표시와 통화 음량은 그대로 유지됩니다.", AppIdentity.name))
                }
                Section {
                    DisclosureGroup(tr("안내음 구분")) {
                        LabeledContent(tr("리모컨 대기"), value: tr("길게 한 번, 짧게 한 번"))
                        LabeledContent(tr("핸즈프리 준비"), value: tr("짧게 세 번"))
                        LabeledContent(tr("촬영 확인 대기"), value: tr("올라갔다 내려가는 소리"))
                        LabeledContent(tr("촬영 요청"), value: tr("한 번"))
                        LabeledContent(tr("메시지 접수"), value: tr("두 번"))
                        LabeledContent(tr("핸즈프리 중단"), value: tr("낮고 긴 소리"))
                    }.font(.subheadline)
                    Button { showMetrics = true } label: {
                        Label(tr("속도와 배터리"), systemImage: "chart.bar")
                    }.accessibilityIdentifier("settingsMetrics")
                }
                Section(AppIdentity.name) {
                    NavigationLink {
                        LicenseView()
                    } label: {
                        Label(tr("라이선스"), systemImage: "doc.text")
                    }.accessibilityIdentifier("licenses")
                }
            }
            .sheet(isPresented: $showMetrics) {
                MetricsView(call: account.call, remote: remote, metrics: metrics)
            }
            .confirmationDialog(tr("이 앱의 ChatGPT 로그인과 Dot 연결 정보, 종료 대기 중인 통화 기록을 지웁니다."),
                                isPresented: $confirmDisconnect, titleVisibility: .visible) {
                Button(tr("연결 해제"), role: .destructive) {
                    if account.request == nil { account.reset(clear: true) }
                }
            }
            .navigationTitle(tr("사용 설정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("완료")) { dismiss() } }
        }.tint(.ink)
    }
}

// A brand illustration, never a live microphone or camera indicator.
struct DotAvatar: View {
    @Environment(\.dotWinks) private var winks
    @Environment(\.colorScheme) private var scheme
    let size: CGFloat

    var body: some View {
        Image(winks ? "DotWink" : "DotAvatar").resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(scheme == .light ? 0.075 : 0),
                    radius: size * 0.042, y: size * 0.028)
            .accessibilityHidden(true)
    }
}

struct GlassesStatus: View {
    let model: CameraModel

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "eyeglasses").accessibilityHidden(true)
            if model.simulated {
                Text(tr("모의 안경"))
            } else {
                let name = model.deviceName.map { $0 + " · " } ?? ""
                let connected = model.registered && model.glassesLinked == true
                let state = Text(status).foregroundStyle(connected ? Color.readyText : .detail)
                Text("\(name)\(state)").privacySensitive()
            }
            if let battery = model.glassesBattery {
                HStack(spacing: 4) {
                    Image(systemName: icon(battery))
                    Text("\(battery)%").monospacedDigit()
                }
                .foregroundStyle(battery <= 15 ? Color.orange : .detail)
                .accessibilityLabel(tr("안경 배터리 %@퍼센트", battery))
            }
        }.font(.subheadline).foregroundStyle(Color.detail)
            .multilineTextAlignment(.center).accessibilityElement(children: .combine)
    }

    private var status: String {
        if !model.registered { return model.registering ? tr("등록 중") : tr("안경 카메라 미등록") }
        if model.glassesLinked == true { return tr("연결됨") }
        return model.glassesLinked == false ? tr("안경 연결 대기") : tr("등록 완료 · 연결 확인 중")
    }
    private func icon(_ battery: Int) -> String {
        switch battery {
        case 0...10: "battery.0percent"
        case 11...35: "battery.25percent"
        case 36...60: "battery.50percent"
        case 61...85: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

struct StandbyNotice: View {
    var body: some View {
        Text(tr("시간 제한 없이 대기합니다. 음악 재생 중에는 두 번 탭이 곡을 넘길 수 있고 대기가 해제될 수 있습니다. 제어 센터의 다음 곡 버튼도 발신할 수 있습니다."))
            .font(.footnote).foregroundStyle(.secondary)
    }
}
