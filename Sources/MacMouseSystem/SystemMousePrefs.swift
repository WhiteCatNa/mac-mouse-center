import Foundation
import IOKit
import IOKit.hidsystem
import Darwin
import MacMouseCore

/// Live macOS system-level mouse preferences backed by IOKit HIDSystem + global CFPreferences.
/// Works instantaneously for ALL connected mice (USB wired, 2.4G, Bluetooth, Apple Magic Mouse).
/// Resolves legacy IOKit HIDParam symbols cleanly via `dlsym` to keep the build 100% warning-free on macOS 13–26+.
public enum SystemMousePrefs {
    private typealias GetAccelFn = @convention(c) (io_connect_t, CFString, UnsafeMutablePointer<Double>) -> kern_return_t
    private typealias SetAccelFn = @convention(c) (io_connect_t, CFString, Double) -> kern_return_t
    private typealias GetParamFn = @convention(c) (io_connect_t, CFString, IOByteCount, UnsafeMutableRawPointer, UnsafeMutablePointer<IOByteCount>) -> kern_return_t
    private typealias SetParamFn = @convention(c) (io_connect_t, CFString, UnsafeMutableRawPointer, IOByteCount) -> kern_return_t
    private typealias GetBtnModeFn = @convention(c) (io_connect_t, UnsafeMutablePointer<Int32>) -> kern_return_t
    private typealias SetBtnModeFn = @convention(c) (io_connect_t, Int32) -> kern_return_t

