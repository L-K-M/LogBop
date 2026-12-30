import Foundation
import LogViewerCore
import XCTest

final class LogTimeNavigationTests: XCTestCase {
    private let gmt = TimeZone(secondsFromGMT: 0)!

    private func gmtMillis(_ text: String) -> Int64 {
        let date = try! XCTUnwrap(LogTimestamp.parse(text, timeZone: gmt))
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    private func structured(_ id: Int, _ timestamp: String) -> LogEntry {
        LogEntry(id: id, timestamp: timestamp, level: .info, thread: "main",
                 logger: "com.example.A", message: "message \(id)",
                 isStructured: true, levelToken: "INFO")
    }

    func testCivilMillisecondsMatchesFoundationInGMT() {
        for text in ["01.01.1970 00:00:00.000", "30.11.2026 10:00:00.000",
                     "30.11.2026 14:23:45.123", "29.02.2024 23:59:59.999"] {
            XCTAssertEqual(LogTimestamp.civilMilliseconds(text), gmtMillis(text), text)
        }
        for text in ["29.02.2026 00:00:00.000", "31.04.2026 00:00:00.000", "2026-11-30 10:00:00"] {
            XCTAssertNil(LogTimestamp.civilMilliseconds(text), text)
        }
    }

    func testTargetParsingUsesTheReferenceDayForTimeOnlyInput() {
        let reference = "30.11.2026 10:00:00.000"
        let cases: [(String, String)] = [
            ("14:23", "30.11.2026 14:23:00.000"),
            ("14:23:45", "30.11.2026 14:23:45.000"),
            ("14:23:45.123", "30.11.2026 14:23:45.123"),
            ("14:23:45,1", "30.11.2026 14:23:45.100"),
            ("14:23:45.12", "30.11.2026 14:23:45.120"),
            ("30.11.2026 14:23", "30.11.2026 14:23:00.000"),
            ("2026-11-30 14:23", "30.11.2026 14:23:00.000"),
            ("2026-11-30T14:23", "30.11.2026 14:23:00.000")
        ]
        for (input, canonical) in cases {
            XCTAssertEqual(LogTimeNavigation.target(for: input, referenceTimestamp: reference),
                           gmtMillis(canonical), input)
        }
        XCTAssertEqual(LogTimeNavigation.target(for: "14:23", referenceTimestamp: "2026-11-30 10:00:00"),
                       gmtMillis("30.11.2026 14:23:00.000"))
    }

    func testTargetParsingRejectsInvalidInput() {
        let reference = "30.11.2026 10:00:00.000"
        for input in ["", "   ", "25:00", "14:60", "14:23:45.1234", "14:23:45.",
                      "30.02.2026 10:00", "31.04.2026 10:00", "10.00", "30.11.2026"] {
            XCTAssertNil(LogTimeNavigation.target(for: input, referenceTimestamp: reference), input)
        }
        XCTAssertNil(LogTimeNavigation.target(for: "14:23", referenceTimestamp: nil))
        XCTAssertNil(LogTimeNavigation.target(for: "14:23", referenceTimestamp: "not a timestamp"))
    }

    func testFirstIDScansInFileOrderAndPlainEntriesInheritTime() {
        let entries = [
            structured(0, "30.11.2026 10:00:00.000"),
            LogEntry(id: 1, message: "plain"),
            structured(2, "30.11.2026 10:05:00.000"),
            LogEntry(id: 3, message: "plain"),
            structured(4, "30.11.2026 11:00:00.000")
        ]
        let at = { LogTimeNavigation.target(for: $0, referenceTimestamp: nil) }
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: try! XCTUnwrap(at("30.11.2026 10:03")), in: entries), 2)
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: try! XCTUnwrap(at("30.11.2026 10:00")), in: entries), 0)
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: try! XCTUnwrap(at("30.11.2026 09:00")), in: entries), 0)
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: try! XCTUnwrap(at("30.11.2026 10:05")), in: entries), 2)
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: try! XCTUnwrap(at("30.11.2026 11:00")), in: entries), 4)
        XCTAssertNil(LogTimeNavigation.firstID(atOrAfter: try! XCTUnwrap(at("30.11.2026 12:00")), in: entries))
    }

    func testTimeCanComeFromAHeaderHiddenByTheFilter() throws {
        let before = structured(0, "29.02.2028 23:59:00.000")
        let header = structured(1, "01.03.2028 00:00:30.000")
        let detail = LogEntry(id: 2, message: "ERROR: offline")
        let after = structured(3, "01.03.2028 00:01:00.000")
        let entries = [before, header, detail, after]
        let target = try XCTUnwrap(LogTimeNavigation.target(for: "01.03.2028 00:00:30", referenceTimestamp: nil))

        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: target, in: entries), header.id)
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: target, in: entries,
                                                   visibleIDs: [before.id, detail.id, after.id]), detail.id)
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: target, in: entries, visibleIDs: [after.id]), after.id)
        XCTAssertNil(LogTimeNavigation.firstID(atOrAfter: target, in: entries, visibleIDs: [before.id]))
        XCTAssertNil(LogTimeNavigation.firstID(atOrAfter: target, in: entries, visibleIDs: []))
    }

    func testAHiddenEarlierTimeSupersedesTheLastVisibleTimestamp() throws {
        let later = structured(0, "02.11.2027 02:45:00.000")
        let earlier = structured(1, "02.11.2027 02:05:00.000")
        let detail = LogEntry(id: 2, message: "after the clock went back")
        let target = try XCTUnwrap(LogTimeNavigation.target(for: "02:30", referenceTimestamp: later.timestamp))
        XCTAssertNil(LogTimeNavigation.firstID(atOrAfter: target, in: [later, earlier, detail],
                                                visibleIDs: [detail.id]))
    }

    func testATimeAloneMeansTheDayOfTheNewestVisibleEntry() throws {
        let error = structured(0, "01.03.2028 10:45:00.000")
        let nextDay = structured(1, "02.03.2028 09:00:00.000")
        let detail = LogEntry(id: 2, message: "ERROR: offline")
        let entries = [error, nextDay, detail]
        func day(_ visible: Set<LogEntry.ID>?) -> String? {
            LogTimeNavigation.newestHeader(in: entries, visibleIDs: visible)?.timestamp
        }

        XCTAssertEqual(day(nil), nextDay.timestamp)
        XCTAssertEqual(day([error.id]), error.timestamp)
        XCTAssertEqual(day([error.id, detail.id]), nextDay.timestamp, "its own header is hidden")
        XCTAssertEqual(day([]), nextDay.timestamp)
        XCTAssertNil(LogTimeNavigation.newestHeader(in: [detail]))
        XCTAssertNil(LogTimeNavigation.newestHeader(in: []))

        let target = try XCTUnwrap(LogTimeNavigation.target(for: "10:30", referenceTimestamp: day([error.id])))
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: target, in: entries, visibleIDs: [error.id]), error.id)
    }

    func testFirstIDSkipsPlainEntriesBeforeTheFirstStructuredEntry() {
        let entries = [
            LogEntry(id: 0, message: "plain before"),
            structured(1, "30.11.2026 10:00:00.000"),
            LogEntry(id: 2, message: "plain after")
        ]
        let target = try! XCTUnwrap(LogTimeNavigation.target(for: "30.11.2026 09:00", referenceTimestamp: nil))
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: target, in: entries), 1)
    }

    func testDSTFallBackUsesTheFirstOccurrenceInFileOrder() {
        let entries = [
            structured(0, "02.11.2027 01:30:00.000"),
            structured(1, "02.11.2027 02:30:00.000"),
            structured(2, "02.11.2027 03:30:00.000")
        ]
        let target = try! XCTUnwrap(LogTimeNavigation.target(for: "02:30", referenceTimestamp: "02.11.2027 01:00:00.000"))
        XCTAssertEqual(LogTimeNavigation.firstID(atOrAfter: target, in: entries), 1)
    }
}
