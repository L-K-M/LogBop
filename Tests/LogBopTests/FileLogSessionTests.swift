import Foundation
import LogViewerCore
import XCTest
@testable import LogBop

final class FileLogSessionTests: XCTestCase {
    @MainActor
    func testCatchUpPublishesAtMostOncePerIntervalAndAlwaysPublishesTheEnd() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("catch-up.log")
        let line = "09.10.2026 14:23:45.123 *INFO* [main] com.example.App " + String(repeating: "x", count: 120) + "\n"
        let lineCount = 1_572_864 / line.utf8.count
        try String(repeating: line, count: lineCount).write(to: url, atomically: true, encoding: .utf8)

        for (interval, expectedPublications) in [(Duration.zero, 3), (.seconds(10), 2)] {
            let session = FileLogSession(url: url, publicationInterval: interval)
            let task = Task { await session.read() }
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while session.status != .watching, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            task.cancel()
            XCTAssertEqual(session.status, .watching)
            XCTAssertEqual(session.entries.count, lineCount)
            XCTAssertEqual(session.revision, expectedPublications, "interval \(interval)")
            XCTAssertEqual(session.counts[.info], lineCount)
        }
    }

    @MainActor
    func testLiveAppendsArePublishedWithoutWaitingForTheInterval() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("live.log")
        try Data("first\n".utf8).write(to: url)

        let session = FileLogSession(url: url, publicationInterval: .seconds(10))
        let task = Task { await session.read() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while session.status != .watching, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(session.revision, 1)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("second\n".utf8))
        try handle.close()
        while session.revision < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        task.cancel()
        XCTAssertEqual(session.revision, 2)
        XCTAssertEqual(session.entries.map(\.message), ["first", "second"])
    }

    @MainActor
    func testFragmentStaysOutOfHistoryUntilItCompletes() async throws {
        try await withSession(initial: "INFO: growing") { url, session in
            try await waitFor { session.preview == "INFO: growing" }
            let capture = session.captureID
            XCTAssertTrue(session.entries.isEmpty)
            XCTAssertTrue(session.counts.isEmpty)
            XCTAssertEqual(session.revision, 0)
            try append(" line", to: url)
            try await waitFor { session.preview == "INFO: growing line" }
            XCTAssertEqual(session.revision, 0)
            try append("\n", to: url)
            try await waitFor { session.revision == 1 }
            XCTAssertEqual(session.entries.map(\.message), ["INFO: growing line"])
            XCTAssertEqual(session.counts, [.info: 1])
            XCTAssertNil(session.preview)
            XCTAssertEqual(session.captureID, capture)
        }
    }

    @MainActor
    func testSplitAEMHeaderCommitsAsStructuredOnlyAfterNewline() async throws {
        let prefix = "09.10.2026 14"
        let suffix = ":23:45.123 *INFO* [worker] com.example.Logger partial message"
        try await withSession(initial: prefix) { url, session in
            try await waitFor { session.preview == prefix }
            let capture = session.captureID
            try append(suffix, to: url)
            try await waitFor { session.preview == prefix + suffix }
            XCTAssertTrue(session.entries.isEmpty)
            XCTAssertTrue(session.counts.isEmpty)
            XCTAssertEqual(session.revision, 0)

            try append("\n", to: url)
            try await waitFor { session.revision > 0 }
            XCTAssertEqual(session.entries.map(\.message), ["partial message"])
            let entry = try XCTUnwrap(session.entries.first)
            XCTAssertTrue(entry.isStructured)
            XCTAssertEqual(entry.headerLine, prefix + suffix)
            XCTAssertEqual(session.counts, [.info: 1])
            XCTAssertNil(session.preview)
            XCTAssertEqual(session.captureID, capture)
        }
    }

    @MainActor
    func testFragmentCanBecomeADetailWithoutChangingEntryIdentity() async throws {
        try await withSession(initial: "ERROR: failed\n    at App") { url, session in
            try await waitFor { session.revision == 1 && session.preview == "    at App" }
            let committed = try XCTUnwrap(session.entries.first)
            let capture = session.captureID
            try append(".run(App.java:1)\n", to: url)
            try await waitFor { session.revision == 2 }
            XCTAssertNil(session.preview)
            XCTAssertEqual(session.captureID, capture)
            XCTAssertEqual(session.entries.map(\.id), [committed.id])
            XCTAssertEqual(session.entries.first?.details, ["    at App.run(App.java:1)"])
            XCTAssertEqual(session.counts, [.error: 1])
            try await Task.sleep(for: .milliseconds(60))
            XCTAssertEqual(session.revision, 2)
        }
    }

    @MainActor
    func testGrowingStackFrameCommitsWithASeparateEntryInTheSamePoll() async throws {
        let prefix = "  a"
        let suffix = "t Example.run(Example.java:1)"
        try await withSession(initial: "ERROR: root\n" + prefix) { url, session in
            try await waitFor { session.revision == 1 && session.preview == prefix }
            let root = try XCTUnwrap(session.entries.first)
            let capture = session.captureID

            try append(suffix, to: url)
            try await waitFor { session.preview == prefix + suffix }
            XCTAssertEqual(session.entries, [root])
            XCTAssertEqual(session.counts, [.error: 1])
            XCTAssertEqual(session.revision, 1)

            try append("\nINFO: next\n", to: url)
            try await waitFor { session.entries.count == 2 }
            XCTAssertEqual(session.entries.map(\.id), [root.id, root.id + 1])
            XCTAssertEqual(session.entries.map(\.message), ["ERROR: root", "INFO: next"])
            XCTAssertEqual(session.entries.first?.details, [prefix + suffix])
            XCTAssertEqual(session.counts, [.error: 1, .info: 1])
            XCTAssertNil(session.preview)
            XCTAssertEqual(session.captureID, capture)
        }
    }

    @MainActor
    func testRotationCommitsThePreviousFragmentOnce() async throws {
        try await withSession(initial: "first\nunfinished") { url, session in
            try await waitFor { session.revision == 1 && session.preview == "unfinished" }
            let capture = session.captureID
            try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
            try Data("new file\n".utf8).write(to: url)
            try await waitFor { session.entries.count == 3 }
            XCTAssertEqual(session.entries.map(\.message), ["first", "unfinished", "new file"])
            XCTAssertEqual(session.captureID, capture)
            XCTAssertNil(session.preview)
        }
    }

    @MainActor
    func testRotationDrainsLateLineAndCommitsThePreviousFragmentOnce() async throws {
        try await withSession(initial: "first\n") { url, session in
            try await waitFor { session.revision == 1 }
            let capture = session.captureID
            let rotated = url.appendingPathExtension("1")
            try FileManager.default.moveItem(at: url, to: rotated)
            try append("late\nunfinished", to: rotated)
            try Data("new file\n".utf8).write(to: url)
            try await waitFor { session.entries.last?.message == "new file" }
            XCTAssertEqual(session.entries.map(\.message), ["first", "late", "unfinished", "new file"])
            XCTAssertEqual(session.captureID, capture)
            XCTAssertNil(session.preview)
        }
    }

    @MainActor
    func testFileSizeClearsWhenTheFollowedPathDisappears() async throws {
        try await withSession(initial: "first\n") { url, session in
            try await waitFor { session.status == .watching }
            XCTAssertEqual(session.fileSize, 6)
            try FileManager.default.removeItem(at: url)
            try await waitFor { session.status == .waitingForFile }
            XCTAssertNil(session.fileSize)
            XCTAssertEqual(session.entries.map(\.message), ["first"])
        }
    }

    @MainActor
    func testRateCountsEntriesRatherThanPublications() async throws {
        try await withSession(initial: "first\n", rateInterval: .milliseconds(250)) { url, session in
            try await waitFor { session.status == .watching }
            XCTAssertEqual(session.entriesPerSecond, 0)
            try append(String(repeating: "INFO: live\n", count: 30), to: url)
            try await waitFor { session.entriesPerSecond > 0 }
            XCTAssertEqual(session.entries.count, 31)
            XCTAssertEqual(session.revision, 2)
            XCTAssertGreaterThan(session.entriesPerSecond, 25)
            try await waitFor { session.entriesPerSecond == 0 }
        }
    }

    @MainActor
    private func withSession(initial: String, rateInterval: Duration = .seconds(2),
                             _ run: (URL, FileLogSession) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("current.log")
        try Data(initial.utf8).write(to: url)
        let session = FileLogSession(url: url, pollInterval: .milliseconds(10), rateInterval: rateInterval)
        let reader = Task { await session.read() }
        defer { reader.cancel() }
        try await run(url, session)
    }

    @MainActor
    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw WaitError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func append(_ text: String, to url: URL) throws {
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: Data(text.utf8))
    }

    private enum WaitError: Error { case timedOut }
}
