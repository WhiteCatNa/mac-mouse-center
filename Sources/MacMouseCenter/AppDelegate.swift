import AppKit
import SwiftUI
import MacMouseCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private var store: MouseStore!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        store = MouseStore()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let symConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            button.image = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: "Mac Mouse & Keyboard Center")?
                .withSymbolConfiguration(symConfig)
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = " —"
            button.action = #selector(handleStatusBarClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = L10n.t("左键打开外设控制台 · 右键快捷控制菜单", "Left-click: Open Control Center · Right-click: Quick Menu")
        }

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 468, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.delegate = self
        window.title = L10n.t("外设控制台", "Mac Mouse & Keyboard Center")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 448, height: 540)
        window.maxSize = NSSize(width: 580, height: 900)

        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 468, height: 680))
        effectView.autoresizingMask = [.width, .height]
        effectView.material = .underWindowBackground
        effectView.blendingMode = .behindWindow
        effectView.state = .followsWindowActiveState

        let hostingView = NSHostingView(rootView: ContentView(store: store))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: effectView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
        ])

        window.contentView = effectView
        window.setContentSize(NSSize(width: 468, height: 680))
        window.center()

        store.onStatusBarUpdate = { [weak self] result in
            self?.updateStatusItem(with: result)
        }

        showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Window Visibility Hooks (Adaptive Eco Polling)

    func windowWillClose(_ notification: Notification) {
        store.setWindowVisible(false)
    }

    func windowDidMiniaturize(_ notification: Notification) {
        store.setWindowVisible(false)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        store.setWindowVisible(true)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        store.setWindowVisible(true)
    }

    // MARK: - Status Bar Left/Right Click & Quick Control Menu

    @objc private func handleStatusBarClick(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isRightClick = (event?.type == .rightMouseUp)
            || (event?.modifierFlags.contains(.control) == true)
            || (event?.modifierFlags.contains(.option) == true)
        if isRightClick {
            showQuickMenu()
        } else {
            toggleWindow(sender)
        }
    }

    @objc private func toggleWindow(_ sender: Any?) {
        if window.isVisible && window.isKeyWindow {
            window.orderOut(nil)
            store.setWindowVisible(false)
        } else {
            showWindow()
        }
    }

    @objc private func openWindowFromMenu(_ sender: Any?) {
        showWindow()
    }

    private func showWindow() {
        window.title = L10n.t("外设控制台", "Mac Mouse & Keyboard Center")
        store.setWindowVisible(true)
        store.refresh()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showQuickMenu() {
        let menu = NSMenu()
        let devices = store.scanResult?.devices ?? []

        let header = NSMenuItem(
            title: L10n.t("外设控制台 · 快捷控制", "Peripheral Control · Quick Menu"),
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        // Connected devices overview (click to select & open)
        if devices.isEmpty {
            let empty = NSMenuItem(title: L10n.t("未检测到外接外设", "No External Devices Detected"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for (idx, dev) in devices.enumerated() {
                let role = store.effectiveCategory(for: dev)
                let iconTag = role == .keyboard ? "⌨" : "🖱"
                let battStr: String
                if let b = dev.battery, let p = b.percent {
                    let chg = (b.chargeState == .charging || b.chargeState == .full) ? " ⚡" : ""
                    battStr = " · \(p)%\(chg)"
                } else {
                    battStr = " · \(dev.connection.rawValue)"
                }
                let item = NSMenuItem(
                    title: "\(iconTag) \(dev.displayName)\(battStr)",
                    action: #selector(selectDeviceFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.tag = idx
                if let active = store.activeDevice, MouseStore.deviceID(for: active) == MouseStore.deviceID(for: dev) {
                    item.state = .on
                }
                menu.addItem(item)
            }
        }

        // Active mouse quick hardware submenus (DPI Stage & Polling Rate)
        if let active = store.activeDevice,
           store.effectiveCategory(for: active) == .mouse,
           active.supportsSettingsEdit,
           let settings = store.currentSettings {
            menu.addItem(.separator())

            if settings.capabilities.supportsStageSwitch, !settings.dpiStages.isEmpty {
                let curDpiText = settings.activeDpiX.map(String.init) ?? "—"
                let dpiMenuItem = NSMenuItem(
                    title: L10n.t("切换 DPI 档位（当前 \(curDpiText)）", "Switch DPI Stage (\(curDpiText))"),
                    action: nil,
                    keyEquivalent: ""
                )
                let sub = NSMenu()
                for st in settings.dpiStages {
                    let stItem = NSMenuItem(
                        title: L10n.t("第 \(st.stage) 档 · \(st.dpiX) DPI", "Stage \(st.stage) · \(st.dpiX) DPI"),
                        action: #selector(quickSelectDpiStage(_:)),
                        keyEquivalent: ""
                    )
                    stItem.target = self
                    stItem.tag = st.stage
                    stItem.state = (st.stage == settings.activeDpiStage) ? .on : .off
                    sub.addItem(stItem)
                }
                dpiMenuItem.submenu = sub
                menu.addItem(dpiMenuItem)
            }

            if settings.capabilities.supportsPollingRate, !settings.capabilities.supportedPollingRatesHz.isEmpty {
                let curRateText = settings.pollingRateHz.map { "\($0) Hz" } ?? "—"
                let rateMenuItem = NSMenuItem(
                    title: L10n.t("回报率（当前 \(curRateText)）", "Polling Rate (\(curRateText))"),
                    action: nil,
                    keyEquivalent: ""
                )
                let sub = NSMenu()
                for hz in settings.capabilities.supportedPollingRatesHz {
                    let hzItem = NSMenuItem(
                        title: "\(hz) Hz",
                        action: #selector(quickSelectPollingRate(_:)),
                        keyEquivalent: ""
                    )
                    hzItem.target = self
                    hzItem.tag = hz
                    hzItem.state = (hz == settings.pollingRateHz) ? .on : .off
                    sub.addItem(hzItem)
                }
                rateMenuItem.submenu = sub
                menu.addItem(rateMenuItem)
            }
        }

        menu.addItem(.separator())

        // Quick mouse wheel toggles
        let enh = store.preferences.eventEnhancement
        let revItem = NSMenuItem(
            title: L10n.t("独立反转外接鼠标滚轮", "Reverse External Mouse Wheel"),
            action: #selector(quickToggleReverseWheel(_:)),
            keyEquivalent: ""
        )
        revItem.target = self
        revItem.state = enh.reverseMouseWheel ? .on : .off
        menu.addItem(revItem)

        let smoothItem = NSMenuItem(
            title: L10n.t("120Hz 平滑滚动", "120Hz Smooth Scroll"),
            action: #selector(quickToggleSmoothScroll(_:)),
            keyEquivalent: ""
        )
        smoothItem.target = self
        smoothItem.state = enh.smoothScroll ? .on : .off
        menu.addItem(smoothItem)

        // Quick keyboard Windows Alt<->Win toggle if any keyboard is connected
        if let kb = devices.first(where: { store.effectiveCategory(for: $0) == .keyboard }) {
            let mod = store.keyboardModifierProfile(for: kb)
            let kbItem = NSMenuItem(
                title: L10n.t("键盘 Windows 布局 (\(kb.displayName))", "Keyboard Win Layout (\(kb.displayName))"),
                action: #selector(quickToggleKeyboardWinLayout(_:)),
                keyEquivalent: ""
            )
            kbItem.target = self
            kbItem.state = mod.swapOptionAndCommand ? .on : .off
            menu.addItem(kbItem)
        }

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: L10n.t("立即刷新硬件状态", "Refresh Now"), action: #selector(quickRefresh(_:)), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let openItem = NSMenuItem(title: L10n.t("打开主窗口", "Open Control Center"), action: #selector(openWindowFromMenu(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.t("退出外设控制台", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectDeviceFromMenu(_ sender: NSMenuItem) {
        let devices = store.scanResult?.devices ?? []
        guard sender.tag >= 0 && sender.tag < devices.count else { return }
        store.selectDevice(devices[sender.tag])
        showWindow()
    }

    @objc private func quickSelectDpiStage(_ sender: NSMenuItem) {
        store.applyActiveDpiStage(sender.tag)
    }

    @objc private func quickSelectPollingRate(_ sender: NSMenuItem) {
        store.applyPollingRate(sender.tag)
    }

    @objc private func quickToggleReverseWheel(_ sender: NSMenuItem) {
        let next = !store.preferences.eventEnhancement.reverseMouseWheel
        store.updateEventEnhancement(
            { $0.reverseMouseWheel = next },
            feedback: next
                ? L10n.t("已开启鼠标滚轮独立反向", "Mouse wheel reverse enabled")
                : L10n.t("已关闭鼠标滚轮独立反向", "Mouse wheel reverse disabled")
        )
    }

    @objc private func quickToggleSmoothScroll(_ sender: NSMenuItem) {
        let next = !store.preferences.eventEnhancement.smoothScroll
        store.updateEventEnhancement(
            { $0.smoothScroll = next },
            feedback: next
                ? L10n.t("已开启 120Hz 平滑滚动", "120Hz smooth scroll enabled")
                : L10n.t("已关闭平滑滚动", "Smooth scroll disabled")
        )
    }

    @objc private func quickToggleKeyboardWinLayout(_ sender: NSMenuItem) {
        guard let kb = store.scanResult?.devices.first(where: { store.effectiveCategory(for: $0) == .keyboard }) else { return }
        var mod = store.keyboardModifierProfile(for: kb)
        mod.swapOptionAndCommand.toggle()
        store.applyKeyboardModifiers(mod, for: kb)
    }

    @objc private func quickRefresh(_ sender: NSMenuItem) {
        store.refresh(alsoReloadSettings: true)
    }

    private func updateStatusItem(with result: ScanResult?) {
        guard let button = statusItem.button else { return }
        let symConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.toolTip = L10n.t("左键打开外设控制台 · 右键快捷控制菜单", "Left-click: Open Control Center · Right-click: Quick Menu")

        guard let first = result?.devices.first(where: { $0.battery?.percent != nil }) ?? result?.devices.first else {
            button.title = ""
            button.image = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "No Device")?
                .withSymbolConfiguration(symConfig)
            button.contentTintColor = .secondaryLabelColor
            return
        }

        if let batt = first.battery, let pct = batt.percent {
            let isCharging = (batt.chargeState == .charging || batt.chargeState == .full)
            let isKb = store.effectiveCategory(for: first) == .keyboard
            let symbol = isCharging ? "bolt.fill" : (isKb ? "keyboard.fill" : "computermouse.fill")
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: first.displayName)?
                .withSymbolConfiguration(symConfig)
            button.title = " \(pct)%"
            let lowThreshold = store.preferences.notifications.lowBatteryThreshold
            button.contentTintColor = isCharging
                ? .systemGreen
                : (pct <= lowThreshold ? .systemRed : nil)
        } else {
            let isKb = store.effectiveCategory(for: first) == .keyboard
            button.image = NSImage(systemSymbolName: isKb ? "keyboard.fill" : "computermouse.fill", accessibilityDescription: first.displayName)?
                .withSymbolConfiguration(symConfig)
            let count = result?.devices.count ?? 0
            button.title = count > 1 ? " \(count)" : ""
            button.contentTintColor = nil
        }
    }
}
