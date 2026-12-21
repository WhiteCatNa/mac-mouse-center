import Foundation

public enum MouseButtonAction: String, Codable, CaseIterable, Identifiable {
    case defaultAction = "default"
    case browserBack = "browser_back"
    case browserForward = "browser_forward"
    case missionControl = "mission_control"
    case spaceLeft = "space_left"
    case spaceRight = "space_right"
    case copy = "copy"
    case paste = "paste"
    case screenshot = "screenshot"
    case showDesktop = "show_desktop"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .defaultAction: return L10n.t("系统默认（不拦截）", "System Default (Pass-through)")
        case .browserBack: return L10n.t("后退（⌘[，适配访达/浏览器）", "Back (⌘[ for Finder & Browsers)")
        case .browserForward: return L10n.t("前进（⌘]，适配访达/浏览器）", "Forward (⌘] for Finder & Browsers)")
        case .missionControl: return L10n.t("调度中心（⌃↑）", "Mission Control (⌃↑)")
        case .spaceLeft: return L10n.t("切到左侧桌面（⌃←）", "Move Left a Space (⌃←)")
        case .spaceRight: return L10n.t("切到右侧桌面（⌃→）", "Move Right a Space (⌃→)")
        case .copy: return L10n.t("复制（⌘C）", "Copy (⌘C)")
        case .paste: return L10n.t("粘贴（⌘V）", "Paste (⌘V)")
        case .screenshot: return L10n.t("区域截屏（⇧⌘4）", "Area Screenshot (⇧⌘4)")
        case .showDesktop: return L10n.t("显示桌面（⌘F3）", "Show Desktop (⌘F3)")
        }
    }

    public var shortLabel: String {
        switch self {
        case .defaultAction: return L10n.t("系统默认", "Default")
        case .browserBack: return L10n.t("后退 ⌘[", "Back ⌘[")
        case .browserForward: return L10n.t("前进 ⌘]", "Forward ⌘]")
        case .missionControl: return L10n.t("调度中心", "Mission Control")
        case .spaceLeft: return L10n.t("左侧桌面", "Left Space")
        case .spaceRight: return L10n.t("右侧桌面", "Right Space")
        case .copy: return L10n.t("复制 ⌘C", "Copy ⌘C")
        case .paste: return L10n.t("粘贴 ⌘V", "Paste ⌘V")
        case .screenshot: return L10n.t("截屏 ⇧⌘4", "Screenshot")
        case .showDesktop: return L10n.t("显示桌面", "Desktop")
        }
    }
}

public struct EventEnhancementSettings: Codable, Equatable {
    public var reverseMouseWheel: Bool
    public var smoothScroll: Bool
    public var scrollMultiplier: Double
    public var middleButtonAction: MouseButtonAction
    public var backButtonAction: MouseButtonAction
    public var forwardButtonAction: MouseButtonAction
    public var excludedAppBundleIDs: [String]

    public static let `default` = EventEnhancementSettings(
        reverseMouseWheel: false,
        smoothScroll: false,
        scrollMultiplier: 1.0,
        middleButtonAction: .defaultAction,
        backButtonAction: .defaultAction,
        forwardButtonAction: .defaultAction,
        excludedAppBundleIDs: []
    )

    public init(
        reverseMouseWheel: Bool = false,
        smoothScroll: Bool = false,
        scrollMultiplier: Double = 1.0,
        middleButtonAction: MouseButtonAction = .defaultAction,
        backButtonAction: MouseButtonAction = .defaultAction,
        forwardButtonAction: MouseButtonAction = .defaultAction,
        excludedAppBundleIDs: [String] = []
    ) {
        self.reverseMouseWheel = reverseMouseWheel
        self.smoothScroll = smoothScroll
        self.scrollMultiplier = scrollMultiplier
        self.middleButtonAction = middleButtonAction
        self.backButtonAction = backButtonAction
        self.forwardButtonAction = forwardButtonAction
        self.excludedAppBundleIDs = excludedAppBundleIDs
    }

    enum CodingKeys: String, CodingKey {
        case reverseMouseWheel
        case smoothScroll
        case scrollMultiplier
        case middleButtonAction
        case backButtonAction
        case forwardButtonAction
        case excludedAppBundleIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.reverseMouseWheel = try c.decodeIfPresent(Bool.self, forKey: .reverseMouseWheel) ?? false
        self.smoothScroll = try c.decodeIfPresent(Bool.self, forKey: .smoothScroll) ?? false
        self.scrollMultiplier = try c.decodeIfPresent(Double.self, forKey: .scrollMultiplier) ?? 1.0
        self.middleButtonAction = try c.decodeIfPresent(MouseButtonAction.self, forKey: .middleButtonAction) ?? .defaultAction
        self.backButtonAction = try c.decodeIfPresent(MouseButtonAction.self, forKey: .backButtonAction) ?? .defaultAction
        self.forwardButtonAction = try c.decodeIfPresent(MouseButtonAction.self, forKey: .forwardButtonAction) ?? .defaultAction
        self.excludedAppBundleIDs = try c.decodeIfPresent([String].self, forKey: .excludedAppBundleIDs) ?? []
    }

    public var requiresEventTap: Bool {
        reverseMouseWheel
            || smoothScroll
            || abs(scrollMultiplier - 1.0) > 0.05
            || middleButtonAction != .defaultAction
            || backButtonAction != .defaultAction
            || forwardButtonAction != .defaultAction
    }

