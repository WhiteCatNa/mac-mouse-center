import SwiftUI
import XiaomiMouseCore

/// Tab 1 overview summary card for external keyboards, mirroring the generic mouse overview card
/// while providing a one-click jump into Tab 2's dedicated keyboard feel & key-mapping view.
struct KeyboardOverviewCard: View {
    let device: DeviceReport
    @ObservedObject var store: MouseStore
    let onOpenFeelTab: () -> Void

    var body: some View {
        let mod = store.keyboardModifierProfile(for: device)
        let sys = store.systemKeyboardSettings

        AppleGroupedCard(padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    AppleSettingsIcon(
                        symbol: "keyboard.badge.ellipsis",
                        topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                        bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("外接键盘模式（\(device.brandName)）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(device.modelNote)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 6) {
                    AppleStatusPill(
                        icon: "command",
                        text: mod.swapOptionAndCommand ? "Win 布局已开" : "macOS 原生布局",
                        tint: mod.swapOptionAndCommand ? .accentColor : .secondary
                    )
                    AppleStatusPill(
                        icon: "capslock.fill",
                        text: "Caps: \(mod.capsLockAction.shortLabel)",
                        tint: mod.capsLockAction == .defaultAction ? .secondary : Color(red: 0.56, green: 0.24, blue: 0.85)
                    )
                    AppleStatusPill(
                        icon: "hare.fill",
                        text: "重复 \(String(sys.keyRepeat))",
                        tint: .secondary
                    )
                }

                HStack {
                    Text("仅对该外接键盘生效，与鼠标手感和滚轮设置完全隔离。")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(action: onOpenFeelTab) {
                        Text("前往键盘手感与映射")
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
}

/// Tab 2 dedicated feel & key-mapping view shown whenever an external keyboard is selected.
/// Completely separated from mouse wheel / side-button / pointer acceleration controls.
struct KeyboardFeelAndMappingTabView: View {
    let device: DeviceReport
    @ObservedObject var store: MouseStore

    var body: some View {
        let mod = store.keyboardModifierProfile(for: device)
        let isScoped = !(device.vid == 0 && device.pid == 0)

        VStack(alignment: .leading, spacing: 14) {
            AppleGroupedCard(padding: 12) {
                HStack(spacing: 10) {
                    AppleSettingsIcon(
                        symbol: "keyboard.fill",
                        topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                        bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("多键盘独立键位记忆")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(isScoped
                             ? "当前已绑定「\(device.displayName)」· 键位映射仅作用于此外接键盘，不影响内置键盘与鼠标"
                             : "当前已绑定「\(device.displayName)」· 内核级实时映射，免辅助功能权限")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    AppleStatusPill(
                        icon: mod.isDefault ? "checkmark.circle.fill" : "slider.horizontal.3",
                        text: mod.isDefault ? "默认" : "已自定义",
                        tint: mod.isDefault ? .secondary : .accentColor
                    )
                }
            }

            KeyboardSettingsPanel(device: device, store: store)
        }
    }
}

/// Apple System Settings style panel for ALL external USB / 2.4G / Bluetooth keyboards.
/// Uses macOS kernel-level `hidutil` UserKeyMapping (scoped per keyboard VID:PID, zero Accessibility permissions)
/// plus live macOS key-repeat / hold-repeat / F1-F12 preferences.
struct KeyboardSettingsPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let device: DeviceReport
    @ObservedObject var store: MouseStore

    private let repeatPresets: [(label: String, value: Int)] = [
        ("极速", 1),
        ("很快", 2),
        ("较快", 4),
        ("标准", 6)
    ]

    private let delayPresets: [(label: String, value: Int)] = [
        ("极短", 10),
        ("较短", 15),
        ("标准", 25),
        ("较长", 35)
    ]

    var body: some View {
        let mod = store.keyboardModifierProfile(for: device)
        let sys = store.systemKeyboardSettings
        let isScoped = !(device.vid == 0 && device.pid == 0)

        VStack(alignment: .leading, spacing: 14) {
            // Card 1: Per-Keyboard Modifier Remapping (hidutil kernel-level, zero permissions)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    AppleSectionTitle(text: isScoped ? "外接键盘键位适配（不影响内置键盘）" : "外接键盘键位适配（内核级实时映射）")
                    Spacer()
                    if !mod.isDefault {
                        Button(action: { store.applyKeyboardModifiers(.macOSDefault, for: device) }) {
                            Text("恢复默认")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 6)
                    }
                }

                AppleGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        // Windows Alt <-> Command Swap
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "command",
                                topColor: Color(red: 0.22, green: 0.60, blue: 1.00),
                                bottomColor: Color(red: 0.00, green: 0.48, blue: 1.00)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Windows 键盘布局（互换 Alt ↔ Win）")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("将物理 Alt 映射为 ⌘ Command，Win 映射为 ⌥ Option")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { mod.swapOptionAndCommand },
                                set: { val in
                                    var next = mod
                                    next.swapOptionAndCommand = val
                                    store.applyKeyboardModifiers(next, for: device)
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)

                        // Caps Lock Remap
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "capslock.fill",
                                topColor: Color(red: 0.72, green: 0.36, blue: 0.96),
                                bottomColor: Color(red: 0.56, green: 0.24, blue: 0.85)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Caps Lock 键功能")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("可改为 Control / Escape（编码与 Vim 必备）或禁用")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Menu {
                                ForEach(CapsLockAction.allCases) { act in
                                    Button(action: {
                                        var next = mod
                                        next.capsLockAction = act
                                        store.applyKeyboardModifiers(next, for: device)
                                    }) {
                                        if act == mod.capsLockAction {
                                            Label(act.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(act.displayName)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(mod.capsLockAction.shortLabel)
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
                        .padding(.vertical, 10)
                    }
                }

                Text("基于 macOS 原生 hidutil 内核级键位映射，无需辅助功能权限，应用重启或键盘重新连接后自动恢复。")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
            }

            // Card 2: Universal macOS Typing Responsiveness & Function Keys
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    AppleSectionTitle(text: "打字响应与功能键（全键盘通用）")
                    Spacer()
                    Button(action: { store.resetKeyboardSettings(for: device) }) {
                        Text("恢复默认")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 6)
                }

                AppleGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        // Key Repeat Speed
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 10) {
                                AppleSettingsIcon(
                                    symbol: "hare.fill",
                                    topColor: Color(red: 0.22, green: 0.80, blue: 0.42),
                                    bottomColor: Color(red: 0.14, green: 0.66, blue: 0.30)
                                )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("按键重复速度（KeyRepeat）")
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text("突破系统设置上限，支持「极速 1」高频连击")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(String(sys.keyRepeat))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.accentColor)
                            }
                            segmentedPresetRail(presets: repeatPresets, current: sys.keyRepeat) { v in
                                store.applyKeyboardRepeat(v)
                            }
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)

                        // Initial Key Repeat Delay
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 10) {
                                AppleSettingsIcon(
                                    symbol: "timer",
                                    topColor: Color(red: 0.24, green: 0.78, blue: 0.88),
                                    bottomColor: Color(red: 0.10, green: 0.58, blue: 0.76)
                                )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("重复前等待延迟")
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text("长按方向键或退格键开始连续触发的延迟")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(String(sys.initialKeyRepeat))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.primary)
                            }
                            segmentedPresetRail(presets: delayPresets, current: sys.initialKeyRepeat) { v in
                                store.applyKeyboardDelay(v)
                            }
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)

