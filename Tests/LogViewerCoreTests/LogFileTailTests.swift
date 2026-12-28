import Foundation
@testable import LogViewerCore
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

    func testPollReportsFileSizeAsTheFileGrowsAndDisappears() throws {
        try withFile { url in
            try write("hello\n", to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().fileSize, 6)

            try append(Data("world\n".utf8), to: url)
            XCTAssertEqual(try tail.poll().fileSize, 12)

            try FileManager.default.removeItem(at: url)
            let update = try tail.poll()
            XCTAssertTrue(update.waitingForFile)
            XCTAssertNil(update.fileSize)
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

    func testPartialLineStaysVisibleAcrossChunkBoundaries() throws {
        try withFile { url in
            let line = String(repeating: "x", count: 254) + "\n"
            try write(String(repeating: line, count: 2_700) + "still typing", to: url)
            let tail = LogFileTail(url: url, historyLines: 100_000, historyBytes: 100_000_000)
            let first = try tail.poll()
            XCTAssertFalse(first.atEnd)
            XCTAssertEqual(first.fragment, "xxxxxxxx")
            try append(Data(" a longer tail\n".utf8), to: url)
            let second = try tail.poll()
            XCTAssertTrue(second.atEnd)
            XCTAssertEqual(second.lines.last, "still typing a longer tail")
            XCTAssertNil(second.fragment)
        }
    }

    func testHistoryCutInsideLongLineStaysHiddenAcrossPolls() throws {
        try withFile { url in
            // One batch reads at most eight 64 KiB chunks. Start a byte
            // into the long line and reach its terminator in the next poll.
            let budget = 9 * 64 * 1024
            try write(String(repeating: "x", count: budget + 1), to: url)
            let tail = LogFileTail(url: url, historyBytes: budget)
            let first = try tail.poll()
            XCTAssertTrue(first.omittedOlderLines)
            XCTAssertFalse(first.atEnd)
            XCTAssertTrue(first.lines.isEmpty)
            XCTAssertNil(first.fragment)

            try append(Data("\r\nfirst\r\npart".utf8), to: url)
            let second = try tail.poll()
            XCTAssertTrue(second.atEnd)
            XCTAssertFalse(second.startsNewFile)
            XCTAssertEqual(second.lines, ["first"])
            XCTAssertEqual(second.fragment, "part")

            try append(Data("ial\n".utf8), to: url)
            XCTAssertEqual(try tail.poll().lines, ["partial"])
            XCTAssertTrue(try tail.poll().lines.isEmpty)
        }
    }

    func testTruncateWhileSkippingLongLineKeepsFirstReplacementLine() throws {
        try withFile { url in
            let budget = 9 * 64 * 1024
            try write(String(repeating: "x", count: budget + 1), to: url)
            let tail = LogFileTail(url: url, historyBytes: budget)
            let first = try tail.poll()
            XCTAssertTrue(first.omittedOlderLines)
            XCTAssertFalse(first.atEnd)

            // Regrow past the previous offset on the same inode. Only the
            // anchor in the skipped bytes distinguishes this from an append.
            let writer = try FileHandle(forWritingTo: url)
            defer { try? writer.close() }
            try writer.truncate(atOffset: 0)
            try writer.write(contentsOf: Data(("new\n" + String(repeating: "y", count: budget)).utf8))

            let replacement = try tail.poll()
            XCTAssertTrue(replacement.startsNewFile)
            XCTAssertNil(replacement.previousFragment)
            XCTAssertEqual(replacement.lines, ["new"])
        }
    }

    func testOversizedUnterminatedLineStaysClippedAcrossTheBatchLimit() throws {
        try withFile { url in
            let chunkSize = 64 * 1024
            let clipped = String(repeating: "x", count: chunkSize) + " … [line truncated]"
            try write(String(repeating: "x", count: 8 * chunkSize + 500), to: url)
            let tail = LogFileTail(url: url)

            let first = try tail.poll()
            XCTAssertFalse(first.atEnd)
            XCTAssertTrue(first.lines.isEmpty)
            XCTAssertTrue(first.fragment == clipped)

            let second = try tail.poll()
            XCTAssertTrue(second.atEnd)
            XCTAssertTrue(second.lines.isEmpty)
            XCTAssertTrue(second.fragment == clipped)

            try append(Data("\nnext\n".utf8), to: url)
            let completed = try tail.poll()
            XCTAssertTrue(completed.lines == [clipped, "next"])
            XCTAssertNil(completed.fragment)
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

    func testAppendOnlyRewriteIsAdoptedAtThePreviousOffset() throws {
        try withFile { url in
            try write("a\nb\n", to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines, ["a", "b"])

            // The rsync / temp-plus-rename / editor-safe-save pattern: a new
            // inode that contains everything already read plus new bytes.
            let temporary = url.deletingLastPathComponent().appendingPathComponent("current.log.tmp")
            try write("a\nb\nc\n", to: temporary)
            try FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: temporary, to: url)

            let update = try tail.poll()
            XCTAssertFalse(update.startsNewFile)
            XCTAssertNil(update.previousFragment)
            XCTAssertEqual(update.lines, ["c"])
            XCTAssertTrue(update.atEnd)
        }
    }

    func testRewriteThatChangesThePrefixStillStartsANewFile() throws {
        try withFile { url in
            try write("a\nb\n", to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines, ["a", "b"])

            let temporary = url.deletingLastPathComponent().appendingPathComponent("current.log.tmp")
            try write("x\ny\nz\n", to: temporary)
            try FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: temporary, to: url)

            let update = try tail.poll()
            XCTAssertTrue(update.startsNewFile)
            XCTAssertEqual(update.lines, ["x", "y", "z"])
        }
    }

    func testLiveReplacementStartsAtFirstByteEvenWithTightHistoryLimits() throws {
        for rename in [true, false] {
            try withFile { url in
                try write("older\nold\n", to: url)
                let tail = LogFileTail(url: url, historyLines: 1, historyBytes: 5)
                XCTAssertEqual(try tail.poll().lines, ["old"])
                try append(Data("old fragment".utf8), to: url)
                XCTAssertEqual(try tail.poll().fragment, "old fragment")

                let replacement = "first line\nsecond line\nthird line\n"
                if rename {
                    try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
                    try write(replacement, to: url)
                } else {
                    let writer = try FileHandle(forWritingTo: url)
                    defer { try? writer.close() }
                    try writer.truncate(atOffset: 0)
                    try writer.write(contentsOf: Data(replacement.utf8))
                }
                let update = try tail.poll()
                XCTAssertTrue(update.startsNewFile)
                XCTAssertEqual(update.previousFragment, "old fragment")
                XCTAssertEqual(update.lines, ["first line", "second line", "third line"])
                XCTAssertFalse(update.omittedOlderLines)
            }
        }
    }

    func testPartialBOMIsHeldAcrossPollsAndStrippedOnce() throws {
        try withFile { url in
            try Data([0xEF]).write(to: url)
            let tail = LogFileTail(url: url)
            XCTAssertNil(try tail.poll().fragment)
            try append(Data([0xBB]), to: url)
            XCTAssertNil(try tail.poll().fragment)
            try append(Data([0xBF]) + Data("first\nmid\u{FEFF}dle\n".utf8), to: url)
            XCTAssertEqual(try tail.poll().lines, ["first", "mid\u{FEFF}dle"])
        }
    }

    func testReplacementBOMRollsBackWhenReadFails() throws {
        try withFile { url in
            try write("old\n", to: url)
            var callsBeforeFailure: Int?
            let tail = LogFileTail(url: url) { file, size in
                if let calls = callsBeforeFailure {
                    if calls == 0 {
                        callsBeforeFailure = nil
                        throw ReadFailure.interrupted
                    }
                    callsBeforeFailure = calls - 1
                    return try file.read(upToCount: 1)
                }
                return try file.read(upToCount: size)
            }
            XCTAssertEqual(try tail.poll().lines, ["old"])
            try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
            try write("\u{FEFF}new\n", to: url)
            callsBeforeFailure = 2
            XCTAssertThrowsError(try tail.poll())
            let replacement = try tail.poll()
            XCTAssertTrue(replacement.startsNewFile)
            XCTAssertEqual(replacement.lines, ["new"])
            XCTAssertFalse(try tail.poll().startsNewFile)
        }
    }

    func testBOMDoesNotCountTowardMaximumCRLFPayload() throws {
        try withFile { url in
            let payload = String(repeating: "x", count: 64 * 1024)
            try write("\u{FEFF}" + payload + "\r\n", to: url)
            let lines = try LogFileTail(url: url).poll().lines
            XCTAssertEqual(lines.count, 1)
            XCTAssertTrue(lines.first == payload, "The BOM must not consume any payload bytes")
        }
    }

    private enum ReadFailure: Error { case interrupted }

    func testReadFailureAfterChunkRetriesFromLastPublishedOffset() throws {
        try withFile { url in
            try write("first\npart", to: url)
            var failNextRead = false
            var shortenNextRead = false
            let tail = LogFileTail(url: url) { file, size in
                if failNextRead {
                    failNextRead = false
                    throw ReadFailure.interrupted
                }
                if shortenNextRead {
                    shortenNextRead = false
                    failNextRead = true
                    return try file.read(upToCount: 5)
                }
                return try file.read(upToCount: size)
            }
            XCTAssertEqual(try tail.poll().fragment, "part")
            try append(Data("ial\nnext\ntail".utf8), to: url)

            shortenNextRead = true
            XCTAssertThrowsError(try tail.poll())
            let retry = try tail.poll()
            XCTAssertEqual(retry.lines, ["partial", "next"])
            XCTAssertEqual(retry.fragment, "tail")
            XCTAssertEqual(try tail.poll().lines, [])
        }
    }

    func testReplacementReadFailureDoesNotConsumeBoundary() throws {
        try withFile { url in
            try write("old fragment", to: url)
            var failOnReplacement = false
            let tail = LogFileTail(url: url) { file, size in
                let data = try file.read(upToCount: size)
                if failOnReplacement, let data, !data.isEmpty { throw ReadFailure.interrupted }
                return data
            }
            XCTAssertEqual(try tail.poll().fragment, "old fragment")
            try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
            try write("new file\n", to: url)

            failOnReplacement = true
            XCTAssertThrowsError(try tail.poll())
            failOnReplacement = false
            let retry = try tail.poll()
            XCTAssertTrue(retry.startsNewFile)
            XCTAssertEqual(retry.previousFragment, "old fragment")
            XCTAssertEqual(retry.lines, ["new file"])
            let next = try tail.poll()
            XCTAssertFalse(next.startsNewFile)
            XCTAssertEqual(next.lines, [])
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

    func testMaximumPayloadWithCRLFDoesNotClip() throws {
        try withFile { url in
            let payload = String(repeating: "x", count: 64 * 1024)
            try write(payload + "\r", to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().fragment, payload)

            try append(Data(("\n" + payload + "x\r\n").utf8), to: url)
            XCTAssertEqual(try tail.poll().lines, [payload, payload + " … [line truncated]"])
        }
    }

    func testClippingPreservesValidUTF8PrefixAndInternalCarriageReturn() throws {
        try withFile { url in
            let prefix = String(repeating: "x", count: 64 * 1024 - 1)
            try write(prefix + "🪩over\n" + prefix + "\rstill on this line\nnext\r\n", to: url)
            let view = try LogFileTail(url: url).poll()
            XCTAssertEqual(view.lines, [prefix + " … [line truncated]",
                                        prefix + "\r … [line truncated]", "next"])
        }
    }

    func testClippingKeepsReplacementGlyphForInvalidUTF8AtBoundary() throws {
        try withFile { url in
            let prefix = String(repeating: "x", count: 64 * 1024 - 1)
            try (Data(prefix.utf8) + Data([0xE2, 0x41, 10])).write(to: url)
            XCTAssertEqual(try LogFileTail(url: url).poll().lines, [prefix + "� … [line truncated]"])
        }
    }
}
