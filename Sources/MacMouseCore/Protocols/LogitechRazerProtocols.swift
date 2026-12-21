import Foundation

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
