import LogViewerCore
import XCTest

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

    func testChangingUnicodeSpellingRecompilesRegexAndRefreshesResults() {
        let composed = "caf\u{E9}"
        let decomposed = "cafe\u{301}"
        let entries = [LogEntry(id: 1, message: composed), LogEntry(id: 2, message: decomposed)]
        var query = LogQuery(text: composed, isRegex: true)
        let previous = query
        var projection = LogProjection()
        projection.update(entries, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [1])

        query.text = decomposed
        XCTAssertNotEqual(previous, query)
        XCTAssertEqual(entries.filter { query.matches($0) }.map(\.id), [2])
        projection.update(entries, query: query)
        XCTAssertEqual(projection.entries.map(\.id), [2])
        XCTAssertEqual(entries.filter { previous.matches($0) }.map(\.id), [1])
    }

    func testMatchesDoesNotRecompilePerEntry() {
        let query = LogQuery(text: "task", isRegex: true)
        let entries = (0..<200).map { LogEntry(id: $0, message: "new [task] \($0) is ready") }
        let regex = query.regex
        XCTAssertEqual(entries.filter { query.matches($0) }.count, 200)
        XCTAssertTrue(regex === query.regex)
    }

    func testLiteralAndRegexCopiesDoNotShareTheWrongPolicyDecision() {
        var literal = LogQuery(text: "(a+)+", isRegex: true)
        let explicit = literal
        XCTAssertTrue(explicit.isComplex)
        XCTAssertNil(explicit.regex)

        literal.isRegex = false
        XCTAssertFalse(literal.isComplex)
        XCTAssertNotNil(literal.regex)
        XCTAssertTrue(explicit.isComplex)
        XCTAssertNil(explicit.regex)
    }
}
