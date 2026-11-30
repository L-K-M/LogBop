import Foundation
import LogViewerCore
import Observation

/// Owns the descriptor and retains only committed entries.
private actor FileLogWorker {
    struct Snapshot: Sendable {
        var historyChanged: Bool
        var appendedEntries: Int
        var fragment: String?
        var fileSize: UInt64?
        var omittedOlderLines: Bool
        var atEnd: Bool
        var waitingForFile: Bool
    }

    private let tail: LogFileTail
    private var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic, maximumTextBytes: 32 * 1024 * 1024))

    init(url: URL) {
        tail = LogFileTail(url: url)
    }

    func poll() throws -> Snapshot {
        let update = try tail.poll()
        let nextID = buffer.accumulator.nextID
        let detailCount = buffer.accumulator.entries.last?.details.count
        let omittedDetails = buffer.accumulator.entries.last?.omittedDetailCount
        if update.startsNewFile {
            if let fragment = update.previousFragment { buffer.append([fragment]) }
            _ = buffer.flush()
        }
        if !update.lines.isEmpty { buffer.append(update.lines) }

        let appended = buffer.accumulator.nextID - nextID
        let tailEntry = buffer.accumulator.entries.last
        return Snapshot(historyChanged: appended > 0 || tailEntry?.details.count != detailCount
                            || tailEntry?.omittedDetailCount != omittedDetails,
                        appendedEntries: appended, fragment: update.fragment, fileSize: update.fileSize,
                        omittedOlderLines: update.omittedOlderLines, atEnd: update.atEnd,
                        waitingForFile: update.waitingForFile)
    }

    /// Only share the buffer with the UI when a publication is due.
    func history() -> LogBuffer { buffer }
}

@MainActor @Observable
final class FileLogSession {
    let url: URL
    private(set) var entries: [LogEntry] = []
    private(set) var counts: [LogLevel: Int] = [:]
    private(set) var preview: String?
    private(set) var trimmed = false
    private(set) var revision = 0
    private(set) var captureID = UUID()
    private(set) var status: Status = .opening
    private(set) var fileSize: UInt64?
    private(set) var entriesPerSecond = 0.0
    var findRequest = 0
    var findNextRequest = 0
    var findPreviousRequest = 0
    var goToTimeRequest = 0

    private let publicationInterval: Duration
    private let pollInterval: Duration
    private let rateInterval: Duration

    enum Status: Equatable {
        case opening, reading, watching, waitingForFile, failed(String)
    }

    init(url: URL, publicationInterval: Duration = .milliseconds(100), pollInterval: Duration = .milliseconds(350),
         rateInterval: Duration = .seconds(2)) {
        self.url = url
        self.publicationInterval = publicationInterval
        self.pollInterval = pollInterval
        self.rateInterval = rateInterval
    }

    func read() async {
        let worker = FileLogWorker(url: url)
        let capture = UUID()
        captureID = capture
        if revision > 0 {
            entries = []
            counts = [:]
            revision += 1
        }
        preview = nil
        trimmed = false
        fileSize = nil
        entriesPerSecond = 0
        status = .opening

        var pendingHistory = false
        var lastPublication: ContinuousClock.Instant?
        var rateStart: ContinuousClock.Instant?
        var liveEntries = 0
        while isReading(capture) {
            do {
                let snapshot = try await worker.poll()
                guard isReading(capture) else { return }
                pendingHistory = pendingHistory || snapshot.historyChanged
                if fileSize != snapshot.fileSize { fileSize = snapshot.fileSize }
                if snapshot.omittedOlderLines && !trimmed { trimmed = true }

                let now = ContinuousClock.now
                let publicationDue = lastPublication.map { now >= $0 + publicationInterval } ?? true
                let visiblePreview = Self.visiblePreview(fragment: snapshot.fragment, atEnd: snapshot.atEnd)
                // Publish pending rows before the strip changes, early if needed,
                // so a line that commits moves from the strip into the list in one
                // update instead of vanishing from both until the next publication.
                if pendingHistory && (snapshot.atEnd || publicationDue || preview != visiblePreview) {
                    guard await publishHistory(from: worker, capture: capture) else { return }
                    pendingHistory = false
                    lastPublication = now
                }
                if preview != visiblePreview { preview = visiblePreview }

                if let start = rateStart {
                    liveEntries += snapshot.appendedEntries
                    let elapsed = start.duration(to: now)
                    if elapsed >= rateInterval {
                        let components = elapsed.components
                        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
                        let rate = Double(liveEntries) / seconds
                        if entriesPerSecond != rate { entriesPerSecond = rate }
                        liveEntries = 0
                        rateStart = now
                    }
                } else if snapshot.atEnd {
                    // Opening history is separate from live activity.
                    rateStart = now
                }

                let next: Status = snapshot.waitingForFile ? .waitingForFile : snapshot.atEnd ? .watching : .reading
                if status != next { status = next }
                if !snapshot.atEnd {
                    await Task.yield()
                    continue
                }
            } catch {
                guard isReading(capture) else { return }
                if pendingHistory {
                    guard await publishHistory(from: worker, capture: capture) else { return }
                    pendingHistory = false
                    lastPublication = ContinuousClock.now
                }
                fileSize = nil
                entriesPerSecond = 0
                rateStart = nil
                liveEntries = 0
                let next = Status.failed(error.localizedDescription)
                if status != next { status = next }
            }
            do { try await Task.sleep(for: pollInterval) } catch { return }
        }
    }

    /// The strip shows a fragment only when a poll reaches the end of the
    /// file. A batch that stops at its size cap usually ends partway through
    /// a line whose rest is already on disk, which is not a live tail.
    nonisolated static func visiblePreview(fragment: String?, atEnd: Bool) -> String? {
        atEnd ? fragment : nil
    }

    private func isReading(_ capture: UUID) -> Bool {
        !Task.isCancelled && captureID == capture
    }

    private func publishHistory(from worker: FileLogWorker, capture: UUID) async -> Bool {
        let history = await worker.history()
        guard isReading(capture) else { return false }
        entries = history.accumulator.entries
        counts = history.counts
        if history.accumulator.droppedCount > 0 && !trimmed { trimmed = true }
        revision += 1
        return true
    }
}
