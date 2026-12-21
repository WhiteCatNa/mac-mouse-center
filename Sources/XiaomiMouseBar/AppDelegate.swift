import AppKit
import SwiftUI
import XiaomiMouseCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private var store: MouseStore!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        store = MouseStore()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let symConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            button.image = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: "小米鼠标")?
                .withSymbolConfiguration(symConfig)
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = " —"
            button.action = #selector(toggleWindow(_:))
            button.target = self
        }

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 468, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "鼠标控制台"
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

    @objc private func toggleWindow(_ sender: Any?) {
        if window.isVisible && window.isKeyWindow {
            window.orderOut(nil)
        } else {
            showWindow()
        }
    }

    private func showWindow() {
        store.refresh()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func updateStatusItem(with result: ScanResult?) {
        guard let button = statusItem.button else { return }
        let symConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

        guard let first = result?.devices.first(where: { $0.battery?.percent != nil }) ?? result?.devices.first else {
            button.title = ""
            button.image = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "未检测到鼠标")?
                .withSymbolConfiguration(symConfig)
            button.contentTintColor = .secondaryLabelColor
            return
        }

        if let batt = first.battery, let pct = batt.percent {
            let isCharging = (batt.chargeState == .charging || batt.chargeState == .full)
            let symbol = isCharging ? "bolt.fill" : "computermouse.fill"
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "鼠标电量")?
                .withSymbolConfiguration(symConfig)
            button.title = " \(pct)%"
            let lowThreshold = store.preferences.notifications.lowBatteryThreshold
            button.contentTintColor = isCharging
                ? .systemGreen
                : (pct <= lowThreshold ? .systemRed : nil)
        } else {
            button.image = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: first.displayName)?
                .withSymbolConfiguration(symConfig)
            let count = result?.devices.count ?? 0
            button.title = count > 1 ? " \(count)" : ""
            button.contentTintColor = nil
        }
    }
}
