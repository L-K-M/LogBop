import LogViewerCore
import XCTest

final class LogLoggerQueryTests: XCTestCase {
    func testExactLoggerAlsoAppliesToOptimizedLiteralSearchAndRegex() {
        let entries = ["example.Worker", "example.WorkerProxy", "example.worker"].enumerated().map {
            LogEntry(id: $0.offset, logger: $0.element, message: "new [task] is ready")
        }
        var query = LogQuery(text: "[task]", logger: "example.Worker")
        var projection = LogProjection()
        projection.update(entries, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [0, 1, 2])

        query.loggerIsExact = true
        projection.update(entries, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [0])
        XCTAssertEqual(entries.filter { query.matches($0) }.map(\.id), [0])

        query.isRegex = true
        query.text = #"\[task\]"#
        projection.update(entries, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [0])
    }
}

final class LogQueryRegexCacheTests: XCTestCase {
    func testRegexIsCompiledOncePerPatternAndQueriesStayEqual() {
        var query = LogQuery(text: "[", isRegex: true)
        XCTAssertNil(query.regex)
        XCTAssertNil(query.regex)
        query.text = #"\[task\]"#
        let first = query.regex
        XCTAssertTrue(first === query.regex)
        XCTAssertTrue(LogQuery(text: #"\[task\]"#, isRegex: true) == query)
        query.caseSensitive = true
        XCTAssertFalse(first === query.regex)
        query.isRegex = false
        XCTAssertEqual(query.regex?.pattern, NSRegularExpression.escapedPattern(for: #"\[task\]"#))
    }

    func testMatchesDoesNotRecompilePerEntry() {
        let query = LogQuery(text: "task", isRegex: true)
        let entries = (0..<200).map { LogEntry(id: $0, message: "new [task] \($0) is ready") }
        let regex = query.regex
        XCTAssertEqual(entries.filter { query.matches($0) }.count, 200)
        XCTAssertTrue(regex === query.regex)
    }
}
