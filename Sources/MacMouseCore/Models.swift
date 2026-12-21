import Foundation

public enum DeviceCategory: String, Codable {
    case mouse = "鼠标"
    case keyboard = "键盘"
}

public enum CapsLockAction: String, Codable, CaseIterable, Identifiable {
    case defaultAction = "default"
    case control = "control"
    case escape = "escape"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .defaultAction: return "大小写锁定（默认）"
        case .control: return "Control (⌃)"
        case .escape: return "Escape (⎋)"
        case .disabled: return "禁用防误触"
        }
    }

    public var shortLabel: String {
        switch self {
        case .defaultAction: return "默认"
        case .control: return "Control ⌃"
        case .escape: return "Escape ⎋"
        case .disabled: return "已禁用"
        }
    }
}

/// Per-keyboard kernel-level modifier mapping applied via macOS `hidutil UserKeyMapping` (zero permissions needed).
public struct KeyboardModifierProfile: Codable, Equatable {
    public var swapOptionAndCommand: Bool
    public var capsLockAction: CapsLockAction

    public static let macOSDefault = KeyboardModifierProfile(
        swapOptionAndCommand: false,
        capsLockAction: .defaultAction
    )

    public init(swapOptionAndCommand: Bool = false, capsLockAction: CapsLockAction = .defaultAction) {
        self.swapOptionAndCommand = swapOptionAndCommand
        self.capsLockAction = capsLockAction
    }

    public var isDefault: Bool {
        !swapOptionAndCommand && capsLockAction == .defaultAction
    }

    /// Standard USB HID Usage Page 0x07 (0x700000000 | usage) key mapping table for macOS `hidutil`.
    public func buildHidutilMappings() -> [[String: UInt64]] {
        let capsLock: UInt64 = 0x700000039
        let escapeKey: UInt64 = 0x700000029
        let leftControl: UInt64 = 0x7000000E0
        let leftOption: UInt64 = 0x7000000E2
        let leftCommand: UInt64 = 0x7000000E3
        let rightOption: UInt64 = 0x7000000E6
        let rightCommand: UInt64 = 0x7000000E7
        let noEvent: UInt64 = 0x700000000

        var list: [[String: UInt64]] = []
        if swapOptionAndCommand {
            list.append(["HIDKeyboardModifierMappingSrc": leftOption, "HIDKeyboardModifierMappingDst": leftCommand])
            list.append(["HIDKeyboardModifierMappingSrc": leftCommand, "HIDKeyboardModifierMappingDst": leftOption])
            list.append(["HIDKeyboardModifierMappingSrc": rightOption, "HIDKeyboardModifierMappingDst": rightCommand])
            list.append(["HIDKeyboardModifierMappingSrc": rightCommand, "HIDKeyboardModifierMappingDst": rightOption])
        }
        switch capsLockAction {
        case .defaultAction:
            break
        case .control:
            list.append(["HIDKeyboardModifierMappingSrc": capsLock, "HIDKeyboardModifierMappingDst": leftControl])
        case .escape:
            list.append(["HIDKeyboardModifierMappingSrc": capsLock, "HIDKeyboardModifierMappingDst": escapeKey])
        case .disabled:
            list.append(["HIDKeyboardModifierMappingSrc": capsLock, "HIDKeyboardModifierMappingDst": noEvent])
        }
        return list
    }
}

/// Universal macOS system keyboard responsiveness & function-key preferences.
public struct SystemKeyboardSettings: Codable, Equatable {
    public var keyRepeat: Int              // 1 (fastest) ... 12 (slow), macOS default 6
    public var initialKeyRepeat: Int       // 10 (shortest) ... 68 (longest), macOS default 25
    public var pressAndHoldRepeat: Bool    // true => ApplePressAndHoldEnabled = false (continuous key repeat)
    public var fnStandardFunctionKeys: Bool // true => com.apple.keyboard.fnState = true (F1-F12 standard)

    public static let macOSDefaults = SystemKeyboardSettings(
        keyRepeat: 6,
        initialKeyRepeat: 25,
        pressAndHoldRepeat: false,
        fnStandardFunctionKeys: false
    )

    public init(
        keyRepeat: Int = 6,
        initialKeyRepeat: Int = 25,
        pressAndHoldRepeat: Bool = false,
        fnStandardFunctionKeys: Bool = false
    ) {
        self.keyRepeat = keyRepeat
        self.initialKeyRepeat = initialKeyRepeat
        self.pressAndHoldRepeat = pressAndHoldRepeat
        self.fnStandardFunctionKeys = fnStandardFunctionKeys
    }
}

