import Foundation

public enum ChargeState: String, Codable, Equatable {
    case charging = "充电中"
    case full = "已充满（插电）"
    case discharging = "使用电池（未充电）"
    case lowDischarging = "低电量（未充电）"
    case unknown = "未知"
}

public struct BatteryReading: Codable, Equatable {
    public let percent: Int?
    public let chargeState: ChargeState
    public let rawStatus: Int?
    public let temperatureC: Int?
    public let source: String
    public let rawHex: String?
    public let note: String?

    public init(
        percent: Int?,
        chargeState: ChargeState,
        rawStatus: Int? = nil,
        temperatureC: Int? = nil,
        source: String,
        rawHex: String? = nil,
        note: String? = nil
    ) {
        self.percent = percent
        self.chargeState = chargeState
        self.rawStatus = rawStatus
        self.temperatureC = temperatureC
        self.source = source
        self.rawHex = rawHex
        self.note = note
    }
}

public enum HexUtil {
    public static func format(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}

/// Official Xiaomi G-HUB X1/X2 protocol (`XiaoMiMouseLibrary.dll`):
/// Target: MI_02 (`UsagePage = 0xFFFF`, `Usage = 0x0001`), 64-byte unnumbered Feature Report (Report ID = 0).
/// Frame: [0x00, category, cmd, lenField, connFlag(0x02=2.4G, 0x00=wired), 0x00, arg0, ..., sumLo, sumHi]
/// Checksum: little-endian uint16 sum of bytes 0..61 placed at [62..63].
/// Reply: rx[0] == 0x01 indicates success; payload starts at rx[6].
public enum XiaomiX1Protocol {
    public static let reportLength = 64

    public static let catSystem: UInt8 = 0x01
    public static let catProfile: UInt8 = 0x02
    public static let catButton: UInt8 = 0x04
    public static let catDPI: UInt8 = 0x05
    public static let catSensor: UInt8 = 0x07
    public static let catPower: UInt8 = 0x08

    // Read commands (bit 7 = 1)
    public static let cmdSerial: UInt8 = 0x81              // cat 0x01, len 0x18
    public static let cmdFwVersion: UInt8 = 0x87           // cat 0x01, len 0x04 -> uint16 LE at rx[6..7]
    public static let cmdPollingRate: UInt8 = 0x89         // cat 0x01, len 0x02, arg6=profileId -> rx[7] * 125 Hz
    public static let cmdActiveProfile: UInt8 = 0x86       // cat 0x02, len 0x06 -> rx[6] = active profileId
    public static let cmdSingleButton: UInt8 = 0x81        // cat 0x04, len 0x06, args=[profileId, btn(1..5), 0] -> rx[8..11]
    public static let cmdDpiStage: UInt8 = 0x81            // cat 0x05, len 0x02, arg6=profileId -> rx[7] = active stage (1..6)
    public static let cmdActiveDPI: UInt8 = 0x82           // cat 0x05, len 0x05, arg6=profileId -> X=rx[7..8] LE, Y=rx[9..10] LE
    public static let cmdDpiValue: UInt8 = 0x83            // cat 0x05, len 0x06, arg6=profileId, arg7=stage -> X=rx[8..9], Y=rx[10..11]
    public static let cmdDpiAllData: UInt8 = 0x84          // cat 0x05, len 0x38, arg6=profileId -> active=rx[7], count=rx[8], entries@rx[9] (5B each)
    public static let cmdDpiColor: UInt8 = 0x85            // cat 0x05, len 0x06, args=[profileId, stage] -> rx[8]=R, rx[9]=G, rx[10]=B
    public static let cmdSensorInfo: UInt8 = 0x81          // cat 0x07, len 0x04 -> sensor ID bytes
    public static let cmdSensorLift: UInt8 = 0x82          // cat 0x07, len 0x03, arg6=profileId, arg7=0 -> rx[7] (0=1mm, 1=2mm)
    public static let cmdSensorRipple: UInt8 = 0x83        // cat 0x07, len 0x02, arg6=profileId -> rx[7] (0/1)
    public static let cmdSensorAngleSnap: UInt8 = 0x84     // cat 0x07, len 0x02, arg6=profileId, arg7=0 -> rx[7] (0/1)
    public static let cmdSensorMotionSync: UInt8 = 0x85    // cat 0x07, len 0x02, arg6=profileId -> rx[7] (0/1)
    public static let cmdBatteryLevel: UInt8 = 0x81        // cat 0x08, len 0x01 -> rx[6] (0..100%)
    public static let cmdChargerStatus: UInt8 = 0x83       // cat 0x08, len 0x01 -> rx[6]
    public static let cmdAutoSleep: UInt8 = 0x84           // cat 0x08, len 0x02, arg6=profileId -> rx[7] (0/1)
    public static let cmdSleepTime: UInt8 = 0x85           // cat 0x08, len 0x03, arg6=profileId -> uint16 LE at rx[7..8] (seconds)

    // Verified safe write commands (bit 7 = 0); NEVER include reset/unpair/DFU commands
    public static let cmdSetPollingRate: UInt8 = 0x09      // cat 0x01, len 0x02, args=[profileId, rateCode]
    public static let cmdSetSingleButton: UInt8 = 0x01     // cat 0x04, len 0x06, args=[profileId, btn(1..5), type, code1, code2, code3]
    public static let cmdSetDpiStage: UInt8 = 0x01         // cat 0x05, len 0x02, args=[profileId, stage(1..6)]
    public static let cmdSetActiveDPI: UInt8 = 0x02        // cat 0x05, len 0x05, args=[profileId, xLo, xHi, yLo, yHi]
    public static let cmdSetDpiValue: UInt8 = 0x03         // cat 0x05, len 0x06, args=[profileId, stage(1..6), xLo, xHi, yLo, yHi]
    public static let cmdSetDpiColor: UInt8 = 0x05         // cat 0x05, len 0x05, args=[profileId, stage(1..6), R, G, B]
    public static let cmdSetSensorLift: UInt8 = 0x02       // cat 0x07, len 0x03, args=[profileId, 0x00, lod(0=1mm, 1=2mm)]
    public static let cmdSetSensorRipple: UInt8 = 0x03     // cat 0x07, len 0x02, args=[profileId, 0/1]
    public static let cmdSetSensorAngleSnap: UInt8 = 0x04  // cat 0x07, len 0x02, args=[profileId, 0/1]
    public static let cmdSetSensorMotionSync: UInt8 = 0x05 // cat 0x07, len 0x02, args=[profileId, 0/1]
    public static let cmdSetAutoSleep: UInt8 = 0x04        // cat 0x08, len 0x02, args=[profileId, 0/1]
    public static let cmdSetSleepTime: UInt8 = 0x05        // cat 0x08, len 0x03, args=[profileId, secLo, secHi]

    public static let validPollingRateMap: [Int: UInt8] = [
        125: 1, 250: 2, 500: 4, 1000: 8, 2000: 16, 4000: 32, 8000: 64
    ]
    public static let dpiMin = 50
    public static let dpiMax = 26000
    public static let dpiStep = 50
    public static let sleepMinSeconds = 10
    public static let sleepMaxSeconds = 3600

    public static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt16 = 0
        for b in bytes.prefix(62) {
            sum &+= UInt16(b)
        }
        return sum
    }

    public static func isValidChecksum(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 64 else { return false }
        let expected = checksum(frame)
        let actual = UInt16(frame[62]) | (UInt16(frame[63]) << 8)
        return expected == actual
    }

    public static func isAckOk(_ reply: [UInt8], category: UInt8, cmd: UInt8) -> Bool {
        reply.count >= 64
            && reply[0] == 0x01
            && reply[1] == category
            && reply[2] == cmd
            && isValidChecksum(reply)
    }

