import Foundation

enum WatchLanguage: String, CaseIterable {
    case en, ar, es, fr, de, ja, ko, hi, ur

    static let preference = "ipa-watch-language"

    static func resolve(_ saved: String, preferred: [String] = Locale.preferredLanguages) -> WatchLanguage {
        if let selected = WatchLanguage(rawValue: saved) { return selected }
        guard let first = preferred.first,
              let code = first.split(whereSeparator: { $0 == "-" || $0 == "_" }).first else { return .en }
        return WatchLanguage(rawValue: String(code).lowercased()) ?? .en
    }

    var rightToLeft: Bool { self == .ar || self == .ur }

    var name: String {
        switch self {
        case .en: return "English"
        case .ar: return "العربية"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .hi: return "हिन्दी"
        case .ur: return "اردو"
        }
    }

    static func text(_ key: String) -> String {
        let language = resolve(UserDefaults.standard.string(forKey: preference) ?? "")
        func value(for code: String) -> String? {
            guard let url = Bundle.main.url(forResource: code, withExtension: "lproj"),
                  let bundle = Bundle(url: url) else { return nil }
            let missing = "\u{1F}"
            let value = bundle.localizedString(forKey: key, value: missing, table: nil)
            return value == missing ? nil : value
        }
        return value(for: language.rawValue) ?? value(for: "en") ?? key
    }
}
