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
    @ObservationIgnored private var generation = UUID()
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
            result = Result()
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
        let generation = generation
        task = Task { [weak self] in
            while !Task.isCancelled, let self, self.generation == generation, let current = self.input,
                  !current.query.isEmpty, self.regexValid {
                let source = self.source
                let previous = self.projection
                let highlight = self.requestedHighlight
                let nextProjection = await Task.detached(priority: .userInitiated) {
                    var result = previous
                    result.update(source, query: current.query)
                    return result
                }.value
                guard !Task.isCancelled, self.generation == generation else { return }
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
            if let self, self.generation == generation { self.task = nil }
        }
    }

    public func stop() {
        generation = UUID()
        task?.cancel()
        task = nil
        isFiltering = false
    }
}
