import Foundation
import LogViewerCore
import LogViewerUI
import XCTest

final class LogFilterTests: XCTestCase {
    @MainActor
    func testRowsAndHighlightStayTogetherAsRequestedQueryChanges() async throws {
        let rows = [LogEntry(id: 0, message: "alpha"), LogEntry(id: 1, message: "beta")]
        let capture = UUID()
        let filter = LogFilter()
        defer { filter.stop() }
        let all = LogQuery()
        let first = LogQuery(text: "alpha")
        let second = LogQuery(text: "beta")
        filter.update(rows, revision: 1, captureID: capture, query: all)
        filter.update(rows, revision: 1, captureID: capture, query: first)
        XCTAssertTrue(filter.isFiltering)
        XCTAssertTrue(filter.isApplied(all, captureID: capture))
        XCTAssertEqual(filter.entries, rows)
        XCTAssertNil(filter.highlight)
        try await waitForResult(filter, query: first, capture: capture)
        XCTAssertEqual(filter.entries, [rows[0]])
        XCTAssertEqual(filter.highlight?.pattern, "alpha")

        filter.update(rows, revision: 1, captureID: capture, query: second)
        let appended = rows + [LogEntry(id: 2, message: "beta again")]
        filter.update(appended, revision: 2, captureID: capture, query: second)
        XCTAssertTrue(filter.isFiltering)
        XCTAssertFalse(filter.isApplied(second, captureID: capture))
        XCTAssertEqual(filter.entries, [rows[0]])
        XCTAssertEqual(filter.highlight?.pattern, "alpha")
        try await waitForResult(filter, query: second, capture: capture)
        XCTAssertEqual(filter.entries, [appended[1], appended[2]])
        XCTAssertEqual(filter.highlight?.pattern, "beta")

        let invalid = LogQuery(text: "(", isRegex: true)
        filter.update(rows, revision: 3, captureID: capture, query: invalid)
        XCTAssertFalse(filter.regexValid)
        XCTAssertFalse(filter.isFiltering)
        XCTAssertTrue(filter.entries.isEmpty)
        XCTAssertNil(filter.highlight)
    }

    @MainActor
    func testCaptureChangeKeepsRowsUntilTheNewCaptureApplies() async throws {
        let filter = LogFilter()
        defer { filter.stop() }
        let query = LogQuery(text: "match")
        let firstCapture = UUID()
        let firstRows = [LogEntry(id: 0, message: "first match"), LogEntry(id: 1, message: "other")]
        filter.update(firstRows, revision: 1, captureID: firstCapture, query: query)
        try await waitForResult(filter, query: query, capture: firstCapture)

        let secondCapture = UUID()
        let secondRows = [LogEntry(id: 0, message: "other"), LogEntry(id: 1, message: "second match")]
        filter.update(secondRows, revision: 2, captureID: secondCapture, query: query)
        XCTAssertEqual(filter.entries, [firstRows[0]])
        XCTAssertFalse(filter.isApplied(query, captureID: secondCapture))
        XCTAssertTrue(filter.isFiltering)
        try await waitForResult(filter, query: query, capture: secondCapture)
        XCTAssertEqual(filter.entries, [secondRows[1]])
    }

    @MainActor
    func testLiveUpdatesUseTheLatestRowsWithoutBypassingQueryDebounce() async throws {
        let filter = LogFilter()
        defer { filter.stop() }
        let capture = UUID()
        let initial = [LogEntry(id: 0, message: "first")]
        let latest = initial + [LogEntry(id: 1, message: "latest")]
        let query = LogQuery(text: "latest")
        let earliestExpected = ContinuousClock.now.advanced(by: .milliseconds(120))
        filter.update(initial, revision: 1, captureID: capture, query: LogQuery(text: "first"))
        filter.update(initial, revision: 1, captureID: capture, query: query)
        filter.update(latest, revision: 2, captureID: capture, query: query)
        XCTAssertFalse(filter.isApplied(query, captureID: capture, revision: 2))
        try await waitForResult(filter, query: query, capture: capture)
        XCTAssertGreaterThanOrEqual(ContinuousClock.now, earliestExpected)
        XCTAssertEqual(filter.entries, [latest[1]])
        XCTAssertTrue(filter.isApplied(query, captureID: capture, revision: 2))
    }

    @MainActor
    private func waitForResult(_ filter: LogFilter, query: LogQuery, capture: UUID) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !filter.isApplied(query, captureID: capture), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(filter.isApplied(query, captureID: capture))
        XCTAssertFalse(filter.isFiltering)
    }
}
