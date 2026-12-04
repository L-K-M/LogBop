import Foundation
import LogViewerCore
import Observation

/// Publishes unfiltered rows immediately and coalesces filtered revisions on
/// a worker. Capture and query checks keep old work from replacing new rows.
@MainActor @Observable
public final class LogFilter {
    public var entries: [LogEntry] { result.entries }
    public var highlight: NSRegularExpression? { result.highlight }
    /// Whether the displayed query's regex ran past the projection's time
    /// budget on one line, which leaves no rows to show.
    public var isRegexTooSlow: Bool { result.isRegexTooSlow }
    public private(set) var regexValid = true
    public private(set) var isFiltering = false

    private struct Result {
        var entries: [LogEntry] = []
        var highlight: NSRegularExpression?
        var isRegexTooSlow = false
        var query: LogQuery?
        var captureID: UUID?
        var revision: Int?
        var sequence: Int?
    }

    private var result = Result()

    var timelineInput: (sequence: Int, captureID: UUID, query: LogQuery, entries: [LogEntry])? {
        guard let sequence = result.sequence, let captureID = result.captureID, let query = result.query else { return nil }
        return (sequence, captureID, query, result.entries)
    }

    private struct Input: Equatable {
        var revision: Int
        var captureID: UUID
        var query: LogQuery
        /// Distinguishes two updates that carry the same revision, capture and
        /// query. A host may publish new entries without changing the revision;
        /// the scan loop must notice and rescan the newest source.
        var sequence: Int
    }

    @ObservationIgnored private var input: Input?
    @ObservationIgnored private var source: [LogEntry] = []
    @ObservationIgnored private var projection = LogProjection()
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var scanGeneration = UUID()
    @ObservationIgnored private var requestedHighlight: NSRegularExpression?
    @ObservationIgnored private var updateSequence = 0

    private let waitForQueryDebounce: @MainActor () async throws -> Void
    private let waitBeforeApplyingScan: @MainActor () async -> Void

    public convenience init() {
        self.init(waitForQueryDebounce: { try await Task.sleep(for: .milliseconds(120)) })
    }

    init(waitForQueryDebounce: @escaping @MainActor () async throws -> Void,
         waitBeforeApplyingScan: @escaping @MainActor () async -> Void = {}) {
        self.waitForQueryDebounce = waitForQueryDebounce
        self.waitBeforeApplyingScan = waitBeforeApplyingScan
    }

    /// Whether the currently displayed rows use the given query and capture.
    public func isApplied(_ query: LogQuery, captureID: UUID) -> Bool {
        result.captureID == captureID && result.query == query
    }

    /// Whether the displayed rows also include the requested live revision.
    public func isApplied(_ query: LogQuery, captureID: UUID, revision: Int) -> Bool {
        isApplied(query, captureID: captureID) && result.revision == revision
    }

    /// The displayed row with the given ID, if `entries` contains it.
    ///
    /// The displayed rows can lag a pending query, capture or revision, so the
    /// row may be one the pending result excludes, or an older copy of an
    /// entry that is still growing. Entry IDs restart with each capture, so
    /// drop stored IDs when the capture changes, and check `isApplied` before
    /// acting on the row as part of the requested query.
    public func displayedEntry(id: LogEntry.ID) -> LogEntry? {
        let entries = result.entries
        let index = LogProjection.lowerBound(entries, id: id)
        return index < entries.count && entries[index].id == id ? entries[index] : nil
    }

    public func update(_ source: [LogEntry], revision: Int, captureID: UUID, query: LogQuery) {
        let next = Input(revision: revision, captureID: captureID, query: query, sequence: updateSequence)
        updateSequence += 1
        let queryChanged = input?.query != query
        let captureChanged = input?.captureID != captureID
        if queryChanged {
            requestedHighlight = query.regex
            regexValid = query.isValid
            debounceTask?.cancel()
            debounceTask = nil
        }
        if queryChanged || captureChanged {
            cancelScan()
        }
        if captureChanged { projection = LogProjection() }
        input = next
        self.source = source
        if query.isEmpty || !regexValid {
            result = Result(entries: regexValid ? source : [], highlight: requestedHighlight,
                            query: query, captureID: captureID, revision: revision, sequence: next.sequence)
            isFiltering = false
            return
        }
        // Keep the previous rows and highlight together until the new
        // projection is ready, even if the capture's IDs have changed.
        isFiltering = !isApplied(query, captureID: captureID)
        if queryChanged {
            debounceTask = Task { [weak self, waitForQueryDebounce] in
                do { try await waitForQueryDebounce() } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.debounceTask = nil
                self.startScan()
            }
        } else if debounceTask == nil {
            startScan()
        }
    }

    private func startScan() {
        guard scanTask == nil else { return }
        let generation = scanGeneration
        scanTask = Task { [weak self] in
            defer {
                if self?.scanGeneration == generation { self?.scanTask = nil }
            }
            while !Task.isCancelled, let current = self?.input,
                  let source = self?.source, let previous = self?.projection {
                let highlight = self?.requestedHighlight
                let scan = Task.detached(priority: .userInitiated) { () -> LogProjection? in
                    var candidate = previous
                    guard candidate.update(source, query: current.query, isCancelled: { Task.isCancelled }) else {
                        return nil
                    }
                    return candidate
                }
                let updated = await withTaskCancellationHandler {
                    await scan.value
                } onCancel: {
                    scan.cancel()
                }
                await self?.waitBeforeApplyingScan()
                guard let self, !Task.isCancelled, self.scanGeneration == generation, let updated else { return }
                self.projection = updated
                self.result = Result(entries: updated.entries, highlight: highlight,
                                     isRegexTooSlow: updated.isRegexTooSlow, query: current.query,
                                     captureID: current.captureID, revision: current.revision, sequence: current.sequence)
                self.isFiltering = false
                if self.input == current { return }
            }
        }
    }

    private func cancelScan() {
        scanGeneration = UUID()
        scanTask?.cancel()
        scanTask = nil
    }

    public func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        cancelScan()
        input = nil
        source = []
        isFiltering = false
    }
}
