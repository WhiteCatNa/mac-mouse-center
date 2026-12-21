import Foundation
import UserNotifications
import MacMouseCore

/// Native macOS notification helper for low-battery and full-charge alerts.
/// Safely no-ops if running outside a signed `.app` bundle and deduplicates alerts per charge cycle.
final class BatteryNotificationManager {
    static let shared = BatteryNotificationManager()

    private var didRequestAuth = false
    private var alertedLowKeys: Set<String> = []
    private var alertedFullKeys: Set<String> = []

    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private init() {}

    func requestAuthorizationIfNeeded() {
        guard isBundledApp, !didRequestAuth else { return }
        didRequestAuth = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func evaluate(devices: [DeviceReport], settings: NotificationSettings) {
        guard isBundledApp else { return }
        guard settings.lowBatteryEnabled || settings.fullChargeEnabled else { return }

        for dev in devices {
            guard let batt = dev.battery, let pct = batt.percent else { continue }
            let key = BatteryHistoryStore.deviceKey(vid: dev.vid, pid: dev.pid, fallbackID: dev.serialNumber ?? dev.displayName)
            let isCharging = (batt.chargeState == .charging || batt.chargeState == .full)

            // Low battery alert (only while discharging)
            if settings.lowBatteryEnabled {
                if !isCharging && pct <= settings.lowBatteryThreshold {
                    if !alertedLowKeys.contains(key) {
                        alertedLowKeys.insert(key)
                        post(
                            id: "low-\(key)",
                            title: L10n.t("\(dev.displayName) 电量低（\(pct)%）", "\(dev.displayName) Low Battery (\(pct)%)"),
                            body: L10n.t("请及时连接充电线，避免无线断开。", "Connect a charging cable soon to prevent disconnect.")
                        )
                    }
                } else if pct >= settings.lowBatteryThreshold + 5 || isCharging {
                    alertedLowKeys.remove(key)
                }
            }

            // Full charge alert (only while charging/full)
            if settings.fullChargeEnabled {
                if isCharging && (pct >= 100 || batt.chargeState == .full) {
                    if !alertedFullKeys.contains(key) {
                        alertedFullKeys.insert(key)
                        post(
                            id: "full-\(key)",
                            title: L10n.t("\(dev.displayName) 已充满（\(pct)%）", "\(dev.displayName) Fully Charged (\(pct)%)"),
                            body: L10n.t("电池已充满，可以拔掉 USB-C 充电线。", "Battery is full. You can unplug the USB-C cable.")
                        )
                    }
                } else if pct <= 95 {
                    alertedFullKeys.remove(key)
                }
            }
        }
    }

    private func post(id: String, title: String, body: String) {
        requestAuthorizationIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req) { _ in }
    }
}