    public static func makeFrame(
        category: UInt8,
        cmd: UInt8,
        lenField: UInt8,
        isDongle: Bool,
        args: [UInt8] = []
    ) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: reportLength)
        frame[0] = 0x00
        frame[1] = category
        frame[2] = cmd
        frame[3] = lenField
        frame[4] = isDongle ? 0x02 : 0x00
        for (idx, b) in args.prefix(56).enumerated() {
            frame[6 + idx] = b
        }
        let sum = checksum(frame)
        frame[62] = UInt8(sum & 0xFF)
        frame[63] = UInt8((sum >> 8) & 0xFF)
        return frame
    }

    public static func makeQuery(
        category: UInt8,
        cmd: UInt8,
        lenField: UInt8,
        isDongle: Bool,
        arg6: UInt8 = 0
    ) -> [UInt8] {
        makeFrame(category: category, cmd: cmd, lenField: lenField, isDongle: isDongle, args: arg6 == 0 ? [] : [arg6])
    }

    public static func isValidDpi(_ dpi: Int) -> Bool {
        (dpiMin...dpiMax).contains(dpi) && dpi % dpiStep == 0
    }

    public static func makeSetPollingRate(profileId: Int, hz: Int, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), let code = validPollingRateMap[hz] else { return nil }
        return makeFrame(
            category: catSystem,
            cmd: cmdSetPollingRate,
            lenField: 0x02,
            isDongle: isDongle,
            args: [UInt8(profileId), code]
        )
    }

    public static func makeSetDpiStage(profileId: Int, stage: Int, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), (1...6).contains(stage) else { return nil }
        return makeFrame(
            category: catDPI,
            cmd: cmdSetDpiStage,
            lenField: 0x02,
            isDongle: isDongle,
            args: [UInt8(profileId), UInt8(stage)]
        )
    }

    public static func makeSetDpiValue(profileId: Int, stage: Int, dpiX: Int, dpiY: Int, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), (1...6).contains(stage), isValidDpi(dpiX), isValidDpi(dpiY) else {
            return nil
        }
        return makeFrame(
            category: catDPI,
            cmd: cmdSetDpiValue,
            lenField: 0x06,
            isDongle: isDongle,
            args: [
                UInt8(profileId),
                UInt8(stage),
                UInt8(dpiX & 0xFF), UInt8((dpiX >> 8) & 0xFF),
                UInt8(dpiY & 0xFF), UInt8((dpiY >> 8) & 0xFF)
            ]
        )
    }

    public static func makeSetActiveDpi(profileId: Int, dpiX: Int, dpiY: Int, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), isValidDpi(dpiX), isValidDpi(dpiY) else { return nil }
        return makeFrame(
            category: catDPI,
            cmd: cmdSetActiveDPI,
            lenField: 0x05,
            isDongle: isDongle,
            args: [
                UInt8(profileId),
                UInt8(dpiX & 0xFF), UInt8((dpiX >> 8) & 0xFF),
                UInt8(dpiY & 0xFF), UInt8((dpiY >> 8) & 0xFF)
            ]
        )
    }

    public static func makeSetAutoSleep(profileId: Int, enabled: Bool, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId) else { return nil }
        return makeFrame(
            category: catPower,
            cmd: cmdSetAutoSleep,
            lenField: 0x02,
            isDongle: isDongle,
            args: [UInt8(profileId), enabled ? 1 : 0]
        )
    }

    public static func makeSetSleepTime(profileId: Int, seconds: Int, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), (sleepMinSeconds...sleepMaxSeconds).contains(seconds) else { return nil }
        return makeFrame(
            category: catPower,
            cmd: cmdSetSleepTime,
            lenField: 0x03,
            isDongle: isDongle,
            args: [UInt8(profileId), UInt8(seconds & 0xFF), UInt8((seconds >> 8) & 0xFF)]
        )
    }

    public static func makeSetSensorLift(profileId: Int, liftOffMm: Int, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), liftOffMm == 1 || liftOffMm == 2 else { return nil }
        let raw: UInt8 = (liftOffMm == 1) ? 0x00 : 0x01
        return makeFrame(
            category: catSensor,
            cmd: cmdSetSensorLift,
            lenField: 0x03,
            isDongle: isDongle,
            args: [UInt8(profileId), 0x00, raw]
        )
    }

    public static func makeSetSensorBool(profileId: Int, cmd: UInt8, enabled: Bool, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId),
              cmd == cmdSetSensorRipple || cmd == cmdSetSensorAngleSnap || cmd == cmdSetSensorMotionSync else {
            return nil
        }
        return makeFrame(
            category: catSensor,
            cmd: cmd,
            lenField: 0x02,
            isDongle: isDongle,
            args: [UInt8(profileId), enabled ? 1 : 0]
        )
    }

    public static func makeSetDpiStageColor(profileId: Int, stage: Int, r: UInt8, g: UInt8, b: UInt8, isDongle: Bool) -> [UInt8]? {
        guard (1...10).contains(profileId), (1...6).contains(stage) else { return nil }
        return makeFrame(
            category: catDPI,
            cmd: cmdSetDpiColor,
            lenField: 0x05,
            isDongle: isDongle,
            args: [UInt8(profileId), UInt8(stage), r, g, b]
        )
    }

    public static func parseDpiStageColor(_ reply: [UInt8]) -> (stage: Int, rgb: [UInt8])? {
        guard isAckOk(reply, category: catDPI, cmd: cmdDpiColor) else { return nil }
        let stage = Int(reply[7])
        guard (1...6).contains(stage) else { return nil }
        return (stage, [reply[8], reply[9], reply[10]])
    }

    public static func makeSetSingleButton(
        profileId: Int,
        buttonIndex: Int,
        actionType: UInt8,
        code1: UInt8,
        code2: UInt8 = 0,
        code3: UInt8 = 0,
        isDongle: Bool
    ) -> [UInt8]? {
        guard (1...10).contains(profileId), (1...5).contains(buttonIndex) else { return nil }
        // Safety lock: never allow disabling primary Left Click (button 1)
        if buttonIndex == 1 && actionType == 0x00 { return nil }
        return makeFrame(
            category: catButton,
            cmd: cmdSetSingleButton,
            lenField: 0x06,
            isDongle: isDongle,
            args: [UInt8(profileId), UInt8(buttonIndex), actionType, code1, code2, code3]
        )
    }

    public static func parseSingleButton(_ reply: [UInt8]) -> OnboardButtonBinding? {
        guard isAckOk(reply, category: catButton, cmd: cmdSingleButton) else { return nil }
        let idx = Int(reply[7])
        guard (1...5).contains(idx) else { return nil }
        return OnboardButtonBinding(
            buttonIndex: idx,
            actionType: reply[8],
            code1: reply[9],
            code2: reply[10],
            code3: reply[11]
        )
    }

    public static func parseActiveProfileID(_ reply: [UInt8]) -> Int? {
        guard isAckOk(reply, category: catProfile, cmd: cmdActiveProfile) else { return nil }
        let id = Int(reply[6])
        return (1...10).contains(id) ? id : nil
    }

    public static func parseDpiStage(_ reply: [UInt8]) -> Int? {
        guard isAckOk(reply, category: catDPI, cmd: cmdDpiStage) else { return nil }
        let stage = Int(reply[7])
        return (1...6).contains(stage) ? stage : nil
    }

    public static func parseDpiValue(_ reply: [UInt8]) -> (stage: Int, x: Int, y: Int)? {
        guard isAckOk(reply, category: catDPI, cmd: cmdDpiValue) else { return nil }
        let stage = Int(reply[7])
        let x = Int(reply[8]) | (Int(reply[9]) << 8)
        let y = Int(reply[10]) | (Int(reply[11]) << 8)
        guard (1...6).contains(stage), x > 0 && x <= 30000 else { return nil }
        return (stage, x, (y > 0 && y <= 30000) ? y : x)
    }

    public static func parseDpiAllData(_ reply: [UInt8]) -> (activeStage: Int, stages: [DpiStageEntry])? {
        guard isAckOk(reply, category: catDPI, cmd: cmdDpiAllData) else { return nil }
        let activeStage = Int(reply[7])
        let count = Int(reply[8])
        guard (1...6).contains(count) else { return nil }
        var stages: [DpiStageEntry] = []
        for idx in 0..<count {
            let base = 9 + idx * 5
            guard base + 4 < 62 else { break }
            let stageNum = Int(reply[base])
            let x = Int(reply[base + 1]) | (Int(reply[base + 2]) << 8)
            let y = Int(reply[base + 3]) | (Int(reply[base + 4]) << 8)
            guard (1...6).contains(stageNum), x > 0 && x <= 30000 else { continue }
            stages.append(DpiStageEntry(stage: stageNum, dpiX: x, dpiY: (y > 0 && y <= 30000) ? y : x))
        }
        guard !stages.isEmpty else { return nil }
        let validActive = (1...6).contains(activeStage) ? activeStage : stages[0].stage
        return (validActive, stages)
    }

    public static func parseAutoSleep(_ reply: [UInt8]) -> Bool? {
        guard isAckOk(reply, category: catPower, cmd: cmdAutoSleep) else { return nil }
        return reply[7] != 0
    }

    public static func parseSleepTimeSeconds(_ reply: [UInt8]) -> Int? {
        guard isAckOk(reply, category: catPower, cmd: cmdSleepTime) else { return nil }
        let sec = Int(reply[7]) | (Int(reply[8]) << 8)
        return (0...86400).contains(sec) ? sec : nil
    }

    public static func parseSensorLiftMm(_ reply: [UInt8]) -> Int? {
        guard isAckOk(reply, category: catSensor, cmd: cmdSensorLift) else { return nil }
        switch reply[7] {
        case 0: return 1
        case 1: return 2
        default: return nil
        }
    }

    public static func parseSensorBool(_ reply: [UInt8], cmd: UInt8) -> Bool? {
        guard isAckOk(reply, category: catSensor, cmd: cmd) else { return nil }
        return reply[7] != 0
    }

    public static func parseBatteryLevel(_ reply: [UInt8]) -> Int? {
        guard reply.count >= 64,
              reply[0] == 0x01,
              reply[1] == catPower,
              reply[2] == cmdBatteryLevel,
              isValidChecksum(reply) else {
            return nil
        }
        let level = Int(reply[6])
        return (0...100).contains(level) ? level : nil
    }

    public static func parseChargerRaw(_ reply: [UInt8]) -> Int? {
        guard reply.count >= 64,
              reply[0] == 0x01,
              reply[1] == catPower,
              reply[2] == cmdChargerStatus,
              isValidChecksum(reply) else {
            return nil
        }
        return Int(reply[6])
    }

    public static func decodeChargeState(raw: Int?, percent: Int?, isWired: Bool) -> (ChargeState, String?) {
        guard let raw else {
            return isWired ? (.charging, "USB 有线已接入（未读到 0x83 状态码）") : (.unknown, nil)
        }
        switch raw {
        case 1:
            return (.discharging, "X1 官方状态码 0x83=1（使用电池）")
        case 2:
            return (.charging, "X1 官方状态码 0x83=2（充电中）")
        case 3:
            if isWired {
                return (.charging, "USB 有线已接入，X1 状态码 0x83=3")
            }
            return (.lowDischarging, "X1 状态码 0x83=3（低电量/未充电，若正插外置充电器请结合电量变化确认）")
        case 4:
            if let pct = percent, pct >= 95 {
                return (.full, "X1 官方状态码 0x83=4（已充满）")
            }
            return (.charging, "X1 状态码 0x83=4（外部供电/充电状态；低电量时固件亦可能上报 4）")
        default:
            return (isWired ? .charging : .unknown, "X1 原始状态码 0x83=\(raw)")
        }
    }

    public static func parseFirmwareVersion(_ reply: [UInt8]) -> String? {
        guard reply.count >= 64,
              reply[0] == 0x01,
              reply[1] == catSystem,
              reply[2] == cmdFwVersion,
              isValidChecksum(reply) else {
            return nil
        }
        let lo = reply[6]
        let hi = reply[7]
        let raw = (UInt16(hi) << 8) | UInt16(lo)
        guard raw != 0 else { return nil }
        return String(format: "0x%04X (v%02X.%02X)", raw, hi, lo)
    }

    public static func parsePollingRateHz(_ reply: [UInt8]) -> Int? {
        guard reply.count >= 64,
              reply[0] == 0x01,
              reply[1] == catSystem,
              reply[2] == cmdPollingRate,
              isValidChecksum(reply) else {
            return nil
        }
        let code = Int(reply[7])
        let hz = code * 125
        return (125...8000).contains(hz) ? hz : nil
    }

    public static func parseActiveDPI(_ reply: [UInt8]) -> (x: Int, y: Int)? {
        guard reply.count >= 64,
              reply[0] == 0x01,
              reply[1] == catDPI,
              reply[2] == cmdActiveDPI,
              isValidChecksum(reply) else {
            return nil
        }
        let x = Int(reply[7]) | (Int(reply[8]) << 8)
        let y = Int(reply[9]) | (Int(reply[10]) << 8)
        guard x > 0 && x <= 30000 else { return nil }
        return (x, y > 0 && y <= 30000 ? y : x)
    }
}

