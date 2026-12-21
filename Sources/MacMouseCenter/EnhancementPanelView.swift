import SwiftUI
import MacMouseCore

/// Apple Battery Settings style sparkline chart + runtime estimate card.
struct BatteryTrendCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let samples: [BatterySample]
    let estimate: RuntimeEstimate?
    let currentPercent: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: "电量走势与续航估算")
            AppleGroupedCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "chart.xyaxis.line",
                            topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                            bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(estimate?.summaryText ?? "正在持续记录电量趋势")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(2)
                            Text("已记录 \(String(samples.count)) 个电量采样点 · 自动本地存档")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }

                    sparklineView
                        .frame(height: 58)
                        .padding(.top, 2)
                }
            }
        }
    }

    private var sparklineView: some View {
        GeometryReader { geo in
            let pts: [BatterySample] = samples.count >= 2
                ? Array(samples.suffix(36))
                : [
                    BatterySample(timestamp: 0, percent: currentPercent, isCharging: false),
                    BatterySample(timestamp: 1, percent: currentPercent, isCharging: false)
                ]
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height - 14, 1)
            let accent = Color(red: 0.20, green: 0.78, blue: 0.35)

            ZStack(alignment: .bottomLeading) {
                // Subtle horizontal reference grid (0% / 50% / 100%)
                VStack {
                    Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5)
                    Spacer()
                    Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5)
                    Spacer()
                    Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5)
                }
                .frame(height: h)
                .padding(.bottom, 14)

                // Area fill
                Path { path in
                    for (idx, s) in pts.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(max(pts.count - 1, 1))
                        let y = h * (1.0 - CGFloat(s.percent) / 100.0)
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: h))
                            path.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(colorScheme == .dark ? 0.32 : 0.24), accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .padding(.bottom, 14)

                // Smooth curve stroke
                Path { path in
                    for (idx, s) in pts.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(max(pts.count - 1, 1))
                        let y = h * (1.0 - CGFloat(s.percent) / 100.0)
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .padding(.bottom, 14)

                // X-axis caption
                HStack {
                    Text(timeRangeStartLabel(pts.first))
                    Spacer()
                    let lo = pts.map(\.percent).min() ?? currentPercent
                    let hi = pts.map(\.percent).max() ?? currentPercent
                    Text("区间 \(String(lo))% – \(String(hi))%")
                    Spacer()
                    Text("现在 \(String(currentPercent))%")
                }
                .font(.system(size: 9.5, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.secondary)
            }
        }
    }

    private func timeRangeStartLabel(_ sample: BatterySample?) -> String {
        guard let sample, sample.timestamp > 100 else { return "初始采样" }
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: Date(timeIntervalSince1970: sample.timestamp))
    }
}