    public func isAppExcluded(_ bundleID: String?) -> Bool {
        guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return false
        }
        return excludedAppBundleIDs.contains { $0.lowercased() == raw }
    }
}

public struct NotificationSettings: Codable, Equatable {
    public var lowBatteryEnabled: Bool
    public var lowBatteryThreshold: Int
    public var fullChargeEnabled: Bool

    public static let `default` = NotificationSettings(
        lowBatteryEnabled: true,
        lowBatteryThreshold: 20,
        fullChargeEnabled: true
    )

    public init(lowBatteryEnabled: Bool = true, lowBatteryThreshold: Int = 20, fullChargeEnabled: Bool = true) {
        self.lowBatteryEnabled = lowBatteryEnabled
        self.lowBatteryThreshold = lowBatteryThreshold
        self.fullChargeEnabled = fullChargeEnabled
    }
}

public struct AppPreferences: Codable, Equatable {
    public var eventEnhancement: EventEnhancementSettings
    public var notifications: NotificationSettings
    public var perMouseProfilesEnabled: Bool
    public var profilesByDeviceKey: [String: SystemMouseSettings]
    public var keyboardModifiersByDeviceKey: [String: KeyboardModifierProfile]
    public var comboRoleByDeviceKey: [String: DeviceCategory]
    public var language: AppLanguage
    public var ecoPollingEnabled: Bool

    public static let `default` = AppPreferences(
        eventEnhancement: .default,
        notifications: .default,
        perMouseProfilesEnabled: true,
        profilesByDeviceKey: [:],
        keyboardModifiersByDeviceKey: [:],
        comboRoleByDeviceKey: [:],
        language: .system,
        ecoPollingEnabled: true
    )

    public init(
        eventEnhancement: EventEnhancementSettings = .default,
        notifications: NotificationSettings = .default,
        perMouseProfilesEnabled: Bool = true,
        profilesByDeviceKey: [String: SystemMouseSettings] = [:],
        keyboardModifiersByDeviceKey: [String: KeyboardModifierProfile] = [:],
        comboRoleByDeviceKey: [String: DeviceCategory] = [:],
        language: AppLanguage = .system,
        ecoPollingEnabled: Bool = true
    ) {
        self.eventEnhancement = eventEnhancement
        self.notifications = notifications
        self.perMouseProfilesEnabled = perMouseProfilesEnabled
        self.profilesByDeviceKey = profilesByDeviceKey
        self.keyboardModifiersByDeviceKey = keyboardModifiersByDeviceKey
        self.comboRoleByDeviceKey = comboRoleByDeviceKey
        self.language = language
        self.ecoPollingEnabled = ecoPollingEnabled
    }

    enum CodingKeys: String, CodingKey {
        case eventEnhancement
        case notifications
        case perMouseProfilesEnabled
        case profilesByDeviceKey
        case keyboardModifiersByDeviceKey
        case comboRoleByDeviceKey
        case language
        case ecoPollingEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.eventEnhancement = try c.decodeIfPresent(EventEnhancementSettings.self, forKey: .eventEnhancement) ?? .default
        self.notifications = try c.decodeIfPresent(NotificationSettings.self, forKey: .notifications) ?? .default
        self.perMouseProfilesEnabled = try c.decodeIfPresent(Bool.self, forKey: .perMouseProfilesEnabled) ?? true
        self.profilesByDeviceKey = try c.decodeIfPresent([String: SystemMouseSettings].self, forKey: .profilesByDeviceKey) ?? [:]
        self.keyboardModifiersByDeviceKey = try c.decodeIfPresent([String: KeyboardModifierProfile].self, forKey: .keyboardModifiersByDeviceKey) ?? [:]
        self.comboRoleByDeviceKey = try c.decodeIfPresent([String: DeviceCategory].self, forKey: .comboRoleByDeviceKey) ?? [:]
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        self.ecoPollingEnabled = try c.decodeIfPresent(Bool.self, forKey: .ecoPollingEnabled) ?? true
    }
}

public enum AppPreferencesStore {
    public static var configDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/mac-mouse-center")
    }

    public static var legacyConfigDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/xiaomi-mouse")
    }

    public static var defaultURL: URL {
        configDirectoryURL.appendingPathComponent("preferences.json")
    }

    public static var legacyURL: URL {
        legacyConfigDirectoryURL.appendingPathComponent("preferences.json")
    }

    public static func load(from url: URL? = nil) -> AppPreferences {
        if let customURL = url {
            guard let data = try? Data(contentsOf: customURL),
                  let prefs = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
                return .default
            }
            return prefs
        }
        if FileManager.default.fileExists(atPath: defaultURL.path),
           let data = try? Data(contentsOf: defaultURL),
           let prefs = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            return prefs
        }
        // Smooth migration from legacy ~/.config/xiaomi-mouse/preferences.json
        if FileManager.default.fileExists(atPath: legacyURL.path),
           let data = try? Data(contentsOf: legacyURL),
           let prefs = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            save(prefs, to: defaultURL)
            return prefs
        }
        return .default
    }

    public static func save(_ prefs: AppPreferences, to url: URL = defaultURL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(prefs)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal
        }
    }
}
