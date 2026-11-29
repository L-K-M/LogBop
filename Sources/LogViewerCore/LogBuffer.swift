/// Bounded entry history and counts for the newest 20,000 entries.
public struct LogBuffer: Sendable {
    public private(set) var accumulator: LogAccumulator
    private var levels: [LogLevel] = []
    private var levelHead = 0
    public private(set) var counts: [LogLevel: Int] = [:]
    private let countWindow = 20_000

    public init(accumulator: LogAccumulator = LogAccumulator()) {
        self.accumulator = accumulator
        self.levels = accumulator.entries.suffix(20_000).map(\.level)
        for level in levels { counts[level, default: 0] += 1 }
    }

    @discardableResult
    public mutating func append(_ lines: [String]) -> [LogEntry] {
        appendDetailed(lines).finalized
    }

    @discardableResult
    public mutating func appendDetailed(_ lines: [String]) -> LogAccumulator.AppendResult {
        let nextID = accumulator.nextID
        let result = accumulator.appendDetailed(lines: lines)
        let start = LogProjection.lowerBound(accumulator.entries, id: nextID)
        for entry in accumulator.entries[start...] {
            levels.append(entry.level)
            counts[entry.level, default: 0] += 1
        }
        // If retention dropped more entries than this count window, rebuild
        // from the retained suffix. Normal live appends touch only new levels.
        let desired = min(countWindow, accumulator.entries.count)
        while levels.count - levelHead > desired {
            counts[levels[levelHead], default: 0] -= 1
            levelHead += 1
        }
        if levelHead > 4096 {
            levels.removeFirst(levelHead)
            levelHead = 0
        }
        return result
    }

    public mutating func flush() -> LogEntry? { accumulator.flush() }
}
