import Foundation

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
    public let matchOffset: Int?
    public let matchValueHex: String?
    public let percentOffset: Int
    public let chargeStateOffset: Int?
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
        matchOffset: Int? = nil,
        matchValueHex: String? = nil,
        percentOffset: Int,
        chargeStateOffset: Int? = nil,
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
        self.matchOffset = matchOffset
        self.matchValueHex = matchValueHex
        self.percentOffset = percentOffset
        self.chargeStateOffset = chargeStateOffset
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

    public func parseReply(_ reply: [UInt8]) -> BatteryReading? {
        guard reply.contains(where: { $0 != 0 }) else { return nil }
        guard reply.count > percentOffset else { return nil }
        if let mOff = matchOffset, let mVal = matchByte {
            guard reply.count > mOff, reply[mOff] == mVal else { return nil }
        }
        let pct = Int(reply[percentOffset])
        guard (0...100).contains(pct) else { return nil }
        var state: ChargeState = .unknown
        var rawStatus: Int? = nil
        if let cOff = chargeStateOffset, reply.count > cOff {
            let v = Int(reply[cOff])
            rawStatus = v
            if chargingValues?.contains(v) == true {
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
            .appendingPathComponent(".config/xiaomi-mouse/protocols.json")
    }

    public static var openSourceConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/mac-mouse-center/protocols.json")
    }

    public static func load(from url: URL? = nil) -> [CustomProtocolRule] {
        let urls = url.map { [$0] } ?? [openSourceConfigURL, defaultConfigURL]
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
}
