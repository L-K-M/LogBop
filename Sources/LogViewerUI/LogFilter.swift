import Foundation
import LogViewerCore
import Observation

/// Publishes unfiltered rows immediately and coalesces filtered revisions on
/// a worker. Capture and query checks keep old work from replacing new rows.
@MainActor @Observable
public final class LogFilter {
    public var entries: [LogEntry] { result.entries }
    public var highlight: NSRegularExpression? { result.highlight }
    public private(set) var regexValid = true
    public private(set) var isFiltering = false

    private struct Result {
        var entries: [LogEntry] = []
        var highlight: NSRegularExpression?
        var query: LogQuery?
        var captureID: UUID?
    }

    private var result = Result()

    private struct Input: Equatable {
        var revision: Int
        var captureID: UUID
        var query: LogQuery
    }

    @ObservationIgnored private var input: Input?
    @ObservationIgnored private var source: [LogEntry] = []
    @ObservationIgnored private var projection = LogProjection()
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Thread-safe so detached projection work can observe a superseded filter.
    @ObservationIgnored private let gate = GenerationGate()
    @ObservationIgnored private var requestedHighlight: NSRegularExpression?

    public init() {}

    /// Whether the currently displayed rows use the given query and capture.
    public func isApplied(_ query: LogQuery, captureID: UUID) -> Bool {
        result.captureID == captureID && result.query == query
    }

    public func update(_ source: [LogEntry], revision: Int, captureID: UUID, query: LogQuery) {
        let next = Input(revision: revision, captureID: captureID, query: query)
        if input?.query != query {
            requestedHighlight = query.regex
            regexValid = query.text.isEmpty || !query.isRegex || requestedHighlight != nil
        }
        if input?.captureID != captureID {
            projection = LogProjection()
            // Keep the previous rows on screen. `isApplied` reports them as stale
            // until the replacement projection is published, so the list does not
            // flash empty while a provisional fragment matures into a new capture.
        }
        input = next
        self.source = source
        if query.isEmpty || !regexValid {
            result = Result(entries: regexValid ? source : [], highlight: requestedHighlight,
                            query: query, captureID: captureID)
            isFiltering = false
            return
        }
        isFiltering = !isApplied(query, captureID: captureID)
        guard task == nil else { return }
        let generation = gate.current()
        let observedGate = gate
        task = Task { [weak self] in
            while !Task.isCancelled, let self, observedGate.current() == generation, let current = self.input,
                  !current.query.isEmpty, self.regexValid {
                let source = self.source
                let previous = self.projection
                let highlight = self.requestedHighlight
                let isCancelled: @Sendable () -> Bool = { observedGate.current() != generation }
                let nextProjection = await Task.detached(priority: .userInitiated) {
                    var result = previous
                    result.update(source, query: current.query, isCancelled: isCancelled)
                    return result
                }.value
                guard !Task.isCancelled, observedGate.current() == generation else { return }
                if self.input?.captureID == current.captureID {
                    self.projection = nextProjection
                    if self.input?.query == current.query {
                        self.result = Result(entries: nextProjection.entries, highlight: highlight,
                                             query: current.query, captureID: current.captureID)
                        self.isFiltering = false
                    }
                }
                if self.input == current {
                    self.task = nil
                    return
                }
            }
            if let self, observedGate.current() == generation { self.task = nil }
        }
    }

    public func stop() {
        _ = gate.next()
        task?.cancel()
        task = nil
        isFiltering = false
    }
}

/// A monotonic counter that detached work can read without leaving its executor.
private final class GenerationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func current() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}
