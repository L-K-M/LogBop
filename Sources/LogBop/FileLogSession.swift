import Foundation
import LogViewerCore
import Observation

/// Keeps the session's file descriptor, parsing and projection input ordered.
private actor FileLogWorker {
    struct Snapshot: Sendable {
        var display: LogBuffer?
        var trimmed: Bool
        var hadPreview: Bool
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
        let previousPreview = lastFragment != nil
        let changed = !update.lines.isEmpty || update.fragment != lastFragment || update.previousFragment != nil
        if update.startsNewFile {
            if let fragment = update.previousFragment { buffer.append([fragment]) }
            _ = buffer.flush()
        }
        if !update.lines.isEmpty { buffer.append(update.lines) }
        lastFragment = update.fragment
        omittedOlderLines = omittedOlderLines || update.omittedOlderLines
        var display = buffer
        if changed, let fragment = update.fragment { display.append([fragment]) }
        return Snapshot(display: changed ? display : nil,
                        trimmed: omittedOlderLines || display.accumulator.droppedCount > 0,
                        hadPreview: previousPreview, atEnd: update.atEnd, waitingForFile: update.waitingForFile)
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
    private let publicationInterval: Duration
    private let clock = ContinuousClock()
    private var lastPublication: ContinuousClock.Instant?

    enum Status: Equatable {
        case opening, reading, watching, waitingForFile, failed(String)
    }

    init(url: URL, publicationInterval: Duration = .milliseconds(100)) {
        self.url = url
        self.publicationInterval = publicationInterval
    }

    func read() async {
        let worker = FileLogWorker(url: url)
        var unpublished: FileLogWorker.Snapshot?
        while !Task.isCancelled {
            do {
                let snapshot = try await worker.poll()
                guard !Task.isCancelled else { return }
                if snapshot.display != nil { unpublished = snapshot }
                if let next = unpublished, snapshot.atEnd || isPublicationDue, let display = next.display {
                    // A provisional EOF line can become a continuation on the
                    // preceding entry. Rebuild the projection if it changes.
                    if next.hadPreview { captureID = UUID() }
                    entries = display.accumulator.entries
                    counts = display.counts
                    revision += 1
                    lastPublication = clock.now
                    unpublished = nil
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

    private var isPublicationDue: Bool {
        guard let lastPublication else { return true }
        return clock.now >= lastPublication + publicationInterval
    }
}
