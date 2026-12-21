import Foundation
import XiaomiMouseCore

/// Live macOS keyboard preferences & kernel-level per-keyboard modifier remapping (`hidutil UserKeyMapping`).
/// Works for ALL external USB / 2.4G / Bluetooth keyboards with ZERO Accessibility permissions required.
public enum SystemKeyboardPrefs {

    public static func readSystem() -> SystemKeyboardSettings {
        var repeatRate = SystemKeyboardSettings.macOSDefaults.keyRepeat
        if let v = CFPreferencesCopyAppValue("KeyRepeat" as CFString, kCFPreferencesAnyApplication) as? NSNumber {
            repeatRate = min(max(v.intValue, 1), 12)
        }

        var initialDelay = SystemKeyboardSettings.macOSDefaults.initialKeyRepeat
        if let v = CFPreferencesCopyAppValue("InitialKeyRepeat" as CFString, kCFPreferencesAnyApplication) as? NSNumber {
            initialDelay = min(max(v.intValue, 10), 68)
        }

        var pressAndHoldRepeat = false
        if let v = CFPreferencesCopyAppValue("ApplePressAndHoldEnabled" as CFString, kCFPreferencesAnyApplication) as? Bool {
            pressAndHoldRepeat = !v
        }

        var fnStandard = false
        if let v = CFPreferencesCopyAppValue("com.apple.keyboard.fnState" as CFString, kCFPreferencesAnyApplication) as? Bool {
            fnStandard = v
        }

        return SystemKeyboardSettings(
            keyRepeat: repeatRate,
            initialKeyRepeat: initialDelay,
            pressAndHoldRepeat: pressAndHoldRepeat,
            fnStandardFunctionKeys: fnStandard
        )
    }

    @discardableResult
    public static func setKeyRepeat(_ value: Int) -> SystemKeyboardSettings {
        let clamped = min(max(value, 1), 12)
        CFPreferencesSetAppValue("KeyRepeat" as CFString, NSNumber(value: clamped), kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return readSystem()
    }

    @discardableResult
    public static func setInitialKeyRepeat(_ value: Int) -> SystemKeyboardSettings {
        let clamped = min(max(value, 10), 68)
        CFPreferencesSetAppValue("InitialKeyRepeat" as CFString, NSNumber(value: clamped), kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return readSystem()
    }

    @discardableResult
    public static func setPressAndHoldRepeat(_ enabled: Bool) -> SystemKeyboardSettings {
        CFPreferencesSetAppValue("ApplePressAndHoldEnabled" as CFString, enabled ? kCFBooleanFalse : kCFBooleanTrue, kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return readSystem()
    }

    @discardableResult
    public static func setFnStandardFunctionKeys(_ enabled: Bool) -> SystemKeyboardSettings {
        CFPreferencesSetAppValue("com.apple.keyboard.fnState" as CFString, enabled ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.apple.keyboard.fnstatedidchange"),
            object: nil,
            userInfo: ["state": enabled],
            deliverImmediately: true
        )
        return readSystem()
    }

    @discardableResult
    public static func resetSystemDefaults() -> SystemKeyboardSettings {
        let d = SystemKeyboardSettings.macOSDefaults
        _ = setKeyRepeat(d.keyRepeat)
        _ = setInitialKeyRepeat(d.initialKeyRepeat)
        _ = setPressAndHoldRepeat(d.pressAndHoldRepeat)
        return setFnStandardFunctionKeys(d.fnStandardFunctionKeys)
    }

    /// Applies `UserKeyMapping` via macOS `/usr/bin/hidutil`.
    /// When `vid` & `pid` are non-zero, scopes ONLY to that external keyboard (leaving MacBook's built-in keyboard untouched).
    @discardableResult
    public static func applyModifierProfile(
        _ profile: KeyboardModifierProfile,
        vid: Int? = nil,
        pid: Int? = nil
    ) -> Bool {
        let mappings = profile.buildHidutilMappings()
        let payloadObj: [String: Any] = ["UserKeyMapping": mappings]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadObj),
              let payloadJSON = String(data: payloadData, encoding: .utf8) else {
            return false
        }

        var args = ["property"]
        if let vid, let pid, !(vid == 0 && pid == 0) {
            args.append("--matching")
            args.append("{\"VendorID\":\(vid),\"ProductID\":\(pid)}")
        }
        args.append("--set")
        args.append(payloadJSON)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}
