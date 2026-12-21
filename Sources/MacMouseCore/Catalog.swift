import Foundation

public enum DeviceConnectionKind: String, Codable {
    case usbWired = "USB 有线"
    case receiver24G = "2.4G 接收器"
    case bluetooth = "蓝牙"
    case usbComposite = "USB 复合设备（模式待确认）"
    case unknown = "未知"
}

public enum ProtocolSupport: String, Codable {
    case xiaomiX1 = "xiaomi_x1"           // 小米 G-HUB X1/X2 系列: MI_02 0xFFFF, 无 RID, 64B Feature + 16-bit 校验和
    case yuemiFFEF = "yuemi_ffef"         // 小米 G-HUB M002: 0xFFEF, Report ID 5, 64B Feature
    case yuemiFF03 = "yuemi_ff03"         // 小米 G-HUB M001: 0xFF03, 无 Report ID, 32B Output/Input
    case logitechHidpp = "logitech_hidpp" // 罗技 HID++ 2.0: 0xFF00, RID 0x11, 20B Output/Input
    case razerHid = "razer_hid"             // 雷蛇 OpenRazer: 90B Feature Report + XOR CRC
    case aulaSC580 = "aula_sc580"           // 狼蛛 AULA SC580 (088D:062E / 089D:062F): 0xFF02 32B Output/Input
    case asusRog = "asus_rog"               // 华硕 ROG / TUF (0x0B05): 0x12 0x07 64B Output/Input
    case corsairBragi = "corsair_bragi"     // 海盗船 Slipstream / Bragi (0x1B1C): 0xFF42 0x08/0x09 0x02 0x0F/0x10
    case hyperxNgenuity = "hyperx_ngenuity" // HyperX NGENUITY (0x03F0 / 0x0951): 0x50/0x51 64B Output/Input
    case wlmouseFeature = "wlmouse_feature" // WLmouse / G-Wolves 64B Feature (0x361D / 0x33E4): 0x83
    case steelseriesHid = "steelseries"     // 赛睿 Aerox / Prime Wireless: 0xD2 / 0x92 电量
    case compxVgn = "compx_vgn"             // CompX 生态 (VGN / VXE / ATK / 迈从 / Pulsar / Hitscan / Lamzu / G-Wolves 8K): 0xFF02 RID 0x08 17B
    case hidBattery = "standard_hid"      // 标准 HID Battery / 系统 BatteryPercent
    case bluetoothGatt = "bluetooth_gatt" // 蓝牙系统上报电量
    case unknown = "unknown"              // 通用 HID 鼠标（支持系统级指针/滚轮调参）
}

public enum MouseVendorCatalog {
    public static let logitechVID = 0x046D
    public static let appleVID = 0x05AC
    public static let razerVID = 0x1532
    public static let steelseriesVID = 0x1038
    public static let asusVID = 0x0B05
    public static let corsairVID = 0x1B1C
    public static let hyperxVIDs: Set<Int> = [0x03F0, 0x0951]
    public static let wlmouseFeatureVIDs: Set<Int> = [0x361D, 0x33E4]
    public static let compxVIDs: Set<Int> = [0x3554, 0x373B, 0x3770, 0x33E4, 0x3057, 0x361D, 0x3710, 0x1050]

