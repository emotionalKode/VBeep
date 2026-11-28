import Foundation

public enum AppLanguage: String, CaseIterable, Equatable, Sendable {
    case system
    case english
    case simplifiedChinese

    public static let storageKey = "interfaceLanguage"

    public static func resolve(
        override rawValue: String?,
        preferredLanguageIdentifier: String?
    ) -> AppLanguage {
        if let rawValue,
           let explicit = AppLanguage(rawValue: rawValue),
           explicit != .system {
            return explicit
        }

        let preferred = preferredLanguageIdentifier?.lowercased() ?? ""
        return preferred.hasPrefix("zh") ? .simplifiedChinese : .english
    }
}

public enum L10n {
    public static var language: AppLanguage {
        AppLanguage.resolve(
            override: UserDefaults.standard.string(
                forKey: AppLanguage.storageKey
            ),
            preferredLanguageIdentifier: Locale.preferredLanguages.first
        )
    }

    public static var isEnglish: Bool {
        language == .english
    }

    public static func text(_ chinese: String, _ english: String) -> String {
        isEnglish ? english : chinese
    }

    public static func languageName(for language: AppLanguage) -> String {
        switch language {
        case .system:
            return text("跟随系统", "System")
        case .english:
            return "English"
        case .simplifiedChinese:
            return "简体中文"
        }
    }
}
