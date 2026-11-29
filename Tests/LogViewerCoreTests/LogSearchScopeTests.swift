import LogViewerCore
import XCTest

final class LogSearchScopeTests: XCTestCase {
    private func entries() -> [LogEntry] {
        [
            LogEntry(id: 0, timestamp: "09.10.2026 14:23:45.123", level: .info, thread: "main",
                      logger: "com.example.App", message: "Started", isStructured: true),
            LogEntry(id: 1, timestamp: "09.10.2026 14:23:46.123", level: .error, thread: "request-2",
                      logger: "com.example.Net", message: "Failed", details: ["java.io.IOException: timeout"],
                      isStructured: true),
            LogEntry(id: 2, message: "plain text"),
        ]
    }

    func testLiteralAndRegexSearchShareTheSameHeaderScope() {
        let source = entries()
        for text in ["INFO", "14:23:46", "com.example.Net", "main"] {
            let literal = LogQuery(text: text)
            let regex = LogQuery(text: text, isRegex: true)
            XCTAssertEqual(source.filter { literal.matches($0) }.map(\.id),
                           source.filter { regex.matches($0) }.map(\.id), text)
        }
        XCTAssertEqual(source.filter { LogQuery(text: "INFO").matches($0) }.map(\.id), [0])
        XCTAssertEqual(source.filter { LogQuery(text: "14:23:46").matches($0) }.map(\.id), [1])
    }

    func testProjectionLiteralPathUsesTheHeaderScope() {
        var projection = LogProjection()
        projection.update(entries(), query: LogQuery(text: "ERROR"))
        XCTAssertEqual(projection.entries.map(\.id), [1])

        projection.update(entries(), query: LogQuery(text: "14:23:45"))
        XCTAssertEqual(projection.entries.map(\.id), [0])
    }

    func testLiteralSearchRespectsTheDetailsScope() {
        let source = entries()
        var query = LogQuery(text: "timeout")
        XCTAssertEqual(source.filter { query.matches($0) }.map(\.id), [1])
        query.includeDetails = false
        XCTAssertTrue(source.filter { query.matches($0) }.isEmpty)
    }

    func testLowercaseLevelPrefixesAreRecognized() {
        var accumulator = LogAccumulator(format: .automatic)
        accumulator.append(lines: ["info: started", "ERROR: failed", "Warn: slow", "debug - detail"])
        XCTAssertEqual(accumulator.entries.map(\.level), [.info, .error, .warn, .debug])
        XCTAssertEqual(accumulator.entries.map(\.message), ["info: started", "ERROR: failed", "Warn: slow", "debug - detail"])
    }

    func testLowercasePrefixDoesNotMatchInsideAWord() {
        var accumulator = LogAccumulator(format: .automatic)
        accumulator.append(lines: ["informational warning", "this is not an error"])
        XCTAssertEqual(accumulator.entries.map(\.level), [.unknown, .unknown])
    }
}
