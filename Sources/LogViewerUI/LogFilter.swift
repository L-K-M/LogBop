import Foundation
import LogViewerCore
import Observation

/// Publishes unfiltered rows immediately and coalesces filtered revisions on
/// a worker. Capture and query checks keep old work from replacing new rows.
@MainActor @Observable
public final class LogFilter {
    public private(set) var entries: [LogEntry] = []
    public private(set) var highlight: NSRegularExpression?
    public private(set) var regexValid = true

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

    public init() {}

    public func update(_ source: [LogEntry], revision: Int, captureID: UUID, query: LogQuery) {
        let next = Input(revision: revision, captureID: captureID, query: query)
        if input?.query != query {
            highlight = query.regex
            regexValid = query.text.isEmpty || !query.isRegex || highlight != nil
        }
        if input?.captureID != captureID {
            projection = LogProjection()
            if !query.isEmpty { entries = [] }
        }
        input = next
        self.source = source
        if query.isEmpty {
            entries = source
            stop()
            return
        }
        guard task == nil else { return }
        let generation = generation
        task = Task { [weak self] in
            while !Task.isCancelled, let self, self.generation == generation, let current = self.input {
                let source = self.source
                let previous = self.projection
                let result = await Task.detached(priority: .userInitiated) {
                    var result = previous
                    result.update(source, query: current.query)
                    return result
                }.value
                guard !Task.isCancelled, self.generation == generation else { return }
                if self.input?.captureID == current.captureID {
                    self.projection = result
                    if self.input?.query == current.query { self.entries = result.entries }
                }
                if self.input == current {
                    self.task = nil
                    return
                }
            }
        }
    }

    public func stop() {
        generation = UUID()
        task?.cancel()
        task = nil
    }
}
