import Foundation
import LogViewerCore
@testable import LogViewerUI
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
    func testRapidQueryEditsSettleOnTheFinalRowsAndHighlight() async throws {
        let rows = (0..<50).map { LogEntry(id: $0, message: "message \($0)") }
        let capture = UUID()
        let filter = LogFilter()
        defer { filter.stop() }

        for index in 0..<10 {
            filter.update(rows, revision: 1, captureID: capture, query: LogQuery(text: "message \(index)"))
        }

        let latest = LogQuery(text: "message 9")
        try await waitForResult(filter, query: latest, capture: capture, revision: 1)
        XCTAssertEqual(filter.entries.map(\.id), [9])
        XCTAssertEqual(filter.highlight?.pattern, "message 9")
    }

    @MainActor
    func testLiveRevisionDoesNotRestartDebounceAfterTheQuerySettles() async throws {
        var debounceCalls = 0
        let filter = LogFilter(waitForQueryDebounce: { debounceCalls += 1 })
        defer { filter.stop() }
        let capture = UUID()
        let query = LogQuery(text: "alpha")
        let rows = [LogEntry(id: 0, message: "alpha")]

        filter.update(rows, revision: 1, captureID: capture, query: query)
        try await waitForResult(filter, query: query, capture: capture, revision: 1)
        XCTAssertEqual(debounceCalls, 1)

        let appended = rows + [LogEntry(id: 1, message: "alpha again")]
        filter.update(appended, revision: 2, captureID: capture, query: query)
        try await waitForResult(filter, query: query, capture: capture, revision: 2)
        XCTAssertEqual(filter.entries, appended)
        XCTAssertEqual(debounceCalls, 1)
    }

    @MainActor
    func testSlowRegexIsReportedUntilTheQueryChanges() async throws {
        let filter = LogFilter(waitForQueryDebounce: {})
        defer { filter.stop() }
        let capture = UUID()
        // The pattern passes the complexity guard, but rejecting the row
        // takes seconds without the projection's time budget.
        let rows = [LogEntry(id: 0, message: String(repeating: "a", count: 34))]
        let slow = LogQuery(text: "(?:a|[a]a)+b", isRegex: true)

        filter.update(rows, revision: 1, captureID: capture, query: slow)
        try await waitForResult(filter, query: slow, capture: capture)
        XCTAssertTrue(filter.regexValid)
        XCTAssertTrue(filter.isRegexTooSlow)
        XCTAssertTrue(filter.entries.isEmpty)

        let literal = LogQuery(text: "aaa")
        filter.update(rows, revision: 1, captureID: capture, query: literal)
        try await waitForResult(filter, query: literal, capture: capture)
        XCTAssertFalse(filter.isRegexTooSlow)
        XCTAssertEqual(filter.entries, rows)
    }

    @MainActor
    func testUpdateWithTheSameRevisionDuringAScanStillScansTheNewestRows() async throws {
        let (enteredStream, entered) = AsyncStream<Void>.makeStream()
        let (releaseStream, release) = AsyncStream<Void>.makeStream()
        var gated = false
        let filter = LogFilter(waitForQueryDebounce: {}, waitBeforeApplyingScan: {
            guard !gated else { return }
            gated = true
            entered.yield()
            for await _ in releaseStream { return }
        })
        defer {
            filter.stop()
            release.finish()
        }
        let capture = UUID()
        let query = LogQuery(text: "match")
        let first = [LogEntry(id: 0, message: "match one")]
        let second = [LogEntry(id: 1, message: "match two")]

        filter.update(first, revision: 1, captureID: capture, query: query)
        var enteredIterator = enteredStream.makeAsyncIterator()
        await enteredIterator.next()

        // A host republishes rows without changing the revision while the
        // first scan is still applying its result.
        filter.update(second, revision: 1, captureID: capture, query: query)
        release.yield()

        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while filter.entries != second, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(filter.entries, second)
        XCTAssertFalse(filter.isFiltering)
    }

    @MainActor
    func testSlowRegexIsSearchedAgainAfterTheSlowRowExpires() async throws {
        let filter = LogFilter(waitForQueryDebounce: {})
        defer { filter.stop() }
        let capture = UUID()
        let rows = [LogEntry(id: 0, message: String(repeating: "a", count: 34))]
        let slow = LogQuery(text: "(?:a|[a]a)+b", isRegex: true)
        filter.update(rows, revision: 1, captureID: capture, query: slow)
        try await waitForResult(filter, query: slow, capture: capture)
        XCTAssertTrue(filter.isRegexTooSlow)

        // Clearing the search shows every row without asking the projection,
        // which still holds the verdict when the pattern comes back.
        filter.update(rows, revision: 1, captureID: capture, query: LogQuery())
        XCTAssertFalse(filter.isRegexTooSlow)
        let retained = [LogEntry(id: 1, message: "aab")]
        filter.update(retained, revision: 2, captureID: capture, query: slow)
        try await waitForResult(filter, query: slow, capture: capture, revision: 2)
        XCTAssertFalse(filter.isRegexTooSlow)
        XCTAssertEqual(filter.entries, retained)
    }

    @MainActor
    func testDisplayedEntryFollowsTheDisplayedRowsWhileAQueryIsPending() async throws {
        let (debounce, releaseDebounce) = AsyncStream<Void>.makeStream()
        defer { releaseDebounce.finish() }
        let filter = LogFilter(waitForQueryDebounce: {
            for await _ in debounce { return }
        })
        defer { filter.stop() }
        let capture = UUID()
        let rows = [LogEntry(id: 0, message: "alpha"), LogEntry(id: 1, message: "beta")]
        let pending = LogQuery(text: "beta")

        filter.update(rows, revision: 1, captureID: capture, query: LogQuery())
        filter.update(rows, revision: 1, captureID: capture, query: pending)
        XCTAssertFalse(filter.isApplied(pending, captureID: capture))
        XCTAssertEqual(filter.displayedEntry(id: 0)?.message, "alpha")
        XCTAssertEqual(filter.displayedEntry(id: 1)?.message, "beta")
        XCTAssertNil(filter.displayedEntry(id: 2))

        releaseDebounce.yield()
        try await waitForResult(filter, query: pending, capture: capture)
        XCTAssertNil(filter.displayedEntry(id: 0))
        XCTAssertEqual(filter.displayedEntry(id: 1)?.message, "beta")
    }

    @MainActor
    private func waitForResult(_ filter: LogFilter, query: LogQuery, capture: UUID, revision: Int? = nil) async throws {
        func isApplied() -> Bool {
            if let revision { return filter.isApplied(query, captureID: capture, revision: revision) }
            return filter.isApplied(query, captureID: capture)
        }

        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !isApplied(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(isApplied())
        XCTAssertFalse(filter.isFiltering)
    }
}