/// Official Xiaomi G-HUB M002 protocol (Mi Gaming Mouse 2: 2717:5110 wired / 2717:5111 2.4G)
/// Channel: UsagePage 0xFFEF, Feature Report ID 0x05, length 64 bytes.
public enum YuemiFFEFProtocol {
    public static let reportID: UInt8 = 0x05
    public static let reportLength = 64
    public static let cmdBattery: UInt8 = 0x16
    public static let cmdSerial: UInt8 = 0x10
    public static let cmdVersion: UInt8 = 0x12
    public static let cmdProfileGet: UInt8 = 0x80
    public static let cmdPollingRate: UInt8 = 0x25
    public static let cmdPollingRateSet: UInt8 = 0x26
    public static let cmdDpiMode: UInt8 = 0x2B
    public static let cmdDpiGet: UInt8 = 0x2D
    public static let cmdDpiSet: UInt8 = 0x2E

    public static let validPollingRateMap: [Int: UInt8] = [
        125: 1, 250: 2, 500: 4, 1000: 8, 2000: 16, 4000: 32, 8000: 64
    ]
    public static let dpiMin = 100
    public static let dpiMax = 6000
    public static let dpiStep = 50

    public enum ReplyState: Equatable {
        case ok(BatteryReading)
        case busy
        case offline
        case invalid
    }

