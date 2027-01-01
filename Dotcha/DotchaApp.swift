import SwiftUI

enum AppIdentity {
    static let slogan = "Your Dot just got eyes."
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Dotcha"
}

@main
struct DotchaApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let standby = StandbyRecoveryController.shared
    private var model: CameraModel { standby.camera }
    var body: some Scene {
        WindowGroup {
            CameraView(model: model, account: standby.account)
                .environment(\.locale, AppLanguage.shared.selection.map { Locale(identifier: $0.rawValue) } ?? .current)
                #if DEBUG && targetEnvironment(simulator)
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-darkUI") ? .dark :
                    ProcessInfo.processInfo.arguments.contains("-lightUI") ? .light : nil)
                #endif
                .task {
                    #if DEBUG && targetEnvironment(simulator)
                    model.useDemo(true)
                    #else
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-demo") { model.useDemo(true); return }
                    #endif
                    model.configure()
                    #endif
                }
                .onOpenURL { url in Task { await model.open(url) } }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        model.backgrounded = true
                        if model.active && !model.mayUseCamera && model.phase != .permission { model.stop() }
                    } else if phase == .active {
                        model.backgrounded = false
                    }
                }
        }
    }
}

extension EnvironmentValues {
    @Entry var dotWinks = false
    @Entry var iconChangeFailed = false
}

// A saved destination can take a few seconds to restore. Never flip the
// Home Screen icon twice during launch or interrupt a call with the iOS alert.
enum CallIcon: Equatable {
    case original, wink
    var name: String? { self == .wink ? "DotReady" : nil }

    static func target(sync: Bool, ready: Bool, restoring: Bool, available: Bool) -> Self? {
        guard available else { return nil }
        guard sync else { return .original }
        guard !restoring else { return nil }
        return ready ? .wink : .original
    }
}

struct CallIconSync: ViewModifier {
    let account: VoiceAccount
    let hasSavedDot: Bool
    @Environment(\.scenePhase) private var phase
    @AppStorage("syncCallIcon") private var sync = false
    @State private var changing = false
    @State private var failed = false

    func body(content: Content) -> some View {
        let ready = account.selected != nil && !account.browser.needsLogin && !account.call.denied
        let restoring = account.selected == nil && !account.browser.needsLogin && hasSavedDot
        let available = phase == .active && !account.busy && !account.call.busy && account.request == nil
        let target = CallIcon.target(sync: sync, ready: ready, restoring: restoring, available: available && !changing && !failed)
        content
            .environment(\.dotWinks, ready)
            .environment(\.iconChangeFailed, failed)
            .onChange(of: target, initial: true) { _, target in
                guard let target else { return }
                let app = UIApplication.shared
                guard app.applicationState == .active, app.supportsAlternateIcons,
                      app.alternateIconName != target.name else { return }
                changing = true
                app.setAlternateIconName(target.name) { error in
                    Task { @MainActor in
                        failed = error != nil
                        changing = false
                    }
                }
            }
            .onChange(of: sync) { failed = false }
            .onChange(of: phase, initial: true) {
                if phase == .active {
                    failed = false
                    account.call.refreshMicrophoneAccess(.current)
                }
            }
    }
}
