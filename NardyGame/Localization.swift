import SwiftUI
import Combine

/// 18 languages. English and Russian texts stand in the code, the other sixteen are in lang.json (key: the English text).
final class AppLang: ObservableObject {
    static let shared = AppLang()
    static let all: [(code: String, name: String)] = [
        ("en", "English"), ("ru", "Русский"), ("uk", "Українська"), ("uz", "O‘zbekcha"), ("kk", "Қазақша"), ("tr", "Türkçe"),
        ("de", "Deutsch"), ("es", "Español"), ("fr", "Français"), ("pt", "Português"), ("id", "Bahasa Indonesia"), ("hi", "हिन्दी"),
        ("ar", "العربية"), ("fa", "فارسی"), ("ja", "日本語"), ("ko", "한국어"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文")
    ]
    @Published var code: String {
        didSet {
            if !Shots.active { UserDefaults.standard.set(code, forKey: "appLang") }
            table = tables[code] ?? [:]
        }
    }
    var name: String { AppLang.all.first { $0.code == code }?.name ?? "English" }
    var direction: LayoutDirection { code == "ar" || code == "fa" ? .rightToLeft : .leftToRight }
    fileprivate var table: [String: String]
    private let tables: [String: [String: String]]

    private init() {
        var all: [String: [String: String]] = [:]
        if let url = Bundle.main.url(forResource: "lang", withExtension: "json"), let data = try? Data(contentsOf: url) {
            all = (try? JSONDecoder().decode([String: [String: String]].self, from: data)) ?? [:]
        }
        let d = UserDefaults.standard
        let c: String
        if let saved = d.string(forKey: "appLang"), AppLang.all.contains(where: { $0.code == saved }) { c = saved }
        else if let old = d.object(forKey: "appIsRussian") as? Bool { c = old ? "ru" : "en" }  // chosen in version 1.0
        else { c = AppLang.deviceLanguage() }
        tables = all
        code = c
        table = all[c] ?? [:]
    }

    /// First launch: the language of the phone if the game has it; Russian for the neighbouring countries; otherwise English.
    private static func deviceLanguage() -> String {
        let l = Locale(identifier: Locale.preferredLanguages.first ?? "en")
        let c = l.language.languageCode?.identifier ?? "en"
        if c == "zh" {
            let hant = l.language.script?.identifier == "Hant" || ["TW", "HK", "MO"].contains(l.region?.identifier ?? "")
            return hant ? "zh-Hant" : "zh-Hans"
        }
        if all.contains(where: { $0.code == c }) { return c }
        return ["be", "ky", "tg", "tk", "az", "hy", "ka"].contains(c) ? "ru" : "en"
    }
}

/// The text in the chosen language; {0}, {1}… are replaced by the arguments.
func t(_ en: String, _ ru: String, _ args: Any...) -> String {
    let l = AppLang.shared
    var s = l.code == "en" ? en : l.code == "ru" ? ru : (l.table[en] ?? en)
    for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: "\(a)") }
    return s
}
