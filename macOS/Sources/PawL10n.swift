import Foundation

enum PawLanguage: String, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"
    case system = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zhHans: return "中文"
        case .en: return "English"
        case .system: return PawL10n.tr("跟随系统", "System")
        }
    }
}

enum PawL10n {
    static let storageKey = "paw.ui.language"

    static var preference: PawLanguage {
        get {
            guard let raw = prefs.string(forKey: storageKey),
                  let lang = PawLanguage(rawValue: raw) else { return .zhHans }
            return lang
        }
        set {
            prefs.set(newValue.rawValue, forKey: storageKey)
        }
    }

    static var isEnglish: Bool {
        if let env = ProcessInfo.processInfo.environment["PAW_LANG"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !env.isEmpty {
            if env.hasPrefix("en") { return true }
            if env.hasPrefix("zh") { return false }
        }
        switch preference {
        case .zhHans: return false
        case .en: return true
        case .system:
            guard let first = Locale.preferredLanguages.first?.lowercased() else { return false }
            return !first.hasPrefix("zh")
        }
    }

    static func tr(_ zh: String, _ en: String) -> String {
        isEnglish ? en : zh
    }
}