    public static let knownVendors: [Int: String] = [
        0x2717: "小米 (Xiaomi)",
        0x3282: "小米 OEM",
        0x05AC: "Apple",
        0x046D: "罗技 (Logitech)",
        0x1532: "雷蛇 (Razer)",
        0x1038: "赛睿 (SteelSeries)",
        0x1B1C: "海盗船 (Corsair)",
        0x24AE: "雷柏 (Rapoo)",
        0x045E: "微软 (Microsoft)",
        0x0B05: "华硕 (ASUS ROG)",
        0x3434: "Keychron",
        0x19F5: "NuPhy",
        0x31E3: "Wooting",
        0x0853: "HHKB / Topre (PFU)",
        0x04FE: "PFU / HHKB",
        0x320F: "Akko / MonsGeek",
        0x28DA: "RK (Royal Kludge)",
        0x342D: "MelGeek",
        0x359B: "Lofree (洛斐)",
        0xFEED: "QMK / VIA 客制化键盘",
        0x3297: "ZSA (Moonlander / Voyager)",
        0x16C0: "QMK / Teensy 客制化",
        0x3151: "易兆无线 (YICHIP)",
        0x088D: "狼蛛 (AULA)",
        0x089D: "狼蛛 (AULA)",
        0x3554: "CompX (VGN / ATK / 迈从 / 狼蛛)",
        0x373B: "迈从 / ATK",
        0x25A7: "Areson (达尔优 / 狼蛛 / RK)",
        0x258A: "SINO WEALTH (黑爵 / 达摩鲨)",
        0x1BCF: "Sunplus (通用电竞外设)",
        0x093A: "PixArt (原相)",
        0x1915: "Nordic (无线外设)",
        0x0951: "HyperX",
        0x1E7D: "冰豹 (ROCCAT)",
        0x2DC8: "八位堂 (8BitDo)",
        0x1EA7: "旋刚 / 通用 2.4G",
        0x04D9: "合泰 / Ducky / Filco (Holtek)",
        0x04F2: "群光 (Chicony)",
        0x17EF: "联想 (Lenovo)",
        0x413C: "戴尔 (Dell)",
        0x03F0: "惠普 / HyperX",
        0x12D1: "华为 (Huawei)",
        0x04E8: "三星 / 通用蓝牙外设",
        0x260D: "卓威 (ZOWIE / BenQ)",
        0x3057: "Pulsar / VAXEE",
        0x3367: "Endgame Gear",
        0x361D: "WLMOUSE",
        0x33E4: "G-Wolves",
        0x3770: "Hitscan",
        0x3710: "ATK / VXE",
        0x3644: "Scyrox",
        0x22D4: "Finalmouse",
        0x1E71: "NZXT",
        0x046A: "Cherry (樱桃)",
        0x1D57: "英菲克 / Attack Shark",
        0x2EA8: "Ninjutso",
        0x352D: "Waizowl",
        0x1050: "Lamzu / 通用",
        0x0C45: "Microdia / RK",
        0x062A: "MosArt (通用 2.4G 鼠)",
        0x1C4F: "SiGma Micro",
        0x0461: "Primax",
        0x04B4: "Cypress"
    ]

    public static func brandName(vid: Int, manufacturer: String, product: String = "") -> String {
        let prodLower = product.lowercased()
        let manufLower = manufacturer.lowercased()
        if prodLower.contains("aula") || prodLower.contains("sc580") {
            return "狼蛛 (AULA)"
        }
        if manufLower.contains("yichip") || (vid == 0x04E8 && prodLower.contains("qwerty")) {
            return "易兆无线 (YICHIP)"
        }
        if let mapped = knownVendors[vid] {
            return mapped
        }
        let trimmed = manufacturer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.lowercased() == "manufacturer" {
            if vid == 0 {
                if prodLower.contains("logi") || prodLower.contains("mx ") { return "罗技 (Logitech)" }
                if prodLower.contains("razer") { return "雷蛇 (Razer)" }
                if prodLower.contains("xiaomi") || prodLower.contains("mi ") { return "小米 (Xiaomi)" }
                return "蓝牙无线外设"
            }
            return String(format: "HID 厂商 0x%04X", vid)
        }
        return trimmed
    }

    /// Classifies an HID device group as `.mouse` or `.keyboard`.
    /// Distinguishes keyboard-first 2.4G combo receivers (e.g. YICHIP 3151:3020 where `if0` is Keyboard
    /// and `if1` is Mouse/Consumer) from gaming mice whose `if0` is Mouse and `if1` is a macro keyboard.
    public static func classifyDeviceCategory(
        vid: Int,
        pid: Int,
        manufacturer: String,
        product: String,
        hasMouseInterface: Bool,
        hasKeyboardInterface: Bool,
        hasPrimaryKeyboardInterface: Bool,
        isKnownXiaomiMouse: Bool
    ) -> DeviceCategory {
        let prodLower = product.lowercased()
        let looksExplicitlyLikeKeyboard = prodLower.contains("keyboard")
            || prodLower.contains("qwerty")
            || prodLower.contains("keychron")
            || prodLower.contains("nuphy")
            || prodLower.contains("hhkb")
            || prodLower.contains("wooting")
            || prodLower.contains("mx keys")
        let looksExplicitlyLikeMouse = isKnownXiaomiMouse
            || prodLower.contains("mouse")
            || prodLower.contains("mice")
            || prodLower.contains("sc580")
            || isAulaSC580(vid: vid, pid: pid)
            || (isLogitech(vid) && hasMouseInterface && !looksExplicitlyLikeKeyboard)

        if hasKeyboardInterface && !looksExplicitlyLikeMouse {
            if looksExplicitlyLikeKeyboard || hasPrimaryKeyboardInterface || !hasMouseInterface {
                return .keyboard
            }
        }
        return (hasMouseInterface || isKnownXiaomiMouse) ? .mouse : .keyboard
    }

