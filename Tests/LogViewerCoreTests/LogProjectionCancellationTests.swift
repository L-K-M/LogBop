@testable import LogViewerCore
import XCTest

final class LogProjectionCancellationTests: XCTestCase {
    /// Passes `LogRegexSafety`, yet rejecting a long run of a's tries
    /// exponentially many ways to split it and takes seconds unbounded.
    private let slowQuery = LogQuery(text: "(?:a|[a]a)+b", isRegex: true)
    private let slowLine = String(repeating: "a", count: 34)

    func testCancelledIncrementalUpdateKeepsThePreviousProjection() {
        let query = LogQuery(text: "match")
        let initial = (0...1).map { LogEntry(id: $0, message: "match") }
        let appended = (1...1000).map { LogEntry(id: $0, message: "match") }
        var projection = LogProjection()
        projection.update(initial, query: query)

        var checks = 0
        XCTAssertFalse(projection.update(appended, query: query, isCancelled: {
            checks += 1
            return checks > 3
        }))
        XCTAssertEqual(projection.entries, initial)
        XCTAssertEqual(projection.evaluatedCount, initial.count)
        XCTAssertEqual(projection.query, query)

        XCTAssertTrue(projection.update(appended, query: query, isCancelled: { false }))
        XCTAssertEqual(projection.entries, appended)
    }

    func testCancelledQueryChangeKeepsThePreviousQueryAndEntries() {
        let initial = LogQuery(text: "first")
        let source = [LogEntry(id: 0, message: "first"), LogEntry(id: 1, message: "second")]
        var projection = LogProjection()
        projection.update(source, query: initial)
        let newQuery = LogQuery(text: "second")

        var checks = 0
        XCTAssertFalse(projection.update(source, query: newQuery, isCancelled: {
            checks += 1
            return checks > 2
        }))
        XCTAssertEqual(projection.query, initial)
        XCTAssertEqual(projection.entries, [source[0]])

        projection.update(source, query: newQuery)
        XCTAssertEqual(projection.entries, [source[1]])
    }

    func testCancellationInterruptsASlowRegexMatch() {
        XCTAssertNotNil(slowQuery.regex)
        let source = [LogEntry(id: 0, message: slowLine)]
        // The budget is long enough that only cancellation can end the match
        // within the asserted time.
        var projection = LogProjection(regexBudget: .seconds(60))
        let start = ContinuousClock.now
        let cancellation = start + .milliseconds(10)

        XCTAssertFalse(projection.update(source, query: slowQuery, isCancelled: { ContinuousClock.now >= cancellation }))
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(200))
        XCTAssertNil(projection.query)
        XCTAssertFalse(projection.isRegexTooSlow)
    }

    func testSlowRegexIsReportedUntilTheQueryChanges() {
        let source = [LogEntry(id: 0, message: "aab"), LogEntry(id: 1, message: slowLine)]
        var projection = LogProjection(regexBudget: .milliseconds(20))

        let start = ContinuousClock.now
        XCTAssertTrue(projection.update(source, query: slowQuery, isCancelled: { false }))
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(200))
        XCTAssertTrue(projection.isRegexTooSlow)
        XCTAssertEqual(projection.entries, [])
        XCTAssertEqual(projection.query, slowQuery)

        // New rows keep the verdict without spending the budget again.
        let appended = source + [LogEntry(id: 2, message: "ab")]
        XCTAssertTrue(projection.update(appended, query: slowQuery, isCancelled: { false }))
        XCTAssertTrue(projection.isRegexTooSlow)
        XCTAssertEqual(projection.entries, [])
        XCTAssertEqual(projection.evaluatedCount, 0)

        projection.update(appended, query: LogQuery(text: "ab"))
        XCTAssertFalse(projection.isRegexTooSlow)
        XCTAssertEqual(projection.entries.map(\.id), [0, 2])
    }

    func testSlowRegexIsSearchedAgainOnceTheSlowLineExpires() {
        var projection = LogProjection(regexBudget: .milliseconds(20))
        projection.update([LogEntry(id: 0, message: "aab"), LogEntry(id: 1, message: slowLine)], query: slowQuery)
        XCTAssertTrue(projection.isRegexTooSlow)

        // Retention has dropped the slow line, so every retained entry is
        // searched again rather than only the new ones.
        let retained = [LogEntry(id: 2, message: "ab"), LogEntry(id: 3, message: "aaab")]
        XCTAssertTrue(projection.update(retained, query: slowQuery, isCancelled: { false }))
        XCTAssertFalse(projection.isRegexTooSlow)
        XCTAssertEqual(projection.entries.map(\.id), [2, 3])
        XCTAssertEqual(projection.evaluatedCount, 2)
    }
}
