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
        case .defaultAction: return "系统默认（不拦截）"
        case .browserBack: return "后退（⌘[，适配访达/浏览器）"
        case .browserForward: return "前进（⌘]，适配访达/浏览器）"
        case .missionControl: return "调度中心（⌃↑）"
        case .spaceLeft: return "切到左侧桌面（⌃←）"
        case .spaceRight: return "切到右侧桌面（⌃→）"
        case .copy: return "复制（⌘C）"
        case .paste: return "粘贴（⌘V）"
        case .screenshot: return "区域截屏（⇧⌘4）"
        case .showDesktop: return "显示桌面（⌘F3）"
        }
    }

    public var shortLabel: String {
        switch self {
        case .defaultAction: return "系统默认"
        case .browserBack: return "后退 ⌘["
        case .browserForward: return "前进 ⌘]"
        case .missionControl: return "调度中心"
        case .spaceLeft: return "左侧桌面"
        case .spaceRight: return "右侧桌面"
        case .copy: return "复制 ⌘C"
        case .paste: return "粘贴 ⌘V"
        case .screenshot: return "截屏 ⇧⌘4"
        case .showDesktop: return "显示桌面"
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

    public static let `default` = EventEnhancementSettings(
        reverseMouseWheel: false,
        smoothScroll: false,
        scrollMultiplier: 1.0,
        middleButtonAction: .defaultAction,
        backButtonAction: .defaultAction,
        forwardButtonAction: .defaultAction
    )

    public init(
        reverseMouseWheel: Bool = false,
        smoothScroll: Bool = false,
        scrollMultiplier: Double = 1.0,
        middleButtonAction: MouseButtonAction = .defaultAction,
        backButtonAction: MouseButtonAction = .defaultAction,
        forwardButtonAction: MouseButtonAction = .defaultAction
    ) {
        self.reverseMouseWheel = reverseMouseWheel
        self.smoothScroll = smoothScroll
        self.scrollMultiplier = scrollMultiplier
        self.middleButtonAction = middleButtonAction
        self.backButtonAction = backButtonAction
        self.forwardButtonAction = forwardButtonAction
    }

    public var requiresEventTap: Bool {
        reverseMouseWheel
            || smoothScroll
            || abs(scrollMultiplier - 1.0) > 0.05
            || middleButtonAction != .defaultAction
            || backButtonAction != .defaultAction
            || forwardButtonAction != .defaultAction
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

    public static let `default` = AppPreferences(
        eventEnhancement: .default,
        notifications: .default,
        perMouseProfilesEnabled: true,
        profilesByDeviceKey: [:],
        keyboardModifiersByDeviceKey: [:]
    )

    public init(
        eventEnhancement: EventEnhancementSettings = .default,
        notifications: NotificationSettings = .default,
        perMouseProfilesEnabled: Bool = true,
        profilesByDeviceKey: [String: SystemMouseSettings] = [:],
        keyboardModifiersByDeviceKey: [String: KeyboardModifierProfile] = [:]
    ) {
        self.eventEnhancement = eventEnhancement
        self.notifications = notifications
        self.perMouseProfilesEnabled = perMouseProfilesEnabled
        self.profilesByDeviceKey = profilesByDeviceKey
        self.keyboardModifiersByDeviceKey = keyboardModifiersByDeviceKey
    }

    enum CodingKeys: String, CodingKey {
        case eventEnhancement
        case notifications
        case perMouseProfilesEnabled
        case profilesByDeviceKey
        case keyboardModifiersByDeviceKey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.eventEnhancement = try c.decodeIfPresent(EventEnhancementSettings.self, forKey: .eventEnhancement) ?? .default
        self.notifications = try c.decodeIfPresent(NotificationSettings.self, forKey: .notifications) ?? .default
        self.perMouseProfilesEnabled = try c.decodeIfPresent(Bool.self, forKey: .perMouseProfilesEnabled) ?? true
        self.profilesByDeviceKey = try c.decodeIfPresent([String: SystemMouseSettings].self, forKey: .profilesByDeviceKey) ?? [:]
        self.keyboardModifiersByDeviceKey = try c.decodeIfPresent([String: KeyboardModifierProfile].self, forKey: .keyboardModifiersByDeviceKey) ?? [:]
    }
}

public enum AppPreferencesStore {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/xiaomi-mouse/preferences.json")
    }

    public static func load(from url: URL = defaultURL) -> AppPreferences {
        guard let data = try? Data(contentsOf: url),
              let prefs = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return .default
        }
        return prefs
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
