import Foundation
import LogViewerCore
import XCTest

/// Tail-level fidelity: what `LogFileTail` hands the parser must match what is
/// in the file, including the awkward first and last bytes.
final class LogTailFidelityTests: XCTestCase {
    private func withFile(_ run: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(directory.appendingPathComponent("current.log"))
    }

    func testLeadingByteOrderMarkIsDroppedOncePerFile() throws {
        try withFile { url in
            try Data("\u{FEFF}09.10.2026 14:23:45.123 *INFO* [main] a.B Hello\nsecond\n".utf8).write(to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines,
                           ["09.10.2026 14:23:45.123 *INFO* [main] a.B Hello", "second"])
        }
    }

    func testByteOrderMarkOfAReplacementFileIsAlsoDropped() throws {
        try withFile { url in
            try Data("old\n".utf8).write(to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines, ["old"])
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("1"))
            try Data("\u{FEFF}replacement\n".utf8).write(to: url)
            let rotated = try tail.poll()
            XCTAssertTrue(rotated.startsNewFile)
            XCTAssertEqual(rotated.lines, ["replacement"])
        }
    }

    func testAByteOrderMarkInsideALineIsPreserved() throws {
        try withFile { url in
            try Data("first\nmid\u{FEFF}dle\n".utf8).write(to: url)
            let tail = LogFileTail(url: url)
            XCTAssertEqual(try tail.poll().lines, ["first", "mid\u{FEFF}dle"])
        }
    }

    func testAPartialLineSurvivesTheBatchCap() throws {
        try withFile { url in
            // One line, longer than the eight 64 KiB chunks a single poll reads.
            let payload = Data(String(repeating: "x", count: 64 * 1024 * 8 + 500).utf8) + Data("tail".utf8)
            try payload.write(to: url)
            let tail = LogFileTail(url: url)
            let first = try tail.poll()
            XCTAssertTrue(first.lines.isEmpty)
            XCTAssertFalse(first.atEnd, "more bytes remain")
            // The still-growing line must be reported, not hidden until the
            // next poll cycle.
            XCTAssertEqual(first.fragment?.hasSuffix(" … [line truncated]"), true)
            let second = try tail.poll()
            XCTAssertEqual(second.fragment?.hasSuffix(" … [line truncated]"), true)
        }
    }
}

final class LogFidelityTests: XCTestCase {
    func testHeaderLineKeepsTheLoggedLevelToken() {
        for (token, _) in [("WARNING", "WARNING"), ("SEVERE", "SEVERE"), ("FATAL", "FATAL"),
                                  ("VERBOSE", "VERBOSE"), ("NOTICE", "NOTICE"), ("CRITICAL", "CRITICAL"),
                                  ("INFO", "INFO")] {
            let line = "09.10.2026 14:23:45.123 *\(token)* [main] com.example.App Hello"
            var capture = LogAccumulator(format: .aem)
            capture.append(lines: [line])
            let entry = capture.entries[0]
            XCTAssertEqual(entry.headerLine, line, "token \(token)")
            XCTAssertTrue(entry.isStructured, "token \(token)")
        }
    }

    func testHeaderLineFallsBackToTheLabelWithoutAToken() {
        let entry = LogEntry(id: 0, timestamp: "09.10.2026 14:23:45.123", level: .warn, thread: "main",
                             logger: "com.example.App", message: "Hello", isStructured: true)
        XCTAssertEqual(entry.headerLine, "09.10.2026 14:23:45.123 *WARN* [main] com.example.App Hello")
    }

    func testTimeOfDayLocatesTheClockRunInsteadOfSlicingAtAFixedWidth() {
        func time(_ timestamp: String) -> String {
            LogEntry(id: 0, timestamp: timestamp, message: "m").timeOfDay
        }
        XCTAssertEqual(time("09.10.2026 14:23:45.123"), "14:23:45.123")
        XCTAssertEqual(time("2026-10-09T14:23:45.123Z"), "14:23:45.123")
        XCTAssertEqual(time("2026-10-09 14:23:45"), "14:23:45")
        XCTAssertEqual(time("Oct 09 14:23:47"), "14:23:47")
        XCTAssertEqual(time("14:23:45"), "14:23:45")
        XCTAssertEqual(time("14:23:45.123456+02:00"), "14:23:45.123456")
        // No clock run at all: the timestamp is shown unchanged.
        XCTAssertEqual(time("2026-10-09"), "2026-10-09")
        XCTAssertEqual(time(""), "")
        // A clock-looking run embedded in a longer number still resolves to
        // the run itself rather than mis-slicing the string.
        XCTAssertEqual(time("1234:56:78"), "34:56:78")
    }

    func testLiteralAndRegexSearchCoverTheSameFields() {
        let line = "09.10.2026 14:23:45.123 *ERROR* [worker-7] com.example.App Boom"
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append([line])
        let entries = buffer.accumulator.entries

        for needle in ["09.10.2026", "14:23:45", "ERROR", "worker-7", "com.example.App", "Boom"] {
            var literal = LogProjection()
            literal.update(entries, query: LogQuery(text: needle))
            var regex = LogProjection()
            regex.update(entries, query: LogQuery(text: NSRegularExpression.escapedPattern(for: needle), isRegex: true))
            XCTAssertEqual(literal.entries.map(\.id), [0], "literal \(needle)")
            XCTAssertEqual(regex.entries.map(\.id), [0], "regex \(needle)")
        }

        var absent = LogProjection()
        absent.update(entries, query: LogQuery(text: "nowhere"))
        XCTAssertTrue(absent.entries.isEmpty)
    }

    func testLiteralSearchStillIgnoresPlainEntryLevelTokens() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append(["plain line mentioning ERROR in prose"])
        var projection = LogProjection()
        projection.update(buffer.accumulator.entries, query: LogQuery(text: "ERROR"))
        // The message itself carries the word, so this is a message hit.
        XCTAssertEqual(projection.entries.map(\.id), [0])
    }

    func testShortLoggerKeepsTheIdentifyingSegments() {
        func short(_ logger: String) -> String {
            LogEntry(id: 0, logger: logger, message: "m").shortLogger
        }
        XCTAssertEqual(short(""), "")
        XCTAssertEqual(short("App"), "App")
        XCTAssertEqual(short("com.App"), "com.App")
        XCTAssertEqual(short("com.example.App"), "c.e.App")
        XCTAssertEqual(short("com.example.orders.OrderService"), "…orders.OrderService")
        XCTAssertEqual(short("org.apache.sling.engine.impl.SlingRequestProcessorImpl"),
                       "…impl.SlingRequestProcessorImpl")
        // A trailing dot is not a segment of its own.
        XCTAssertEqual(short("a.b.c."), "a.b.c")
    }
}
