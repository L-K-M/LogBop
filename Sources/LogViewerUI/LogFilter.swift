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
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var requestedHighlight: NSRegularExpression?

    /// Query edits wait for a short pause so typing does not start a
    /// full-history scan per keystroke. Live revisions are never debounced.
    @ObservationIgnored static let debounceInterval: Duration = .milliseconds(120)

    public init() {}

    /// Whether the currently displayed rows use the given query and capture.
    public func isApplied(_ query: LogQuery, captureID: UUID) -> Bool {
        result.captureID == captureID && result.query == query
    }

    public func update(_ source: [LogEntry], revision: Int, captureID: UUID, query: LogQuery) {
        let next = Input(revision: revision, captureID: captureID, query: query)
        let queryChanged = input?.query != query
        if queryChanged {
            requestedHighlight = query.regex
            regexValid = query.text.isEmpty || !query.isRegex || requestedHighlight != nil
        }
        if input?.captureID != captureID {
            projection = LogProjection()
            result = Result()
            cancelWork()
        }
        input = next
        self.source = source
        if query.isEmpty || !regexValid {
            result = Result(entries: regexValid ? source : [], highlight: requestedHighlight,
                            query: query, captureID: captureID)
            isFiltering = false
            cancelWork()
            return
        }
        isFiltering = !isApplied(query, captureID: captureID)
        if queryChanged {
            scheduleDebouncedFilter()
        } else if task == nil {
            startFilter()
        }
    }

    public func stop() {
        cancelWork()
        isFiltering = false
    }

    private func cancelWork() {
        generation = UUID()
        task?.cancel()
        task = nil
        debounce?.cancel()
        debounce = nil
    }

    private func scheduleDebouncedFilter() {
        debounce?.cancel()
        let generation = generation
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: LogFilter.debounceInterval) } catch { return }
            guard let self, !Task.isCancelled, self.generation == generation else { return }
            self.startFilter()
        }
    }

    private func startFilter() {
        debounce?.cancel()
        debounce = nil
        task?.cancel()
        let generation = self.generation
        task = Task { [weak self] in
            while !Task.isCancelled, let self, self.generation == generation, let current = self.input,
                  !current.query.isEmpty, self.regexValid {
                let source = self.source
                let previous = self.projection
                let highlight = self.requestedHighlight
                let query = current.query
                let captureID = current.captureID
                // The scan runs off the main actor but observes cancellation, so
                // a newer query or capture stops it between entries instead of
                // stacking full-history passes.
                let scan = Task.detached(priority: .userInitiated) {
                    var projection = previous
                    let completed = projection.update(source, query: query, isCancelled: { Task.isCancelled })
                    return (completed, projection)
                }
                let value: (Bool, LogProjection) = await withTaskCancellationHandler {
                    await scan.value
                } onCancel: {
                    scan.cancel()
                }
                guard !Task.isCancelled, self.generation == generation, value.0 else { return }
                if self.input?.captureID == captureID, self.input?.query == query {
                    self.projection = value.1
                    self.result = Result(entries: value.1.entries, highlight: highlight,
                                         query: query, captureID: captureID)
                    self.isFiltering = false
                }
                if self.input == current {
                    self.task = nil
                    return
                }
            }
            if let self, self.generation == generation { self.task = nil }
        }
    }
}
