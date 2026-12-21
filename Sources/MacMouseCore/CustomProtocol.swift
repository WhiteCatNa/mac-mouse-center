import Foundation

/// Declarative JSON protocol plugin rule (v2) supporting:
/// - Feature reports & Output/Input round-trips
/// - Built-in checksum algorithms (`none`, `sum16_le`, `sum8`, `xor8`, `compx_0x55`, `aula_neg_sum8`)
/// - Multi-format battery encodings (`u8`, `u8_mask`, `u16_le_tenths`, `u16_be_tenths`, `mv_u16_le`, `mv_u16_be`)
/// - Bitmask or value-list charge state parsing, temperature, and schema validation.
public struct CustomProtocolRule: Codable, Equatable {
    public let id: String
    public let name: String
    public let enabled: Bool?
    public let vidHex: String
    public let pidHex: String
    public let usagePageHex: String
    public let reportType: String        // "feature" or "output_input"
    public let reportID: Int
    public let reportLength: Int
    public let queryHex: String          // space-separated hex bytes
    public let checksumType: String?     // "none", "sum16_le", "sum8", "xor8", "compx_0x55", "aula_neg_sum8"
    public let checksumRange: [Int]?     // [start, endInclusive]
    public let checksumOffset: Int?      // byte index where checksum is written
    public let matchOffset: Int?
    public let matchValueHex: String?
    public let percentOffset: Int
    public let percentEncoding: String?  // "u8", "u8_mask", "u16_le_tenths", "u16_be_tenths", "mv_u16_le", "mv_u16_be"
    public let percentMask: Int?         // bitmask e.g. 127 (0x7F)
    public let chargeStateOffset: Int?
    public let chargingBitMask: Int?     // if set, (byte & mask) != 0 => charging
    public let chargingValues: [Int]?
    public let fullValues: [Int]?
    public let dischargingValues: [Int]?
    public let tempOffset: Int?

    public init(
        id: String,
        name: String,
        enabled: Bool? = true,
        vidHex: String,
        pidHex: String,
        usagePageHex: String,
        reportType: String,
        reportID: Int,
        reportLength: Int,
        queryHex: String,
        checksumType: String? = nil,
        checksumRange: [Int]? = nil,
        checksumOffset: Int? = nil,
        matchOffset: Int? = nil,
        matchValueHex: String? = nil,
        percentOffset: Int,
        percentEncoding: String? = nil,
        percentMask: Int? = nil,
        chargeStateOffset: Int? = nil,
        chargingBitMask: Int? = nil,
        chargingValues: [Int]? = nil,
        fullValues: [Int]? = nil,
        dischargingValues: [Int]? = nil,
        tempOffset: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.vidHex = vidHex
        self.pidHex = pidHex
        self.usagePageHex = usagePageHex
        self.reportType = reportType
        self.reportID = reportID
        self.reportLength = reportLength
        self.queryHex = queryHex
        self.checksumType = checksumType
        self.checksumRange = checksumRange
        self.checksumOffset = checksumOffset
        self.matchOffset = matchOffset
        self.matchValueHex = matchValueHex
        self.percentOffset = percentOffset
        self.percentEncoding = percentEncoding
        self.percentMask = percentMask
        self.chargeStateOffset = chargeStateOffset
        self.chargingBitMask = chargingBitMask
        self.chargingValues = chargingValues
        self.fullValues = fullValues
        self.dischargingValues = dischargingValues
        self.tempOffset = tempOffset
    }

    public var vid: Int? { parseHex(vidHex) }
    public var pid: Int? { parseHex(pidHex) }
    public var usagePage: Int? { parseHex(usagePageHex) }
    public var queryBytes: [UInt8] {
        queryHex
            .split(whereSeparator: { $0 == " " || $0 == "," || $0 == ":" })
            .compactMap { UInt8($0.replacingOccurrences(of: "0x", with: ""), radix: 16) }
    }
    public var matchByte: UInt8? {
        guard let v = matchValueHex else { return nil }
        return UInt8(v.replacingOccurrences(of: "0x", with: ""), radix: 16)
    }

    public var isEnabled: Bool {
        (enabled ?? true) && !id.hasPrefix("example_")
    }

