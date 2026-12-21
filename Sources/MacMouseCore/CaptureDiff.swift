import Foundation

public struct CapturedPacket: Codable, Equatable {
    public let channel: String   // e.g. "if1 RID=5 len=24" or "if0 TAIL len=5"
    public let bytes: [UInt8]

    public init(channel: String, bytes: [UInt8]) {
        self.channel = channel
        self.bytes = bytes
    }
}

public struct ByteDiffEntry: Codable, Equatable, Identifiable {
    public var id: String { "\(channel)#\(index)" }
    public let channel: String
    public let index: Int
    public let beforeValues: [UInt8]
    public let afterValues: [UInt8]

    public init(channel: String, index: Int, beforeValues: [UInt8], afterValues: [UInt8]) {
        self.channel = channel
        self.index = index
        self.beforeValues = beforeValues
        self.afterValues = afterValues
    }

    public var summary: String {
        let b = beforeValues.map { String(format: "%02x", $0) }.joined(separator: "/")
        let a = afterValues.map { String(format: "%02x", $0) }.joined(separator: "/")
        return "\(channel) byte[\(index)]: \(b.isEmpty ? "无" : b) → \(a.isEmpty ? "无" : a)"
    }
}

public struct CaptureDiffResult: Codable, Equatable {
    public let newChannels: [String]
    public let missingChannels: [String]
    public let changedBytes: [ByteDiffEntry]
    public let baselinePacketCount: Int
    public let afterPacketCount: Int

    public init(
        newChannels: [String],
        missingChannels: [String],
        changedBytes: [ByteDiffEntry],
        baselinePacketCount: Int,
        afterPacketCount: Int
    ) {
        self.newChannels = newChannels
        self.missingChannels = missingChannels
        self.changedBytes = changedBytes
        self.baselinePacketCount = baselinePacketCount
        self.afterPacketCount = afterPacketCount
    }

    public var hasMeaningfulChange: Bool {
        !newChannels.isEmpty || !missingChannels.isEmpty || !changedBytes.isEmpty
    }
}

public enum CaptureDiffAnalyzer {
    public static func compare(baseline: [CapturedPacket], after: [CapturedPacket]) -> CaptureDiffResult {
        let baseByChannel = Dictionary(grouping: baseline, by: \.channel)
        let afterByChannel = Dictionary(grouping: after, by: \.channel)
        let baseKeys = Set(baseByChannel.keys)
        let afterKeys = Set(afterByChannel.keys)

        let newChannels = afterKeys.subtracting(baseKeys).sorted()
        let missingChannels = baseKeys.subtracting(afterKeys).sorted()
        var changed: [ByteDiffEntry] = []

        for ch in baseKeys.intersection(afterKeys).sorted() {
            let bPackets = baseByChannel[ch] ?? []
            let aPackets = afterByChannel[ch] ?? []
            let maxLen = max(bPackets.map(\.bytes.count).max() ?? 0, aPackets.map(\.bytes.count).max() ?? 0)
            for idx in 0..<maxLen {
                let bVals = Set(bPackets.compactMap { idx < $0.bytes.count ? $0.bytes[idx] : nil }).sorted()
                let aVals = Set(aPackets.compactMap { idx < $0.bytes.count ? $0.bytes[idx] : nil }).sorted()
                // Only flag bytes whose value set strictly changed across phases
                if bVals != aVals {
                    changed.append(ByteDiffEntry(
                        channel: ch,
                        index: idx,
                        beforeValues: bVals,
                        afterValues: aVals
                    ))
                }
            }
        }

        return CaptureDiffResult(
            newChannels: newChannels,
            missingChannels: missingChannels,
            changedBytes: changed,
            baselinePacketCount: baseline.count,
            afterPacketCount: after.count
        )
    }

    public static func format(_ diff: CaptureDiffResult) -> String {
        var lines: [String] = []
        lines.append("基准阶段报文数: \(diff.baselinePacketCount)  |  操作后报文数: \(diff.afterPacketCount)")
        if !diff.hasMeaningfulChange {
            lines.append("未观察到通道或字节集合变化。")
            return lines.joined(separator: "\n")
        }
        if !diff.newChannels.isEmpty {
            lines.append("新增通道:")
            for c in diff.newChannels { lines.append("  + \(c)") }
        }
        if !diff.missingChannels.isEmpty {
            lines.append("消失通道:")
            for c in diff.missingChannels { lines.append("  - \(c)") }
        }
        if !diff.changedBytes.isEmpty {
            lines.append("发生变化的字节 (\(diff.changedBytes.count) 处):")
            for e in diff.changedBytes {
                lines.append("  • \(e.summary)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
