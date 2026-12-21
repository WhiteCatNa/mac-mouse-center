import SwiftUI
import MacMouseCore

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
        .onValueChange(of: store.systemSettings) { _ in syncFromStore() }
    }

    private func syncFromStore() {
        speedDraft = store.systemSettings.trackingSpeed
        scrollDraft = store.systemSettings.scrollSpeed
        clickDraft = store.systemSettings.doubleClickInterval
    }
}