public struct InterfaceReport: Codable {
    public let interfaceNumber: Int?
    public let primaryUsagePage: Int
    public let primaryUsage: Int
    public let maxInputSize: Int
    public let maxOutputSize: Int
    public let maxFeatureSize: Int
    public let reportIntervalUs: Int?
    public let pollingRateHz: Int?
    public let parsedReports: [ParsedReportSummary]
    public let passiveFeatureSnapshots: [FeatureSnapshot]

    public init(
        interfaceNumber: Int?,
        primaryUsagePage: Int,
        primaryUsage: Int,
        maxInputSize: Int,
        maxOutputSize: Int,
        maxFeatureSize: Int,
        reportIntervalUs: Int?,
        pollingRateHz: Int?,
        parsedReports: [ParsedReportSummary],
        passiveFeatureSnapshots: [FeatureSnapshot]
    ) {
        self.interfaceNumber = interfaceNumber
        self.primaryUsagePage = primaryUsagePage
        self.primaryUsage = primaryUsage
        self.maxInputSize = maxInputSize
        self.maxOutputSize = maxOutputSize
        self.maxFeatureSize = maxFeatureSize
        self.reportIntervalUs = reportIntervalUs
        self.pollingRateHz = pollingRateHz
        self.parsedReports = parsedReports
        self.passiveFeatureSnapshots = passiveFeatureSnapshots
    }
}

public struct FeatureSnapshot: Codable {
    public let reportID: Int
    public let length: Int
    public let allZero: Bool
    public let hex: String

    public init(reportID: Int, length: Int, allZero: Bool, hex: String) {
        self.reportID = reportID
        self.length = length
        self.allZero = allZero
        self.hex = hex
    }
}

public struct ProbeAttempt: Codable {
    public let interfaceLabel: String
    public let transport: String
    public let txName: String
    public let txHex: String
    public let resultStatus: String
    public let rxHex: String?
    public let parsed: BatteryReading?

    public init(
        interfaceLabel: String,
        transport: String,
        txName: String,
        txHex: String,
        resultStatus: String,
        rxHex: String?,
        parsed: BatteryReading?
    ) {
        self.interfaceLabel = interfaceLabel
        self.transport = transport
        self.txName = txName
        self.txHex = txHex
        self.resultStatus = resultStatus
        self.rxHex = rxHex
        self.parsed = parsed
    }
}

public struct DpiStageEntry: Codable, Equatable, Identifiable {
    public var id: Int { stage }
    public let stage: Int
    public var dpiX: Int
    public var dpiY: Int
    public var colorRGB: [UInt8]?
    public var enableSeparateY: Bool?

    public init(
        stage: Int,
        dpiX: Int,
        dpiY: Int,
        colorRGB: [UInt8]? = nil,
        enableSeparateY: Bool? = nil
    ) {
        self.stage = stage
        self.dpiX = dpiX
        self.dpiY = dpiY
        self.colorRGB = colorRGB
        self.enableSeparateY = enableSeparateY
    }
}

public struct OnboardButtonBinding: Codable, Equatable, Identifiable {
    public var id: Int { buttonIndex }
    public let buttonIndex: Int   // 1=Left, 2=Right, 3=Middle, 4=Back, 5=Forward
    public var actionType: UInt8  // 0x01=Mouse, 0x02=Keyboard, 0x03=DPI/Special, 0x00=Disabled
    public var code1: UInt8
    public var code2: UInt8
    public var code3: UInt8

    public init(buttonIndex: Int, actionType: UInt8, code1: UInt8, code2: UInt8 = 0, code3: UInt8 = 0) {
        self.buttonIndex = buttonIndex
        self.actionType = actionType
        self.code1 = code1
        self.code2 = code2
        self.code3 = code3
    }
}

public struct SettingsCapabilities: Codable, Equatable {
    public let supportsPollingRate: Bool
    public let supportedPollingRatesHz: [Int]
    public let supportsDpiStages: Bool
    public let supportsStageSwitch: Bool
    public let dpiMin: Int
    public let dpiMax: Int
    public let dpiStep: Int
    public let supportsSeparateXY: Bool
    public let supportsSleepSettings: Bool
    public let sleepMinSeconds: Int
    public let sleepMaxSeconds: Int
    public let supportsSensorLift: Bool
    public let supportsAngleSnapping: Bool
    public let supportsMotionSync: Bool
    public let supportsRippleControl: Bool
    public let supportsDpiColors: Bool
    public let supportsOnboardButtons: Bool

