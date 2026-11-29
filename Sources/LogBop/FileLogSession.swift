import Foundation
import LogViewerCore
import Observation

/// Keeps the session's file descriptor, parsing and projection input ordered.
actor FileLogWorker {
    struct Snapshot: Sendable {
        var display: LogBuffer?
        /// The not-yet-terminated tail, shown live but kept out of history.
        var preview: String?
        var trimmed: Bool
        var atEnd: Bool
        var waitingForFile: Bool
    }

    private let tail: LogFileTail
    private var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic, maximumTextBytes: 32 * 1024 * 1024))
    private var omittedOlderLines = false
    private var lastFragment: String?

    init(url: URL) {
        tail = LogFileTail(url: url)
    }

    func poll() throws -> Snapshot {
        let update = try tail.poll()
        let changed = !update.lines.isEmpty || update.fragment != lastFragment || update.previousFragment != nil
        if update.startsNewFile {
            if let fragment = update.previousFragment { buffer.append([fragment]) }
            _ = buffer.flush()
        }
        if !update.lines.isEmpty { buffer.append(update.lines) }
        lastFragment = update.fragment
        omittedOlderLines = omittedOlderLines || update.omittedOlderLines
        // The preview is published beside the real history, never inside it, so
        // a fragment that matures cannot leave a duplicate entry behind.
        return Snapshot(display: changed ? buffer : nil,
                        preview: update.fragment,
                        trimmed: omittedOlderLines || buffer.accumulator.droppedCount > 0,
                        atEnd: update.atEnd, waitingForFile: update.waitingForFile)
    }
}

@MainActor @Observable
final class FileLogSession {
    let url: URL
    private(set) var entries: [LogEntry] = []
    /// The unterminated tail currently being written, if any.
    private(set) var preview: String?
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
                var publish = false
                if let display = snapshot.display {
                    entries = display.accumulator.entries
                    counts = display.counts
                    publish = true
                }
                if preview != snapshot.preview {
                    preview = snapshot.preview
                    publish = true
                }
                if publish { revision += 1 }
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
