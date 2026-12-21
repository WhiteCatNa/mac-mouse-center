import SwiftUI
import MacMouseCore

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
