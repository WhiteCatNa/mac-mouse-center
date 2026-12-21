import SwiftUI
import XiaomiMouseCore

/// Inline Apple System Settings style configuration panel embedded directly in the main window.
struct DeviceSettingsPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let device: DeviceReport
    @ObservedObject var store: MouseStore

    @State private var selectedStage: Int = 1
    @State private var didInitialSync: Bool = false
    @State private var draftDpiX: Int = 1600
    @State private var draftDpiY: Int = 1600
    @State private var separateXY: Bool = false
    @State private var showCustomSleep: Bool = false
    @State private var customSleepSecondsText: String = "300"

    private let sleepPresets: [(label: String, seconds: Int)] = [
        ("1 分钟", 60),
        ("3 分钟", 180),
        ("5 分钟", 300),
        ("6 分钟", 360),
        ("10 分钟", 600),
        ("15 分钟", 900),
        ("30 分钟", 1800)
    ]

    private let dpiPresets: [Int] = [400, 800, 1200, 1600, 2400, 3200, 6400]

    private let dpiColorPresets: [(name: String, r: UInt8, g: UInt8, b: UInt8)] = [
        ("红色", 0xFF, 0x00, 0x00),
        ("橙色", 0xFF, 0x80, 0x00),
        ("黄色", 0xFF, 0xFF, 0x00),
        ("绿色", 0x00, 0xFF, 0x00),
        ("青色", 0x00, 0xFF, 0xFF),
        ("蓝色", 0x00, 0x00, 0xFF),
        ("紫色", 0x80, 0x00, 0x80),
        ("白色", 0xFF, 0xFF, 0xFF)
    ]

    private let onboardButtonOptions: [(label: String, actionType: UInt8, code1: UInt8)] = [
        ("鼠标左键", 0x01, 0x01),
        ("鼠标右键", 0x01, 0x02),
        ("滚轮中键", 0x01, 0x03),
        ("侧键后退", 0x01, 0x04),
        ("侧键前进", 0x01, 0x05),
        ("禁用此按键", 0x00, 0x00)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.isLoadingSettings && store.currentSettings == nil {
                AppleGroupedCard(padding: 18) {
                    HStack(spacing: 10) {
                        ProgressView().scaleEffect(0.75)
                        Text("正在读取鼠标板载配置…")
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
            } else if let settings = store.currentSettings {
                if settings.capabilities.supportsPollingRate {
                    pollingRateCard(settings)
                }
                if settings.capabilities.supportsDpiStages {
                    dpiCard(settings)
                }
                if settings.capabilities.supportsSleepSettings {
                    sleepCard(settings)
                }
                if settings.capabilities.supportsSensorLift
                    || settings.capabilities.supportsMotionSync
                    || settings.capabilities.supportsAngleSnapping
                    || settings.capabilities.supportsRippleControl {
                    sensorCard(settings)
                }
                if settings.capabilities.supportsOnboardButtons && !settings.onboardButtons.isEmpty {
                    onboardButtonsCard(settings)
                }
            } else {
                AppleGroupedCard(padding: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("暂未读到鼠标参数")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("请轻移鼠标唤醒后点击重试。")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("重新读取") { store.reloadSettings() }
                            .controlSize(.small)
                    }
                }
            }
        }
        .onChange(of: store.currentSettings) { newSettings in
            guard let s = newSettings else { return }
            syncDraft(from: s, keepSelectedStage: didInitialSync)
            didInitialSync = true
        }
        .onAppear {
            if let s = store.currentSettings {
                syncDraft(from: s, keepSelectedStage: didInitialSync)
                didInitialSync = true
            }
        }
    }

    // MARK: - Polling Rate

    private func pollingRateCard(_ settings: MouseSettings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "性能与回报率")
            AppleGroupedCard(padding: 13) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "speedometer",
                            topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                            bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("USB 回报率")
                                .font(.system(size: 13, weight: .semibold))
                            Text("1000 Hz 续航均衡，2K–8K 延迟更低")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if let hz = settings.pollingRateHz {
                            Text("\(String(hz)) Hz")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.accentColor)
                        }
                    }

                    // Apple Control Center style segmented pill rail
                    HStack(spacing: 4) {
                        ForEach(settings.capabilities.supportedPollingRatesHz, id: \.self) { hz in
                            let selected = settings.pollingRateHz == hz
                            Button(action: { store.applyPollingRate(hz) }) {
                                Text(hz >= 1000 ? "\(hz / 1000)K" : "\(hz)")
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium, design: .rounded))
                                    .monospacedDigit()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(selected
                                                  ? Color.accentColor
                                                  : Color.clear)
                                    )
                                    .foregroundColor(selected ? .white : .primary.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isApplyingSetting)
                            .help("设置为 \(hz) Hz")
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.055))
                    )
                }
            }
        }
    }

    // MARK: - DPI Stages & Sensitivity

    private func dpiCard(_ settings: MouseSettings) -> some View {
        let caps = settings.capabilities
        let validPresets = dpiPresets.filter { $0 >= caps.dpiMin && $0 <= caps.dpiMax }
        let currentEntry = settings.dpiStages.first(where: { $0.stage == selectedStage })
        let isDirty = currentEntry.map { $0.dpiX != draftDpiX || $0.dpiY != (separateXY ? draftDpiY : draftDpiX) } ?? true

        return VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "指针灵敏度（DPI）")
            AppleGroupedCard(padding: 13) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "scope",
                            topColor: Color(red: 0.72, green: 0.36, blue: 0.96),
                            bottomColor: Color(red: 0.56, green: 0.24, blue: 0.85)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("板载 DPI 档位")
                                .font(.system(size: 13, weight: .semibold))
                            Text("点选档位即可修改或切换当前生效档位")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if let dx = settings.activeDpiX {
                            let dy = settings.activeDpiY ?? dx
                            Text(dx == dy ? String(dx) : "\(String(dx))×\(String(dy))")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.primary)
                        }
                    }

            if !settings.dpiStages.isEmpty {
                if settings.dpiStages.count > 1 {
                    let isCompact = settings.dpiStages.count >= 6
                    HStack(spacing: isCompact ? 4 : 6) {
                        ForEach(settings.dpiStages) { entry in
                            let isEditing = (entry.stage == selectedStage)
                            let isActive = (settings.activeDpiStage == entry.stage)
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    selectedStage = entry.stage
                                    draftDpiX = entry.dpiX
                                    draftDpiY = entry.dpiY
                                    separateXY = (entry.dpiX != entry.dpiY)
                                }
                            }) {
                                VStack(spacing: 3) {
                                    HStack(spacing: 3) {
                                        if let rgb = entry.colorRGB, rgb.count == 3 {
                                            Circle()
                                                .fill(Color(red: Double(rgb[0]) / 255.0,
                                                            green: Double(rgb[1]) / 255.0,
                                                            blue: Double(rgb[2]) / 255.0))
                                                .overlay(
                                                    Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.5)
                                                )
                                                .frame(width: 6.5, height: 6.5)
                                        } else {
                                            Circle()
                                                .fill(isActive ? Color(red: 0.20, green: 0.78, blue: 0.35) : Color.clear)
                                                .frame(width: 5, height: 5)
                                        }
                                        Text("档 \(entry.stage)")
                                            .font(.system(size: isCompact ? 9.5 : 10, weight: .medium))
                                            .foregroundColor(isEditing ? .accentColor : .secondary)
                                    }
                                    Text(String(entry.dpiX))
                                        .font(.system(size: isCompact ? 11 : 12, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .foregroundColor(.primary)
                                    Capsule(style: .continuous)
                                        .fill(isActive ? Color(red: 0.20, green: 0.78, blue: 0.35) : Color.clear)
                                        .frame(width: 18, height: 2.2)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .padding(.horizontal, isCompact ? 2 : 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isEditing
                                              ? Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.12)
                                              : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04)))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isEditing ? Color.accentColor.opacity(0.85) : Color.clear, lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

                    AppleInsetDivider()

                    // Stage detail editor
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Text("档位 \(selectedStage)")
                                .font(.system(size: 12, weight: .semibold))
                            if settings.activeDpiStage == selectedStage {
                                AppleStatusPill(icon: "checkmark.circle.fill", text: "当前使用中", tint: Color(red: 0.16, green: 0.72, blue: 0.32))
                            } else if caps.supportsStageSwitch {
                                Button(action: { store.applyActiveDpiStage(selectedStage) }) {
                                    Text("设为当前档位")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
                                        .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.14)))
                                        .foregroundColor(.accentColor)
                                }
                                .buttonStyle(.plain)
                                .disabled(store.isApplyingSetting)
                            }
                            Spacer()
                            if caps.supportsSeparateXY {
                                Toggle("X/Y 独立", isOn: $separateXY)
                                    .toggleStyle(.checkbox)
                                    .controlSize(.small)
                                    .font(.system(size: 11))
                                    .onChange(of: separateXY) { isSep in
                                        if !isSep { draftDpiY = draftDpiX }
                                    }
                            }
                        }

                        // Quick presets capsule row
                        HStack(spacing: 5) {
                            ForEach(validPresets, id: \.self) { preset in
                                let isMatch = (draftDpiX == preset && (!separateXY || draftDpiY == preset))
                                Button(action: {
                                    draftDpiX = preset
                                    if !separateXY { draftDpiY = preset }
                                }) {
                                    Text(String(preset))
                                        .font(.system(size: 10.5, weight: isMatch ? .semibold : .regular, design: .rounded))
                                        .monospacedDigit()
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(isMatch
                                                      ? Color.accentColor.opacity(0.18)
                                                      : (colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.05)))
                                        )
                                        .foregroundColor(isMatch ? .accentColor : .primary.opacity(0.82))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // X slider + stepper
                        dpiSliderRow(
                            label: separateXY ? "X 轴" : "数值",
                            value: Binding(
                                get: { draftDpiX },
                                set: { v in
                                    let snapped = snapDpi(v, minVal: caps.dpiMin, maxVal: caps.dpiMax, step: caps.dpiStep)
                                    draftDpiX = snapped
                                    if !separateXY { draftDpiY = snapped }
                                }
                            ),
                            caps: caps
                        )

                        if separateXY {
                            dpiSliderRow(
                                label: "Y 轴",
                                value: Binding(
                                    get: { draftDpiY },
                                    set: { v in
                                        draftDpiY = snapDpi(v, minVal: caps.dpiMin, maxVal: caps.dpiMax, step: caps.dpiStep)
                                    }
                                ),
                                caps: caps
                            )
                        }

                        if caps.supportsDpiColors {
                            HStack(spacing: 8) {
                                Text("指示灯颜色")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.secondary)
                                Spacer()
                                HStack(spacing: 7) {
                                    ForEach(dpiColorPresets, id: \.name) { preset in
                                        let isMatched: Bool = {
                                            guard let rgb = currentEntry?.colorRGB, rgb.count == 3 else { return false }
                                            return rgb[0] == preset.r && rgb[1] == preset.g && rgb[2] == preset.b
                                        }()
                                        let isLight = (Int(preset.r) + Int(preset.g) + Int(preset.b)) > 500
                                        Button(action: {
                                            store.applyDpiStageColor(
                                                stage: selectedStage,
                                                r: preset.r,
                                                g: preset.g,
                                                b: preset.b,
                                                colorName: preset.name
                                            )
                                        }) {
                                            ZStack {
                                                Circle()
                                                    .fill(Color(red: Double(preset.r) / 255.0,
                                                                green: Double(preset.g) / 255.0,
                                                                blue: Double(preset.b) / 255.0))
                                                    .frame(width: 18, height: 18)
                                                    .overlay(
                                                        Circle().strokeBorder(
                                                            isMatched ? Color.accentColor : Color.primary.opacity(0.22),
                                                            lineWidth: isMatched ? 2 : 0.6
                                                        )
                                                    )
                                                if isMatched {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 8.5, weight: .bold))
                                                        .foregroundColor(isLight ? .black.opacity(0.75) : .white)
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(store.isApplyingSetting)
                                        .help("将档位 \(selectedStage) 指示灯设为\(preset.name)")
                                    }
                                }
                            }
                            .padding(.top, 2)
                        }

                        HStack {
                            Text("范围 \(String(caps.dpiMin))–\(String(caps.dpiMax)) · 步长 \(String(caps.dpiStep))")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button(action: {
                                let yVal = separateXY ? draftDpiY : draftDpiX
                                store.applyDpiStageValue(stage: selectedStage, dpiX: draftDpiX, dpiY: yVal)
                            }) {
                                Text(isDirty ? "应用到档位 \(selectedStage)" : "已与鼠标同步")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(isDirty ? Color.accentColor : Color.primary.opacity(0.08))
                                    )
                                    .foregroundColor(isDirty ? .white : .secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isApplyingSetting || !isDirty)
                        }
                    }
                }
            }
        }
    }

    private func dpiSliderRow(label: String, value: Binding<Int>, caps: SettingsCapabilities) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .frame(width: 30, alignment: .leading)
            Slider(
                value: Binding(
                    get: { Double(min(value.wrappedValue, 12800)) },
                    set: { value.wrappedValue = Int($0.rounded()) }
                ),
                in: Double(caps.dpiMin)...Double(min(caps.dpiMax, 12800))
            )
            Stepper(value: value, in: caps.dpiMin...caps.dpiMax, step: caps.dpiStep) {
                Text(String(value.wrappedValue))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 50, alignment: .trailing)
            }
            .controlSize(.small)
        }
    }

    // MARK: - Sleep Management (Apple System Settings grouped rows)

    private func sleepCard(_ settings: MouseSettings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "电池与休眠")
            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    // Row 1: Auto Sleep Toggle
                    if let auto = settings.autoSleepEnabled {
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "moon.fill",
                                topColor: Color(red: 0.42, green: 0.40, blue: 0.96),
                                bottomColor: Color(red: 0.32, green: 0.29, blue: 0.85)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("自动休眠省电")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("静置后自动降低功耗以延长无线续航")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { auto },
                                set: { store.applySleep(autoSleep: $0, seconds: nil) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(store.isApplyingSetting)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)
                    }

                    // Row 2: Sleep Time Menu
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "timer",
                            topColor: Color(red: 0.35, green: 0.72, blue: 0.98),
                            bottomColor: Color(red: 0.12, green: 0.54, blue: 0.92)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("静置休眠等待时间")
                                .font(.system(size: 12.5, weight: .medium))
                            if let sec = settings.sleepTimeSeconds {
                                Text(sec % 60 == 0 ? "当前：\(sec / 60) 分钟（\(sec) 秒）" : "当前：\(sec) 秒")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        Spacer()

                        Menu {
                            let validSleep = sleepPresets.filter {
                                $0.seconds >= settings.capabilities.sleepMinSeconds
                                && $0.seconds <= settings.capabilities.sleepMaxSeconds
                            }
                            ForEach(validSleep, id: \.seconds) { preset in
                                Button(action: {
                                    showCustomSleep = false
                                    customSleepSecondsText = "\(preset.seconds)"
                                    store.applySleep(autoSleep: nil, seconds: preset.seconds)
                                }) {
                                    if settings.sleepTimeSeconds == preset.seconds {
                                        Label(preset.label, systemImage: "checkmark")
                                    } else {
                                        Text(preset.label)
                                    }
                                }
                            }
                            Divider()
                            Button("自定义秒数…") {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showCustomSleep.toggle()
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(formattedSleepShort(settings.sleepTimeSeconds))
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.055))
                            )
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(store.isApplyingSetting)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    if showCustomSleep {
                        AppleInsetDivider(leadingInset: 49)
                        HStack(spacing: 8) {
                            Text("自定义秒数（\(String(settings.capabilities.sleepMinSeconds))–\(String(settings.capabilities.sleepMaxSeconds))）")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Spacer()
                            TextField("300", text: $customSleepSecondsText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(width: 72)
                            Button("应用") {
                                if let sec = Int(customSleepSecondsText.trimmingCharacters(in: .whitespacesAndNewlines)) {
                                    store.applySleep(autoSleep: nil, seconds: sec)
                                    showCustomSleep = false
                                } else {
                                    store.showToast("请输入 \(settings.capabilities.sleepMinSeconds)–\(settings.capabilities.sleepMaxSeconds) 之间的整数秒", isError: true)
                                }
                            }
                            .controlSize(.small)
                            .disabled(store.isApplyingSetting)
                        }
                        .padding(.leading, 49)
                        .padding(.trailing, 13)
                        .padding(.vertical, 9)
                    }
                }
            }
        }
    }

    // MARK: - Sensor Settings (PAW3395 grouped inset rows)

    private func sensorCard(_ settings: MouseSettings) -> some View {
        let caps = settings.capabilities
        return VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "光学传感器（PAW3395）")
            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    if caps.supportsSensorLift {
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "arrow.up.and.down",
                                topColor: Color(red: 1.00, green: 0.64, blue: 0.10),
                                bottomColor: Color(red: 0.94, green: 0.45, blue: 0.04)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("静默高度（LOD）")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("抬鼠停止追踪的高度")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 3) {
                                ForEach([1, 2], id: \.self) { mm in
                                    let selected = settings.liftOffDistanceMm == mm
                                    Button(action: {
                                        store.applySensor(liftOffMm: mm, angleSnap: nil, motionSync: nil, rippleControl: nil)
                                    }) {
                                        Text("\(mm) mm")
                                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4.5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(selected ? Color.accentColor : Color.clear)
                                            )
                                            .foregroundColor(selected ? .white : .primary.opacity(0.82))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(store.isApplyingSetting)
                                }
                            }
                            .padding(2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                            )
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                    }

                    if caps.supportsMotionSync, let val = settings.motionSync {
                        if caps.supportsSensorLift { AppleInsetDivider(leadingInset: 49) }
                        sensorSwitchRow(
                            symbol: "waveform.path",
                            topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                            bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30),
                            title: "移动同步（Motion Sync）",
                            subtitle: "对齐传感器采样与 USB 回报节拍，轨迹更顺滑",
                            value: val
                        ) {
                            store.applySensor(liftOffMm: nil, angleSnap: nil, motionSync: $0, rippleControl: nil)
                        }
                    }

                    if caps.supportsAngleSnapping, let val = settings.angleSnapping {
                        AppleInsetDivider(leadingInset: 49)
                        sensorSwitchRow(
                            symbol: "line.diagonal",
                            topColor: Color(red: 0.98, green: 0.40, blue: 0.56),
                            bottomColor: Color(red: 0.86, green: 0.22, blue: 0.38),
                            title: "直线修正（Angle Snapping）",
                            subtitle: "自动平滑接近水平或垂直的轨迹（游戏建议关闭）",
                            value: val
                        ) {
                            store.applySensor(liftOffMm: nil, angleSnap: $0, motionSync: nil, rippleControl: nil)
                        }
                    }

                    if caps.supportsRippleControl, let val = settings.rippleControl {
                        AppleInsetDivider(leadingInset: 49)
                        sensorSwitchRow(
                            symbol: "water.waves",
                            topColor: Color(red: 0.24, green: 0.78, blue: 0.88),
                            bottomColor: Color(red: 0.10, green: 0.58, blue: 0.76),
                            title: "波纹控制（Ripple Control）",
                            subtitle: "在高 DPI 下抑制高频微小抖动",
                            value: val
                        ) {
                            store.applySensor(liftOffMm: nil, angleSnap: nil, motionSync: nil, rippleControl: $0)
                        }
                    }
                }
            }

            Text("所有修改均按官方协议写入板载内存并自动回读校验，换电脑或重启后依然生效。")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .padding(.horizontal, 6)
                .padding(.top, 2)
        }
    }

    // MARK: - On-Board Button Mapping (XiaoMi X1)

    private func onboardButtonsCard(_ settings: MouseSettings) -> some View {
        let sorted = settings.onboardButtons.sorted { $0.buttonIndex < $1.buttonIndex }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                AppleSectionTitle(text: "板载按键映射（写入鼠标内存）")
                Spacer()
                Button(action: { store.resetOnboardButtons() }) {
                    Text("恢复默认")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .disabled(store.isApplyingSetting)
                .padding(.trailing, 6)
            }

            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(sorted.enumerated()), id: \.element.buttonIndex) { idx, btn in
                        if idx > 0 {
                            AppleInsetDivider(leadingInset: 49)
                        }
                        onboardButtonRow(btn)
                    }
                }
            }

            Text("修改会直接写入 X1 鼠标板载内存；如需将侧键映射为 macOS 调度中心 / ⌘[ / 截屏，请切换到顶部「手感与映射」页。")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .padding(.horizontal, 6)
                .padding(.top, 2)
        }
    }

    private func onboardButtonRow(_ btn: OnboardButtonBinding) -> some View {
        let meta: (title: String, symbol: String, top: Color, bottom: Color) = {
            switch btn.buttonIndex {
            case 1:
                return ("左键（Button 1）", "cursorarrow.click", Color(red: 0.56, green: 0.56, blue: 0.60), Color(red: 0.42, green: 0.42, blue: 0.46))
            case 2:
                return ("右键（Button 2）", "cursorarrow.click.2", Color(red: 0.22, green: 0.60, blue: 1.00), Color(red: 0.00, green: 0.48, blue: 1.00))
            case 3:
                return ("滚轮中键（Button 3）", "circle.circle.fill", Color(red: 0.42, green: 0.40, blue: 0.96), Color(red: 0.32, green: 0.29, blue: 0.85))
            case 4:
                return ("侧键后退（Button 4）", "arrow.uturn.backward.circle.fill", Color(red: 1.00, green: 0.64, blue: 0.10), Color(red: 0.94, green: 0.45, blue: 0.04))
            default:
                return ("侧键前进（Button 5）", "arrow.uturn.forward.circle.fill", Color(red: 0.22, green: 0.80, blue: 0.42), Color(red: 0.14, green: 0.66, blue: 0.30))
            }
        }()

        return HStack(spacing: 10) {
            AppleSettingsIcon(symbol: meta.symbol, topColor: meta.top, bottomColor: meta.bottom)
            Text(meta.title)
                .font(.system(size: 12.5, weight: .medium))
            Spacer()

            if btn.buttonIndex == 1 {
                AppleStatusPill(icon: "lock.fill", text: "安全锁定 · 左键", tint: .secondary)
            } else {
                Menu {
                    ForEach(onboardButtonOptions, id: \.label) { opt in
                        let matched = (btn.actionType == opt.actionType && (opt.actionType == 0 || btn.code1 == opt.code1))
                        Button(action: {
                            store.applyOnboardButton(
                                buttonIndex: btn.buttonIndex,
                                actionType: opt.actionType,
                                code1: opt.code1,
                                label: opt.label
                            )
                        }) {
                            if matched {
                                Label(opt.label, systemImage: "checkmark")
                            } else {
                                Text(opt.label)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(onboardButtonLabel(btn))
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.055))
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(store.isApplyingSetting)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
    }

    private func onboardButtonLabel(_ btn: OnboardButtonBinding) -> String {
        if btn.actionType == 0x00 { return "已禁用" }
        if btn.actionType == 0x01 {
            switch btn.code1 {
            case 0x01: return "鼠标左键"
            case 0x02: return "鼠标右键"
            case 0x03: return "滚轮中键"
            case 0x04: return "侧键后退"
            case 0x05: return "侧键前进"
            default: break
            }
        }
        return String(format: "自定义 %02X:%02X", btn.actionType, btn.code1)
    }

    private func sensorSwitchRow(
        symbol: String,
        topColor: Color,
        bottomColor: Color,
        title: String,
        subtitle: String,
        value: Bool,
        onChange: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            AppleSettingsIcon(symbol: symbol, topColor: topColor, bottomColor: bottomColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { value }, set: onChange))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(store.isApplyingSetting)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private func formattedSleepShort(_ sec: Int?) -> String {
        guard let sec else { return "未知" }
        if sec % 60 == 0 {
            return "\(sec / 60) 分钟"
        }
        return "\(sec) 秒"
    }

    private func syncDraft(from settings: MouseSettings, keepSelectedStage: Bool) {
        if !keepSelectedStage || !settings.dpiStages.contains(where: { $0.stage == selectedStage }) {
            selectedStage = settings.activeDpiStage ?? settings.dpiStages.first?.stage ?? 1
        }
        if let entry = settings.dpiStages.first(where: { $0.stage == selectedStage }) {
            draftDpiX = entry.dpiX
            draftDpiY = entry.dpiY
            separateXY = (entry.dpiX != entry.dpiY)
        }
        if let sec = settings.sleepTimeSeconds {
            customSleepSecondsText = "\(sec)"
        }
    }

    private func snapDpi(_ raw: Int, minVal: Int, maxVal: Int, step: Int) -> Int {
        let clamped = min(max(raw, minVal), maxVal)
        let rounded = ((clamped + step / 2) / step) * step
        return min(max(rounded, minVal), maxVal)
    }
}

/// Universal macOS system-level pointer & scroll controls — works LIVE for EVERY mouse (USB / 2.4G / Bluetooth / Apple).
struct SystemMousePanel: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: MouseStore

    @State private var speedDraft: Double = 0.6875
    @State private var scrollDraft: Double = 0.3125
    @State private var clickDraft: Double = 0.50

    var body: some View {
        let s = store.systemSettings
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                AppleSectionTitle(text: "系统指针与滚轮（全鼠标实时通用）")
                Spacer()
                Button(action: { store.resetSystemMouseSettings() }) {
                    Text("恢复默认")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
            }

            AppleGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    // Row 1: Pointer Tracking Speed
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "cursorarrow.motionlines",
                                topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                                bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("指针移动速度")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text(s.disableAcceleration ? "当前为原始线性模式（拖动滑块将切回加速曲线）" : "对应 macOS 追踪速度，松手即实时生效")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(String(format: "%.2f", speedDraft))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(s.disableAcceleration ? .secondary : .accentColor)
                        }
                        Slider(
                            value: $speedDraft,
                            in: 0.0...3.0,
                            onEditingChanged: { editing in
                                if !editing {
                                    store.applySystemTrackingSpeed(speedDraft)
                                }
                            }
                        )
                        .padding(.leading, 36)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    AppleInsetDivider(leadingInset: 49)

                    // Row 2: Disable macOS Pointer Acceleration (Linear / Raw)
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "dial.min.fill",
                            topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                            bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text("关闭指针加速（原始线性）")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("1:1 线性移动，解决外接鼠标在 Mac 上发飘感")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { s.disableAcceleration },
                            set: { store.applySystemDisableAcceleration($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    AppleInsetDivider(leadingInset: 49)

                    // Row 3: Scroll Wheel Speed
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "arrow.up.arrow.down",
                                topColor: Color(red: 0.24, green: 0.78, blue: 0.88),
                                bottomColor: Color(red: 0.10, green: 0.58, blue: 0.76)
                            )
                            Text("滚轮滚动速度")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            Text(String(format: "%.2f", scrollDraft))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.primary)
                        }
                        Slider(
                            value: $scrollDraft,
                            in: 0.0...1.0,
                            onEditingChanged: { editing in
                                if !editing {
                                    store.applySystemScrollSpeed(scrollDraft)
                                }
                            }
                        )
                        .padding(.leading, 36)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    AppleInsetDivider(leadingInset: 49)

                    // Row 4: Double Click Interval
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "hand.tap.fill",
                                topColor: Color(red: 1.00, green: 0.64, blue: 0.10),
                                bottomColor: Color(red: 0.94, green: 0.45, blue: 0.04)
                            )
                            Text("双击判定间隔")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            Text(String(format: "%.2f 秒", clickDraft))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.primary)
                        }
                        Slider(
                            value: $clickDraft,
                            in: 0.20...1.00,
                            onEditingChanged: { editing in
                                if !editing {
                                    store.applySystemDoubleClick(clickDraft)
                                }
                            }
                        )
                        .padding(.leading, 36)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)

                    AppleInsetDivider(leadingInset: 49)

                    // Row 5: Primary Button Handedness
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "hand.point.up.left.fill",
                            topColor: Color(red: 0.42, green: 0.40, blue: 0.96),
                            bottomColor: Color(red: 0.32, green: 0.29, blue: 0.85)
                        )
                        Text("主按键方向")
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach([(label: "右手", swap: false), (label: "左手", swap: true)], id: \.swap) { opt in
                                let selected = (s.swapLeftRightButtons == opt.swap)
                                Button(action: { store.applySystemSwapButtons(opt.swap) }) {
                                    Text(opt.label)
                                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 4.5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(selected ? Color.accentColor : Color.clear)
                                        )
                                        .foregroundColor(selected ? .white : .primary.opacity(0.82))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                        )
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                }
            }
        }
        .onAppear { syncFromStore() }
        .onChange(of: store.systemSettings) { _ in syncFromStore() }
    }

    private func syncFromStore() {
        speedDraft = store.systemSettings.trackingSpeed
        scrollDraft = store.systemSettings.scrollSpeed
        clickDraft = store.systemSettings.doubleClickInterval
    }
}

