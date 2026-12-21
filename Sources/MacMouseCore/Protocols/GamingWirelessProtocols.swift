import Foundation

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
