import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return L10n.t("跟随系统", "System Default")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Zero-dependency runtime localization supporting instant zh-Hans / en switching
/// across SwiftUI views, AppKit menus, notifications, and CLI output.
public enum L10n {
    private static let lock = NSLock()
    private static var _language: AppLanguage = .system

    public static var language: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _language
        }
        set {
            lock.lock()
            _language = newValue
            lock.unlock()
        }
    }

    public static var isEnglish: Bool {
        switch language {
        case .en:
            return true
        case .zhHans:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
            return preferred.hasPrefix("en")
        }
    }

    public static func t(_ zh: String, _ en: String) -> String {
        isEnglish ? en : zh
    }
}
