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
}