    public static func isAulaSC580(vid: Int, pid: Int) -> Bool {
        (vid == 0x088D && pid == 0x062E) || (vid == 0x089D && pid == 0x062F)
    }

    public static func isAulaSC580Bluetooth(product: String) -> Bool {
        product.lowercased().contains("sc580")
    }

    public static func isLogitech(_ vid: Int) -> Bool {
        vid == logitechVID
    }

    public static func isRazer(_ vid: Int) -> Bool {
        vid == razerVID
    }

    public static func isSteelSeries(_ vid: Int) -> Bool {
        vid == steelseriesVID
    }

    public static func isCompxVgn(_ vid: Int) -> Bool {
        compxVIDs.contains(vid)
    }

    public static func isAsusRog(_ vid: Int) -> Bool {
        vid == asusVID
    }

    public static func isCorsair(_ vid: Int) -> Bool {
        vid == corsairVID
    }

    public static func isHyperX(vid: Int, product: String) -> Bool {
        if vid == 0x0951 { return true }
        if vid == 0x03F0 {
            let p = product.lowercased()
            return p.contains("hyperx") || p.contains("pulsefire") || p.contains("haste") || p.contains("dart") || p.contains("saga")
        }
        return false
    }

    public static func isWlmouseOrGWolves(_ vid: Int) -> Bool {
        wlmouseFeatureVIDs.contains(vid)
    }
}

public struct XiaomiModelInfo: Codable, Equatable {
    public let vid: Int
    public let pid: Int
    public let displayName: String
    public let connectionHint: DeviceConnectionKind
    public let protocolSupport: ProtocolSupport
    public let note: String

    public init(
        vid: Int = 0x2717,
        pid: Int,
        displayName: String,
        connectionHint: DeviceConnectionKind,
        protocolSupport: ProtocolSupport,
        note: String
    ) {
        self.vid = vid
        self.pid = pid
        self.displayName = displayName
        self.connectionHint = connectionHint
        self.protocolSupport = protocolSupport
        self.note = note
    }
}

public enum XiaomiCatalog {
    public static let xiaomiVID = 0x2717
    public static let x1OemVID = 0x3282

