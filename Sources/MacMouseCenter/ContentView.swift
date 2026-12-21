import SwiftUI
import AppKit
import MacMouseCore

enum MainTab: String, CaseIterable {
    case hardware
    case feel
    case preferences

    var label: String {
        switch self {
        case .hardware: return L10n.t("设备与硬件", "Devices")
        case .feel: return L10n.t("手感与映射", "Feel & Map")
        case .preferences: return L10n.t("硬件与偏好", "Preferences")
        }
    }
}

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: MouseStore
    @State private var activeTab: MainTab = .hardware

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                unifiedTitleBar
                AppleInsetDivider()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        switch activeTab {
                        case .hardware:
                            overviewTabContent
                        case .feel:
                            feelTabContent
                        case .preferences:
                            diagnosticsTabContent
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 54)
                }
            }

            floatingStatusCapsule
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: store.statusToast)
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: store.isApplyingSetting)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .top)
        .id(store.languageRevision)
        .sheet(isPresented: $store.showModelsSheet) {
            SupportedModelsView(onClose: { store.showModelsSheet = false })
        }
    }

    // MARK: - Unified macOS Transparent Titlebar

    private var unifiedTitleBar: some View {
        ZStack {
            Picker("", selection: $activeTab) {
                ForEach(MainTab.allCases, id: \.self) { tab in
                    Text(tab.label).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 282)
            .controlSize(.regular)

            HStack {
                Spacer()
                Button(action: { store.refresh(alsoReloadSettings: true) }) {
                    ZStack {
                        Circle()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                            .frame(width: 26, height: 26)
                        if store.isScanning || store.isLoadingSettings {
                            ProgressView()
                                .scaleEffect(0.55)
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.primary.opacity(0.8))
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("立即刷新电量与硬件参数")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 9)
        .frame(height: 44)
    }

    // MARK: - Tab 1: Overview & Interactive Settings

    @ViewBuilder
    private var overviewTabContent: some View {
        if let devices = store.scanResult?.devices, !devices.isEmpty {
            if devices.count > 1 {
                deviceSwitcherBar(devices)
            }

            if let device = store.activeDevice {
                if device.isComboReceiver {
                    comboRoleSwitcherCard(device)
                }
                heroDeviceCard(device)

                if let pct = device.battery?.percent {
                    BatteryTrendCard(
                        samples: store.activeDeviceBatteryHistory,
                        estimate: store.activeDeviceRuntimeEstimate,
                        currentPercent: pct
                    )
                }

                if store.effectiveCategory(for: device) == .keyboard {
                    KeyboardOverviewCard(device: device, store: store) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            activeTab = .feel
                        }
                    }
                } else if device.supportsSettingsEdit {
                    DeviceSettingsPanel(device: device, store: store)
                } else {
                    nonConfigurableNoteCard(device)
                }
            }
        } else {
            appleEmptyStateCard
        }
    }

    @ViewBuilder
    private var feelTabContent: some View {
        if let devices = store.scanResult?.devices, devices.count > 1 {
            deviceSwitcherBar(devices)
        }
        if let device = store.activeDevice {
            if device.isComboReceiver {
                comboRoleSwitcherCard(device)
            }
            if store.effectiveCategory(for: device) == .keyboard {
                KeyboardFeelAndMappingTabView(device: device, store: store)
            } else {
                FeelAndMappingTabView(store: store)
            }
        } else {
            FeelAndMappingTabView(store: store)
        }
    }

    private func comboRoleSwitcherCard(_ device: DeviceReport) -> some View {
        let currentRole = store.effectiveCategory(for: device)
        return AppleGroupedCard(padding: 10) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.2.swap")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.t("复合 2.4G 键鼠接收器", "Combo 2.4G Receiver"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(L10n.t("同时包含键盘与鼠标接口，可随时切换控制面板", "Exposes both Keyboard & Mouse interfaces"))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                HStack(spacing: 3) {
                    ForEach([DeviceCategory.keyboard, DeviceCategory.mouse], id: \.self) { role in
                        let isSel = (currentRole == role)
                        Button(action: { store.setComboRole(role, for: device) }) {
                            Label(
                                role == .keyboard ? L10n.t("键盘", "Keyboard") : L10n.t("鼠标", "Mouse"),
                                systemImage: role == .keyboard ? "keyboard" : "computermouse"
                            )
                            .font(.system(size: 10.5, weight: isSel ? .semibold : .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(isSel ? Color.accentColor : Color.clear)
                            )
                            .foregroundColor(isSel ? .white : .primary.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                )
            }
        }
    }

    private func deviceSwitcherBar(_ devices: [DeviceReport]) -> some View {
        let cols = [
            GridItem(.flexible(minimum: 140), spacing: 6),
            GridItem(.flexible(minimum: 140), spacing: 6)
        ]
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                AppleSectionTitle(text: L10n.t("已连接外设（共 \(String(devices.count)) 台）", "Connected Peripherals (\(String(devices.count)))"))
                Spacer()
            }
            LazyVGrid(columns: cols, spacing: 6) {
                ForEach(Array(devices.enumerated()), id: \.offset) { _, dev in
                    let id = MouseStore.deviceID(for: dev)
                    let selected = store.activeDevice.map(MouseStore.deviceID(for:)) == id
                    let effectiveRole = store.effectiveCategory(for: dev)
                    let badgeText: String = {
                        if let pct = dev.battery?.percent { return "\(pct)%" }
                        if effectiveRole == .keyboard { return dev.connection.rawValue }
                        if dev.connection == .usbWired { return L10n.t("有线", "Wired") }
                        if let hz = dev.currentPollingRateHz ?? dev.interfaces.compactMap(\.pollingRateHz).max() {
                            return "\(String(hz))Hz"
                        }
                        return dev.connection.rawValue
                    }()
                    Button(action: { store.selectDevice(dev) }) {
                        HStack(spacing: 5) {
                            Image(systemName: effectiveRole == .keyboard ? "keyboard.fill" : "computermouse.fill")
                                .font(.system(size: 10.5))
                            Text(dev.displayName)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 2)
                            Text(badgeText)
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                                )
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected
                                      ? Color.accentColor
                                      : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.74)))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(selected ? Color.clear : Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                        .foregroundColor(selected ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func heroDeviceCard(_ device: DeviceReport) -> some View {
        let batt = device.battery
        let isCharging = (batt?.chargeState == .charging || batt?.chargeState == .full)
        let pct = batt?.percent
        let liveHz = (device.supportsSettingsEdit ? store.currentSettings?.pollingRateHz : nil)
            ?? device.currentPollingRateHz
            ?? device.interfaces.compactMap(\.pollingRateHz).max()
        let liveDpiX = (device.supportsSettingsEdit ? store.currentSettings?.activeDpiX : nil) ?? device.activeDpiX
        let liveDpiY = (device.supportsSettingsEdit ? store.currentSettings?.activeDpiY : nil) ?? device.activeDpiY

        return AppleGroupedCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    AppleBatteryRing(
                        percent: pct,
                        isCharging: isCharging,
                        isWired: device.connection == .usbWired,
                        symbol: store.effectiveCategory(for: device) == .keyboard ? "keyboard.fill" : "computermouse.fill",
                        diameter: 78
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(device.displayName)
                                    .font(.system(size: 16.5, weight: .semibold))
                                    .lineLimit(1)
                                Text(device.brandName)
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if let pct {
                                Text("\(pct)%")
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(
                                        isCharging
                                            ? Color(red: 0.16, green: 0.72, blue: 0.32)
                                            : (pct <= 20 ? Color(red: 1.00, green: 0.23, blue: 0.19) : .primary)
                                    )
                            } else if let hz = liveHz {
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text("\(String(hz))")
                                        .font(.system(size: 22, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(.primary)
                                    Text("Hz")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            AppleStatusPill(
                                icon: device.connection == .usbWired ? "cable.connector" : (device.connection == .bluetooth ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right"),
                                text: device.connection.rawValue,
                                tint: .accentColor
                            )
                            if let batt {
                                AppleStatusPill(
                                    icon: isCharging ? "bolt.fill" : "battery.75",
                                    text: batt.chargeState.rawValue,
                                    tint: isCharging ? Color(red: 0.16, green: 0.72, blue: 0.32) : .secondary
                                )
                            } else if device.connection == .usbWired {
                                AppleStatusPill(
                                    icon: "powerplug.fill",
                                    text: "USB 供电",
                                    tint: Color(red: 0.16, green: 0.72, blue: 0.32)
                                )
                            } else {
                                AppleStatusPill(
                                    icon: "checkmark.circle.fill",
                                    text: "已连接",
                                    tint: Color(red: 0.16, green: 0.72, blue: 0.32)
                                )
                            }
                        }

                        HStack(spacing: 10) {
                            if let hz = liveHz {
                                Label("\(String(hz)) Hz", systemImage: "speedometer")
                            }
                            if let dx = liveDpiX {
                                let dpiStr = (liveDpiY != nil && liveDpiY != dx) ? "\(String(dx))×\(String(liveDpiY!))" : String(dx)
                                Label("\(dpiStr) DPI", systemImage: "scope")
                            }
                            if let fw = device.firmwareVersion {
                                Label(fw.components(separatedBy: " ").first ?? fw, systemImage: "memorychip")
                            } else if device.vid != 0 || device.pid != 0 {
                                Label(String(format: "%04X:%04X", device.vid, device.pid), systemImage: "cpu")
                            } else if let serial = device.serialNumber, !serial.isEmpty {
                                Label(serial, systemImage: "dot.radiowaves.left.and.right")
                            }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    }
                }

                if let temp = batt?.temperatureC {
                    AppleInsetDivider()
                    HStack {
                        Text("电池温度")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(temp) °C")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func nonConfigurableNoteCard(_ device: DeviceReport) -> some View {
        AppleGroupedCard(padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    AppleSettingsIcon(
                        symbol: "sparkles.rectangle.stack.fill",
                        topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                        bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("通用鼠标模式（\(device.brandName)）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(device.modelNote)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Text("滚轮反向、120Hz 平滑滚动、侧键映射与独立手感均已支持。")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            activeTab = .feel
                        }
                    }) {
                        Text("前往手感与映射")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.14)))
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var appleEmptyStateCard: some View {
        AppleGroupedCard(padding: 26) {
            VStack(spacing: 11) {
                ZStack {
                    Circle()
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 60, height: 60)
                    Image(systemName: "computermouse")
                        .font(.system(size: 26, weight: .light))
                        .foregroundColor(.secondary)
                }
                Text("未检测到外接鼠标或键盘")
                    .font(.system(size: 15, weight: .semibold))
                Text("请插好 USB 有线外设、2.4G 接收器，或连接任意蓝牙鼠标/键盘。")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button(action: { store.refresh(alsoReloadSettings: true) }) {
                    Text("重新扫描")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(Capsule(style: .continuous).fill(Color.accentColor))
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Tab 3: Notifications, Hardware Info, Preferences & Diagnostics

    private var diagnosticsTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            batteryNotificationsSection

            if let device = store.activeDevice {
                hardwareDetailsSection(device)
            }

            preferencesSection

            if let others = store.scanResult?.otherMouseLikeReceivers, !others.isEmpty {
                otherReceiversSection(others)
            }

            diffWizardSection

            if !store.lastProbes.isEmpty {
                probeResultsSection
            }
        }
    }

    private var batteryNotificationsSection: some View {
        let notif = store.preferences.notifications
        return VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "电池状态系统通知")
            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "battery.25",
                            topColor: Color(red: 1.00, green: 0.34, blue: 0.28),
                            bottomColor: Color(red: 0.88, green: 0.16, blue: 0.14)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("低电量提醒通知")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("电量跌破阈值时发送 macOS 通知（每次充电周期提醒一次）")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { notif.lowBatteryEnabled },
                            set: { val in
                                store.updateNotificationSettings({ $0.lowBatteryEnabled = val },
                                                                 feedback: val ? "已开启低电量系统通知" : "已关闭低电量系统通知")
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)

                    if notif.lowBatteryEnabled {
                        AppleInsetDivider(leadingInset: 49)
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "slider.horizontal.below.rectangle",
                                topColor: Color(red: 1.00, green: 0.64, blue: 0.10),
                                bottomColor: Color(red: 0.94, green: 0.45, blue: 0.04)
                            )
                            Text("低电量提醒阈值")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            Picker("", selection: Binding(
                                get: { notif.lowBatteryThreshold },
                                set: { val in
                                    store.updateNotificationSettings({ $0.lowBatteryThreshold = val },
                                                                     feedback: "低电量提醒阈值设为 \(val)%")
                                }
                            )) {
                                Text("15%").tag(15)
                                Text("20%").tag(20)
                                Text("25%").tag(25)
                                Text("30%").tag(30)
                            }
                            .labelsHidden()
                            .frame(width: 84)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                    }

                    AppleInsetDivider(leadingInset: 49)

                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "bolt.batteryblock.fill",
                            topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                            bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("充满电提醒通知")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("充电达到 100% 或充满状态时提醒拔线")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { notif.fullChargeEnabled },
                            set: { val in
                                store.updateNotificationSettings({ $0.fullChargeEnabled = val },
                                                                 feedback: val ? "已开启充满电提醒" : "已关闭充满电提醒")
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                }
            }
        }
    }

    private func hardwareDetailsSection(_ device: DeviceReport) -> some View {
        let devKey = MouseStore.deviceID(for: device)
        let isExpanded = store.expandedDevices.contains(devKey)

        return VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "硬件信息")
            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    kvRow("设备名称", device.displayName)
                    AppleInsetDivider(leadingInset: 14)
                    kvRow("品牌厂商", device.brandName)
                    AppleInsetDivider(leadingInset: 14)
                    kvRow("设备标识 (VID:PID)", (device.vid == 0 && device.pid == 0) ? "BLE 设备（无 USB PnP ID）" : String(format: "%04X:%04X", device.vid, device.pid), mono: true)
                    if let serial = device.serialNumber, !serial.isEmpty {
                        AppleInsetDivider(leadingInset: 14)
                        kvRow(device.connection == .bluetooth ? "蓝牙地址" : "序列号", serial, mono: true)
                    }
                    AppleInsetDivider(leadingInset: 14)
                    kvRow("连接方式", "\(device.connection.rawValue) (\(device.transport))")
                    if let fw = device.firmwareVersion {
                        AppleInsetDivider(leadingInset: 14)
                        kvRow("固件版本", fw, mono: true)
                    }
                    if let speed = device.usbLinkSpeedMbps {
                        AppleInsetDivider(leadingInset: 14)
                        kvRow("USB 速率", "\(speed) Mb/s", mono: true)
                    }
                    if let ma = device.usbPowerAllocatedMa {
                        AppleInsetDivider(leadingInset: 14)
                        kvRow("USB 声明供电上限", "\(ma) mA", mono: true)
                    }
                    if let batt = device.battery {
                        AppleInsetDivider(leadingInset: 14)
                        kvRow("电量协议来源", batt.source)
                    }
                    AppleInsetDivider(leadingInset: 14)

                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if isExpanded {
                                store.expandedDevices.remove(devKey)
                            } else {
                                store.expandedDevices.insert(devKey)
                            }
                        }
                    }) {
                        HStack {
                            Text("HID 接口与描述符（\(device.interfaces.count) 个）")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.accentColor)
                            Spacer()
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isExpanded {
                        AppleInsetDivider(leadingInset: 14)
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(device.interfaces.enumerated()), id: \.offset) { _, iface in
                                VStack(alignment: .leading, spacing: 2) {
                                    let ifName = iface.interfaceNumber.map { "if\($0)" } ?? "if?"
                                    Text(String(format: "%@  UP=0x%04X U=0x%04X  in=%d out=%d feat=%d",
                                                ifName, iface.primaryUsagePage, iface.primaryUsage,
                                                iface.maxInputSize, iface.maxOutputSize, iface.maxFeatureSize))
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    ForEach(Array(iface.parsedReports.enumerated()), id: \.offset) { _, r in
                                        let rid = r.reportID.map { String($0) } ?? "无"
                                        Text("  RID=\(rid) in=\(r.inputBytes)B out=\(r.outputBytes)B feat=\(r.featureBytes)B · \(r.note)")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                    ForEach(Array(iface.passiveFeatureSnapshots.enumerated()), id: \.offset) { _, s in
                                        Text("  GetFeature(RID=\(s.reportID), \(s.length)B): \(s.allZero ? "全 00" : s.hex)")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundColor(.secondary)
                                            .lineLimit(2)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.03))
                    }
                }
            }
        }
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "通用偏好与工具")
            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    // Refresh interval row
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "clock.arrow.circlepath",
                            topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                            bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                        )
                        Text(L10n.t("自动刷新频率", "Refresh Interval"))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Picker("", selection: $store.refreshInterval) {
                            Text(L10n.t("每 5 秒", "5s")).tag(5)
                            Text(L10n.t("每 10 秒", "10s")).tag(10)
                            Text(L10n.t("每 30 秒", "30s")).tag(30)
                            Text(L10n.t("每 60 秒", "60s")).tag(60)
                        }
                        .labelsHidden()
                        .frame(width: 96)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)

                    AppleInsetDivider(leadingInset: 49)

                    // Adaptive Eco Polling row
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "leaf.fill",
                            topColor: Color(red: 0.20, green: 0.78, blue: 0.46),
                            bottomColor: Color(red: 0.12, green: 0.62, blue: 0.34)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L10n.t("后台自适应省电轮询", "Adaptive Eco Polling"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(L10n.t("关闭主窗口后自动降频至 30s+，休眠自动暂停并在唤醒后自愈", "Slows to 30s+ when hidden; pauses on sleep & auto-recovers on wake"))
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.preferences.ecoPollingEnabled },
                            set: { store.setEcoPollingEnabled($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)

                    AppleInsetDivider(leadingInset: 49)

                    // Language switcher row
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "globe",
                            topColor: Color(red: 0.38, green: 0.56, blue: 0.98),
                            bottomColor: Color(red: 0.22, green: 0.40, blue: 0.88)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L10n.t("界面语言", "Interface Language"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(L10n.t("支持简体中文与 English 实时切换", "Instant switching between Chinese and English"))
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.preferences.language },
                            set: { store.setLanguage($0) }
                        )) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 112)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)

                    AppleInsetDivider(leadingInset: 49)

                    // Launch at login row
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "power",
                            topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                            bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L10n.t("登录时自动启动", "Launch at Login"))
                                .font(.system(size: 12.5, weight: .medium))
                            Text(L10n.t("在顶部菜单栏常驻显示实时电量（右键打开快捷菜单）", "Keep live battery in Menu Bar (right-click for quick controls)"))
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.launchAtLogin },
                            set: { _ in store.toggleLaunchAtLogin() }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)

                    AppleInsetDivider(leadingInset: 49)

                    actionRow(
                        symbol: "list.bullet.rectangle",
                        topColor: Color(red: 0.68, green: 0.44, blue: 0.96),
                        bottomColor: Color(red: 0.52, green: 0.28, blue: 0.84),
                        title: "全品牌鼠标与键盘兼容说明",
                        trailing: "全外设通用"
                    ) {
                        store.showModelsSheet = true
                    }

                    AppleInsetDivider(leadingInset: 49)

                    actionRow(
                        symbol: "doc.badge.gearshape",
                        topColor: Color(red: 0.56, green: 0.56, blue: 0.60),
                        bottomColor: Color(red: 0.42, green: 0.42, blue: 0.46),
                        title: "自定义协议配置目录",
                        trailing: store.customRuleCount > 0 ? "已加载 \(store.customRuleCount) 条" : "protocols.json"
                    ) {
                        store.openProtocolsConfigFolder()
                    }

                    AppleInsetDivider(leadingInset: 49)

                    actionRow(
                        symbol: "doc.on.doc",
                        topColor: Color(red: 0.24, green: 0.78, blue: 0.88),
                        bottomColor: Color(red: 0.10, green: 0.58, blue: 0.76),
                        title: "复制完整诊断报告",
                        trailing: "纯文本"
                    ) {
                        store.copyDiagnostics()
                    }

                    AppleInsetDivider(leadingInset: 49)

                    actionRow(
                        symbol: "square.and.arrow.up",
                        topColor: Color(red: 1.00, green: 0.64, blue: 0.10),
                        bottomColor: Color(red: 0.94, green: 0.45, blue: 0.04),
                        title: "导出 JSON 诊断快照…",
                        trailing: ""
                    ) {
                        store.exportJSON()
                    }

                    AppleInsetDivider(leadingInset: 49)

                    actionRow(
                        symbol: "antenna.radiowaves.left.and.right",
                        topColor: Color(red: 0.96, green: 0.36, blue: 0.44),
                        bottomColor: Color(red: 0.82, green: 0.18, blue: 0.28),
                        title: "未知型号实验性只读探测…",
                        trailing: "需二次确认"
                    ) {
                        store.requestExperimentalProbeWithConfirmation()
                    }

                    AppleInsetDivider(leadingInset: 49)

                    Button(action: { NSApp.terminate(nil) }) {
                        HStack {
                            Text("退出外设控制台")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.red)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func otherReceiversSection(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "其他已连接的鼠标 / 接收器")
            AppleGroupedCard(padding: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(items, id: \.self) { item in
                        HStack(spacing: 6) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 5))
                                .foregroundColor(.secondary)
                            Text(item)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var diffWizardSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "高级抓包对比（只读）")
            AppleGroupedCard(padding: 13) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label("插拔对比监听", systemImage: "waveform.path.ecg")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        if store.diffStage == .done {
                            Button("重置") { store.resetDiff() }
                                .controlSize(.mini)
                        }
                    }

                    switch store.diffStage {
                    case .idle:
                        Text("用于排查未知新型号：对比插拔充电线前后的 HID 报文差异（仅此抓包功能需要输入监控权限；常规读写均免权限）。")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        HStack(spacing: 8) {
                            Button("第 1 步：采集基准（3 秒）") { store.startBaselineCapture() }
                                .controlSize(.small)
                            if !store.hasInputMonitoring {
                                Button("授权输入监控") { store.requestInputMonitoring() }
                                    .controlSize(.small)
                            }
                        }
                    case .capturingBaseline:
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.7)
                            Text("正在采集基准状态，请保持连接不变…").font(.system(size: 11.5))
                        }
                    case .waitingAction:
                        Text("已采集 \(store.baselinePackets.count) 条基准报文。请插拔充电线或拨动开关，再点击：")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                        Button("第 2 步：采集操作后状态（3 秒）") { store.startAfterCapture() }
                            .controlSize(.small)
                    case .capturingAfter:
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.7)
                            Text("正在对比字节差异…").font(.system(size: 11.5))
                        }
                    case .done:
                        if let diff = store.diffResult {
                            Text(CaptureDiffAnalyzer.format(diff))
                                .font(.system(size: 10.5, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
    }

    private var probeResultsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "最近实验性查询结果")
            AppleGroupedCard(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(store.lastProbes.enumerated()), id: \.offset) { _, p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("[\(p.interfaceLabel) / \(p.transport)] \(p.txName) — \(p.resultStatus)")
                                .font(.system(size: 10.5, weight: .medium))
                            if let rx = p.rxHex {
                                Text("RX: \(rx)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .lineLimit(3)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Floating Apple Capsule Toast

    @ViewBuilder
    private var floatingStatusCapsule: some View {
        if store.isApplyingSetting {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.6).frame(width: 14, height: 14)
                Text("正在写入并回读确认…")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule(style: .continuous).fill(.regularMaterial))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let toast = store.statusToast {
            HStack(spacing: 7) {
                Image(systemName: store.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundColor(store.toastIsError ? .red : Color(red: 0.16, green: 0.72, blue: 0.32))
                Text(toast)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule(style: .continuous).fill(.regularMaterial))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Helpers

    private func kvRow(_ key: String, _ value: String, mono: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(mono ? .system(size: 11.5, design: .monospaced) : .system(size: 12, weight: .medium))
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func actionRow(
        symbol: String,
        topColor: Color,
        bottomColor: Color,
        title: String,
        trailing: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AppleSettingsIcon(symbol: symbol, topColor: topColor, bottomColor: bottomColor)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.primary)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