    public static func makeQuery(devID: UInt8, cmd: UInt8, payload: [UInt8] = [], reportID: UInt8 = Self.reportID) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: reportLength)
        frame[0] = reportID
        frame[1] = devID & 0x0F
        frame[2] = cmd
        frame[3] = UInt8(min(payload.count, reportLength - 4))
        for (idx, b) in payload.prefix(reportLength - 4).enumerated() {
            frame[4 + idx] = b
        }
        return frame
    }

    public static func makeUnnumberedQuery(devID: UInt8, cmd: UInt8) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: reportLength)
        frame[0] = devID & 0x0F
        frame[1] = cmd
        return frame
    }

    public static func parseBatteryReply(_ reply: [UInt8], expectedReportID: UInt8 = Self.reportID) -> ReplyState {
        guard reply.count >= 7 else { return .invalid }
        guard reply[0] == expectedReportID, reply[2] == cmdBattery else { return .invalid }
        let statusNibble = reply[1] >> 4
        switch statusNibble {
        case 1:
            return .busy
        case 2:
            return .offline
        case 0:
            break
        default:
            return .invalid
        }
        guard reply[3] >= 2 else { return .invalid }
        let rawState = Int(reply[4])
        let level = Int(reply[5])
        guard (1...4).contains(rawState), (0...100).contains(level) else { return .invalid }
        let temp: Int? = (reply[3] >= 3 && reply[6] > 0 && reply[6] < 100) ? Int(reply[6]) : nil
        let state: ChargeState
        switch rawState {
        case 1: state = .discharging
        case 2: state = .charging
        case 3: state = .lowDischarging
        case 4: state = .full
        default: state = .unknown
        }
        return .ok(
            BatteryReading(
                percent: level,
                chargeState: state,
                rawStatus: rawState,
                temperatureC: temp,
                source: "Yuemi 0xFFEF (CMD 0x16)",
                rawHex: HexUtil.format(Array(reply.prefix(16)))
            )
        )
    }

    public static func parseVersionReply(_ reply: [UInt8], expectedReportID: UInt8 = Self.reportID) -> String? {
        guard reply.count >= 6, reply[0] == expectedReportID, (reply[1] >> 4) == 0, reply[2] == cmdVersion else {
            return nil
        }
        return "\(reply[4]).\(reply[5])"
    }

    public static func parseSerialReply(_ reply: [UInt8], expectedReportID: UInt8 = Self.reportID) -> String? {
        guard reply.count >= 6, reply[0] == expectedReportID, (reply[1] >> 4) == 0, reply[2] == cmdSerial else {
            return nil
        }
        let len = min(Int(reply[3]), reply.count - 4)
        guard len > 0 else { return nil }
        let slice = reply[4..<(4 + len)].filter { $0 >= 0x20 && $0 <= 0x7E }
        guard !slice.isEmpty else { return nil }
        return String(bytes: slice, encoding: .ascii)
    }

    public static func parseProfileReply(_ reply: [UInt8], expectedReportID: UInt8 = Self.reportID) -> Int? {
        guard reply.count >= 5, reply[0] == expectedReportID, (reply[1] >> 4) == 0, reply[2] == cmdProfileGet else {
            return nil
        }
        return Int(reply[4])
    }

    public static func parsePollingRateReply(
        _ reply: [UInt8],
        expectedReportID: UInt8 = Self.reportID
    ) -> (hz: Int, mode: Int, motionSync: Bool)? {
        guard reply.count >= 11, reply[0] == expectedReportID, (reply[1] >> 4) == 0, reply[2] == cmdPollingRate else {
            return nil
        }
        let code = Int(reply[6])
        let hz = code * 125
        guard (125...8000).contains(hz) else { return nil }
        return (hz, Int(reply[9]), reply[10] != 0)
    }

    public static func makeSetPollingRate(
        devID: UInt8,
        profileId: Int,
        hz: Int,
        mode: Int,
        motionSync: Bool
    ) -> [UInt8]? {
        guard (0...10).contains(profileId), let code = validPollingRateMap[hz] else { return nil }
        return makeQuery(
            devID: devID,
            cmd: cmdPollingRateSet,
            payload: [UInt8(profileId), 7, code, 0, 0, UInt8(clamping: mode), motionSync ? 1 : 0]
        )
    }

    public static func parseDpiModeReply(
        _ reply: [UInt8],
        expectedReportID: UInt8 = Self.reportID
    ) -> (totalStages: Int, mode: Int)? {
        guard reply.count >= 7, reply[0] == expectedReportID, (reply[1] >> 4) == 0, reply[2] == cmdDpiMode else {
            return nil
        }
        let total = Int(reply[5])
        guard (1...8).contains(total) else { return nil }
        return (total, Int(reply[6]))
    }

    public static func parseDpiEntryReply(
        _ reply: [UInt8],
        expectedReportID: UInt8 = Self.reportID
    ) -> DpiStageEntry? {
        guard reply.count >= 14, reply[0] == expectedReportID, (reply[1] >> 4) == 0, reply[2] == cmdDpiGet else {
            return nil
        }
        let idx = Int(reply[5])
        let dpiX = Int(reply[6]) | (Int(reply[7]) << 8)
        let rgb = [reply[8], reply[9], reply[10]]
        let enableY = reply[11] != 0
        let rawY = Int(reply[12]) | (Int(reply[13]) << 8)
        let dpiY = (enableY && rawY > 0) ? rawY : dpiX
        guard dpiX >= 50 && dpiX <= 30000 else { return nil }
        return DpiStageEntry(
            stage: idx + 1,
            dpiX: dpiX,
            dpiY: dpiY,
            colorRGB: rgb,
            enableSeparateY: enableY
        )
    }

    public static func isValidDpi(_ dpi: Int) -> Bool {
        (dpiMin...dpiMax).contains(dpi) && dpi % dpiStep == 0
    }

    public static func makeSetDpiEntry(
        devID: UInt8,
        profileId: Int,
        stageOneBased: Int,
        dpiX: Int,
        dpiY: Int,
        colorRGB: [UInt8],
        enableSeparateY: Bool
    ) -> [UInt8]? {
        guard (0...10).contains(profileId), (1...8).contains(stageOneBased), isValidDpi(dpiX), isValidDpi(dpiY) else {
            return nil
        }
        let r = colorRGB.count >= 1 ? colorRGB[0] : 0xFF
        let g = colorRGB.count >= 2 ? colorRGB[1] : 0xFF
        let b = colorRGB.count >= 3 ? colorRGB[2] : 0xFF
        return makeQuery(
            devID: devID,
            cmd: cmdDpiSet,
            payload: [
                UInt8(profileId),
                UInt8(stageOneBased - 1),
                UInt8(dpiX & 0xFF), UInt8((dpiX >> 8) & 0xFF),
                r, g, b,
                enableSeparateY ? 1 : 0,
                UInt8(dpiY & 0xFF), UInt8((dpiY >> 8) & 0xFF)
            ]
        )
    }

    public static func isWriteAck(_ reply: [UInt8], expectedReportID: UInt8 = Self.reportID) -> Bool {
        guard reply.count >= 4, reply[0] == expectedReportID else { return false }
        let st = reply[1]
        return (st >> 4) == 0 || st == 0x11 || st == 0x60
    }
}

/// Official Xiaomi G-HUB M001 protocol (Xiaomi Wireless Mouse 4 Pro: 2717:50FC)
/// Channel: UsagePage 0xFF03, unnumbered 32-byte Output/Input report.
public enum YuemiFF03Protocol {
    public static let payloadLength = 32
    public static let cmdBattery: UInt8 = 0x16

    public static func makeBatteryQuery() -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: payloadLength)
        frame[0] = 0x00
        frame[1] = cmdBattery
        return frame
    }

    public static func parseBatteryReply(_ raw: [UInt8]) -> BatteryReading? {
        let payload: [UInt8]
        if raw.count == payloadLength + 1 && raw[0] == 0x00 {
            payload = Array(raw.dropFirst())
        } else if raw.count == payloadLength {
            payload = raw
        } else {
            return nil
        }
        guard payload[0] == 0x00, payload[1] == cmdBattery, payload[2] >= 0x02 else { return nil }
        let rawState = Int(payload[3])
        let level = Int(payload[4])
        guard (1...100).contains(level) else { return nil }
        let chargeState: ChargeState
        switch rawState {
        case 2: chargeState = .charging
        case 4: chargeState = .full
        case 1: chargeState = .discharging
        case 3: chargeState = .lowDischarging
        default: chargeState = .unknown
        }
        return BatteryReading(
            percent: level,
            chargeState: chargeState,
            rawStatus: rawState,
            source: "Yuemi 0xFF03 (CMD 0x16)",
            rawHex: HexUtil.format(Array(payload.prefix(12))),
            note: "M001 协议的充电状态字节待实机复核，电量字节已由官方网页驱动确认。"
        )
    }
}

/// Reference NearLink (HiSilicon BS25) read-only battery query observed on Thunderobot ML903.
/// Used ONLY under explicit `--probe-experimental --yes`.
public enum NearLinkBS25Probe {
    public static let reportLength = 64

    public static func makeQuery() -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: reportLength)
        frame[0] = 0xA0
        frame[1] = 0x02
        return frame
    }

    public static func parseBatteryReply(_ reply: [UInt8]) -> BatteryReading? {
        guard reply.count >= 23,
              reply[0] == 0xA1, reply[1] == 0x02,
              reply[20] == 0x02, reply[21] == 0x25,
              reply[22] <= 100 else {
            return nil
        }
        return BatteryReading(
            percent: Int(reply[22]),
            chargeState: .unknown,
            source: "NearLink BS25 实验性特征 (A0 02 / A1 02)",
            rawHex: HexUtil.format(Array(reply.prefix(26))),
            note: "未包含充电状态位，需实机核对。"
        )
    }
}

/// Official public Logitech HID++ 2.0 protocol (`VID 0x046D`: MX Master / Anywhere / G Pro / G305 / G502 / Bolt / Unifying / Lightspeed).
/// Uses dynamic `IRoot` (`0x0000`) feature index discovery first — never guesses unsupported features.
public enum LogitechHidppProtocol {
    public static let reportIDLong: UInt8 = 0x11
    public static let longLength = 20
    public static let swID: UInt8 = 0x0A