    public static let knownModels: [Int: XiaomiModelInfo] = [
        // 小米鼠标 X1 系列（PAW3395 + 海思 BS25，Xiaomi G-HUB X1 官方只读协议）
        0x50A5: XiaomiModelInfo(
            pid: 0x50A5,
            displayName: "XiaoMi Mouse X1",
            connectionHint: .receiver24G,
            protocolSupport: .xiaomiX1,
            note: "已支持官方只读协议（MI_02 0xFFFF 64B Feature）：电量、充电状态、固件版本、回报率与当前 DPI。"
        ),
        0x50A6: XiaomiModelInfo(
            pid: 0x50A6,
            displayName: "XiaoMi Mouse X1",
            connectionHint: .usbWired,
            protocolSupport: .xiaomiX1,
            note: "已支持官方只读协议（MI_02 0xFFFF 64B Feature）：电量、充电状态、固件版本、回报率与当前 DPI。"
        ),
        0x50A7: XiaomiModelInfo(
            pid: 0x50A7,
            displayName: "XiaoMi Mouse X1 / X2 系列",
            connectionHint: .receiver24G,
            protocolSupport: .xiaomiX1,
            note: "已支持官方只读协议（MI_02 0xFFFF 64B Feature）：电量、充电状态、固件版本、回报率与当前 DPI。"
        ),
        0x50A8: XiaomiModelInfo(
            pid: 0x50A8,
            displayName: "XiaoMi Mouse X1 / X2 系列",
            connectionHint: .usbWired,
            protocolSupport: .xiaomiX1,
            note: "已支持官方只读协议（MI_02 0xFFFF 64B Feature）：电量、充电状态、固件版本、回报率与当前 DPI。"
        ),

        // 小米电竞鼠标 2（G-HUB M002，官方协议已实锤）
        0x5110: XiaomiModelInfo(
            pid: 0x5110,
            displayName: "小米电竞鼠标 2 (Xiaomi Gaming Mouse 2)",
            connectionHint: .usbWired,
            protocolSupport: .yuemiFFEF,
            note: "已支持只读电量、充电状态、温度、固件版本、序列号读取（0xFFEF Feature Report ID 5）。"
        ),
        0x5111: XiaomiModelInfo(
            pid: 0x5111,
            displayName: "小米电竞鼠标 2 (Xiaomi Gaming Mouse 2)",
            connectionHint: .receiver24G,
            protocolSupport: .yuemiFFEF,
            note: "已支持只读电量、充电状态、温度、固件版本、序列号读取（0xFFEF Feature Report ID 5）。"
        ),

        // 小米无线鼠标 4 Pro（G-HUB M001，官方协议已公开）
        0x50FC: XiaomiModelInfo(
            pid: 0x50FC,
            displayName: "小米无线鼠标 4 Pro (Xiaomi Wireless Mouse 4 Pro)",
            connectionHint: .receiver24G,
            protocolSupport: .yuemiFF03,
            note: "已支持只读电量与状态字节读取（0xFF03 Output/Input 32B，CMD 0x16）。"
        ),

        // 其他已知小米鼠标 / 键鼠套装接收器（识别 + HID 诊断 + 系统电量检查）
        0x003B: XiaomiModelInfo(
            pid: 0x003B,
            displayName: "小米无线鼠标（初代）",
            connectionHint: .receiver24G,
            protocolSupport: .hidBattery,
            note: "仅识别与标准 HID 检查；干电池版通常不通过接收器上报精确电量。"
        ),
        0x5013: XiaomiModelInfo(
            pid: 0x5013,
            displayName: "小米无线鼠标 / 双模静音版",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别 2.4G 接收器（含 FF01 接口），暂无公开电量查询帧。"
        ),
        0x5016: XiaomiModelInfo(
            pid: 0x5016,
            displayName: "小米无线鼠标 Lite",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别接收器；若使用干电池通常无接收器电量回传。"
        ),
        0x503A: XiaomiModelInfo(
            pid: 0x503A,
            displayName: "小米无线鼠标 Lite 2",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别接收器，暂无公开电量查询帧。"
        ),
        0x503E: XiaomiModelInfo(
            pid: 0x503E,
            displayName: "小米无线鼠标 Lite（修订版）",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别接收器，暂无公开电量查询帧。"
        ),
        0x503F: XiaomiModelInfo(
            pid: 0x503F,
            displayName: "小米无线键鼠套装",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别套装接收器（含 FF01 接口），暂无公开电量查询帧。"
        ),
        0x5055: XiaomiModelInfo(
            pid: 0x5055,
            displayName: "小米无线键鼠套装 2",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别套装接收器，暂无公开电量查询帧。"
        ),
        0x5070: XiaomiModelInfo(
            pid: 0x5070,
            displayName: "小米无线鼠标 3 缤纷版",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别接收器（含 FFEF/FF01/FF02 接口）；如确认支持 Report ID 5 可用 --probe-experimental 测试。"
        ),
        0x5091: XiaomiModelInfo(
            pid: 0x5091,
            displayName: "小米无线鼠标接收器 (5091)",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别接收器（含 FFEF/FF01/FF02 接口），暂无公开确认的查询帧。"
        ),
        0x5094: XiaomiModelInfo(
            pid: 0x5094,
            displayName: "小米无线鼠标接收器 (5094)",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别接收器（含 FF01/FF02 接口），暂无公开电量查询帧。"
        ),
        0x50D6: XiaomiModelInfo(
            pid: 0x50D6,
            displayName: "小米无线键鼠套装 舒适版",
            connectionHint: .receiver24G,
            protocolSupport: .unknown,
            note: "已识别套装接收器（含 FFEF 接口），暂无公开确认的查询帧。"
        ),
    ]

    public static func lookup(vid: Int, pid: Int) -> XiaomiModelInfo? {
        if vid == xiaomiVID {
            return knownModels[pid]
        }
        if vid == x1OemVID && pid == 0x0006 {
            return XiaomiModelInfo(
                vid: x1OemVID,
                pid: 0x0006,
                displayName: "XiaoMi Mouse X1 / X2 (OEM)",
                connectionHint: .usbComposite,
                protocolSupport: .xiaomiX1,
                note: "已支持官方只读协议（MI_02 0xFFFF 64B Feature）。"
            )
        }
        return nil
    }

    public static func isLikelyXiaomiMouse(
        vid: Int,
        pid: Int,
        manufacturer: String,
        product: String,
        isMouseLike: Bool
    ) -> Bool {
        if vid == xiaomiVID || (vid == x1OemVID && pid == 0x0006) {
            return true
        }
        let combined = "\(manufacturer) \(product)".lowercased()
        let brandHit = combined.contains("xiaomi")
            || combined.contains("xiaomimouse")
            || combined.contains("小米")
            || combined.contains("yuemi")
            || combined.hasPrefix("mi mouse")
            || combined.contains(" mi mouse")
            || combined.hasPrefix("mi wireless mouse")
            || combined.contains("mi silent mouse")
            || combined.contains("mi portable mouse")
            || combined.contains("mi dual mode")
            || combined.contains("mi gaming mouse")
        return brandHit && isMouseLike
    }
}
