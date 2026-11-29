import Foundation
import LogViewerCore
import LogViewerUI
import XCTest

final class LogFilterTests: XCTestCase {
    @MainActor
    func testCaptureChangeKeepsPreviousRowsUntilTheNewResultsAreReady() async throws {
        let rows = [LogEntry(id: 0, message: "alpha"), LogEntry(id: 1, message: "beta")]
        let firstCapture = UUID()
        let secondCapture = UUID()
        let filter = LogFilter()
        defer { filter.stop() }
        let query = LogQuery(text: "alpha")
        filter.update(rows, revision: 1, captureID: firstCapture, query: query)
        try await waitForResult(filter, query: query, capture: firstCapture)
        XCTAssertEqual(filter.entries, [rows[0]])

        let appended = rows + [LogEntry(id: 2, message: "alpha again")]
        filter.update(appended, revision: 2, captureID: secondCapture, query: query)
        XCTAssertEqual(filter.entries, [rows[0]])
        XCTAssertTrue(filter.isFiltering)
        XCTAssertFalse(filter.isApplied(query, captureID: secondCapture))

        try await waitForResult(filter, query: query, capture: secondCapture)
        XCTAssertEqual(filter.entries, [rows[0], appended[2]])
        XCTAssertFalse(filter.isFiltering)
    }

    func testProjectionUpdateCanBeCancelledWithoutPublishingPartialResults() {
        var projection = LogProjection()
        let rows = (0..<2000).map { LogEntry(id: $0, message: String(format: "line %04d", $0)) }
        projection.update(rows, query: LogQuery(text: "line 0005"))
        XCTAssertEqual(projection.entries.map(\.id), [5])

        var next = projection
        final class Counter: @unchecked Sendable { var value = 0 }
        let counter = Counter()
        next.update(rows, query: LogQuery(text: "line"), isCancelled: {
            counter.value += 1
            return counter.value > 1
        })
        XCTAssertEqual(next.entries, projection.entries)
    }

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
    private func waitForResult(_ filter: LogFilter, query: LogQuery, capture: UUID) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !filter.isApplied(query, captureID: capture), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(filter.isApplied(query, captureID: capture))
        XCTAssertFalse(filter.isFiltering)
    }
}