    /// Builds a padded TX frame of length `reportLength` and injects the configured checksum (if any).
    public func buildQueryFrame() -> [UInt8] {
        let len = max(reportLength, max(queryBytes.count, 1))
        var frame = [UInt8](repeating: 0, count: len)
        for (i, b) in queryBytes.enumerated() where i < len {
            frame[i] = b
        }
        guard let algo = checksumType?.lowercased(), !algo.isEmpty, algo != "none" else {
            return frame
        }
        let defaultEnd = algo == "sum16_le" ? max(0, len - 3) : max(0, len - 2)
        let startIdx = max(0, min(checksumRange?.first ?? 0, len - 1))
        let endIdx = max(startIdx, min(checksumRange?.dropFirst().first ?? defaultEnd, len - 1))
        let slice = Array(frame[startIdx...endIdx])

        switch algo {
        case "sum16_le":
            let sum = slice.reduce(UInt32(0)) { $0 + UInt32($1) }
            let off = checksumOffset ?? max(0, len - 2)
            if off + 1 < len {
                frame[off] = UInt8(sum & 0xFF)
                frame[off + 1] = UInt8((sum >> 8) & 0xFF)
            }
        case "sum8":
            let sum = slice.reduce(UInt32(0)) { $0 + UInt32($1) }
            let off = checksumOffset ?? (len - 1)
            if off < len { frame[off] = UInt8(sum & 0xFF) }
        case "xor8":
            let x = slice.reduce(UInt8(0)) { $0 ^ $1 }
            let off = checksumOffset ?? (len - 1)
            if off < len { frame[off] = x }
        case "compx_0x55":
            let sum = slice.reduce(0) { $0 + Int($1) }
            let off = checksumOffset ?? (len - 1)
            if off < len { frame[off] = UInt8((0x55 - sum) & 0xFF) }
        case "aula_neg_sum8":
            let sum = slice.reduce(0) { $0 + Int($1) }
            let off = checksumOffset ?? (len - 1)
            if off < len { frame[off] = UInt8((0 - sum) & 0xFF) }
        default:
            break
        }
        return frame
    }

