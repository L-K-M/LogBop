import Foundation
import LogViewerCore
import XCTest
@testable import LogBop

@MainActor
final class FileLogSessionTests: XCTestCase {
    func testCaptureIdentitySurvivesAnIncompleteTailFragment() async throws {
        let url = try temporaryLog(initial: "first\n")
        let session = FileLogSession(url: url)
        let task = Task { await session.read() }
        defer { task.cancel() }

        try await waitUntil { session.revision >= 1 }
        let capture = session.captureID
        XCTAssertEqual(session.entries.count, 1)

        try append("second", to: url)
        try await waitUntil { session.revision >= 2 }
        XCTAssertEqual(session.captureID, capture)
        XCTAssertEqual(session.entries.last?.message, "second")

        try append("\n", to: url)
        try await waitUntil { session.revision >= 3 }
        XCTAssertEqual(session.captureID, capture)
        XCTAssertEqual(session.entries.suffix(2).map(\.message), ["first", "second"])
    }

    func testCaptureIdentitySurvivesAFragmentJoiningThePreviousEntry() async throws {
        let header = "09.10.2026 14:23:45.123 *INFO* [main] com.example.App first\n"
        let url = try temporaryLog(initial: header)
        let session = FileLogSession(url: url)
        let task = Task { await session.read() }
        defer { task.cancel() }

        try await waitUntil { session.revision >= 1 }
        let capture = session.captureID

        try append("    at com.example.App.run(App.java:1)", to: url)
        try await waitUntil { session.revision >= 2 }
        XCTAssertEqual(session.captureID, capture)
        XCTAssertEqual(session.entries.count, 1)
        XCTAssertEqual(session.entries.first?.details.count, 1)

        try append("\n", to: url)
        try await waitUntil { session.revision >= 3 }
        XCTAssertEqual(session.captureID, capture)
        XCTAssertEqual(session.entries.count, 1)
        XCTAssertEqual(session.entries.first?.details.count, 1)
    }

    private func temporaryLog(initial: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".log")
        try Data(initial.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private func waitUntil(timeout: Duration = .seconds(5), _ condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for the session to publish")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
