import Foundation

public struct ParsedReportSummary: Codable, Equatable {
    public let reportID: Int?
    public let usagePage: Int
    public let usage: Int
    public let inputBytes: Int
    public let outputBytes: Int
    public let featureBytes: Int
    public let note: String

    public init(
        reportID: Int?,
        usagePage: Int,
        usage: Int,
        inputBytes: Int,
        outputBytes: Int,
        featureBytes: Int,
        note: String
    ) {
        self.reportID = reportID
        self.usagePage = usagePage
        self.usage = usage
        self.inputBytes = inputBytes
        self.outputBytes = outputBytes
        self.featureBytes = featureBytes
        self.note = note
    }
}

public enum HidDescriptorParser {
    public static func describeUsagePage(_ page: Int) -> String {
        switch page {
        case 0x01: return "Generic Desktop"
        case 0x06: return "Generic Device Controls"
        case 0x07: return "Keyboard/Keypad"
        case 0x08: return "LED"
        case 0x09: return "Button"
        case 0x0C: return "Consumer"
        case 0x84: return "Power Device"
        case 0x85: return "Battery System"
        case 0xFF00...0xFFFF: return "Vendor-Defined"
        default: return String(format: "Page 0x%04X", page)
        }
    }

    public static func describeUsage(page: Int, usage: Int) -> String {
        switch (page, usage) {
        case (0x01, 0x00): return "Undefined"
        case (0x01, 0x01): return "Pointer"
        case (0x01, 0x02): return "Mouse"
        case (0x01, 0x06): return "Keyboard"
        case (0x01, 0x80): return "System Control"
        case (0x06, 0x20): return "Battery Strength"
        case (0x0C, 0x01): return "Consumer Control"
        case (0x85, 0x65): return "Absolute State of Charge"
        case (0x85, 0x66): return "Remaining Capacity"
        case (0x85, 0x44): return "Charging"
        case (0x85, 0x45): return "Discharging"
        case (0xFF00...0xFFFF, _): return String(format: "Vendor Usage 0x%04X", usage)
        default: return String(format: "Usage 0x%04X", usage)
        }
    }

    /// Parses a raw HID report descriptor into per-(collection, reportID) byte lengths.
    public static func parse(_ bytes: [UInt8]) -> [ParsedReportSummary] {
        var i = 0
        var usagePage = 0
        var usageStack: [Int] = []
        var currentReportID: Int? = nil
        var reportSize = 0
        var reportCount = 0
        var pendingUsage: Int? = nil
        var collectionStack: [(page: Int, usage: Int)] = []

        struct Key: Hashable {
            let reportID: Int?
            let page: Int
            let usage: Int
        }
        struct Acc {
            var inBits = 0
            var outBits = 0
            var featBits = 0
        }
        var accMap: [Key: Acc] = [:]
        var order: [Key] = []

        func readUnsigned(_ offset: Int, _ count: Int) -> Int {
            var value = 0
            for k in 0..<count where offset + k < bytes.count {
                value |= Int(bytes[offset + k]) << (8 * k)
            }
            return value
        }

        func currentTarget() -> (page: Int, usage: Int) {
            if let top = collectionStack.first {
                return top
            }
            return (usagePage, pendingUsage ?? 0)
        }

        func addBits(kind: Int, bits: Int) {
            guard bits > 0 else { return }
            let target = currentTarget()
            let key = Key(reportID: currentReportID, page: target.page, usage: target.usage)
            if accMap[key] == nil {
                accMap[key] = Acc()
                order.append(key)
            }
            switch kind {
            case 8: accMap[key]!.inBits += bits
            case 9: accMap[key]!.outBits += bits
            case 11: accMap[key]!.featBits += bits
            default: break
            }
        }

        while i < bytes.count {
            let prefix = bytes[i]
            if prefix == 0xFE { // Long item
                if i + 2 >= bytes.count { break }
                let len = Int(bytes[i + 1])
                i += 3 + len
                continue
            }
            let sizeCode = Int(prefix & 0x03)
            let dataSize = sizeCode == 3 ? 4 : sizeCode
            let itemType = Int((prefix >> 2) & 0x03)
            let tag = Int((prefix >> 4) & 0x0F)
            let data = readUnsigned(i + 1, dataSize)
            i += 1 + dataSize

            switch itemType {
            case 0: // Main
                switch tag {
                case 8, 9, 11: // Input, Output, Feature
                    addBits(kind: tag, bits: reportSize * reportCount)
                    pendingUsage = nil
                case 10: // Collection
                    let u = pendingUsage ?? 0
                    collectionStack.append((usagePage, u))
                    pendingUsage = nil
                case 12: // End Collection
                    if !collectionStack.isEmpty {
                        collectionStack.removeLast()
                    }
                    pendingUsage = nil
                default:
                    pendingUsage = nil
                }
            case 1: // Global
                switch tag {
                case 0: usagePage = data
                case 7: reportSize = data
                case 8: currentReportID = data
                case 9: reportCount = data
                case 10: usageStack.append(usagePage) // Push (simplified)
                case 11: if let prev = usageStack.popLast() { usagePage = prev } // Pop
                default: break
                }
            case 2: // Local
                if tag == 0 {
                    pendingUsage = data
                }
            default:
                break
            }
        }

        return order.compactMap { key in
            guard let acc = accMap[key] else { return nil }
            let idOverhead = key.reportID == nil ? 0 : 1
            let inBytes = acc.inBits > 0 ? ((acc.inBits + 7) / 8 + idOverhead) : 0
            let outBytes = acc.outBits > 0 ? ((acc.outBits + 7) / 8 + idOverhead) : 0
            let featBytes = acc.featBits > 0 ? ((acc.featBits + 7) / 8 + idOverhead) : 0
            var note = "\(describeUsagePage(key.page)) / \(describeUsage(page: key.page, usage: key.usage))"
            if key.page >= 0xFF00 && featBytes > 0 {
                note += " [私有 Feature 通道]"
            } else if key.page == 0x85 || key.page == 0x06 {
                note += " [标准电池相关]"
            } else if key.reportID == 5 && inBytes >= 16 {
                note += " [疑似状态上报通道]"
            }
            return ParsedReportSummary(
                reportID: key.reportID,
                usagePage: key.page,
                usage: key.usage,
                inputBytes: inBytes,
                outputBytes: outBytes,
                featureBytes: featBytes,
                note: note
            )
        }
    }

    public static func containsBatteryUsage(_ bytes: [UInt8]) -> Bool {
        let items = parse(bytes)
        return items.contains { $0.usagePage == 0x85 || ($0.usagePage == 0x06 && $0.usage == 0x20) }
    }
}
