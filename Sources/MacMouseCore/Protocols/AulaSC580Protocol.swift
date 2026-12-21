import Foundation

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