    public init(
        supportsPollingRate: Bool,
        supportedPollingRatesHz: [Int],
        supportsDpiStages: Bool,
        supportsStageSwitch: Bool,
        dpiMin: Int,
        dpiMax: Int,
        dpiStep: Int,
        supportsSeparateXY: Bool,
        supportsSleepSettings: Bool,
        sleepMinSeconds: Int,
        sleepMaxSeconds: Int,
        supportsSensorLift: Bool,
        supportsAngleSnapping: Bool,
        supportsMotionSync: Bool,
        supportsRippleControl: Bool,
        supportsDpiColors: Bool = false,
        supportsOnboardButtons: Bool = false
    ) {
        self.supportsPollingRate = supportsPollingRate
        self.supportedPollingRatesHz = supportedPollingRatesHz
        self.supportsDpiStages = supportsDpiStages
        self.supportsStageSwitch = supportsStageSwitch
        self.dpiMin = dpiMin
        self.dpiMax = dpiMax
        self.dpiStep = dpiStep
        self.supportsSeparateXY = supportsSeparateXY
        self.supportsSleepSettings = supportsSleepSettings
        self.sleepMinSeconds = sleepMinSeconds
        self.sleepMaxSeconds = sleepMaxSeconds
        self.supportsSensorLift = supportsSensorLift
        self.supportsAngleSnapping = supportsAngleSnapping
        self.supportsMotionSync = supportsMotionSync
        self.supportsRippleControl = supportsRippleControl
        self.supportsDpiColors = supportsDpiColors
        self.supportsOnboardButtons = supportsOnboardButtons
    }

    public static let xiaomiX1 = SettingsCapabilities(
        supportsPollingRate: true,
        supportedPollingRatesHz: [125, 250, 500, 1000, 2000, 4000, 8000],
        supportsDpiStages: true,
        supportsStageSwitch: true,
        dpiMin: 50,
        dpiMax: 26000,
        dpiStep: 50,
        supportsSeparateXY: true,
        supportsSleepSettings: true,
        sleepMinSeconds: 10,
        sleepMaxSeconds: 3600,
        supportsSensorLift: true,
        supportsAngleSnapping: true,
        supportsMotionSync: true,
        supportsRippleControl: true,
        supportsDpiColors: true,
        supportsOnboardButtons: true
    )

    public static let razerHid = SettingsCapabilities(
        supportsPollingRate: true,
        supportedPollingRatesHz: [125, 500, 1000],
        supportsDpiStages: true,
        supportsStageSwitch: false,
        dpiMin: 100,
        dpiMax: 30000,
        dpiStep: 50,
        supportsSeparateXY: true,
        supportsSleepSettings: false,
        sleepMinSeconds: 0,
        sleepMaxSeconds: 0,
        supportsSensorLift: false,
        supportsAngleSnapping: false,
        supportsMotionSync: false,
        supportsRippleControl: false
    )

    public static let aulaSC580 = SettingsCapabilities(
        supportsPollingRate: true,
        supportedPollingRatesHz: [125, 250, 500, 1000],
        supportsDpiStages: true,
        supportsStageSwitch: true,
        dpiMin: 50,
        dpiMax: 12000,
        dpiStep: 50,
        supportsSeparateXY: false,
        supportsSleepSettings: true,
        sleepMinSeconds: 180,
        sleepMaxSeconds: 600,
        supportsSensorLift: false,
        supportsAngleSnapping: false,
        supportsMotionSync: false,
        supportsRippleControl: false
    )

    public static let yuemiFFEF = SettingsCapabilities(
        supportsPollingRate: true,
        supportedPollingRatesHz: [125, 250, 500, 1000, 2000, 4000, 8000],
        supportsDpiStages: true,
        supportsStageSwitch: false,
        dpiMin: 100,
        dpiMax: 6000,
        dpiStep: 50,
        supportsSeparateXY: true,
        supportsSleepSettings: false,
        sleepMinSeconds: 0,
        sleepMaxSeconds: 0,
        supportsSensorLift: false,
        supportsAngleSnapping: false,
        supportsMotionSync: true,
        supportsRippleControl: false
    )

