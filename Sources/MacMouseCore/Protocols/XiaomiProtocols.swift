import Foundation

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