                        // Press-and-Hold Continuous Repeat
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "repeat",
                                topColor: Color(red: 1.00, green: 0.64, blue: 0.10),
                                bottomColor: Color(red: 0.94, green: 0.45, blue: 0.04)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("长按连续输入（关闭重音弹窗）")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("长按字母键连续输出字符，适合编程与 Vim（新开应用生效）")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { sys.pressAndHoldRepeat },
                                set: { store.applyKeyboardHoldRepeat($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)

                        AppleInsetDivider(leadingInset: 49)

                        // F1-F12 Standard Function Keys
                        HStack(spacing: 10) {
                            AppleSettingsIcon(
                                symbol: "fn",
                                topColor: Color(red: 0.42, green: 0.40, blue: 0.96),
                                bottomColor: Color(red: 0.32, green: 0.29, blue: 0.85)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("将 F1–F12 用作标准功能键")
                                    .font(.system(size: 12.5, weight: .medium))
                                Text("开启后直接按 F1–F12 触发快捷键，按 Fn+F 触发媒体键")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { sys.fnStandardFunctionKeys },
                                set: { store.applyKeyboardFnStandard($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private func segmentedPresetRail(
        presets: [(label: String, value: Int)],
        current: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(presets, id: \.value) { p in
                let selected = (current == p.value)
                Button(action: { onSelect(p.value) }) {
                    Text("\(p.label) (\(String(p.value)))")
                        .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selected ? Color.accentColor : Color.clear)
                        )
                        .foregroundColor(selected ? .white : .primary.opacity(0.84))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.055))
        )
    }
}
