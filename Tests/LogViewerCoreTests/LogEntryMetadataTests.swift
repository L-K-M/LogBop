import LogViewerCore
import XCTest

final class LogEntryMetadataTests: XCTestCase {
    func testDayLabelRequiresAValidStructuredTimestamp() {
        func label(_ timestamp: String, structured: Bool = true) -> String? {
            LogEntry(id: 0, timestamp: timestamp, message: "message", isStructured: structured).dayLabel
        }

        XCTAssertEqual(label("29.11.2026 23:59:59.999"), "29.11.2026")
        XCTAssertEqual(label("30.11.2026 00:00:00"), "30.11.2026")
        XCTAssertEqual(label("29.02.2024 12:00:00"), "29.02.2024")
        XCTAssertNil(label("29.02.2026 12:00:00"))
        XCTAssertNil(label("2026-11-30invalid"))
        XCTAssertNil(label("30.11.2026 00:00:00", structured: false))
    }

    func testShortLoggerKeepsTheIdentifyingSegments() {
        func short(_ logger: String) -> String {
            LogEntry(id: 0, logger: logger, message: "message").shortLogger
        }

        XCTAssertEqual(short(""), "")
        XCTAssertEqual(short("App"), "App")
        XCTAssertEqual(short("com.App"), "com.App")
        XCTAssertEqual(short("com.example.App"), "c.e.App")
        XCTAssertEqual(short("com.example.orders.OrderService"), "…orders.OrderService")
        XCTAssertEqual(short("a.b.c."), "a.b.c")
    }

    func testBlankSeparatorLinesAreNotSignificantDetails() throws {
        var capture = LogAccumulator(format: .automatic)
        capture.append(lines: ["Completed 200 OK in 10ms", "", "", "Started GET /"])
        let completed = try XCTUnwrap(capture.entries.first)

        XCTAssertEqual(completed.significantDetailCount, 0)
        XCTAssertEqual(completed.details, ["", ""])
        XCTAssertEqual(completed.fullText, "Completed 200 OK in 10ms\n\n")
    }

    func testDoubledLineSeparatorsLeaveEveryRowWithoutSignificantDetails() {
        var capture = LogAccumulator(format: .aem)
        capture.append(lines: ["09.10.2026 14:23:45.123 *INFO* [main] app.Logger first", "",
                               "09.10.2026 14:23:46.123 *INFO* [main] app.Logger second", ""])

        XCTAssertEqual(capture.entries.map(\.details.count), [1, 1])
        XCTAssertEqual(capture.entries.map(\.significantDetailCount), [0, 0])
    }

    func testSignificantDetailCountKeepsInteriorBlankLines() {
        let entry = LogEntry(id: 0, message: "ERROR: x", details: ["", "    at A.b(A.java:1)"])
        XCTAssertEqual(entry.significantDetailCount, 2)
    }

    func testSignificantDetailCountDropsTrailingWhitespaceOnlyLines() {
        let entry = LogEntry(id: 0, message: "ERROR: x", details: ["    at A.b(A.java:1)", "", " ", "\t"])
        XCTAssertEqual(entry.significantDetailCount, 1)
    }

    func testSignificantDetailCountTreatsControlSequencesAsInvisible() {
        XCTAssertEqual(LogEntry(id: 0, message: "x", details: ["\u{1B}[0m"]).significantDetailCount, 0)
        XCTAssertEqual(LogEntry(id: 0, message: "x", details: ["\u{1B}[2m \u{1B}[0m"]).significantDetailCount, 0)
        XCTAssertEqual(LogEntry(id: 0, message: "x", details: ["\u{1B}[31m    at A.b\u{1B}[0m", "\u{1B}[0m"])
            .significantDetailCount, 1)
    }

    func testSignificantDetailCountIsZeroWithoutDetails() {
        XCTAssertEqual(LogEntry(id: 0, message: "x").significantDetailCount, 0)
    }
}