    public static let featRoot: UInt16 = 0x0000
    public static let featDeviceFwInfo: UInt16 = 0x0003
    public static let featBatteryStatus: UInt16 = 0x1000
    public static let featBatteryVoltage: UInt16 = 0x1001
    public static let featUnifiedBattery: UInt16 = 0x1004
    public static let featAdjustableDpi: UInt16 = 0x2201
    public static let featReportRate: UInt16 = 0x8060

    public static func makeLongRequest(
        devIndex: UInt8,
        featureIndex: UInt8,
        functionID: UInt8,
        params: [UInt8] = []
    ) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: longLength)
        frame[0] = reportIDLong
        frame[1] = devIndex
        frame[2] = featureIndex
        frame[3] = ((functionID & 0x0F) << 4) | (swID & 0x0F)
        for (i, b) in params.prefix(longLength - 4).enumerated() {
            frame[4 + i] = b
        }
        return frame
    }

    public static func makeGetFeatureIndex(devIndex: UInt8, featureID: UInt16) -> [UInt8] {
        makeLongRequest(
            devIndex: devIndex,
            featureIndex: 0x00,
            functionID: 0x00,
            params: [UInt8((featureID >> 8) & 0xFF), UInt8(featureID & 0xFF), 0x00]
        )
    }

    public static func isErrorReply(_ reply: [UInt8]) -> Bool {
        reply.count >= 4 && (reply[2] == 0xFF || reply[2] == 0x8F)
    }

    public static func matchesReply(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8, functionID: UInt8) -> Bool {
        guard reply.count >= 7 else { return false }
        guard reply[0] == reportIDLong || reply[0] == 0x10 else { return false }
        guard reply[1] == devIndex, reply[2] == featureIndex else { return false }
        return (reply[3] >> 4) == (functionID & 0x0F) && (reply[3] & 0x0F) == swID
    }

    public static func parseFeatureIndex(_ reply: [UInt8], devIndex: UInt8) -> UInt8? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: 0x00, functionID: 0x00) else { return nil }
        let idx = reply[4]
        return idx > 0 ? idx : nil
    }

    public static func parseUnifiedBattery(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> BatteryReading? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x01) else { return nil }
        let soc = Int(reply[4])
        let status = reply[6]
        guard (0...100).contains(soc) else { return nil }
        let chargeState: ChargeState
        switch status {
        case 0: chargeState = soc <= 15 ? .lowDischarging : .discharging
        case 1, 2, 4: chargeState = .charging
        case 3: chargeState = .full
        default: chargeState = .unknown
        }
        return BatteryReading(
            percent: soc,
            chargeState: chargeState,
            rawStatus: Int(status),
            source: "Logitech HID++ 2.0 (Unified Battery 0x1004)",
            rawHex: HexUtil.format(Array(reply.prefix(8)))
        )
    }

    public static func parseBatteryStatus(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> BatteryReading? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x00) else { return nil }
        let pct = Int(reply[4])
        let status = reply[6]
        guard (0...100).contains(pct) else { return nil }
        let chargeState: ChargeState
        switch status {
        case 0: chargeState = pct <= 15 ? .lowDischarging : .discharging
        case 1, 2, 4: chargeState = .charging
        case 3: chargeState = .full
        default: chargeState = .unknown
        }
        return BatteryReading(
            percent: pct,
            chargeState: chargeState,
            rawStatus: Int(status),
            source: "Logitech HID++ 2.0 (Battery Status 0x1000)",
            rawHex: HexUtil.format(Array(reply.prefix(8)))
        )
    }

    public static func parseBatteryVoltage(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> BatteryReading? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x00) else { return nil }
        let mv = (Int(reply[4]) << 8) | Int(reply[5])
        guard mv >= 900 && mv <= 4500 else { return nil }
        let flags = reply[6]
        let externalPower = (flags & 0x80) != 0
        let chargeBits = flags & 0x07
        let pct: Int
        if mv >= 2500 {
            // Single-cell Li-ion (3500..4180 mV)
            pct = min(100, max(0, Int(round(Double(mv - 3500) / 680.0 * 100.0))))
        } else {
            // Single AA alkaline/NiMH (1000..1500 mV)
            pct = min(100, max(0, Int(round(Double(mv - 1000) / 500.0 * 100.0))))
        }
        let state: ChargeState
        if externalPower {
            state = (chargeBits == 1 || pct >= 99) ? .full : .charging
        } else {
            state = pct <= 15 ? .lowDischarging : .discharging
        }
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(flags),
            source: "Logitech HID++ 2.0 (Voltage 0x1001 · \(mv) mV)",
            rawHex: HexUtil.format(Array(reply.prefix(8)))
        )
    }

    public static func parseDpiList(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> (min: Int, max: Int, step: Int)? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x01), reply.count >= 11 else {
            return nil
        }
        var values: [Int] = []
        var step: Int? = nil
        var offset = 5
        while offset + 1 < reply.count {
            let word = (Int(reply[offset]) << 8) | Int(reply[offset + 1])
            offset += 2
            if word == 0 { break }
            if (word & 0xE000) == 0xE000 {
                step = word & 0x1FFF
            } else {
                values.append(word)
            }
        }
        guard let lo = values.min(), let hi = values.max(), lo >= 50, hi <= 40000 else { return nil }
        return (lo, hi, max(50, step ?? 50))
    }

    public static func parseCurrentDpi(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> Int? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x02), reply.count >= 7 else {
            return nil
        }
        let dpi = (Int(reply[5]) << 8) | Int(reply[6])
        return (50...40000).contains(dpi) ? dpi : nil
    }

    public static func makeSetDpi(devIndex: UInt8, featureIndex: UInt8, dpi: Int) -> [UInt8]? {
        guard (50...40000).contains(dpi) else { return nil }
        return makeLongRequest(
            devIndex: devIndex,
            featureIndex: featureIndex,
            functionID: 0x03,
            params: [0x00, UInt8((dpi >> 8) & 0xFF), UInt8(dpi & 0xFF)]
        )
    }

    public static func parseReportRateList(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> [Int] {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x00) else { return [] }
        let mask = reply[4]
        var rates: [Int] = []
        if (mask & 0x80) != 0 { rates.append(125) }
        if (mask & 0x08) != 0 { rates.append(250) }
        if (mask & 0x02) != 0 { rates.append(500) }
        if (mask & 0x01) != 0 { rates.append(1000) }
        return rates
    }

    public static func parseReportRateHz(_ reply: [UInt8], devIndex: UInt8, featureIndex: UInt8) -> Int? {
        guard matchesReply(reply, devIndex: devIndex, featureIndex: featureIndex, functionID: 0x01) else { return nil }
        let ms = Int(reply[4])
        guard ms > 0 && ms <= 8 else { return nil }
        let hz = 1000 / ms
        return [125, 250, 500, 1000].contains(hz) ? hz : nil
    }

    public static func makeSetReportRate(devIndex: UInt8, featureIndex: UInt8, hz: Int) -> [UInt8]? {
        let msMap: [Int: UInt8] = [1000: 1, 500: 2, 250: 4, 125: 8]
        guard let ms = msMap[hz] else { return nil }
        return makeLongRequest(devIndex: devIndex, featureIndex: featureIndex, functionID: 0x02, params: [ms])
    }
}

/// Official OpenRazer 90-byte HID Feature protocol (`VID 0x1532`: Viper / DeathAdder / Basilisk / Orochi).
/// CRC at byte [88] = XOR of bytes [2...87]. Reply status byte [0] == 0x02 indicates success.
public enum RazerProtocol {
    public static let reportLength = 90
    public static let statusSuccess: UInt8 = 0x02

    public static func crc(_ frame: [UInt8]) -> UInt8 {
        var x: UInt8 = 0
        for i in 2..<min(88, frame.count) {
            x ^= frame[i]
        }
        return x
    }

    public static func isValidChecksum(_ frame: [UInt8]) -> Bool {
        frame.count >= reportLength && frame[88] == crc(frame)
    }

