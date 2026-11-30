/// Bounded entry history and per-level counts over all retained entries.
public struct LogBuffer: Sendable {
    public private(set) var accumulator: LogAccumulator
    private var levels: [LogLevel] = []
    private var levelHead = 0
    public private(set) var counts: [LogLevel: Int] = [:]

    public init(accumulator: LogAccumulator = LogAccumulator()) {
        self.accumulator = accumulator
        self.levels = accumulator.entries.map(\.level)
        for level in levels { counts[level, default: 0] += 1 }
    }

    @discardableResult
    public mutating func append(_ lines: [String]) -> [LogEntry] {
        let nextID = accumulator.nextID
        let finalized = accumulator.append(lines: lines)
        let start = LogProjection.lowerBound(accumulator.entries, id: nextID)
        for entry in accumulator.entries[start...] {
            levels.append(entry.level)
            counts[entry.level, default: 0] += 1
        }
        // Retention can drop entries from the front; keep the level counts in
        // sync with exactly the retained entries.
        while levels.count - levelHead > accumulator.entries.count {
            counts[levels[levelHead], default: 0] -= 1
            levelHead += 1
        }
        if levelHead > 4096 {
            levels.removeFirst(levelHead)
            levelHead = 0
        }
        return finalized
    }

    public mutating func flush() -> LogEntry? { accumulator.flush() }

    /// Clears the retained entries and per-level counts together.
    public mutating func removeAll() {
        accumulator.removeAll()
        levels.removeAll(keepingCapacity: true)
        levelHead = 0
        counts.removeAll(keepingCapacity: true)
    }
}
