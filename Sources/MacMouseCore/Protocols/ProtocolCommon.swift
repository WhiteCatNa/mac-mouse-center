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

