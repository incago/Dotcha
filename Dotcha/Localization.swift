import Foundation
import Observation
import Synchronization

// SwiftUI tracks reads through tr(), including in sheets. Non-UI callers
// can read the same language without hopping to the main actor.
@Observable final class AppLanguage: Sendable {
    static let shared = AppLanguage()
    private static let key: String = {
        #if DEBUG && targetEnvironment(simulator)
        if let id = ProcessInfo.processInfo.environment["DOTCHA_RELAUNCH_TEST"] {
            return "appLanguage." + id
        }
        #endif
        return "appLanguage"
    }()
    private let stored = Mutex(UserDefaults.standard.string(forKey: key).flatMap(CommandLanguage.init(rawValue:)))

    var selection: CommandLanguage? {
        access(keyPath: \.selection)
        return stored.withLock { $0 }
    }

    @MainActor func select(_ value: CommandLanguage?) {
        guard selection != value else { return }
        withMutation(keyPath: \.selection) {
            stored.withLock { $0 = value }
            UserDefaults.standard.set(value?.rawValue, forKey: Self.key)
        }
    }
}

// Only translate static UI copy. Dot names, transcripts, server and device data
// are arguments, never lookup keys or format strings.
func tr(_ key: String, _ values: Any...) -> String {
    let format = CommandLanguage.current.strings.localizedString(forKey: key, value: nil, table: nil)
    guard !values.isEmpty else { return format }
    return String(format: format, arguments: values.map { String(describing: $0) as NSString })
}

enum CommandLanguage: String, CaseIterable, Sendable {
    case english = "en", korean = "ko", japanese = "ja", chinese = "zh-Hans", spanish = "es"

    static let system = CommandLanguage(rawValue: Bundle.main.preferredLocalizations.first ?? "") ?? .english
    static var current: Self { AppLanguage.shared.selection ?? system }

    private static let tables = Dictionary(uniqueKeysWithValues: allCases.map { language in
        let bundle = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj").flatMap(Bundle.init(url:))
        return (language, bundle ?? Bundle.main)
    })
    fileprivate var strings: Bundle { Self.tables[self] ?? .main }

    var nativeName: String {
        switch self {
        case .english: "English"
        case .korean: "한국어"
        case .japanese: "日本語"
        case .chinese: "简体中文"
        case .spanish: "Español"
        }
    }

    var speechLocale: Locale {
        switch self {
        case .english: Locale(identifier: "en-US")
        case .korean: Locale(identifier: "ko-KR")
        case .japanese: Locale(identifier: "ja-JP")
        case .chinese: Locale(identifier: "zh-CN")
        case .spanish: Locale(identifier: "es-ES")
        }
    }

    // An exact full utterance is required for an immediate photo. Keep a
    // separate confirmation phrase that can only act on a pending question.
    private var phrases: (capture: String, ask: String, confirm: String, stop: String) {
        switch self {
        case .english: ("Check with my glasses", "What is this", "Take a photo", "Turn off hands-free")
        case .korean: (KoreanCommand.primary, "이거 뭐야", "찍어 줘", "핸즈프리 꺼 줘")
        case .japanese: ("メガネで確認して", "これは何", "写真を撮って", "ハンズフリーをオフにして")
        case .chinese: ("用眼镜看一下", "这是什么", "拍照", "关闭免提")
        case .spanish: ("Mira con mis gafas", "Qué es esto", "Haz una foto", "Desactiva el manos libres")
        }
    }

    var primary: String { phrases.capture }
    var hints: [String] {
        if self == .korean {
            return [primary, "안경으로 설명해 줘", "안경으로", "안경 카메라로", "유통기한", "메뉴판",
                    "읽어 줄래", "설명해 줘", "뭐라고 쓰여 있어", "찍어 줘", "핸즈프리 꺼 줘"]
        }
        return [primary, phrases.ask, phrases.confirm, phrases.stop]
    }

    private func normalized(_ text: String) -> String {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".?!。？！¿¡"))
        let words = text.trimmingCharacters(in: edges)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: speechLocale)
            .replacingOccurrences(of: "’", with: "'")
        if self == .japanese || self == .chinese {
            return words.filter { !$0.isWhitespace }
                .replacingOccurrences(of: "眼鏡", with: "メガネ")
                .replacingOccurrences(of: "めがね", with: "メガネ")
        }
        return words.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    func classify(_ text: String, name: String? = nil, handsFree: Bool = false) -> KoreanCommand {
        if self == .korean { return KoreanCommand.classify(text, name: name, handsFree: handsFree) }
        let input = normalized(text)
        if input == normalized(primary) { return .capture }
        if input == normalized(phrases.ask)
            || (self == .english && input == "what's this")
            || (self == .spanish && input == "que es esto")
            || (self == .japanese && input == "これはなに") { return .confirm }
        return .ignore
    }

    func confirmsPhoto(_ text: String, name: String? = nil) -> Bool {
        if self == .korean { return KoreanCommand.confirmsPhoto(text, name: name) }
        return normalized(text) == normalized(phrases.confirm)
    }

    func turnsOffHandsFree(_ text: String, name: String? = nil) -> Bool {
        if self == .korean { return KoreanCommand.turnsOffHandsFree(text, name: name) }
        let input = normalized(text)
        return input == normalized(phrases.stop) || (self == .english && input == "turn off hands free")
    }

    func unfinishedPrimary(_ text: String) -> Bool {
        if self == .korean { return KoreanCommand.unfinishedPrimary(text) }
        let input = normalized(text)
        let command = normalized(primary)
        return !input.isEmpty && input != command && command.hasPrefix(input)
    }
}
