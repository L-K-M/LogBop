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