    /// Validates rule structure, hex fields, report bounds, and checksum config.
    public func validate() -> [String] {
        var issues: [String] = []
        if id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append("id 不能为空")
        }
        if vid == nil { issues.append("vidHex 无效: \(vidHex)") }
        if pid == nil { issues.append("pidHex 无效: \(pidHex)") }
        if usagePage == nil { issues.append("usagePageHex 无效: \(usagePageHex)") }
        if reportType != "feature" && reportType != "output_input" {
            issues.append("reportType 必须为 feature 或 output_input（当前: \(reportType)）")
        }
        if reportLength < 2 || reportLength > 1024 {
            issues.append("reportLength 超出合理范围 (2..1024): \(reportLength)")
        }
        if reportID < 0 || reportID > 255 {
            issues.append("reportID 超出 0..255: \(reportID)")
        }
        if queryBytes.isEmpty {
            issues.append("queryHex 解析为空")
        }
        if percentOffset < 0 || percentOffset >= reportLength {
            issues.append("percentOffset (\(percentOffset)) 越界 reportLength (\(reportLength))")
        }
        if let mOff = matchOffset, (mOff < 0 || mOff >= reportLength) {
            issues.append("matchOffset (\(mOff)) 越界")
        }
        if let cOff = chargeStateOffset, (cOff < 0 || cOff >= reportLength) {
            issues.append("chargeStateOffset (\(cOff)) 越界")
        }
        if let algo = checksumType?.lowercased(),
           !["", "none", "sum16_le", "sum8", "xor8", "compx_0x55", "aula_neg_sum8"].contains(algo) {
            issues.append("未知 checksumType: \(algo)")
        }
        if let enc = percentEncoding?.lowercased(),
           !["", "u8", "u8_mask", "u16_le_tenths", "u16_be_tenths", "mv_u16_le", "mv_u16_be"].contains(enc) {
            issues.append("未知 percentEncoding: \(enc)")
        }
        return issues
    }

    public func parseReply(_ reply: [UInt8]) -> BatteryReading? {
        guard reply.contains(where: { $0 != 0 }) else { return nil }
        guard reply.count > percentOffset else { return nil }
        if let mOff = matchOffset, let mVal = matchByte {
            guard reply.count > mOff, reply[mOff] == mVal else { return nil }
        }

        let pct: Int
        let enc = percentEncoding?.lowercased() ?? "u8"
        switch enc {
        case "u8_mask":
            let mask = UInt8((percentMask ?? 0x7F) & 0xFF)
            pct = Int(reply[percentOffset] & mask)
        case "u16_le_tenths":
            guard reply.count > percentOffset + 1 else { return nil }
            let tenths = Int(reply[percentOffset]) | (Int(reply[percentOffset + 1]) << 8)
            pct = Int((Double(tenths) / 10.0).rounded())
        case "u16_be_tenths":
            guard reply.count > percentOffset + 1 else { return nil }
            let tenths = (Int(reply[percentOffset]) << 8) | Int(reply[percentOffset + 1])
            pct = Int((Double(tenths) / 10.0).rounded())
        case "mv_u16_le":
            guard reply.count > percentOffset + 1 else { return nil }
            let mv = Int(reply[percentOffset]) | (Int(reply[percentOffset + 1]) << 8)
            guard (2800...4500).contains(mv) else { return nil }
            pct = Self.millivoltsToPercent(mv)
        case "mv_u16_be":
            guard reply.count > percentOffset + 1 else { return nil }
            let mv = (Int(reply[percentOffset]) << 8) | Int(reply[percentOffset + 1])
            guard (2800...4500).contains(mv) else { return nil }
            pct = Self.millivoltsToPercent(mv)
        default:
            if let mask = percentMask {
                pct = Int(reply[percentOffset] & UInt8(mask & 0xFF))
            } else {
                pct = Int(reply[percentOffset])
            }
        }
        guard (0...100).contains(pct) else { return nil }

        var state: ChargeState = .unknown
        var rawStatus: Int? = nil
        if let cOff = chargeStateOffset, reply.count > cOff {
            let v = Int(reply[cOff])
            rawStatus = v
            if let bitMask = chargingBitMask {
                state = (v & bitMask) != 0 ? (pct >= 100 ? .full : .charging) : .discharging
            } else if chargingValues?.contains(v) == true {
                state = .charging
            } else if fullValues?.contains(v) == true {
                state = .full
            } else if dischargingValues?.contains(v) == true {
                state = .discharging
            }
        }
        var temp: Int? = nil
        if let tOff = tempOffset, reply.count > tOff {
            let tv = Int(reply[tOff])
            if tv > 0 && tv < 100 { temp = tv }
        }
        return BatteryReading(
            percent: pct,
            chargeState: state,
            rawStatus: rawStatus,
            temperatureC: temp,
            source: "自定义协议: \(name)",
            rawHex: HexUtil.format(Array(reply.prefix(min(reply.count, 24))))
        )
    }

    /// Standard 1S Li-Po discharge curve approximation (3300 mV = 0% ... 4200 mV = 100%).
    public static func millivoltsToPercent(_ mv: Int) -> Int {
        let curve: [(Int, Int)] = [
            (4200, 100), (4120, 95), (4060, 90), (3980, 80), (3910, 70),
            (3850, 60), (3800, 50), (3760, 40), (3720, 30), (3670, 20),
            (3600, 10), (3500, 5), (3300, 0)
        ]
        if mv >= 4200 { return 100 }
        if mv <= 3300 { return 0 }
        for i in 0..<(curve.count - 1) {
            let (vHi, pHi) = curve[i]
            let (vLo, pLo) = curve[i + 1]
            if mv <= vHi && mv >= vLo {
                let frac = Double(mv - vLo) / Double(vHi - vLo)
                return Int((Double(pLo) + frac * Double(pHi - pLo)).rounded())
            }
        }
        return 0
    }

    private func parseHex(_ raw: String) -> Int? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "0x", with: "")
        return Int(cleaned, radix: 16)
    }
}

public enum CustomProtocolStore {
    public static var defaultConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/mac-mouse-center/protocols.json")
    }

    public static var legacyConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/xiaomi-mouse/protocols.json")
    }

    public static func load(from url: URL? = nil) -> [CustomProtocolRule] {
        let urls = url.map { [$0] } ?? [defaultConfigURL, legacyConfigURL]
        var seen = Set<String>()
        var merged: [CustomProtocolRule] = []
        for u in urls {
            guard FileManager.default.fileExists(atPath: u.path),
                  let data = try? Data(contentsOf: u),
                  let rules = try? JSONDecoder().decode([CustomProtocolRule].self, from: data) else {
                continue
            }
            for r in rules where !seen.contains(r.id) {
                seen.insert(r.id)
                merged.append(r)
            }
        }
        return merged
    }

    public static func validateAll(from url: URL? = nil) -> [(rule: CustomProtocolRule, issues: [String])] {
        load(from: url).map { ($0, $0.validate()) }
    }
}
