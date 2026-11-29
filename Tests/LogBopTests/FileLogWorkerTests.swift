import Foundation
import XCTest
@testable import LogBop

final class FileLogWorkerTests: XCTestCase {
    private func withFile(_ run: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await run(directory.appendingPathComponent("current.log"))
    }

    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    func testFragmentThatBecomesItsOwnEntryKeepsPreviewIdentity() async throws {
        try await withFile { url in
            try write("partial", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.message), ["partial"])
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            try append(" plus", to: url)
            snapshot = try await worker.poll()
            XCTAssertFalse(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.message), ["partial plus"])
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])

            try append(" end\nnext\n", to: url)
            snapshot = try await worker.poll()
            XCTAssertFalse(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.message), ["partial plus end", "next"])
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0, 1])
        }
    }

    func testFragmentAbsorbedAsContinuationBreaksPreviewIdentity() async throws {
        try await withFile { url in
            try write("ERROR: root\n  at", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0, 1])
            XCTAssertEqual(snapshot.display?.accumulator.entries.last?.message, "  at")
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            try append(" example.Run.go(Run.java:1)\nINFO: next\n", to: url)
            snapshot = try await worker.poll()
            XCTAssertTrue(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0, 1])
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.details,
                           ["  at example.Run.go(Run.java:1)"])
            XCTAssertEqual(snapshot.display?.accumulator.entries.last?.message, "INFO: next")
        }
    }

    func testRotationCommitsAnUnfinishedStandalonePreviewWithoutBreakingIdentity() async throws {
        try await withFile { url in
            try write("partial", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            let rotated = url.appendingPathExtension("1")
            try FileManager.default.moveItem(at: url, to: rotated)
            try write("replacement\n", to: url)
            snapshot = try await worker.poll()
            XCTAssertFalse(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.message), ["partial", "replacement"])
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0, 1])
        }
    }

    func testFragmentReclassifiedAsContinuationBeforeCompletionBreaksPreviewIdentity() async throws {
        try await withFile { url in
            try write("ERROR: root\n  a", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.last?.message, "  a")
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            try append("t ", to: url)
            snapshot = try await worker.poll()
            XCTAssertTrue(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.count, 1)
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.details, ["  at "])
        }
    }

    func testAEMHeaderFragmentKeepsPreviewIdentityAsItBecomesStructured() async throws {
        try await withFile { url in
            try write("09.10.2026 14", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.isStructured, false)
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            try append(":23:45.123 *INFO* [worker] com.example.Logger partial message", to: url)
            snapshot = try await worker.poll()
            XCTAssertFalse(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.isStructured, true)
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.message, "partial message")
        }
    }

    func testHiddenCatchUpFragmentKeepsIdentityWhenItCompletes() async throws {
        try await withFile { url in
            try write("partial", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            try append(String(repeating: "x", count: 520 * 1024), to: url)
            snapshot = try await worker.poll()
            XCTAssertFalse(snapshot.atEnd)
            XCTAssertFalse(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [])
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.message), [])

            try append("\n", to: url)
            snapshot = try await worker.poll()
            XCTAssertFalse(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.message.hasSuffix(" … [line truncated]"), true)
        }
    }

    func testAbsorbedFragmentBreaksIdentityEvenWithoutImmediateIDReuse() async throws {
        try await withFile { url in
            try write("ERROR: root\n  at", to: url)
            let worker = FileLogWorker(url: url)
            var snapshot = try await worker.poll()
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0, 1])
            XCTAssertFalse(snapshot.previewBrokeIdentity)

            try append(" example.Run.go(Run.java:1)\n", to: url)
            snapshot = try await worker.poll()
            XCTAssertTrue(snapshot.previewBrokeIdentity)
            XCTAssertEqual(snapshot.display?.accumulator.entries.map(\.id), [0])
            XCTAssertEqual(snapshot.display?.accumulator.entries.first?.details,
                           ["  at example.Run.go(Run.java:1)"])
        }
    }

}
