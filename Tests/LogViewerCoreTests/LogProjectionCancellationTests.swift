import LogViewerCore
import XCTest

final class LogProjectionCancellationTests: XCTestCase {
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
}
