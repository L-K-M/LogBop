import Foundation
import LogViewerCore
import XCTest

final class LogFileTailTests: XCTestCase {
    private func withFile(_ run: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(directory.appendingPathComponent("current.log"))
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

    func testMissingFileWaitsAndDistinguishesAnEmptyFileFromADirectory() throws {
        try withFile { url in
            let tail = LogFileTail(url: url)
            let missing = try tail.poll()
            XCTAssertTrue(missing.waitingForFile)
            XCTAssertTrue(missing.atEnd)
            XCTAssertTrue(missing.lines.isEmpty)

            try write("", to: url)
            let empty = try tail.poll()
            XCTAssertFalse(empty.waitingForFile)
            XCTAssertTrue(empty.lines.isEmpty)
            try append(Data("arrived\n".utf8), to: url)
            XCTAssertEqual(try tail.poll().lines, ["arrived"])

            try FileManager.default.removeItem(at: url)
            XCTAssertTrue(try tail.poll().waitingForFile)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            XCTAssertThrowsError(try tail.poll())
        }
    }

    func testHistoryLimitAndAppendAcrossUTF8AndLineBoundaries() throws {
        try withFile { url in
            try write("old\nprevious\r\nlast\n", to: url)
            let tail = LogFileTail(url: url, historyLines: 2)
            let initial = try tail.poll()
            XCTAssertEqual(initial.lines, ["previous", "last"])
            XCTAssertTrue(initial.omittedOlderLines)

            try append(Data([0xE2, 0x82]), to: url)
            XCTAssertNotNil(try tail.poll().fragment)
            try append(Data([0xAC, 10]) + Data("unfinished".utf8), to: url)
            let updated = try tail.poll()
            XCTAssertEqual(updated.lines, ["€"])
            XCTAssertEqual(updated.fragment, "unfinished")
            XCTAssertEqual(try tail.poll().lines, [])
        }
    }

    func testRenameDrainsOldFileAndPreservesItsFragmentSeparately() throws {
        try withFile { url in
            try write("old\n", to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines, ["old"])

            let rotated = url.appendingPathExtension("1")
            try FileManager.default.moveItem(at: url, to: rotated)
            let missing = try tail.poll()
            XCTAssertTrue(missing.waitingForFile)
            try append(Data("late\npartial".utf8), to: rotated)
            try write("new\n", to: url)
            XCTAssertEqual(try tail.poll().lines, ["late"])
            let replacement = try tail.poll()
            XCTAssertTrue(replacement.startsNewFile)
            XCTAssertEqual(replacement.previousFragment, "partial")
            XCTAssertEqual(replacement.lines, ["new"])
        }
    }

    func testCopyTruncateAfterFileRegrowsPastPreviousOffset() throws {
        try withFile { url in
            try write("first\n", to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines, ["first"])
            let writer = try FileHandle(forWritingTo: url)
            defer { try? writer.close() }
            try writer.truncate(atOffset: 0)
            try writer.seek(toOffset: 0)
            try writer.write(contentsOf: Data("replacement\n".utf8))
            let replacement = try tail.poll()
            XCTAssertTrue(replacement.startsNewFile)
            XCTAssertEqual(replacement.lines, ["replacement"])
        }
    }

    func testByteLimitAndLongLineClipping() throws {
        try withFile { url in
            try write("start\nlonger old line\nlast\n", to: url)
            let suffix = try LogFileTail(url: url, historyBytes: 8).poll()
            XCTAssertEqual(suffix.lines, ["last"])
            XCTAssertTrue(suffix.omittedOlderLines)

            let line = String(repeating: "x", count: 96 * 1024)
            try write(line + "\nnext\n", to: url)
            let view = try LogFileTail(url: url).poll()
            XCTAssertEqual(view.lines.last, "next")
            XCTAssertTrue(view.lines[0].hasSuffix(" [line truncated]"))
        }
    }
}
