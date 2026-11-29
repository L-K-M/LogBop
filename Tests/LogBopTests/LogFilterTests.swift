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
    private func waitForResult(_ filter: LogFilter, query: LogQuery, capture: UUID) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !filter.isApplied(query, captureID: capture), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(filter.isApplied(query, captureID: capture))
        XCTAssertFalse(filter.isFiltering)
    }

    @MainActor
    func testRapidQueryEditsSettleOnTheLatestQuery() async throws {
        let rows = (0..<50).map { LogEntry(id: $0, message: "message \($0)") }
        let capture = UUID()
        let filter = LogFilter()
        defer { filter.stop() }
        for index in 0..<10 {
            filter.update(rows, revision: 1, captureID: capture, query: LogQuery(text: "message \(index)"))
        }
        let latest = LogQuery(text: "message 9")
        try await waitForResult(filter, query: latest, capture: capture)
        XCTAssertEqual(filter.entries.map(\.id), [9])
        XCTAssertEqual(filter.highlight?.pattern, "message 9")
    }

    @MainActor
    func testLiveRevisionsAreNotDebounced() async throws {
        let capture = UUID()
        let filter = LogFilter()
        defer { filter.stop() }
        filter.update([LogEntry(id: 0, message: "alpha")], revision: 1, captureID: capture,
                      query: LogQuery(text: "alpha"))
        try await waitForResult(filter, query: LogQuery(text: "alpha"), capture: capture)

        filter.update([LogEntry(id: 0, message: "alpha"), LogEntry(id: 1, message: "alpha again")],
                      revision: 2, captureID: capture, query: LogQuery(text: "alpha"))
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(60))
        while filter.entries.count != 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(filter.entries.map(\.id), [0, 1])
    }
}