    public static func logitechHidpp(
        supportedRates: [Int],
        supportsDpi: Bool,
        dpiMin: Int,
        dpiMax: Int,
        dpiStep: Int
    ) -> SettingsCapabilities {
        SettingsCapabilities(
            supportsPollingRate: !supportedRates.isEmpty,
            supportedPollingRatesHz: supportedRates,
            supportsDpiStages: supportsDpi,
            supportsStageSwitch: false,
            dpiMin: dpiMin,
            dpiMax: dpiMax,
            dpiStep: max(50, dpiStep),
            supportsSeparateXY: false,
            supportsSleepSettings: false,
            sleepMinSeconds: 0,
            sleepMaxSeconds: 0,
            supportsSensorLift: false,
            supportsAngleSnapping: false,
            supportsMotionSync: false,
            supportsRippleControl: false
        )
    }
}

/// Universal macOS system-level pointer & scroll preferences that apply live to ALL mice.
public struct SystemMouseSettings: Codable, Equatable {
    public var trackingSpeed: Double          // 0.0 ... 3.0 (macOS default ~0.6875)
    public var disableAcceleration: Bool      // true => linear / raw pointer movement
    public var scrollSpeed: Double            // 0.0 ... 1.0 (macOS default ~0.3125)
    public var doubleClickInterval: Double    // 0.2 ... 1.0 seconds (macOS default 0.5)
    public var swapLeftRightButtons: Bool     // false => right-handed, true => left-handed

    public static let macOSDefaults = SystemMouseSettings(
        trackingSpeed: 0.6875,
        disableAcceleration: false,
        scrollSpeed: 0.3125,
        doubleClickInterval: 0.5,
        swapLeftRightButtons: false
    )

    public init(
        trackingSpeed: Double,
        disableAcceleration: Bool,
        scrollSpeed: Double,
        doubleClickInterval: Double,
        swapLeftRightButtons: Bool
    ) {
        self.trackingSpeed = trackingSpeed
        self.disableAcceleration = disableAcceleration
        self.scrollSpeed = scrollSpeed
        self.doubleClickInterval = doubleClickInterval
        self.swapLeftRightButtons = swapLeftRightButtons
    }
}

public struct MouseSettings: Codable, Equatable {
    public let protocolSupport: ProtocolSupport
    public let profileId: Int
    public var pollingRateHz: Int?
    public var activeDpiStage: Int?
    public var activeDpiX: Int?
    public var activeDpiY: Int?
    public var dpiStages: [DpiStageEntry]
    public var autoSleepEnabled: Bool?
    public var sleepTimeSeconds: Int?
    public var liftOffDistanceMm: Int?
    public var angleSnapping: Bool?
    public var motionSync: Bool?
    public var rippleControl: Bool?
    public var m002RateMode: Int?
    public var m002DpiMode: Int?
    public var onboardButtons: [OnboardButtonBinding]
    public let capabilities: SettingsCapabilities

    public init(
        protocolSupport: ProtocolSupport,
        profileId: Int,
        pollingRateHz: Int? = nil,
        activeDpiStage: Int? = nil,
        activeDpiX: Int? = nil,
        activeDpiY: Int? = nil,
        dpiStages: [DpiStageEntry] = [],
        autoSleepEnabled: Bool? = nil,
        sleepTimeSeconds: Int? = nil,
        liftOffDistanceMm: Int? = nil,
        angleSnapping: Bool? = nil,
        motionSync: Bool? = nil,
        rippleControl: Bool? = nil,
        m002RateMode: Int? = nil,
        m002DpiMode: Int? = nil,
        onboardButtons: [OnboardButtonBinding] = [],
        capabilities: SettingsCapabilities
    ) {
        self.protocolSupport = protocolSupport
        self.profileId = profileId
        self.pollingRateHz = pollingRateHz
        self.activeDpiStage = activeDpiStage
        self.activeDpiX = activeDpiX
        self.activeDpiY = activeDpiY
        self.dpiStages = dpiStages
        self.autoSleepEnabled = autoSleepEnabled
        self.sleepTimeSeconds = sleepTimeSeconds
        self.liftOffDistanceMm = liftOffDistanceMm
        self.angleSnapping = angleSnapping
        self.motionSync = motionSync
        self.rippleControl = rippleControl
        self.m002RateMode = m002RateMode
        self.m002DpiMode = m002DpiMode
        self.onboardButtons = onboardButtons
        self.capabilities = capabilities
    }
}

