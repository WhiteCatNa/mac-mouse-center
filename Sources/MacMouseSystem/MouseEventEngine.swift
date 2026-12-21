import Foundation
import AppKit
import CoreGraphics
import ApplicationServices
import MacMouseCore

/// Real-time macOS CGEventTap engine providing:
/// 1. Independent external mouse wheel reverse (does NOT touch Trackpad / Magic Mouse continuous scroll)
/// 2. 120 Hz Mos-style smooth scroll interpolation + scroll multiplier
/// 3. Global Side Button (Button 4/5) & Middle Button (Button 3) remapping
/// 4. Per-App Bundle ID exclusion list (O(1) cached frontmost app check — zero hot-path overhead)
/// 5. Automatic self-healing across macOS sleep/wake and tap timeout events
///
/// Strictly opt-in: does NOT request Accessibility or install a tap unless at least one feature is enabled.
public final class MouseEventEngine {
    public static let shared = MouseEventEngine()
    private static let syntheticTag: Int64 = 0x4D4D4353 // "MMCS"

    private let lock = NSLock()
    private var settings: EventEnhancementSettings = .default
    private var frontmostBundleID: String?
    private var workspaceObserver: NSObjectProtocol?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var smoothTimer: DispatchSourceTimer?
    private var pendingSmoothY: Double = 0
    private var pendingSmoothX: Double = 0
    public private(set) var isRunning: Bool = false

