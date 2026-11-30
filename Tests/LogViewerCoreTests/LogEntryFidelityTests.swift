import LogViewerCore
import XCTest

final class LogEntryFidelityTests: XCTestCase {
    func testAEMHeadersKeepKnownAliasesAndUnrecognizedTokens() throws {
        for token in ["WARNING", "Severe", "FATAL", "VERBOSE", "NOTICE", "CRITICAL", "WARNINGX"] {
            let line = "09.10.2026 14:23:45.123 *\(token)* [main] app.Reader Hello"
            var capture = LogAccumulator()
            capture.append(lines: [line])
            let entry = try XCTUnwrap(capture.entries.first)
            XCTAssertTrue(entry.isStructured)
            XCTAssertEqual(entry.headerLine, line)
            XCTAssertEqual(entry.fullText, line)
        }
    }

    func testStructuredHeaderFallsBackToTheLevelLabelWithoutAToken() {
        let entry = LogEntry(id: 0, timestamp: "09.10.2026 14:23:45.123", level: .warn, thread: "main",
                             logger: "app.Reader", message: "Hello", isStructured: true)
        XCTAssertEqual(entry.headerLine, "09.10.2026 14:23:45.123 *WARN* [main] app.Reader Hello")
    }

    func testClockDisplayHandlesOptionalFractionsAndOffsets() {
        for (timestamp, expected) in [
            ("09.10.2026 14:23:45", "14:23:45"),
            ("09.10.2026 14:23:45.123", "14:23:45.123"),
            ("2026-10-09T14:23:45,123456+02:00", "14:23:45,123456"),
            ("Oct 09 14:23:47", "14:23:47"),
            ("2026-10-09", "2026-10-09"),
            ("", ""),
        ] {
            XCTAssertEqual(LogEntry(id: 0, timestamp: timestamp, message: "x").timeOfDay, expected, timestamp)
        }
    }

    func testImpossibleAEMDatesStayPlainText() throws {
        for stamp in [
            "31.04.2024 00:00:00.000", "29.02.1900 00:00:00.000",
            "01.01.1970 24:00:00.000", "01.01.1970 00:60:00.000",
            "01.01.1970 00:00:60.000", "00.01.1970 00:00:00.000",
            "01.00.1970 00:00:00.000", "01.01.0000 00:00:00.000",
        ] {
            let line = "\(stamp) *INFO* [main] app.Reader Hello"
            XCTAssertNil(AEMLogLine.parse(line), stamp)
            var capture = LogAccumulator(format: .automatic)
            capture.append(lines: [line])
            let entry = try XCTUnwrap(capture.entries.first)
            XCTAssertFalse(entry.isStructured)
            XCTAssertEqual(entry.headerLine, line)
        }
        XCTAssertNotNil(AEMLogLine.parse("29.02.2000 23:59:59.999 *INFO* [main] app.Reader Hello"))
    }

    func testEditedMessageReplacesTheCapturedHeaderEverywhere() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["09.10.2026 14:23:45.123 *INFO* [main] app.Reader token=SECRET"])
        var entry = try XCTUnwrap(capture.entries.first)
        entry.message = "token=[redacted]"

        XCTAssertFalse(entry.fullText.contains("SECRET"))
        XCTAssertTrue(entry.fullText.contains("token=[redacted]"))
        XCTAssertTrue(entry.headerLine.hasSuffix("token=[redacted]"))
        XCTAssertFalse(LogQuery(text: "SECRET").matches(entry))
        XCTAssertTrue(LogQuery(text: "redacted").matches(entry))
    }

    func testEditedLevelDropsTheCapturedToken() {
        var entry = LogEntry(id: 0, timestamp: "09.10.2026 14:23:45.123", level: .info, thread: "main",
                             logger: "app.Reader", message: "Hello", isStructured: true,
                             originalHeader: "09.10.2026 14:23:45.123 *INFO* [main] app.Reader Hello",
                             levelToken: "INFO")
        entry.level = .warn
        XCTAssertEqual(entry.headerLine, "09.10.2026 14:23:45.123 *WARN* [main] app.Reader Hello")
        XCTAssertNil(entry.levelToken)
    }

    func testUnchangedAssignmentKeepsTheCapturedHeaderByteIdentical() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["09.10.2026 14:23:45.123 *INFO* [main] app.Reader Hello"])
        var entry = try XCTUnwrap(capture.entries.first)
        let before = entry.fullText
        let message = entry.message
        let level = entry.level
        entry.message = message
        entry.level = level
        XCTAssertEqual(entry.fullText, before)
        XCTAssertEqual(entry.headerLine, before)
    }

    func testEditingAParsedMessageReplacesItInSearchCopyAndExport() throws {
        let line = "09.10.2026 14:23:45.123 *INFO* [main] a.B token=SECRET"
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: [line])
        var entry = try XCTUnwrap(capture.entries.first)
        XCTAssertEqual(entry.fullText, line)

        entry.message = "token=[redacted]"

        XCTAssertFalse(entry.fullText.contains("SECRET"))
        XCTAssertTrue(entry.fullText.contains("token=[redacted]"))
        XCTAssertFalse(LogQuery(text: "SECRET").matches(entry))
        XCTAssertTrue(LogQuery(text: "redacted").matches(entry))
        XCTAssertTrue(entry.headerLine.hasSuffix("token=[redacted]"))
    }

    func testEditingOtherParsedFieldsRebuildsTheHeader() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["09.10.2026 14:23:45.123 *INFO* [main] a.B Hello"])
        var entry = try XCTUnwrap(capture.entries.first)

        entry.level = .warn
        entry.thread = "worker-1"
        entry.logger = "a.Redacted"

        XCTAssertTrue(entry.headerLine.contains("*WARN*"))
        XCTAssertTrue(entry.headerLine.contains("[worker-1]"))
        XCTAssertTrue(entry.headerLine.contains("a.Redacted"))
        XCTAssertFalse(entry.headerLine.contains("*INFO*"))
        XCTAssertEqual(entry.levelToken, nil)
    }

    func testAssigningAnUnchangedFieldKeepsTheRawHeader() throws {
        // The canonical reconstruction collapses the two spaces before the
        // message, so only the retained raw header preserves this exact text.
        let line = "09.10.2026 14:23:45.123 *INFO* [main] a.B  Hello"
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: [line])
        var entry = try XCTUnwrap(capture.entries.first)

        let message = entry.message
        let level = entry.level
        entry.message = message
        entry.level = level

        XCTAssertEqual(entry.fullText, line)
    }
}
