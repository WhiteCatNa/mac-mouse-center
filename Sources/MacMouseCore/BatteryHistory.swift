import Foundation

public struct BatterySample: Codable, Equatable {
    public let timestamp: TimeInterval
    public let percent: Int
    public let isCharging: Bool
    public let pollingRateHz: Int?

    public init(timestamp: TimeInterval, percent: Int, isCharging: Bool, pollingRateHz: Int? = nil) {
        self.timestamp = timestamp
        self.percent = percent
        self.isCharging = isCharging
        self.pollingRateHz = pollingRateHz
    }
}

public struct RuntimeEstimate: Equatable {
    public let hours: Double?
    public let drainPerHourPercent: Double?
    public let isMeasured: Bool
    public let summaryText: String

    public init(hours: Double?, drainPerHourPercent: Double?, isMeasured: Bool, summaryText: String) {
        self.hours = hours
        self.drainPerHourPercent = drainPerHourPercent
        self.isMeasured = isMeasured
        self.summaryText = summaryText
    }
}

public enum BatteryHistoryStore {
    public static let maxSamplesPerDevice = 200

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/mac-mouse-center/battery-history.json")
    }

    public static var legacyURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/xiaomi-mouse/battery-history.json")
    }

    public static func deviceKey(vid: Int, pid: Int, fallbackID: String? = nil) -> String {
        if vid == 0 && pid == 0,
           let fb = fallbackID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fb.isEmpty {
            return "BLE:\(fb.uppercased())"
        }
        return String(format: "%04X:%04X", vid, pid)
    }

    public static func loadAll(from url: URL? = nil) -> [String: [BatterySample]] {
        if let customURL = url {
            guard let data = try? Data(contentsOf: customURL),
                  let dict = try? JSONDecoder().decode([String: [BatterySample]].self, from: data) else {
                return [:]
            }
            return dict
        }
        if FileManager.default.fileExists(atPath: defaultURL.path),
           let data = try? Data(contentsOf: defaultURL),
           let dict = try? JSONDecoder().decode([String: [BatterySample]].self, from: data) {
            return dict
        }
        if FileManager.default.fileExists(atPath: legacyURL.path),
           let data = try? Data(contentsOf: legacyURL),
           let dict = try? JSONDecoder().decode([String: [BatterySample]].self, from: data) {
            saveAll(dict, to: defaultURL)
            return dict
        }
        return [:]
    }

    public static func saveAll(_ dict: [String: [BatterySample]], to url: URL = defaultURL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(dict)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal persistence error
        }
    }

    @discardableResult
    public static func record(
        vid: Int,
        pid: Int,
        percent: Int,
        isCharging: Bool,
        pollingRateHz: Int?,
        fallbackID: String? = nil,
        now: TimeInterval = Date().timeIntervalSince1970,
        url: URL = defaultURL
    ) -> [BatterySample] {
        guard (0...100).contains(percent) else { return [] }
        var all = loadAll(from: url)
        let key = deviceKey(vid: vid, pid: pid, fallbackID: fallbackID)
        var list = all[key] ?? []

        if let last = list.last {
            let elapsed = now - last.timestamp
            let unchanged = last.percent == percent && last.isCharging == isCharging && last.pollingRateHz == pollingRateHz
            if unchanged && elapsed < 600 {
                return list
            }
        }

        list.append(BatterySample(timestamp: now, percent: percent, isCharging: isCharging, pollingRateHz: pollingRateHz))
        if list.count > maxSamplesPerDevice {
            list = Array(list.suffix(maxSamplesPerDevice))
        }
        all[key] = list
        saveAll(all, to: url)
        return list
    }

    public static func estimateRuntime(
        currentPercent: Int,
        isCharging: Bool,
        pollingRateHz: Int?,
        samples: [BatterySample]
    ) -> RuntimeEstimate {
        if isCharging {
            if currentPercent >= 100 {
                return RuntimeEstimate(hours: nil, drainPerHourPercent: nil, isMeasured: false, summaryText: "已充满 100%，可拔掉充电线")
            }
            return RuntimeEstimate(hours: nil, drainPerHourPercent: nil, isMeasured: false, summaryText: "正在充电中（当前 \(currentPercent)%）")
        }

        // Check measured discharge span: find contiguous discharging tail
        var tail: [BatterySample] = []
        for s in samples.reversed() {
            if s.isCharging { break }
            tail.append(s)
        }
        tail.reverse()

        if let first = tail.first, let last = tail.last {
            let dtHours = (last.timestamp - first.timestamp) / 3600.0
            let drop = Double(first.percent - last.percent)
            if dtHours >= 0.25 && drop >= 2.0 {
                let rate = drop / dtHours
                if rate > 0.05 && rate < 60.0 {
                    let rem = Double(currentPercent) / rate
                    return RuntimeEstimate(
                        hours: rem,
                        drainPerHourPercent: rate,
                        isMeasured: true,
                        summaryText: String(format: "预计续航约 %.1f 小时（实测约 %.1f%%/时）", rem, rate)
                    )
                }
            }
        }

        // Engineering baseline estimate by active wireless polling rate
        let fullBatteryHours: Double
        let rateLabel: String
        let tip: String
        switch pollingRateHz {
        case .some(let hz) where hz >= 8000:
            fullBatteryHours = 18.0
            rateLabel = "8000 Hz"
            tip = "（调至 1000 Hz 可延长续航）"
        case .some(let hz) where hz >= 4000:
            fullBatteryHours = 30.0
            rateLabel = "4000 Hz"
            tip = "（调至 1000 Hz 可延长续航）"
        case .some(let hz) where hz >= 2000:
            fullBatteryHours = 48.0
            rateLabel = "2000 Hz"
            tip = "（调至 1000 Hz 可延长续航）"
        case .some(let hz) where hz <= 125:
            fullBatteryHours = 120.0
            rateLabel = "低功耗 \(hz) Hz"
            tip = "（长续航节能模式）"
        case .some(let hz):
            fullBatteryHours = 105.0
            rateLabel = "\(hz) Hz"
            tip = "（当前为高续航均衡模式）"
        case .none:
            fullBatteryHours = 105.0
            rateLabel = "日常无线模式"
            tip = ""
        }
        let estHours = fullBatteryHours * (Double(currentPercent) / 100.0)
        return RuntimeEstimate(
            hours: estHours,
            drainPerHourPercent: 100.0 / fullBatteryHours,
            isMeasured: false,
            summaryText: String(format: "按当前 %@ 估算约 %.1f 小时%@", rateLabel, estHours, tip)
        )
    }
}