/// Supported Mouse brands & compatibility tiers sheet styled in macOS System Settings aesthetic.
struct SupportedModelsView: View {
    let onClose: () -> Void

    private var sortedModels: [XiaomiModelInfo] {
        XiaomiCatalog.knownModels.values.sorted { ($0.protocolSupport.rawValue, $0.pid) < ($1.protocolSupport.rawValue, $1.pid) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("全品牌鼠标与键盘兼容说明")
                        .font(.system(size: 15, weight: .semibold))
                    Text("自动发现所有外接 USB / 2.4G / 蓝牙鼠标与键盘，按能力分级支持")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("完成", action: onClose)
                    .controlSize(.small)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    tierCard(
                        icon: "slider.horizontal.3",
                        top: Color(red: 0.22, green: 0.80, blue: 0.42),
                        bottom: Color(red: 0.14, green: 0.66, blue: 0.30),
                        title: "第一层 · 硬件级深度控制（电量 + 板载参数读写）",
                        detail: "XiaoMi Mouse X1 / X2 系列（DPI 5档与指示灯色/回报率 125–8K/板载按键重映射/休眠/LOD/移动同步/直线修正/波纹）、狼蛛 AULA SC580 三模（蓝牙 BLE 实时电量 + USB-C 有线 / 2.4G 6 档 DPI 50–12000 / 回报率 125–1000 Hz / 休眠时长）、小米电竞鼠标 2（DPI/回报率/Motion Sync）、罗技 HID++ 2.0 系列、雷蛇 Razer OpenRazer 系列。"
                    )
                    tierCard(
                        icon: "battery.100.bolt",
                        top: Color(red: 0.22, green: 0.60, blue: 1.00),
                        bottom: Color(red: 0.00, green: 0.48, blue: 1.00),
                        title: "第二层 · 多品牌无线电量、走势曲线与充放电通知",
                        detail: "华硕 ASUS ROG / TUF、海盗船 Corsair Slipstream/Bragi、HyperX Pulsefire (NGENUITY)、赛睿 SteelSeries、CompX 生态（VGN / VXE / ATK / 迈从 / Pulsar / Hitscan / Lamzu / G-Wolves / WLmouse）、Apple Magic Mouse、小米无线鼠标 4 Pro，以及所有蓝牙 BLE GATT / USB HID Battery 无线鼠标。"
                    )
                    tierCard(
                        icon: "computermouse.fill",
                        top: Color(red: 0.72, green: 0.36, blue: 0.96),
                        bottom: Color(red: 0.56, green: 0.24, blue: 0.85),
                        title: "第三层 · 全品牌鼠标与键盘 100% 通用增强",
                        detail: "任意品牌鼠标（小米/狼蛛/联想/罗技/雷蛇等）：独立反转滚轮（不影响触控板）、120Hz 平滑滚动、侧键/中键全局映射、多鼠标独立手感记忆与关闭系统加速。\n任意品牌键盘（Keychron/NuPhy/Wooting/HHKB/Akko/RK/蓝牙机械键盘等）：按设备独立的 Windows 布局（互换 Alt↔⌘，不影响内置键盘）、Caps Lock 重映射为 Control/Escape、极速按键重复速度、关闭长按重音弹窗与 F1–F12 功能键切换。"
                    )

                    AppleSectionTitle(text: "已内置小米精确型号列表")
                    ForEach(sortedModels, id: \.pid) { m in
                        AppleGroupedCard(padding: 11) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(m.displayName)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Spacer()
                                    Text(String(format: "%04X:%04X", m.vid, m.pid))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                                HStack(spacing: 6) {
                                    AppleStatusPill(
                                        text: statusLabel(m.protocolSupport),
                                        tint: statusColor(m.protocolSupport)
                                    )
                                    Text(m.connectionHint.rawValue)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                }
                                Text(m.note)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 500, height: 500)
        .background(VisualEffectBackground(material: .windowBackground))
    }

    private func tierCard(icon: String, top: Color, bottom: Color, title: String, detail: String) -> some View {
        AppleGroupedCard(padding: 12) {
            HStack(alignment: .top, spacing: 10) {
                AppleSettingsIcon(symbol: icon, topColor: top, bottomColor: bottom)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func statusLabel(_ p: ProtocolSupport) -> String {
        switch p {
        case .xiaomiX1: return "电量 + 全参数与灯色/按键"
        case .yuemiFFEF: return "电量 + 参数修改"
        case .yuemiFF03: return "官方电量读取"
        case .logitechHidpp: return "HID++ 2.0 读写"
        case .razerHid: return "Razer 协议读写"
        case .aulaSC580: return "SC580 全参数读写"
        case .asusRog: return "ASUS ROG 电量"
        case .corsairBragi: return "Corsair Bragi 电量"
        case .hyperxNgenuity: return "HyperX NGENUITY 电量"
        case .wlmouseFeature: return "WLmouse / G-Wolves 电量"
        case .steelseriesHid: return "SteelSeries 电量"
        case .compxVgn: return "CompX / VGN 电量"
        case .hidBattery: return "标准 HID 电量"
        case .bluetoothGatt: return "系统蓝牙电量"
        case .unknown: return "识别 + 手感与映射"
        }
    }

    private func statusColor(_ p: ProtocolSupport) -> Color {
        switch p {
        case .xiaomiX1, .yuemiFFEF, .yuemiFF03, .logitechHidpp, .razerHid, .aulaSC580, .asusRog, .corsairBragi, .hyperxNgenuity, .wlmouseFeature, .steelseriesHid, .compxVgn, .bluetoothGatt:
            return Color(red: 0.16, green: 0.72, blue: 0.32)
        case .hidBattery:
            return .accentColor
        case .unknown:
            return .secondary
        }
    }
}