public struct DeviceReport: Codable {
    public let category: DeviceCategory
    public let displayName: String
    public let brandName: String
    public let productString: String
    public let manufacturer: String
    public let vid: Int
    public let pid: Int
    public let bcdDevice: Int?
    public let serialNumber: String?
    public let locationID: Int?
    public let transport: String
    public let connection: DeviceConnectionKind
    public let usbLinkSpeedMbps: Int?
    public let usbPowerAllocatedMa: Int?
    public let protocolSupport: ProtocolSupport
    public let modelNote: String
    public let firmwareVersion: String?
    public let protocolSerial: String?
    public let currentPollingRateHz: Int?
    public let activeDpiX: Int?
    public let activeDpiY: Int?
    public let battery: BatteryReading?
    public let statusMessage: String
    public let interfaces: [InterfaceReport]
    public let experimentalProbes: [ProbeAttempt]
    public let isComboReceiver: Bool

    public init(
        category: DeviceCategory = .mouse,
        displayName: String,
        brandName: String = "",
        productString: String,
        manufacturer: String,
        vid: Int,
        pid: Int,
        bcdDevice: Int?,
        serialNumber: String?,
        locationID: Int?,
        transport: String,
        connection: DeviceConnectionKind,
        usbLinkSpeedMbps: Int?,
        usbPowerAllocatedMa: Int?,
        protocolSupport: ProtocolSupport,
        modelNote: String,
        firmwareVersion: String?,
        protocolSerial: String?,
        currentPollingRateHz: Int? = nil,
        activeDpiX: Int? = nil,
        activeDpiY: Int? = nil,
        battery: BatteryReading?,
        statusMessage: String,
        interfaces: [InterfaceReport],
        experimentalProbes: [ProbeAttempt] = [],
        isComboReceiver: Bool = false
    ) {
        self.category = category
        self.displayName = displayName
        self.brandName = brandName.isEmpty ? MouseVendorCatalog.brandName(vid: vid, manufacturer: manufacturer, product: productString) : brandName
        self.productString = productString
        self.manufacturer = manufacturer
        self.vid = vid
        self.pid = pid
        self.bcdDevice = bcdDevice
        self.serialNumber = serialNumber
        self.locationID = locationID
        self.transport = transport
        self.connection = connection
        self.usbLinkSpeedMbps = usbLinkSpeedMbps
        self.usbPowerAllocatedMa = usbPowerAllocatedMa
        self.protocolSupport = protocolSupport
        self.modelNote = modelNote
        self.firmwareVersion = firmwareVersion
        self.protocolSerial = protocolSerial
        self.currentPollingRateHz = currentPollingRateHz
        self.activeDpiX = activeDpiX
        self.activeDpiY = activeDpiY
        self.battery = battery
        self.statusMessage = statusMessage
        self.interfaces = interfaces
        self.experimentalProbes = experimentalProbes
        self.isComboReceiver = isComboReceiver
    }

    public var supportsSettingsEdit: Bool {
        guard category == .mouse else { return false }
        return protocolSupport == .xiaomiX1
            || protocolSupport == .yuemiFFEF
            || protocolSupport == .logitechHidpp
            || protocolSupport == .razerHid
            || protocolSupport == .aulaSC580
    }
}

public struct ScanResult: Codable {
    public let timestamp: String
    public let devices: [DeviceReport]
    public let otherMouseLikeReceivers: [String]

    public init(timestamp: String, devices: [DeviceReport], otherMouseLikeReceivers: [String]) {
        self.timestamp = timestamp
        self.devices = devices
        self.otherMouseLikeReceivers = otherMouseLikeReceivers
    }
}

