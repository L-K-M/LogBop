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

    func testContainsModeIgnoresCaseWithoutTheSystemLocale() {
        let index = LogEntry(id: 0, logger: "com.example.IndexService", message: "ready")
        let worker = LogEntry(id: 1, logger: "com.example.Worker", message: "ready")
        for logger in ["index", "INDEX", "IndexS"] {
            let query = LogQuery(logger: logger)
            XCTAssertTrue(query.matches(index), logger)
            XCTAssertFalse(query.matches(worker), logger)
            var projection = LogProjection()
            projection.update([index, worker], query: query)
            XCTAssertEqual(projection.entries.map(\.id), [0], logger)
        }

        var exact = LogQuery(logger: "com.example.indexservice")
        exact.loggerIsExact = true
        XCTAssertFalse(exact.matches(index), "exact mode stays case-sensitive")
    }

    #if canImport(Darwin)
    /// Why contains mode must not fold case with the system locale: Turkish
    /// and Azerbaijani fold a capital I to a dotless i, so a logger filter
    /// "index" would hide `IndexService` while a text search still found it.
    func testTurkishLocaleFoldsCapitalIToADotlessI() {
        let turkish = Locale(identifier: "tr_TR")
        XCTAssertNil("com.example.IndexService".range(of: "index", options: .caseInsensitive, locale: turkish))
        XCTAssertNotNil("com.example.IndexService".range(of: "index", options: .caseInsensitive))
    }
    #endif
}
