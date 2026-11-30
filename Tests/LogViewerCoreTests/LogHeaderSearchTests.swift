import LogViewerCore
import XCTest

final class LogHeaderSearchTests: XCTestCase {
    private let aemHeader = "09.10.2026 14:23:45.123 *INFO* [main] com.example.App Started"
    private let isoHeader = "2026-10-09T14:23:46.004Z [WARN] Reconnecting"

    private func entries() -> [LogEntry] {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append([aemHeader, isoHeader, "plain text"])
        return buffer.accumulator.entries
    }

    func testLiteralSearchMatchesTimestampAndLevelTokenLikeEscapedRegex() {
        let entries = entries()
        for text in ["09.10.2026", "14:23:45.123", "*INFO*", "[WARN]", "2026-10-09", "[main]"] {
            let literal = LogQuery(text: text)
            let escaped = LogQuery(text: NSRegularExpression.escapedPattern(for: text), isRegex: true)
            XCTAssertEqual(entries.filter { literal.matches($0) }.map(\.id),
                           entries.filter { escaped.matches($0) }.map(\.id),
                           "literal and escaped regex disagree for \(text)")
        }
        // The AEM timestamp and level token only live in the structured header.
        XCTAssertEqual(entries.filter { LogQuery(text: "09.10.2026").matches($0) }.map(\.id), [0])
        XCTAssertEqual(entries.filter { LogQuery(text: "*INFO*").matches($0) }.map(\.id), [0])
        XCTAssertEqual(entries.filter { LogQuery(text: "[WARN]").matches($0) }.map(\.id), [1])
    }

    func testLiteralSearchMatchesHeaderThroughTheOptimizedProjectionPath() {
        let entries = entries()
        var projection = LogProjection()
        projection.update(entries, query: LogQuery(text: "14:23:45"))
        XCTAssertEqual(projection.entries.map(\.id), [0])
        projection.update(entries, query: LogQuery(text: "reconnecting"))
        XCTAssertEqual(projection.entries.map(\.id), [1])
        // Case-insensitive by default, case-sensitive on request.
        projection.update(entries, query: LogQuery(text: "*info*"))
        XCTAssertEqual(projection.entries.map(\.id), [0])
        var caseSensitive = LogQuery(text: "*info*")
        caseSensitive.caseSensitive = true
        projection.update(entries, query: caseSensitive)
        XCTAssertEqual(projection.entries.map(\.id), [])
    }

    func testPlainEntriesStillSearchTheirRawLine() {
        let entries = entries()
        var projection = LogProjection()
        projection.update(entries, query: LogQuery(text: "plain text"))
        XCTAssertEqual(projection.entries.map(\.id), [2])
    }

    func testSearchCanCrossHeaderFieldsAndAnchorToTheWholeHeader() {
        let entries = entries()
        var projection = LogProjection()
        for query in [
            LogQuery(text: "[main] com.example.App"),
            LogQuery(text: #"^09\.10\.2026.*\[main\] com\.example\.App Started$"#, isRegex: true),
        ] {
            XCTAssertTrue(query.matches(entries[0]))
            projection.update(entries, query: query)
            XCTAssertEqual(projection.entries.map(\.id), [0])
        }

        let messageOnlyAnchor = LogQuery(text: "^Started$", isRegex: true)
        XCTAssertFalse(messageOnlyAnchor.matches(entries[0]))
    }

    func testSearchRespectsTheDetailsScope() {
        let entry = LogEntry(id: 0, message: "Unable to start", details: ["java.io.IOException: timeout"])
        var projection = LogProjection()
        for isRegex in [false, true] {
            var query = LogQuery(text: "timeout", isRegex: isRegex)
            XCTAssertTrue(query.matches(entry))
            projection.update([entry], query: query)
            XCTAssertEqual(projection.entries, [entry])

            query.includeDetails = false
            XCTAssertFalse(query.matches(entry))
            projection.update([entry], query: query)
            XCTAssertTrue(projection.entries.isEmpty)
        }
    }
}