public enum TextFormatter {
    public static func render(_ result: ScanResult, verbose: Bool) -> String {
        var lines: [String] = []
        lines.append("全品牌鼠标与键盘外设检测报告  (\(result.timestamp))")
        lines.append(String(repeating: "=", count: 60))
        if result.devices.isEmpty {
            lines.append("未检测到外接鼠标或键盘（USB 有线 / 2.4G 接收器 / 蓝牙外设）。")
            return lines.joined(separator: "\n")
        }

        for (index, dev) in result.devices.enumerated() {
            lines.append("")
            let comboTag = dev.isComboReceiver ? "·键鼠复合" : ""
            lines.append("[\(index + 1)] [\(dev.category.rawValue)\(comboTag)] \(dev.displayName)  [\(dev.brandName)]")
            lines.append(String(format: "    设备标识  : %04X:%04X  (厂商: %@, 产品: %@)", dev.vid, dev.pid, dev.manufacturer, dev.productString))
            lines.append("    连接方式  : \(dev.connection.rawValue) (\(dev.transport))")
            if let bcd = dev.bcdDevice {
                lines.append(String(format: "    USB 版本号: 0x%04X", bcd))
            }
            if let speed = dev.usbLinkSpeedMbps {
                lines.append("    USB 速率  : \(speed) Mb/s")
            }
            if let ma = dev.usbPowerAllocatedMa {
                let watts = String(format: "%.2f", Double(ma) * 5.0 / 1000.0)
                lines.append("    请求供电  : \(ma) mA (约 \(watts) W)  [注意: 这是 USB 声明上限，不代表正在充电]")
            }
            if let loc = dev.locationID {
                lines.append(String(format: "    位置 ID   : 0x%08X", loc))
            }
            if let serial = dev.serialNumber ?? dev.protocolSerial, !serial.isEmpty {
                lines.append("    序列号    : \(serial)")
            }
            if let fw = dev.firmwareVersion {
                lines.append("    固件版本  : \(fw)")
            }
            if let hz = dev.currentPollingRateHz {
                lines.append("    当前回报率: \(hz) Hz")
            } else if let maxHz = dev.interfaces.compactMap(\.pollingRateHz).max() {
                let label = dev.connection == .bluetooth ? "蓝牙回报率" : "USB 轮询率"
                lines.append("    \(label): 最高 \(maxHz) Hz")
            }
            if let dx = dev.activeDpiX {
                if let dy = dev.activeDpiY, dy != dx {
                    lines.append("    当前 DPI  : \(dx) x \(dy)")
                } else {
                    lines.append("    当前 DPI  : \(dx)")
                }
            }

            if let batt = dev.battery {
                let pctText = batt.percent.map { "\($0)%" } ?? "未知"
                lines.append("    电量状态  : \(pctText) · \(batt.chargeState.rawValue)")
                if let temp = batt.temperatureC {
                    lines.append("    电池温度  : \(temp) °C")
                }
                lines.append("    数据来源  : \(batt.source)")
                if let note = batt.note, !note.isEmpty {
                    lines.append("    提示      : \(note)")
                }
            } else {
                lines.append("    电量/充电 : 无法通过当前只读协议确认")
                lines.append("    状态说明  : \(dev.statusMessage)")
            }

            if !dev.modelNote.isEmpty {
                lines.append("    型号备注  : \(dev.modelNote)")
            }

            if verbose || dev.battery == nil {
                lines.append("    HID 接口  : \(dev.interfaces.count) 个")
                for iface in dev.interfaces {
                    let ifLabel = iface.interfaceNumber.map { "if\($0)" } ?? "if?"
                    let hzLabel = iface.pollingRateHz.map { " · 上报上限 \($0) Hz" } ?? ""
                    lines.append(String(format: "      • %@  UP=0x%04X U=0x%04X  in=%d out=%d feat=%d%@",
                                        ifLabel, iface.primaryUsagePage, iface.primaryUsage,
                                        iface.maxInputSize, iface.maxOutputSize, iface.maxFeatureSize, hzLabel))
                    for r in iface.parsedReports {
                        let ridStr = r.reportID.map { String($0) } ?? "无"
                        lines.append("        - ReportID=\(ridStr)  in=\(r.inputBytes)B out=\(r.outputBytes)B feat=\(r.featureBytes)B  (\(r.note))")
                    }
                    for snap in iface.passiveFeatureSnapshots {
                        if snap.allZero {
                            lines.append("        - 只读 GetFeature(RID=\(snap.reportID), \(snap.length)B): 全为 00")
                        } else {
                            lines.append("        - 只读 GetFeature(RID=\(snap.reportID), \(snap.length)B): \(snap.hex)")
                        }
                    }
                }
            }

            if !dev.experimentalProbes.isEmpty {
                lines.append("    实验探测  : \(dev.experimentalProbes.count) 次（仅已知只读查询帧）")
                for p in dev.experimentalProbes {
                    lines.append("      • [\(p.interfaceLabel) / \(p.transport)] \(p.txName)")
                    lines.append("        TX: \(p.txHex)")
                    lines.append("        状态: \(p.resultStatus)")
                    if let rx = p.rxHex {
                        lines.append("        RX: \(rx)")
                    }
                    if let parsed = p.parsed {
                        let pct = parsed.percent.map { "\($0)%" } ?? "未知"
                        lines.append("        解析: \(pct) · \(parsed.chargeState.rawValue) (\(parsed.source))")
                    }
                }
            }
        }

        if !result.otherMouseLikeReceivers.isEmpty {
            lines.append("")
            lines.append("其他已连接的无线接收器/蓝牙输入设备（非小米 VID）：")
            for item in result.otherMouseLikeReceivers {
                lines.append("  - \(item)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func renderSettings(_ settings: MouseSettings, device: DeviceReport) -> String {
        var lines: [String] = []
        lines.append("鼠标参数配置  —  \(device.displayName) (\(String(format: "%04X:%04X", device.vid, device.pid)))")
        lines.append(String(repeating: "=", count: 60))
        lines.append("  配置文件 ID : Profile \(settings.profileId)")
        if let hz = settings.pollingRateHz {
            lines.append("  回报率      : \(hz) Hz")
        }
        if let stage = settings.activeDpiStage {
            let dpiText: String
            if let dx = settings.activeDpiX {
                if let dy = settings.activeDpiY, dy != dx {
                    dpiText = "（当前 \(dx) x \(dy) DPI）"
                } else {
                    dpiText = "（当前 \(dx) DPI）"
                }
            } else {
                dpiText = ""
            }
            lines.append("  当前 DPI 档 : 第 \(stage) 档 \(dpiText)")
        } else if let dx = settings.activeDpiX {
            let dy = settings.activeDpiY ?? dx
            lines.append("  当前 DPI    : \(dx == dy ? "\(dx)" : "\(dx) x \(dy)")")
        }
        if !settings.dpiStages.isEmpty {
            lines.append("  各档位 DPI  :")
            for entry in settings.dpiStages {
                let mark = (settings.activeDpiStage == entry.stage) ? "*" : " "
                let val = entry.dpiX == entry.dpiY ? "\(entry.dpiX)" : "\(entry.dpiX) x \(entry.dpiY)"
                let colorTag: String
                if let rgb = entry.colorRGB, rgb.count == 3 {
                    colorTag = String(format: "  [灯色 #%02X%02X%02X]", rgb[0], rgb[1], rgb[2])
                } else {
                    colorTag = ""
                }
                lines.append("   \(mark) 档位 \(entry.stage): \(val) DPI\(colorTag)")
            }
        }
        if settings.capabilities.supportsSleepSettings {
            let autoText = settings.autoSleepEnabled.map { $0 ? "开启" : "关闭" } ?? "未知"
            let timeText: String = {
                guard let sec = settings.sleepTimeSeconds else { return "未知" }
                if sec % 60 == 0 {
                    return "\(sec) 秒（\(sec / 60) 分钟）"
                }
                return "\(sec) 秒"
            }()
            lines.append("  自动休眠    : \(autoText) · 休眠等待 \(timeText)")
        }
        if settings.capabilities.supportsSensorLift || settings.capabilities.supportsMotionSync {
            var parts: [String] = []
            if let lod = settings.liftOffDistanceMm {
                parts.append("静默高度 LOD=\(lod)mm")
            }
            if let ms = settings.motionSync {
                parts.append("移动同步=\(ms ? "开" : "关")")
            }
            if let angle = settings.angleSnapping {
                parts.append("直线修正=\(angle ? "开" : "关")")
            }
            if let ripple = settings.rippleControl {
                parts.append("波纹控制=\(ripple ? "开" : "关")")
            }
            if !parts.isEmpty {
                lines.append("  传感器设置  : \(parts.joined(separator: " · "))")
            }
        }
        if !settings.onboardButtons.isEmpty {
            lines.append("  板载按键映射:")
            for btn in settings.onboardButtons.sorted(by: { $0.buttonIndex < $1.buttonIndex }) {
                let slotName: String
                switch btn.buttonIndex {
                case 1: slotName = "按键 1 (左键)"
                case 2: slotName = "按键 2 (右键)"
                case 3: slotName = "按键 3 (中键)"
                case 4: slotName = "按键 4 (后退)"
                case 5: slotName = "按键 5 (前进)"
                default: slotName = "按键 \(btn.buttonIndex)"
                }
                let actionDesc: String
                if btn.actionType == 0x00 {
                    actionDesc = "已禁用"
                } else if btn.actionType == 0x01 {
                    switch btn.code1 {
                    case 0x01: actionDesc = "鼠标左键"
                    case 0x02: actionDesc = "鼠标右键"
                    case 0x03: actionDesc = "鼠标中键"
                    case 0x04: actionDesc = "侧键后退"
                    case 0x05: actionDesc = "侧键前进"
                    default: actionDesc = String(format: "鼠标功能 0x%02X", btn.code1)
                    }
                } else {
                    actionDesc = String(format: "自定义 (type=0x%02X, code=0x%02X)", btn.actionType, btn.code1)
                }
                lines.append("    • \(slotName) -> \(actionDesc)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func renderBatteryHistory(_ history: [String: [BatterySample]], filterKey: String? = nil) -> String {
        var lines: [String] = []
        lines.append("鼠标电量历史记录与续航估算")
        lines.append(String(repeating: "=", count: 60))
        let keys = history.keys.sorted().filter { filterKey == nil || $0.caseInsensitiveCompare(filterKey!) == .orderedSame }
        if keys.isEmpty {
            lines.append("暂无本地电量历史记录（连接无线鼠标并扫描后将自动记录）。")
            return lines.joined(separator: "\n")
        }
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        for key in keys {
            guard let samples = history[key], !samples.isEmpty else { continue }
            lines.append("")
            lines.append("设备 \(key)  （共 \(samples.count) 个采样点）")
            if let latest = samples.last {
                let est = BatteryHistoryStore.estimateRuntime(
                    currentPercent: latest.percent,
                    isCharging: latest.isCharging,
                    pollingRateHz: latest.pollingRateHz,
                    samples: samples
                )
                lines.append("  最新电量: \(latest.percent)% · \(latest.isCharging ? "充电中" : "放电中")")
                lines.append("  续航估算: \(est.summaryText)")
            }
            for s in samples.suffix(10) {
                let ts = df.string(from: Date(timeIntervalSince1970: s.timestamp))
                let hz = s.pollingRateHz.map { " · \($0)Hz" } ?? ""
                lines.append("    \(ts)  \(String(format: "%3d%%", s.percent))  [\(s.isCharging ? "充电" : "放电")\(hz)]")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func renderSystemSettings(_ s: SystemMouseSettings) -> String {
        var lines: [String] = []
        lines.append("macOS 通用鼠标系统参数（适用于所有鼠标）")
        lines.append(String(repeating: "=", count: 60))
        lines.append(String(format: "  指针追踪速度  : %.2f (范围 0.00–3.00，系统默认 0.69)", s.trackingSpeed))
        lines.append("  关闭指针加速  : \(s.disableAcceleration ? "开启（原始线性移动）" : "关闭（macOS 默认曲线）")")
        lines.append(String(format: "  滚轮滚动速度  : %.2f (范围 0.00–1.00，系统默认 0.31)", s.scrollSpeed))
        lines.append(String(format: "  双击判定间隔  : %.2f 秒 (范围 0.20–1.00，系统默认 0.50)", s.doubleClickInterval))
        lines.append("  主按键方向    : \(s.swapLeftRightButtons ? "左手（左右键互换）" : "右手（标准）")")
        return lines.joined(separator: "\n")
    }

    public static func renderKeyboardSettings(
        _ s: SystemKeyboardSettings,
        modifiers: KeyboardModifierProfile,
        deviceName: String? = nil
    ) -> String {
        var lines: [String] = []
        let scope = deviceName.map { " — \($0)" } ?? "（全局外接键盘）"
        lines.append("macOS 键盘布局与打字手感参数\(scope)")
        lines.append(String(repeating: "=", count: 60))
        lines.append("  Windows 布局  : \(modifiers.swapOptionAndCommand ? "已开启（Alt ↔ Command 互换）" : "关闭（Mac 原生布局）")")
        lines.append("  Caps Lock 键  : \(modifiers.capsLockAction.displayName)")
        lines.append("  按键重复速度  : \(s.keyRepeat)  (越小越快：1=极速, 2=很快, 6=默认)")
        lines.append("  重复前延迟    : \(s.initialKeyRepeat)  (越小越快：10=极短, 15=较短, 25=默认)")
        lines.append("  长按连续输入  : \(s.pressAndHoldRepeat ? "已开启（关闭重音符号弹窗）" : "关闭（系统默认重音弹窗）")")
        lines.append("  标准功能键    : \(s.fnStandardFunctionKeys ? "已开启（F1–F12 作为标准功能键）" : "关闭（F1–F12 为媒体/亮度键）")")
        return lines.joined(separator: "\n")
    }
}
