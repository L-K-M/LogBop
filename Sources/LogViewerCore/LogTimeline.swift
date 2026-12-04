/// Bounded counts for the visible projection of a log. Each interval retains
/// a jump target so navigation never has to scan the log on the UI actor.
public struct LogTimeline: Equatable, Sendable {
    public enum Axis: Equatable, Sendable {
        case time(start: Int64, end: Int64)
        case entryOrder(count: Int)
    }

    public struct Bucket: Equatable, Sendable {
        public private(set) var counts: [LogLevel: Int] = [:]
        private var firstByLevel: [LogLevel: LogEntry.ID] = [:]

        /// Prefer the earliest entry of the most severe level in this interval.
        public var jumpEntryID: LogEntry.ID? {
            LogTimeline.levels.lazy.compactMap { firstByLevel[$0] }.first
        }

        fileprivate mutating func add(_ entry: LogEntry) {
            counts[entry.level, default: 0] += 1
            if firstByLevel[entry.level] == nil { firstByLevel[entry.level] = entry.id }
        }
    }

    public static let levels = LogLevel.filterable + [.unknown]
    public let axis: Axis
    public let buckets: [Bucket]
    public let peak: Int

    /// Use logged civil time when it spans more than one instant. Undated
    /// entries inherit the preceding time (the first logged time for a leading
    /// preamble). Otherwise use equal groups of entries in displayed order.
    public static func build(entries: [LogEntry], bucketCount: Int = 256,
                             isCancelled: () -> Bool = { false }) -> Self? {
        guard !entries.isEmpty, !isCancelled() else { return nil }
        let requestedCount = min(entries.count, max(1, min(256, bucketCount)))
        var times: [Int64?] = []
        times.reserveCapacity(entries.count)
        var first: Int64?
        var earliest: Int64?
        var latest: Int64?
        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 256), isCancelled() { return nil }
            let time = timestamp(of: entry)
            times.append(time)
            if let time {
                if first == nil { first = time }
                earliest = min(earliest ?? time, time)
                latest = max(latest ?? time, time)
            }
        }

        let axis: Axis
        let count: Int
        if let earliest, let latest, earliest < latest {
            axis = .time(start: earliest, end: latest)
            count = Int(min(Int64(requestedCount), latest - earliest))
        } else {
            axis = .entryOrder(count: entries.count)
            count = requestedCount
        }

        var buckets = Array(repeating: Bucket(), count: count)
        var previousTime = first
        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 256), isCancelled() { return nil }
            let bucket: Int
            switch axis {
            case .time(let start, let end):
                previousTime = times[index] ?? previousTime
                let elapsed = (previousTime ?? start) - start
                bucket = min(count - 1, Int(elapsed * Int64(count) / (end - start)))
            case .entryOrder:
                bucket = index * count / entries.count
            }
            buckets[bucket].add(entry)
        }
        guard !isCancelled() else { return nil }
        return Self(axis: axis, buckets: buckets, peak: buckets.lazy.flatMap(\.counts.values).max() ?? 1)
    }

    private static func timestamp(of entry: LogEntry) -> Int64? {
        if !entry.timestamp.isEmpty, let time = LogTimestamp.civilMilliseconds(entry.timestamp) { return time }
        // Recognize an ISO-style date at the start of a plain row without
        // changing the stored message or scanning through an entire long line.
        let bytes = (entry.timestamp.isEmpty ? entry.message : entry.timestamp).utf8
        guard let first = bytes.first, (48...57).contains(first) else { return nil }
        let prefix = Array(bytes.prefix(23))
        guard prefix.count >= 19, prefix[4] == 45, prefix[7] == 45, prefix[10] == 84 || prefix[10] == 32 else {
            return nil
        }
        var timestamp = String(decoding: prefix[8..<10], as: UTF8.self) + "."
        timestamp += String(decoding: prefix[5..<7], as: UTF8.self) + "."
        timestamp += String(decoding: prefix[0..<4], as: UTF8.self) + " "
        timestamp += String(decoding: prefix[11..<19], as: UTF8.self)
        if prefix.count > 19 {
            switch prefix[19] {
            case 44, 46: // comma or decimal point
                let fraction = prefix.dropFirst(20).prefix { (48...57).contains($0) }
                guard !fraction.isEmpty else { return nil }
                timestamp += "." + String(decoding: fraction, as: UTF8.self) + String(repeating: "0", count: 3 - fraction.count)
            case 9, 32, 43, 45, 90: break // tab, space or ISO time-zone suffix
            default: return nil
            }
        }
        // Like Go to Time, use logged wall-clock fields rather than applying
        // the viewing Mac's time zone to the capture.
        return LogTimestamp.civilMilliseconds(timestamp)
    }
}