    private static let ioKitHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/Frameworks/IOKit.framework/IOKit",
        RTLD_LAZY | RTLD_LOCAL
    )

    private static func resolve<T>(_ name: String, as type: T.Type) -> T? {
        guard let h = ioKitHandle, let sym = dlsym(h, name) else { return nil }
        return unsafeBitCast(sym, to: type)
    }

    private static let fnGetAccel: GetAccelFn? = resolve("IOHIDGetAccelerationWithKey", as: GetAccelFn.self)
    private static let fnSetAccel: SetAccelFn? = resolve("IOHIDSetAccelerationWithKey", as: SetAccelFn.self)
    private static let fnGetParam: GetParamFn? = resolve("IOHIDGetParameter", as: GetParamFn.self)
    private static let fnSetParam: SetParamFn? = resolve("IOHIDSetParameter", as: SetParamFn.self)
    private static let fnGetBtnMode: GetBtnModeFn? = resolve("IOHIDGetMouseButtonMode", as: GetBtnModeFn.self)
    private static let fnSetBtnMode: SetBtnModeFn? = resolve("IOHIDSetMouseButtonMode", as: SetBtnModeFn.self)

    private static func withHidConnect<T>(_ body: (io_connect_t) -> T) -> T? {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard svc != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(svc) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(svc, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return nil
        }
        defer { IOServiceClose(connect) }
        return body(connect)
    }

    public static func read() -> SystemMouseSettings {
        var speed = SystemMouseSettings.macOSDefaults.trackingSpeed
        var disableAccel = false
        var scroll = SystemMouseSettings.macOSDefaults.scrollSpeed
        var doubleClick = SystemMouseSettings.macOSDefaults.doubleClickInterval
        var swapButtons = false

        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]
        if let savedSpeed = (global["com.apple.mouse.scaling"] as? NSNumber)?.doubleValue {
            if savedSpeed < 0 {
                disableAccel = true
            } else {
                speed = min(max(savedSpeed, 0.0), 3.0)
            }
        }
        if let savedLinear = (global["com.apple.mouse.linear"] as? NSNumber)?.boolValue, savedLinear {
            disableAccel = true
        }
        if let savedScroll = (global["com.apple.scrollwheel.scaling"] as? NSNumber)?.doubleValue {
            scroll = min(max(savedScroll, 0.0), 1.0)
        }
        if let savedClick = (global["com.apple.mouse.doubleClickThreshold"] as? NSNumber)?.doubleValue {
            doubleClick = min(max(savedClick, 0.2), 1.0)
        }
        if let savedSwap = (global["com.apple.mouse.swapLeftRightButton"] as? NSNumber)?.boolValue {
            swapButtons = savedSwap
        }

        _ = withHidConnect { connect in
            var liveAccel: Double = 0
            if let getAccel = fnGetAccel,
               getAccel(connect, kIOHIDMouseAccelerationTypeKey as CFString, &liveAccel) == KERN_SUCCESS {
                if liveAccel < 0 {
                    disableAccel = true
                } else {
                    speed = min(max(liveAccel, 0.0), 3.0)
                }
            }
            var liveScroll: Double = 0
            if let getAccel = fnGetAccel,
               getAccel(connect, kIOHIDMouseScrollAccelerationKey as CFString, &liveScroll) == KERN_SUCCESS,
               liveScroll >= 0 {
                scroll = min(max(liveScroll, 0.0), 1.0)
            }
            var clickNs: UInt64 = 0
            var nsSize: IOByteCount = IOByteCount(MemoryLayout<UInt64>.size)
            if let getParam = fnGetParam,
               getParam(connect, kIOHIDClickTimeKey as CFString, nsSize, &clickNs, &nsSize) == KERN_SUCCESS,
               clickNs > 0 {
                let sec = Double(clickNs) / 1_000_000_000.0
                if sec >= 0.1 && sec <= 2.0 {
                    doubleClick = min(max(sec, 0.2), 1.0)
                }
            }
            var mode: Int32 = 0
            if let getBtn = fnGetBtnMode,
               getBtn(connect, &mode) == KERN_SUCCESS {
                swapButtons = (mode == Int32(NX_LeftButton.rawValue))
            }
        }

        return SystemMouseSettings(
            trackingSpeed: speed,
            disableAcceleration: disableAccel,
            scrollSpeed: scroll,
            doubleClickInterval: doubleClick,
            swapLeftRightButtons: swapButtons
        )
    }

    @discardableResult
    public static func setTrackingSpeed(_ speed: Double) -> SystemMouseSettings {
        let clamped = min(max(speed, 0.0), 3.0)
        _ = withHidConnect { connect in
            fnSetAccel?(connect, kIOHIDMouseAccelerationTypeKey as CFString, clamped)
        }
        CFPreferencesSetAppValue("com.apple.mouse.scaling" as CFString, NSNumber(value: clamped), kCFPreferencesAnyApplication)
        CFPreferencesSetAppValue("com.apple.mouse.linear" as CFString, kCFBooleanFalse, kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return read()
    }

    @discardableResult
    public static func setDisableAcceleration(_ disabled: Bool, fallbackSpeed: Double) -> SystemMouseSettings {
        let clampedFallback = min(max(fallbackSpeed, 0.0), 3.0)
        let targetAccel = disabled ? -1.0 : clampedFallback
        _ = withHidConnect { connect in
            fnSetAccel?(connect, kIOHIDMouseAccelerationTypeKey as CFString, targetAccel)
        }
        CFPreferencesSetAppValue("com.apple.mouse.linear" as CFString, disabled ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesAnyApplication)
        CFPreferencesSetAppValue("com.apple.mouse.scaling" as CFString, NSNumber(value: disabled ? -1.0 : clampedFallback), kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return read()
    }

    @discardableResult
    public static func setScrollSpeed(_ speed: Double) -> SystemMouseSettings {
        let clamped = min(max(speed, 0.0), 1.0)
        _ = withHidConnect { connect in
            fnSetAccel?(connect, kIOHIDMouseScrollAccelerationKey as CFString, clamped)
        }
        CFPreferencesSetAppValue("com.apple.scrollwheel.scaling" as CFString, NSNumber(value: clamped), kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return read()
    }

    @discardableResult
    public static func setDoubleClickInterval(_ seconds: Double) -> SystemMouseSettings {
        let clamped = min(max(seconds, 0.2), 1.0)
        var ns = UInt64((clamped * 1_000_000_000.0).rounded())
        _ = withHidConnect { connect in
            fnSetParam?(connect, kIOHIDClickTimeKey as CFString, &ns, IOByteCount(MemoryLayout<UInt64>.size))
        }
        CFPreferencesSetAppValue("com.apple.mouse.doubleClickThreshold" as CFString, NSNumber(value: clamped), kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return read()
    }

    @discardableResult
    public static func setSwapLeftRightButtons(_ swapped: Bool) -> SystemMouseSettings {
        let mode = Int32(swapped ? NX_LeftButton.rawValue : NX_RightButton.rawValue)
        _ = withHidConnect { connect in
            fnSetBtnMode?(connect, mode)
        }
        CFPreferencesSetAppValue("com.apple.mouse.swapLeftRightButton" as CFString, swapped ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesAnyApplication)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return read()
    }

    @discardableResult
    public static func resetToMacOSDefaults() -> SystemMouseSettings {
        let def = SystemMouseSettings.macOSDefaults
        _ = setDisableAcceleration(false, fallbackSpeed: def.trackingSpeed)
        _ = setScrollSpeed(def.scrollSpeed)
        _ = setDoubleClickInterval(def.doubleClickInterval)
        _ = setSwapLeftRightButtons(def.swapLeftRightButtons)
        return read()
    }
}