    public static func makeReport(
        transactionID: UInt8 = 0x1F,
        commandClass: UInt8,
        commandID: UInt8,
        dataSize: UInt8,
        args: [UInt8] = []
    ) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[0] = 0x00 // new command
        f[1] = transactionID
        f[5] = dataSize
        f[6] = commandClass
        f[7] = commandID
        for (i, b) in args.prefix(80).enumerated() {
            f[8 + i] = b
        }
        f[88] = crc(f)
        return f
    }

    public static func makeGetBattery(txID: UInt8 = 0x1F) -> [UInt8] {
        makeReport(transactionID: txID, commandClass: 0x07, commandID: 0x80, dataSize: 0x02)
    }

    public static func makeGetCharging(txID: UInt8 = 0x1F) -> [UInt8] {
        makeReport(transactionID: txID, commandClass: 0x07, commandID: 0x84, dataSize: 0x02)
    }

    public static func makeGetFirmware(txID: UInt8 = 0x1F) -> [UInt8] {
        makeReport(transactionID: txID, commandClass: 0x00, commandID: 0x81, dataSize: 0x02)
    }

    public static func makeGetPollingRate(txID: UInt8 = 0x1F) -> [UInt8] {
        makeReport(transactionID: txID, commandClass: 0x00, commandID: 0x85, dataSize: 0x01)
    }

    public static func makeSetPollingRate(hz: Int, txID: UInt8 = 0x1F) -> [UInt8]? {
        let codeMap: [Int: UInt8] = [1000: 0x01, 500: 0x02, 125: 0x08]
        guard let code = codeMap[hz] else { return nil }
        return makeReport(transactionID: txID, commandClass: 0x00, commandID: 0x05, dataSize: 0x01, args: [code])
    }

    public static func makeGetDpi(txID: UInt8 = 0x1F) -> [UInt8] {
        makeReport(transactionID: txID, commandClass: 0x04, commandID: 0x85, dataSize: 0x07, args: [0x01])
    }

    public static func makeSetDpi(dpiX: Int, dpiY: Int, txID: UInt8 = 0x1F) -> [UInt8]? {
        guard (100...30000).contains(dpiX), (100...30000).contains(dpiY) else { return nil }
        return makeReport(
            transactionID: txID,
            commandClass: 0x04,
            commandID: 0x05,
            dataSize: 0x07,
            args: [
                0x01,
                UInt8((dpiX >> 8) & 0xFF), UInt8(dpiX & 0xFF),
                UInt8((dpiY >> 8) & 0xFF), UInt8(dpiY & 0xFF),
                0x00, 0x00
            ]
        )
    }

    public static func isSuccess(_ reply: [UInt8], commandClass: UInt8, commandID: UInt8) -> Bool {
        reply.count >= reportLength
            && reply[0] == statusSuccess
            && reply[6] == commandClass
            && reply[7] == commandID
            && isValidChecksum(reply)
    }

    public static func parseBatteryPercent(_ reply: [UInt8]) -> Int? {
        guard isSuccess(reply, commandClass: 0x07, commandID: 0x80) else { return nil }
        return min(100, max(0, Int(round(Double(reply[9]) * 100.0 / 255.0))))
    }

    public static func parseIsCharging(_ reply: [UInt8]) -> Bool? {
        guard isSuccess(reply, commandClass: 0x07, commandID: 0x84) else { return nil }
        return reply[9] != 0
    }

    public static func parseFirmware(_ reply: [UInt8]) -> String? {
        guard isSuccess(reply, commandClass: 0x00, commandID: 0x81) else { return nil }
        return "v\(reply[8]).\(reply[9])"
    }

    public static func parsePollingRateHz(_ reply: [UInt8]) -> Int? {
        guard isSuccess(reply, commandClass: 0x00, commandID: 0x85) else { return nil }
        switch reply[8] {
        case 0x01: return 1000
        case 0x02: return 500
        case 0x08: return 125
        default: return nil
        }
    }

    public static func parseDpi(_ reply: [UInt8]) -> (x: Int, y: Int)? {
        guard isSuccess(reply, commandClass: 0x04, commandID: 0x85) else { return nil }
        let x = (Int(reply[9]) << 8) | Int(reply[10])
        let y = (Int(reply[11]) << 8) | Int(reply[12])
        guard (100...35000).contains(x) else { return nil }
        return (x, (100...35000).contains(y) ? y : x)
    }
}

/// Public CompX wireless mouse protocol (`VID 0x3554` / `0x373B`: VGN Dragonfly F1 / ATK / MCHOSE).
/// Channel: `UsagePage 0xFF02`, Report ID `0x08`, 17-byte Output/Input report, checksum = `0x55 - sum(0..15) mod 256`.
public enum CompxVgnProtocol {
    public static let reportID: UInt8 = 0x08
    public static let reportLength = 17
    public static let cmdBattery: UInt8 = 0x04

    public static func checksum(_ bytes: [UInt8]) -> UInt8 {
        var sum: UInt8 = 0
        for b in bytes.prefix(16) {
            sum &+= b
        }
        return 0x55 &- sum
    }

    public static func makeBatteryQuery() -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[0] = reportID
        f[1] = cmdBattery
        f[16] = checksum(f)
        return f
    }

    public static func parseBatteryReply(_ raw: [UInt8]) -> BatteryReading? {
        guard raw.count >= reportLength,
              raw[0] == reportID,
              raw[1] == cmdBattery,
              raw[16] == checksum(raw) else {
            return nil
        }
        let pct = Int(raw[6])
        guard (0...100).contains(pct) else { return nil }
        let charging = raw[7] != 0
        let state: ChargeState = charging ? (pct >= 100 ? .full : .charging) : (pct <= 15 ? .lowDischarging : .discharging)
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(raw[7]),
            source: "CompX / VGN 0xFF02 (RID 0x08 CMD 0x04)",
            rawHex: HexUtil.format(Array(raw.prefix(10)))
        )
    }
}

/// Public SteelSeries wireless mouse battery protocol (`VID 0x1038`: Aerox 3/5/9, Prime Wireless).
/// 64-byte Output/Input report starting with `0xD2` (modern) or `0x92` (legacy).
public enum SteelSeriesProtocol {
    public static let reportLength = 64

    public static func makeBatteryQuery(cmd: UInt8 = 0xD2) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[0] = cmd
        return f
    }

    public static func parseBatteryReply(_ raw: [UInt8], expectedCmd: UInt8) -> BatteryReading? {
        guard raw.count >= 2, raw[0] == expectedCmd else { return nil }
        let v = raw[1]
        guard v != 0 else { return nil }
        let charging = (v & 0x80) != 0
        let rawLevel = Int(v & 0x7F)
        guard rawLevel >= 1 && rawLevel <= 21 else { return nil }
        let pct = min(100, max(0, (rawLevel - 1) * 5))
        let state: ChargeState = charging ? (pct >= 100 ? .full : .charging) : (pct <= 15 ? .lowDischarging : .discharging)
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(v),
            source: String(format: "SteelSeries HID (CMD 0x%02X)", expectedCmd),
            rawHex: HexUtil.format(Array(raw.prefix(6)))
        )
    }
}

/// Hardware-verified AULA SC580 protocol (`0x088D:0x062E` USB-C wired & `0x089D:0x062F` 2.4G dongle).
/// Channel: `UsagePage 0xFF02`, `Usage 0x0000`, 32-byte Output/Input reports (no Report ID).
/// Packet framing: `[0]=cmd, [1]=status(0), [2]=0x01, [3]=len(0..27), [4..30]=data, [31]=sum(4..30)&0xFF`.
public enum AulaSC580Protocol {
    public static let reportLength = 32
    public static let maxPayload = 27
    public static let cmdSetRate: UInt8 = 0x02
    public static let cmdSetDpi: UInt8 = 0x03
    public static let cmdSetWireless: UInt8 = 0x07
    public static let cmdGetDpi: UInt8 = 0x13
    public static let cmdGetInfo: UInt8 = 0x30

    public static let dpiMin = 50
    public static let dpiMax = 12000
    public static let sleepMinMinutes = 3
    public static let sleepMaxMinutes = 10

