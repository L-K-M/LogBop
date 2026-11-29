import Foundation
import LogViewerCore
@testable import LogBop
import XCTest

final class FileLogSessionTests: XCTestCase {
    private func withFile(_ run: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await run(directory.appendingPathComponent("current.log"))
    }

    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    private func append(_ bytes: Data, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: bytes)
    }

    func testPartialLineIsPreviewOnlyAndMaturesWithoutDuplicate() async throws {
        try await withFile { url in
            try write("09.10.2026 14:23:45.123 *INFO* [main] a.b.C first\npartial", to: url)
            let worker = FileLogWorker(url: url)
            let first = try await worker.poll()
            XCTAssertEqual(first.preview, "partial")
            XCTAssertEqual(first.display?.accumulator.entries.count, 1)
            XCTAssertEqual(first.display?.accumulator.entries.first?.message, "first")

            try append(Data(" done\n".utf8), to: url)
            let second = try await worker.poll()
            XCTAssertNil(second.preview)
            XCTAssertEqual(second.display?.accumulator.entries.map(\.message), ["first", "partial done"])
        }
    }

    func testPartialContinuationAttachesWithoutDuplicate() async throws {
        try await withFile { url in
            try write("09.10.2026 14:23:45.123 *INFO* [main] a.b.C first\n    at ", to: url)
            let worker = FileLogWorker(url: url)
            let first = try await worker.poll()
            XCTAssertEqual(first.preview, "    at ")
            XCTAssertEqual(first.display?.accumulator.entries.count, 1)
            XCTAssertEqual(first.display?.accumulator.entries.first?.details.count, 0)

            try append(Data("example.App.run(App.java:1)\n".utf8), to: url)
            let second = try await worker.poll()
            XCTAssertNil(second.preview)
            XCTAssertEqual(second.display?.accumulator.entries.count, 1)
            XCTAssertEqual(second.display?.accumulator.entries.first?.details,
                           ["    at example.App.run(App.java:1)"])
        }
    }

    func testRotationCommitsThePreviousFragmentOnce() async throws {
        try await withFile { url in
            try write("old\n", to: url)
            let worker = FileLogWorker(url: url)
            _ = try await worker.poll()

            let rotated = url.appendingPathExtension("1")
            try FileManager.default.moveItem(at: url, to: rotated)
            try append(Data("late\npartial".utf8), to: rotated)
            try write("new\n", to: url)

            let drained = try await worker.poll()
            XCTAssertEqual(drained.preview, "partial")
            XCTAssertEqual(drained.display?.accumulator.entries.map(\.message), ["old", "late"])

            let replacement = try await worker.poll()
            XCTAssertNil(replacement.preview)
            XCTAssertEqual(replacement.display?.accumulator.entries.map(\.message),
                           ["old", "late", "partial", "new"])
        }
    }
}
