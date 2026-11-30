import LogViewerCore
import XCTest

final class LogThreadQueryTests: XCTestCase {
    private let requestThread = "[127.0.0.1 [1696851234567] GET /x HTTP/1.1]"
    private let otherThread = "[127.0.0.1 [1696851234568] GET /y HTTP/1.1]"

    private func entry(id: Int, thread: String, message: String = "request") -> LogEntry {
        LogEntry(id: id, timestamp: "30.11.2026 10:00:00.000", level: .info, thread: thread,
                 logger: "example.App", message: message, isStructured: true)
    }

    private func threadQuery(_ thread: String) -> LogQuery {
        var query = LogQuery()
        query.thread = thread
        return query
    }

    func testThreadMatchesExactlyAndExcludesPlainEntries() {
        let query = threadQuery(requestThread)
        XCTAssertTrue(query.matches(entry(id: 0, thread: requestThread)))
        XCTAssertFalse(query.matches(entry(id: 1, thread: otherThread)))
        XCTAssertFalse(query.matches(entry(id: 2, thread: requestThread + " ")))
        XCTAssertFalse(query.matches(LogEntry(id: 3, message: "plain line")))
    }

    func testThreadIsPartOfEqualityAndEmpty() {
        var query = LogQuery()
        XCTAssertTrue(query.isEmpty)
        query.thread = requestThread
        XCTAssertFalse(query.isEmpty)
        XCTAssertNotEqual(query, LogQuery())
        XCTAssertEqual(query, threadQuery(requestThread))
    }

    func testThreadCombinesWithTextAndLevelFilters() {
        var literal = LogQuery(text: "timeout")
        literal.thread = requestThread
        XCTAssertTrue(literal.matches(entry(id: 0, thread: requestThread, message: "request timeout")))
        XCTAssertFalse(literal.matches(entry(id: 1, thread: otherThread, message: "request timeout")))
        XCTAssertFalse(literal.matches(entry(id: 2, thread: requestThread, message: "request")))

        var regex = LogQuery(text: "time.?out", isRegex: true)
        regex.thread = requestThread
        XCTAssertTrue(regex.matches(entry(id: 3, thread: requestThread, message: "request timeout")))
        XCTAssertFalse(regex.matches(entry(id: 4, thread: otherThread, message: "request timeout")))

        var level = threadQuery(requestThread)
        level.levels = [.error]
        XCTAssertFalse(level.matches(entry(id: 5, thread: requestThread)))
    }

    func testIncrementalProjectionFollowsInterleavedThreads() {
        let query = threadQuery(requestThread)
        let first = [entry(id: 0, thread: requestThread), entry(id: 1, thread: otherThread),
                     entry(id: 2, thread: requestThread)]
        var projection = LogProjection()
        projection.update(first, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [0, 2])

        let appended = first + [entry(id: 3, thread: otherThread), entry(id: 4, thread: requestThread)]
        projection.update(appended, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [0, 2, 4])
    }

    func testRegexProjectionAppliesTheThreadFilter() {
        var query = LogQuery(text: "request", isRegex: true)
        query.thread = requestThread
        let source = [entry(id: 0, thread: requestThread), entry(id: 1, thread: otherThread)]
        var projection = LogProjection()
        projection.update(source, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [0])
    }
}