    public static let pollingRateToCode: [Int: UInt8] = [
        1000: 0x01,
        500: 0x02,
        250: 0x04,
        125: 0x08
    ]

    public static func checksum(_ packet: [UInt8]) -> UInt8 {
        guard packet.count >= reportLength else { return 0 }
        var sum = 0
        for i in 4..<31 {
            sum += Int(packet[i])
        }
        return UInt8(sum & 0xFF)
    }

    public static func buildPacket(cmd: UInt8, data: [UInt8] = []) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: reportLength)
        let clipped = Array(data.prefix(maxPayload))
        packet[0] = cmd
        packet[1] = 0x00
        packet[2] = 0x01
        packet[3] = UInt8(clipped.count)
        for (i, b) in clipped.enumerated() {
            packet[4 + i] = b
        }
        packet[31] = checksum(packet)
        return packet
    }

    public static func isValidReply(_ packet: [UInt8], expectedCmd: UInt8) -> Bool {
        packet.count >= reportLength
            && packet[0] == expectedCmd
            && packet[31] == checksum(packet)
    }

    /// Hardware-verified SC580 DPI stage index encoding:
    /// `index <= 200 -> index * 50` (50..10000); `index > 200 -> 10100 + (index - 201) * 100` (10100..12000).
    public static func dpiIndexToValue(_ index: Int) -> Int {
        if index <= 200 {
            return max(50, index * 50)
        }
        return min(dpiMax, 10100 + (index - 201) * 100)
    }

    public static func snapDpi(_ raw: Int) -> Int {
        let clamped = min(max(raw, dpiMin), dpiMax)
        if clamped <= 10000 {
            let rounded = ((clamped + 25) / 50) * 50
            return min(max(rounded, dpiMin), 10000)
        }
        let rounded = ((clamped + 50) / 100) * 100
        return min(max(rounded, 10100), dpiMax)
    }

    public static func dpiValueToIndex(_ dpi: Int) -> Int? {
        guard (dpiMin...dpiMax).contains(dpi) else { return nil }
        if dpi <= 10000 {
            guard dpi % 50 == 0 else { return nil }
            return dpi / 50
        }
        guard (dpi - 10100) % 100 == 0 else { return nil }
        return 201 + (dpi - 10100) / 100
    }

    public static func makeGetInfo() -> [UInt8] {
        buildPacket(cmd: cmdGetInfo)
    }

    public static func makeGetDpi() -> [UInt8] {
        buildPacket(cmd: cmdGetDpi)
    }

    public static func makeSetPollingRate(hz: Int) -> [UInt8]? {
        guard let code = pollingRateToCode[hz] else { return nil }
        return buildPacket(cmd: cmdSetRate, data: [code])
    }

    public static func makeSetDpi(stages: [Int], activeStageOneBased: Int) -> [UInt8]? {
        guard (1...6).contains(stages.count),
              (1...stages.count).contains(activeStageOneBased) else {
            return nil
        }
        var data = [UInt8](repeating: 0, count: maxPayload)
        let activeZero = UInt8((activeStageOneBased - 1) & 0x0F)
        data[0] = 0x00
        data[1] = (activeZero << 4) | UInt8(stages.count & 0x0F)
        for (i, rawDpi) in stages.enumerated() {
            guard let idx = dpiValueToIndex(rawDpi) else { return nil }
            let u = UInt32(idx)
            let off = 2 + 4 * i
            data[off] = UInt8(u & 0xFF)
            data[off + 1] = UInt8((u >> 8) & 0xFF)
            data[off + 2] = UInt8((u >> 16) & 0xFF)
            data[off + 3] = UInt8((u >> 24) & 0xFF)
        }
        return buildPacket(cmd: cmdSetDpi, data: data)
    }

    public static func makeSetSleep(seconds: Int, wakeOnMove: Bool = true) -> [UInt8]? {
        guard (180...600).contains(seconds) else { return nil }
        let minutes = min(max((seconds + 30) / 60, sleepMinMinutes), sleepMaxMinutes)
        return buildPacket(cmd: cmdSetWireless, data: [UInt8(minutes), wakeOnMove ? 0x01 : 0x00, 0x00, 0x08])
    }

    public struct DeviceInfo: Equatable {
        public let identity: String
        public let firmware: String
        public let sensorName: String
        public let battery: BatteryReading
        public let online: Bool
    }

    public static func parseDeviceInfo(_ reply: [UInt8]) -> DeviceInfo? {
        guard isValidReply(reply, expectedCmd: cmdGetInfo),
              reply[1] == 0x00,
              reply[3] >= 11 else {
            return nil
        }
        let idBytes = Array(reply[4..<8])
        let identity = String(bytes: idBytes, encoding: .ascii) ?? "SC580"
        let fwRaw = UInt16(reply[8]) | (UInt16(reply[9]) << 8)
        let firmware = String(format: "0x%04X", fwRaw)
        let sensorName: String
        switch reply[10] {
        case 0x11: sensorName = "PAW3311"
        case 0x25: sensorName = "PMW3325"
        case 0x35: sensorName = "PAW3335"
        case 0x95: sensorName = "PAW3395"
        default: sensorName = String(format: "0x%02X", reply[10])
        }
        let chargeRaw = reply[12]
        let pct = min(100, max(0, Int(reply[13])))
        let online = reply[14] != 0

        let chargeState: ChargeState
        switch chargeRaw {
        case 1: chargeState = .charging
        case 2: chargeState = .full
        case 0: chargeState = pct <= 15 ? .lowDischarging : .discharging
        default: chargeState = .unknown
        }
        let reading = BatteryReading(
            percent: pct,
            chargeState: chargeState,
            rawStatus: Int(chargeRaw),
            source: "AULA SC580 官方协议 (0xFF02 CMD 0x30 · \(identity)/\(sensorName))",
            rawHex: HexUtil.format(Array(reply[4..<15])),
            note: online ? "鼠标在线（传感器 \(sensorName)）" : "接收器在线，鼠标可能休眠"
        )
        return DeviceInfo(identity: identity, firmware: firmware, sensorName: sensorName, battery: reading, online: online)
    }

    public static func parseDpiConfig(_ reply: [UInt8]) -> (activeStage: Int, stages: [DpiStageEntry])? {
        guard isValidReply(reply, expectedCmd: cmdGetDpi),
              reply[1] == 0x00,
              reply[3] >= 5 else {
            return nil
        }
        let header = reply[4]
        let activeZero = Int(header >> 4)
        let count = Int(header & 0x0F)
        guard (1...6).contains(count) else { return nil }
        var stages: [DpiStageEntry] = []
        for i in 0..<count {
            let off = 5 + 4 * i
            guard off + 3 < 31 else { break }
            let idx = Int(reply[off])
                | (Int(reply[off + 1]) << 8)
                | (Int(reply[off + 2]) << 16)
                | (Int(reply[off + 3]) << 24)
            guard idx >= 1 && idx <= 225 else { continue }
            let dpi = dpiIndexToValue(idx)
            stages.append(DpiStageEntry(stage: i + 1, dpiX: dpi, dpiY: dpi))
        }
        guard !stages.isEmpty else { return nil }
        let activeOne = min(max(activeZero + 1, 1), stages.count)
        return (activeOne, stages)
    }
}

/// Public ASUS ROG / TUF wireless mouse protocol (`VID 0x0B05`: Gladius / Chakram / Keris / Harpe Ace / Spatha).
/// Derived from G-Helper (`seerge/g-helper`) & community captures: `0x12 0x07` 64-byte Output/Input (RID 0 or 3).
public enum AsusRogProtocol {
    public static let reportLength = 64

