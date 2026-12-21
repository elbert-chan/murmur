import Foundation

/// The user-selectable language for Murmur's interface. The dictation
/// recognition language is a separate setting (see AppSettings.languageCode).
enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L("跟随系统")
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        }
    }

    static func resolved(_ choice: AppLanguage,
                         preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedAppLanguage {
        switch choice {
        case .english: return .english
        case .simplifiedChinese: return .simplifiedChinese
        case .system:
            let first = preferredLanguages.first?.lowercased() ?? "en"
            return first.hasPrefix("zh") ? .simplifiedChinese : .english
        }
    }
}

enum ResolvedAppLanguage: String, CaseIterable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var locale: Locale { Locale(identifier: rawValue) }
    var isChinese: Bool { self == .simplifiedChinese }
}

/// Central lookup point for interface copy.
///
/// Source keys are the Simplified Chinese copy, so a missing translation falls
/// back to readable Chinese instead of a raw key. Translators edit
/// `Resources/en.lproj/Localizable.strings`; app language is applied at
/// runtime and views re-render when AppSettings.uiLanguage changes.
///
/// Dynamic copy uses named `{placeholders}` (e.g. "按住 {key} 说话") so the
/// same template can be translated without string-format specifier mistakes.
enum L10n {
    private(set) static var language: ResolvedAppLanguage = AppLanguage.resolved(.system)
    private static var english: [String: String] = [:]
    private static var loadedEnglish = false

    static var locale: Locale { language.locale }

    static func apply(_ choice: AppLanguage,
                      preferredLanguages: [String] = Locale.preferredLanguages) {
        language = AppLanguage.resolved(choice, preferredLanguages: preferredLanguages)
        if language == .english { loadEnglishIfNeeded() }
    }

    static func t(_ key: String, _ args: [String: String] = [:]) -> String {
        let template: String
        if language == .simplifiedChinese {
            template = key
        } else {
            loadEnglishIfNeeded()
            template = english[key] ?? key
        }
        guard !args.isEmpty else { return template }
        var result = template
        for (name, value) in args {
            result = result.replacingOccurrences(of: "{\(name)}", with: value)
        }
        return result
    }

    private static func loadEnglishIfNeeded() {
        guard !loadedEnglish else { return }
        loadedEnglish = true
        guard let path = Bundle.main.path(forResource: "Localizable", ofType: "strings",
                                          inDirectory: nil, forLocalization: "en"),
              let dictionary = NSDictionary(contentsOfFile: path) as? [String: String] else {
            return
        }
        english = dictionary
    }

    /// For tests and localisation checks.
    static var englishKeyCount: Int { loadEnglishIfNeeded(); return english.count }
    static func hasEnglishKey(_ key: String) -> Bool { loadEnglishIfNeeded(); return english[key] != nil }
}

/// Short helper used across views and state code: `L("按住 {key} 说话", ["key": key])`.
@inline(__always)
func L(_ key: String, _ args: [String: String] = [:]) -> String {
    L10n.t(key, args)
}
