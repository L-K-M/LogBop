import Foundation
import LogViewerCore
import Observation

/// Keeps the session's file descriptor, parsing and projection input ordered.
actor FileLogWorker {
    struct Snapshot: Sendable {
        var display: LogBuffer?
        var trimmed: Bool
        /// The displayed provisional entry disappeared without becoming the
        /// same real entry, so its ID can be reused by an unrelated entry.
        var previewBrokeIdentity: Bool
        var atEnd: Bool
        var waitingForFile: Bool
    }

    private let tail: LogFileTail
    private var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic, maximumTextBytes: 32 * 1024 * 1024))
    private var omittedOlderLines = false
    private var lastFragment: String?
    /// The ID of the provisional entry in the most recent display snapshot.
    /// Fragments that are already continuations produce no provisional entry.
    private var provisionalEntryID: Int?

    init(url: URL) {
        tail = LogFileTail(url: url)
    }

    func poll() throws -> Snapshot {
        let update = try tail.poll()
        let publishedProvisionalID = provisionalEntryID
        let changed = !update.lines.isEmpty || update.fragment != lastFragment || update.previousFragment != nil
        var identityBroke = false
        var boundaryDisposition: LogAccumulator.LineDisposition?
        var firstLineDisposition: LogAccumulator.LineDisposition?

        if update.startsNewFile {
            if let fragment = update.previousFragment {
                boundaryDisposition = buffer.appendDetailed([fragment]).lineDispositions.first
            }
            _ = buffer.flush()
        }
        if !update.lines.isEmpty {
            let result = buffer.appendDetailed(update.lines)
            if !update.startsNewFile { firstLineDisposition = result.lineDispositions.first }
        }

        if publishedProvisionalID != nil {
            if update.startsNewFile {
                // Rotation commits the fragment as a line even though it never
                // received a newline. It only preserves the preview identity
                // when that line becomes its own entry.
                identityBroke = boundaryDisposition != .newEntry
            } else if !update.lines.isEmpty {
                // The first completed line contains the previously displayed
                // fragment. A continuation or ignored line means the preview's
                // ID can now belong to an unrelated entry.
                identityBroke = firstLineDisposition != .newEntry
            }
        }

        lastFragment = update.fragment
        omittedOlderLines = omittedOlderLines || update.omittedOlderLines
        var display = buffer
        if changed {
            var nextProvisionalID: Int?
            if let fragment = update.fragment {
                let candidateID = display.accumulator.nextID
                let disposition = display.appendDetailed([fragment]).lineDispositions.first
                if disposition == .newEntry { nextProvisionalID = candidateID }
            } else if !update.atEnd, update.lines.isEmpty, !update.startsNewFile {
                // During a bounded catch-up read the tail does not publish the
                // still-growing fragment. Keep its identity state so the first
                // completed line is still checked when it arrives.
                nextProvisionalID = publishedProvisionalID
            }

            // A fragment can change classification as bytes arrive (for example
            // "  at" becoming "  at "). If a published standalone preview turns
            // into a continuation before it even completes, its old row identity
            // cannot survive.
            if let publishedProvisionalID, !update.startsNewFile, update.lines.isEmpty,
               update.fragment != nil, nextProvisionalID != publishedProvisionalID {
                identityBroke = true
            }
            provisionalEntryID = nextProvisionalID
        }

        return Snapshot(display: changed ? display : nil,
                        trimmed: omittedOlderLines || display.accumulator.droppedCount > 0,
                        previewBrokeIdentity: identityBroke,
                        atEnd: update.atEnd, waitingForFile: update.waitingForFile)
    }
}

@MainActor @Observable
final class FileLogSession {
    let url: URL
    private(set) var entries: [LogEntry] = []
    private(set) var counts: [LogLevel: Int] = [:]
    private(set) var trimmed = false
    private(set) var revision = 0
    private(set) var captureID = UUID()
    private(set) var status: Status = .opening
    var findRequest = 0

    enum Status: Equatable {
        case opening, reading, watching, waitingForFile, failed(String)
    }

    init(url: URL) { self.url = url }

    func read() async {
        let worker = FileLogWorker(url: url)
        while !Task.isCancelled {
            do {
                let snapshot = try await worker.poll()
                guard !Task.isCancelled else { return }
                // A provisional EOF line usually matures into the same entry
                // and can keep its row identity. Reset only when it was absorbed
                // or reclassified, making its old ID available to another row.
                if let display = snapshot.display {
                    if snapshot.previewBrokeIdentity { captureID = UUID() }
                    entries = display.accumulator.entries
                    counts = display.counts
                    revision += 1
                }
                if trimmed != snapshot.trimmed { trimmed = snapshot.trimmed }
                let next: Status = snapshot.waitingForFile ? .waitingForFile : snapshot.atEnd ? .watching : .reading
                if status != next { status = next }
                if !snapshot.atEnd {
                    await Task.yield()
                    continue
                }
            } catch {
                guard !Task.isCancelled else { return }
                let next = Status.failed(error.localizedDescription)
                if status != next { status = next }
            }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
        }
    }
}
