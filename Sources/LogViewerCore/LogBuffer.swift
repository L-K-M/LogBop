/// Bounded entry history and counts for the newest 20,000 entries.
public struct LogBuffer: Sendable {
    public private(set) var accumulator: LogAccumulator
    private var levels: [LogLevel] = []
    private var levelHead = 0
    public private(set) var counts: [LogLevel: Int] = [:]
    private let countWindow = 20_000

    public init(accumulator: LogAccumulator = LogAccumulator()) {
        self.accumulator = accumulator
        self.levels = accumulator.entries.suffix(countWindow).map(\.level)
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
        return finalized
    }

    public mutating func flush() -> LogEntry? { accumulator.flush() }

    /// Clears history and the newest-entry counts together.
    ///
    /// `accumulator.removeAll()` alone leaves `counts` describing entries that
    /// are no longer retained; hosts that reset a buffer should use this instead.
    public mutating func removeAll() {
        accumulator.removeAll()
        levels.removeAll(keepingCapacity: true)
        levelHead = 0
        counts.removeAll(keepingCapacity: true)
    }
}
