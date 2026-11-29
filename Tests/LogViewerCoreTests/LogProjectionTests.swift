import LogViewerCore
import XCTest

final class LogProjectionTests: XCTestCase {
    private func entries(_ count: Int) -> [LogEntry] {
        (0..<count).map { LogEntry(id: $0, logger: "example.\($0)", message: "entry \($0)") }
    }

    func testUpdateCanBeCancelledBetweenEntries() {
        var projection = LogProjection()
        var checks = 0
        let completed = projection.update(entries(1_000), query: LogQuery(text: "entry"), isCancelled: {
            checks += 1
            return checks > 2
        })
        XCTAssertFalse(completed)
        XCTAssertGreaterThan(checks, 2)
    }

    func testUpdateCompletesWhenNotCancelled() {
        var projection = LogProjection()
        XCTAssertTrue(projection.update(entries(1_000), query: LogQuery(text: "^entry 1$", isRegex: true), isCancelled: { false }))
        XCTAssertEqual(projection.entries.map(\.id), [1])
        XCTAssertEqual(projection.evaluatedCount, 1_000)
    }
}