/// Tab 2: Universal feel, independent wheel reverse/smooth scroll, side-button remapping, and per-mouse feel profiles.
struct FeelAndMappingTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: MouseStore
    @State private var multDraft: Double = 1.0
    @State private var customBundleIDDraft: String = ""

    private let appExclusionPresets: [(name: String, bundleID: String)] = [
        ("Blender", "org.blenderfoundation.blender"),
        ("AutoCAD", "com.autodesk.AutoCAD"),
        ("Parallels Desktop", "com.parallels.desktop.console"),
        ("Windows App / RDP", "com.microsoft.rdc.macos"),
        ("VMware Fusion", "com.vmware.fusion"),
        ("Figma", "com.figma.Desktop"),
        ("Steam", "com.valvesoftware.steam")
    ]

    var body: some View {
        let enh = store.preferences.eventEnhancement

        VStack(alignment: .leading, spacing: 14) {
            perMouseProfileCard

            // Feature 1: Independent Mouse Wheel Reverse + Smooth Scroll
            VStack(alignment: .leading, spacing: 6) {
                AppleSectionTitle(text: "外接鼠标滚轮增强（不影响触控板）")
                AppleGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        if enh.requiresEventTap && !store.isAccessibilityTrusted {
                            accessibilityBanner
                            AppleInsetDivider()
                        }

                        // Reverse wheel toggle
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "arrow.up.arrow.down.circle.fill",
                                topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                                bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("独立反转外接鼠标滚轮")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("仅反转物理鼠标滚轮，Mac 触控板保持自然滚动")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { enh.reverseMouseWheel },
                                set: { val in
                                    store.updateEventEnhancement({ $0.reverseMouseWheel = val },
                                                                 feedback: val ? "已开启鼠标滚轮独立反向" : "已关闭鼠标滚轮独立反向")
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)

                        // Smooth scroll toggle
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "wind",
                                topColor: Color(red: 0.24, green: 0.78, blue: 0.88),
                                bottomColor: Color(red: 0.10, green: 0.58, blue: 0.76)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("120Hz 平滑滚动（Mos 风格）")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("将分段式滚轮转为丝滑连续缓动动画")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { enh.smoothScroll },
                                set: { val in
                                    store.updateEventEnhancement({ $0.smoothScroll = val },
                                                                 feedback: val ? "已开启 120Hz 平滑滚动" : "已关闭平滑滚动")
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)

                        // Scroll multiplier slider
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 10) {
                                AppleSettingsIcon(
                                    symbol: "gauge.with.needle.fill",
                                    topColor: Color(red: 0.72, green: 0.36, blue: 0.96),
                                    bottomColor: Color(red: 0.56, green: 0.24, blue: 0.85)
                                )
                                Text("滚轮步进倍率")
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                Text(String(format: "%.1fx", multDraft))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.accentColor)
                            }
                            Slider(
                                value: $multDraft,
                                in: 0.5...4.0,
                                onEditingChanged: { editing in
                                    if !editing {
                                        let snapped = (multDraft * 10).rounded() / 10
                                        multDraft = snapped
                                        store.updateEventEnhancement({ $0.scrollMultiplier = snapped },
                                                                     feedback: String(format: "滚轮倍率设为 %.1fx", snapped))
                                    }
                                }
                            )
                            .padding(.leading, 36)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                    }
                }
            }

            // Feature 2: Global Side & Middle Button Remapping
            VStack(alignment: .leading, spacing: 6) {
                AppleSectionTitle(text: "侧键与中键全局映射（全鼠标通用）")
                AppleGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        buttonMappingRow(
                            symbol: "arrow.uturn.backward.circle.fill",
                            topColor: Color(red: 1.00, green: 0.64, blue: 0.10),
                            bottomColor: Color(red: 0.94, green: 0.45, blue: 0.04),
                            title: "侧键后退（Button 4）",
                            current: enh.backButtonAction
                        ) { action in
                            store.updateEventEnhancement({ $0.backButtonAction = action },
                                                         feedback: "侧键后退 → \(action.shortLabel)")
                        }

                        AppleInsetDivider(leadingInset: 49)

                        buttonMappingRow(
                            symbol: "arrow.uturn.forward.circle.fill",
                            topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                            bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30),
                            title: "侧键前进（Button 5）",
                            current: enh.forwardButtonAction
                        ) { action in
                            store.updateEventEnhancement({ $0.forwardButtonAction = action },
                                                         feedback: "侧键前进 → \(action.shortLabel)")
                        }

                        AppleInsetDivider(leadingInset: 49)

                        buttonMappingRow(
                            symbol: "circle.circle.fill",
                            topColor: Color(red: 0.42, green: 0.40, blue: 0.96),
                            bottomColor: Color(red: 0.32, green: 0.29, blue: 0.85),
                            title: "滚轮中键（Button 3）",
                            current: enh.middleButtonAction
                        ) { action in
                            store.updateEventEnhancement({ $0.middleButtonAction = action },
                                                         feedback: "滚轮中键 → \(action.shortLabel)")
                        }
                    }
                }
            }

            // Feature 2b: Per-App Exclusion List (CAD / 3D / Remote Desktop / Games)
            appExclusionSection(excluded: enh.excludedAppBundleIDs)

            // Feature 5 + Universal macOS System Pointer/Scroll Settings
            SystemMousePanel(store: store)
        }
        .onAppear {
            multDraft = store.preferences.eventEnhancement.scrollMultiplier
            store.refreshAccessibilityState()
        }
        .onValueChange(of: store.preferences.eventEnhancement.scrollMultiplier) { v in
            multDraft = v
        }
    }

    private func appExclusionSection(excluded: [String]) -> some View {
        let running = store.runningUserApps()
        return VStack(alignment: .leading, spacing: 6) {
            AppleSectionTitle(text: L10n.t("按 App 排除清单（CAD / 3D / 远程桌面 / 游戏直通）", "Per-App Exclusion List (Pass-through for CAD / 3D / RDP / Games)"))
            AppleGroupedCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        AppleSettingsIcon(
                            symbol: "app.badge.checkmark.fill",
                            topColor: Color(red: 0.96, green: 0.52, blue: 0.22),
                            bottomColor: Color(red: 0.84, green: 0.34, blue: 0.10)
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L10n.t("滚轮与侧键增强自动直通", "Auto Pass-through in Excluded Apps"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(L10n.t("切到下方应用时自动暂停滚轮反转、平滑滚动与侧键劫持", "Temporarily bypasses wheel & side-button interception when focused"))
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Menu {
                            if !running.isEmpty {
                                Section(L10n.t("当前正在运行的应用", "Running Applications")) {
                                    ForEach(running, id: \.bundleID) { app in
                                        Button(action: { store.addExcludedApp(bundleID: app.bundleID, displayName: app.name) }) {
                                            Text("\(app.name) (\(app.bundleID))")
                                        }
                                    }
                                }
                            }
                            Section(L10n.t("常见专业/游戏软件预设", "Common Presets")) {
                                ForEach(appExclusionPresets, id: \.bundleID) { preset in
                                    Button(action: { store.addExcludedApp(bundleID: preset.bundleID, displayName: preset.name) }) {
                                        Text("\(preset.name) (\(preset.bundleID))")
                                    }
                                }
                            }
                        } label: {
                            Label(L10n.t("添加应用", "Add App"), systemImage: "plus.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.14)))
                                .foregroundColor(.accentColor)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    if excluded.isEmpty {
                        Text(L10n.t("暂无排除应用；点击右上角「添加应用」可直接从正在运行的应用或预设中添加。", "No excluded apps yet. Click Add App to pick from running apps or presets."))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(excluded, id: \.self) { bid in
                                HStack(spacing: 5) {
                                    Text(bid)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 2)
                                    Button(action: { store.removeExcludedApp(bundleID: bid) }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                                )
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        TextField(L10n.t("手动输入 Bundle ID（如 com.autodesk.AutoCAD）", "Enter Bundle ID (e.g. com.autodesk.AutoCAD)"), text: $customBundleIDDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .controlSize(.small)
                        Button(L10n.t("加入", "Add")) {
                            let val = customBundleIDDraft
                            customBundleIDDraft = ""
                            store.addExcludedApp(bundleID: val)
                        }
                        .controlSize(.small)
                        .disabled(customBundleIDDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private var perMouseProfileCard: some View {
        AppleGroupedCard(padding: 12) {
            HStack(spacing: 10) {
                AppleSettingsIcon(
                    symbol: "person.2.crop.square.stack.fill",
                    topColor: Color(red: 0.98, green: 0.40, blue: 0.56),
                    bottomColor: Color(red: 0.86, green: 0.22, blue: 0.38)
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("多鼠标独立手感记忆")
                        .font(.system(size: 12.5, weight: .semibold))
                    if let dev = store.activeDevice, dev.category == .mouse {
                        Text(store.preferences.perMouseProfilesEnabled
                             ? "当前已绑定「\(dev.displayName)」，切鼠标或插拔自动切换"
                             : "已关闭（所有鼠标共用同一套系统手感）")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    } else {
                        Text("按鼠标型号独立保存速度 / 去加速 / 滚轮设置")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.preferences.perMouseProfilesEnabled },
                    set: { store.setPerMouseProfilesEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .foregroundColor(.orange)
                .font(.system(size: 14))
            VStack(alignment: .leading, spacing: 1) {
                Text("需要「辅助功能」权限以接管滚轮与侧键")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("仅在开启上方滚轮/侧键增强时需要；常规电量与调参免权限。")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("前往授权") {
                store.requestAccessibilityPermission()
            }
            .controlSize(.small)
            Button(action: { store.refreshAccessibilityState() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.borderless)
            .help("重新检查授权状态")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.09))
    }

    private func buttonMappingRow(
        symbol: String,
        topColor: Color,
        bottomColor: Color,
        title: String,
        current: MouseButtonAction,
        onSelect: @escaping (MouseButtonAction) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            AppleSettingsIcon(symbol: symbol, topColor: topColor, bottomColor: bottomColor)
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Spacer()
            Menu {
                ForEach(MouseButtonAction.allCases) { action in
                    Button(action: { onSelect(action) }) {
                        if action == current {
                            Label(action.displayName, systemImage: "checkmark")
                        } else {
                            Text(action.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(current.shortLabel)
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
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
    }
}