    private init() {
        refreshFrontmostApp()
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.setFrontmostBundleID(app?.bundleIdentifier)
        }
    }

    public static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public static func promptAccessibilityAccess() -> Bool {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    /// Updates cached frontmost app bundle ID (also callable from unit tests).
    public func setFrontmostBundleID(_ bundleID: String?) {
        lock.lock()
        frontmostBundleID = bundleID
        lock.unlock()
    }

    public func refreshFrontmostApp() {
        setFrontmostBundleID(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    /// Pure decision helper so System integration tests can verify per-app exclusions without CGEventTap permissions.
    public func shouldBypassCurrentApp() -> Bool {
        lock.lock()
        let cur = settings
        let active = frontmostBundleID
        lock.unlock()
        return cur.isAppExcluded(active)
    }

    /// Applies updated settings. Returns true if the engine is in the requested state (false if Accessibility permission is needed).
    @discardableResult
    public func configure(_ newSettings: EventEnhancementSettings) -> Bool {
        lock.lock()
        settings = newSettings
        let needTap = newSettings.requiresEventTap
        lock.unlock()

        if !needTap {
            stop()
            return true
        }
        guard Self.isAccessibilityTrusted() else {
            stop()
            return false
        }
        refreshFrontmostApp()
        if isRunning {
            ensureTapEnabled()
            return true
        }
        return start()
    }

    /// Self-heals the CGEventTap after macOS sleep/wake or screen unlock.
    @discardableResult
    public func recoverAfterWake() -> Bool {
        lock.lock()
        let cur = settings
        lock.unlock()
        guard cur.requiresEventTap, Self.isAccessibilityTrusted() else {
            stop()
            return !cur.requiresEventTap
        }
        refreshFrontmostApp()
        if let tap = eventTap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) {
                isRunning = true
                return true
            }
        }
        return start()
    }

    private func ensureTapEnabled() {
        if let tap = eventTap {
            if !CFMachPortIsValid(tap) {
                _ = start()
            } else if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        }
    }

    @discardableResult
    private func start() -> Bool {
        stop()
        let mask: CGEventMask = (1 << CGEventType.scrollWheel.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
            | (1 << CGEventType.otherMouseUp.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let engine = Unmanaged<MouseEventEngine>.fromOpaque(refcon).takeUnretainedValue()
                return engine.handle(proxy: proxy, type: type, event: event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isRunning = true
        startSmoothScrollTimer()
        return true
    }

    public func stop() {
        smoothTimer?.cancel()
        smoothTimer = nil
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isRunning = false
        lock.lock()
        pendingSmoothY = 0
        pendingSmoothX = 0
        lock.unlock()
    }

    private func startSmoothScrollTimer() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(8)) // ~125 Hz smooth ticks
        timer.setEventHandler { [weak self] in
            self?.tickSmoothScroll()
        }
        timer.resume()
        smoothTimer = timer
    }

    private func tickSmoothScroll() {
        lock.lock()
        let remY = pendingSmoothY
        let remX = pendingSmoothX
        if abs(remY) < 0.35 && abs(remX) < 0.35 {
            pendingSmoothY = 0
            pendingSmoothX = 0
            lock.unlock()
            return
        }
        let stepY = remY * 0.24
        let stepX = remX * 0.24
        pendingSmoothY -= stepY
        pendingSmoothX -= stepX
        lock.unlock()

        let iy = Int32(stepY.rounded())
        let ix = Int32(stepX.rounded())
        if iy == 0 && ix == 0 { return }
        if let ev = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: iy,
            wheel2: ix,
            wheel3: 0
        ) {
            ev.setIntegerValueField(.eventSourceUserData, value: Self.syntheticTag)
            ev.post(tap: .cgSessionEventTap)
        }
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Ignore our own synthetic events
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticTag {
            return Unmanaged.passUnretained(event)
        }

        lock.lock()
        let cur = settings
        let activeApp = frontmostBundleID
        lock.unlock()

        // Respect Per-App Exclusion List (CAD / 3D / Remote Desktop / Games)
        if cur.isAppExcluded(activeApp) {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .scrollWheel:
            // Only intercept discrete external mouse scroll wheels (continuous == 0); leave Trackpad untouched!
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
            guard isContinuous == 0 else {
                return Unmanaged.passUnretained(event)
            }
            let rawY = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let rawX = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
            let dir: Double = cur.reverseMouseWheel ? -1.0 : 1.0
            let mult = min(max(cur.scrollMultiplier, 0.5), 4.0)

            if cur.smoothScroll {
                let pixelsY = Double(rawY) * 28.0 * dir * mult
                let pixelsX = Double(rawX) * 28.0 * dir * mult
                lock.lock()
                pendingSmoothY = min(max(pendingSmoothY + pixelsY, -1600), 1600)
                pendingSmoothX = min(max(pendingSmoothX + pixelsX, -1600), 1600)
                lock.unlock()
                return nil
            } else if cur.reverseMouseWheel || abs(mult - 1.0) > 0.05 {
                let scaledY = Int64((Double(rawY) * dir * mult).rounded())
                let scaledX = Int64((Double(rawX) * dir * mult).rounded())
                let finalY = (scaledY == 0 && rawY != 0) ? (rawY > 0 ? Int64(dir) : Int64(-dir)) : scaledY
                let finalX = (scaledX == 0 && rawX != 0) ? (rawX > 0 ? Int64(dir) : Int64(-dir)) : scaledX
                event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: finalY)
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: finalX)
                let ptY = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
                let ptX = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
                event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64((Double(ptY) * dir * mult).rounded()))
                event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64((Double(ptX) * dir * mult).rounded()))
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseDown, .otherMouseUp:
            let btn = event.getIntegerValueField(.mouseEventButtonNumber)
            let mapped: MouseButtonAction
            switch btn {
            case 2: mapped = cur.middleButtonAction
            case 3: mapped = cur.backButtonAction
            case 4: mapped = cur.forwardButtonAction
            default: mapped = .defaultAction
            }
            guard mapped != .defaultAction else {
                return Unmanaged.passUnretained(event)
            }
            if type == .otherMouseDown {
                dispatchAction(mapped)
            }
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func dispatchAction(_ action: MouseButtonAction) {
        switch action {
        case .defaultAction:
            return
        case .browserBack:
            postKey(keyCode: 33, flags: .maskCommand) // ⌘[
        case .browserForward:
            postKey(keyCode: 30, flags: .maskCommand) // ⌘]
        case .missionControl:
            postKey(keyCode: 126, flags: .maskControl) // ⌃↑
        case .spaceLeft:
            postKey(keyCode: 123, flags: .maskControl) // ⌃←
        case .spaceRight:
            postKey(keyCode: 124, flags: .maskControl) // ⌃→
        case .copy:
            postKey(keyCode: 8, flags: .maskCommand) // ⌘C
        case .paste:
            postKey(keyCode: 9, flags: .maskCommand) // ⌘V
        case .screenshot:
            postKey(keyCode: 21, flags: [.maskCommand, .maskShift]) // ⇧⌘4
        case .showDesktop:
            postKey(keyCode: 99, flags: .maskCommand) // ⌘F3
        }
    }

    private func postKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticTag)
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticTag)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