    public static func makeBatteryQuery(reportID: UInt8 = 0) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        if reportID == 0 {
            f[0] = 0x12
            f[1] = 0x07
        } else {
            f[0] = reportID
            f[1] = 0x12
            f[2] = 0x07
        }
        return f
    }

    public static func isWakeRefusal(_ raw: [UInt8]) -> Bool {
        if raw.count >= 2 && raw[0] == 0xFF && raw[1] == 0xAA { return true }
        if raw.count >= 3 && raw[1] == 0xFF && raw[2] == 0xAA { return true }
        return false
    }

    public static func parseBatteryReply(_ raw: [UInt8]) -> BatteryReading? {
        guard !isWakeRefusal(raw), raw.count >= 10 else { return nil }
        let body: [UInt8]
        if raw[0] == 0x12 && raw[1] == 0x07 {
            body = raw
        } else if raw.count >= 11 && raw[1] == 0x12 && raw[2] == 0x07 {
            body = Array(raw.dropFirst())
        } else {
            return nil
        }
        let pct = Int(body[4])
        let charging = body[9] > 0
        // 0 without charging means standby/asleep, not empty
        guard (0...100).contains(pct), !(pct == 0 && !charging) else { return nil }
        let state: ChargeState = charging ? (pct >= 100 ? .full : .charging) : (pct <= 15 ? .lowDischarging : .discharging)
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(body[9]),
            source: "ASUS ROG HID (0x12 0x07)",
            rawHex: HexUtil.format(Array(body.prefix(11)))
        )
    }

    public static func makeKeyboardBatteryQuery(reportID: UInt8 = 0) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        if reportID == 0 {
            f[0] = 0x12
            f[1] = 0x01
        } else {
            f[0] = reportID
            f[1] = 0x12
            f[2] = 0x01
        }
        return f
    }

    /// ASUS ROG wireless keyboard `0x12 0x01` reply (verified on ROG Strix Scope RX TKL Wireless):
    /// Without leading reportID: `body[0]=0x12, body[1]=0x01, body[5]=percent, body[8]=charging`.
    public static func parseKeyboardBatteryReply(_ raw: [UInt8]) -> BatteryReading? {
        guard !isWakeRefusal(raw), raw.count >= 9 else { return nil }
        let body: [UInt8]
        if raw[0] == 0x12 && raw[1] == 0x01 {
            body = raw
        } else if raw.count >= 10 && raw[1] == 0x12 && raw[2] == 0x01 {
            body = Array(raw.dropFirst())
        } else {
            return nil
        }
        if body[5] == 0xFF && body.count > 6 && body[6] == 0xAA { return nil }
        let pct = Int(body[5])
        let charging = body[8] > 0
        guard (0...100).contains(pct), !(pct == 0 && !charging) else { return nil }
        let state: ChargeState = charging ? (pct >= 100 ? .full : .charging) : (pct <= 15 ? .lowDischarging : .discharging)
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(body[8]),
            source: "ASUS ROG Keyboard HID (0x12 0x01)",
            rawHex: HexUtil.format(Array(body.prefix(10)))
        )
    }
}

/// Public Corsair Slipstream / Bragi wireless mouse protocol (`VID 0x1B1C`: Dark Core / M65 / M75 / Scimitar / Harpoon / Ironclaw / Katar).
/// Channel: `UsagePage 0xFF42`, 64-byte Output/Input (unnumbered). Target `0x09` = paired slot 1 behind receiver, `0x08` = direct/cable.
/// Command `0x02` (Get Property): `0x0F` = battery in tenths of percent (u16 LE), `0x10` = charge state (1=charging, 2=discharging, 3=full).
public enum CorsairBragiProtocol {
    public static let reportLength = 64
    public static let targetDirect: UInt8 = 0x08
    public static let targetReceiverSlot1: UInt8 = 0x09
    public static let cmdGetProperty: UInt8 = 0x02
    public static let propBatteryLevel: UInt8 = 0x0F
    public static let propBatteryStatus: UInt8 = 0x10

    public static func makeGetProperty(target: UInt8, property: UInt8) -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[0] = target
        f[1] = cmdGetProperty
        f[2] = property
        return f
    }

    public static func parseBatteryTenths(_ raw: [UInt8]) -> Int? {
        guard raw.count >= 5,
              raw[1] == cmdGetProperty,
              raw[2] == 0x00 else { return nil }
        let tenths = Int(raw[3]) | (Int(raw[4]) << 8)
        guard tenths > 0 && tenths <= 1000 else { return nil }
        return tenths
    }

    public static func parseChargeStatus(_ raw: [UInt8]) -> ChargeState? {
        guard raw.count >= 5,
              raw[1] == cmdGetProperty,
              raw[2] == 0x00 else { return nil }
        let code = Int(raw[3]) | (Int(raw[4]) << 8)
        switch code {
        case 1: return .charging
        case 2: return .discharging
        case 3: return .full
        default: return nil
        }
    }
}

/// Public HyperX NGENUITY wireless mouse protocol (`VID 0x03F0` / `0x0951`: Pulsefire Haste / Haste 2 / Haste 2 S).
/// Supports modern NGENUITY `0x50 0x02 -> 0x51 0x02 <pct> <chg> <temp> <mV>` and legacy Haste 1 `0x51`.
public enum HyperXNgenuityProtocol {
    public static let reportLength = 64

    public static func makeBatteryQuery() -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[0] = 0x50
        f[1] = 0x02
        return f
    }

    public static func makeLegacyHasteQuery() -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[0] = 0x51
        return f
    }

    public static func parseNgenuityBatteryReply(_ raw: [UInt8]) -> BatteryReading? {
        guard raw.count >= 8, raw[0] == 0x51, raw[1] == 0x02 else { return nil }
        let pct = Int(raw[2])
        guard (0...100).contains(pct) else { return nil }
        let chg = raw[3]
        if pct == 0 && chg == 0 { return nil }
        let tempRaw = Int16(bitPattern: UInt16(raw[4]) | (UInt16(raw[5]) << 8))
        let tempC: Int? = (tempRaw > 0 && tempRaw < 85) ? Int(tempRaw) : nil
        let state: ChargeState
        switch chg {
        case 0: state = pct <= 15 ? .lowDischarging : .discharging
        case 1: state = .charging
        case 2: state = .full
        default: state = .unknown
        }
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(chg),
            temperatureC: tempC,
            source: "HyperX NGENUITY HID (0x50/0x51)",
            rawHex: HexUtil.format(Array(raw.prefix(10)))
        )
    }

    public static func parseLegacyHasteReply(_ raw: [UInt8]) -> BatteryReading? {
        guard raw.count >= 6, raw[0] == 0x51, raw[1] != 0x02 else { return nil }
        let pct = Int(raw[4])
        guard pct >= 1 && pct <= 100 else { return nil }
        let chg = raw[5]
        let state: ChargeState
        switch chg {
        case 0: state = pct <= 15 ? .lowDischarging : .discharging
        case 1: state = .charging
        case 2: state = .full
        default: state = .unknown
        }
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: Int(chg),
            source: "HyperX Pulsefire Haste HID (0x51)",
            rawHex: HexUtil.format(Array(raw.prefix(8)))
        )
    }
}

/// Public WLmouse / G-Wolves 64-byte Feature Report battery protocol (`VID 0x361D` / `0x33E4`).
/// Request: `00 00 02 02 00 83 ...`, reply: `A1 ... 83 <charging> <percent>`.
public enum WlmouseFeatureProtocol {
    public static let reportLength = 64

    public static func makeBatteryQuery() -> [UInt8] {
        var f = [UInt8](repeating: 0, count: reportLength)
        f[2] = 0x02
        f[3] = 0x02
        f[5] = 0x83
        return f
    }

    public static func parseBatteryReply(_ raw: [UInt8]) -> BatteryReading? {
        guard raw.count >= 8, raw[0] == 0xA1 else { return nil }
        // Find marker 0x83 within bytes 2..6
        for idx in 2...5 {
            if raw[idx] == 0x83, idx + 2 < raw.count {
                let charging = raw[idx + 1] != 0
                let pct = Int(raw[idx + 2])
                guard (1...100).contains(pct) else { return nil }
                let state: ChargeState = charging ? (pct >= 100 ? .full : .charging) : (pct <= 15 ? .lowDischarging : .discharging)
                return BatteryReading(
                    percent: pct,
                    chargeState: state,
                    rawStatus: Int(raw[idx + 1]),
                    source: "WLmouse / G-Wolves 64B Feature (0x83)",
                    rawHex: HexUtil.format(Array(raw.prefix(10)))
                )
            }
        }
        return nil
    }
}
