import LogViewerCore
import XCTest

final class LogEntryMetadataTests: XCTestCase {
    func testShortLoggerKeepsTheIdentifyingSegments() {
        func short(_ logger: String) -> String {
            LogEntry(id: 0, logger: logger, message: "message").shortLogger
        }

        XCTAssertEqual(short(""), "")
        XCTAssertEqual(short("App"), "App")
        XCTAssertEqual(short("com.App"), "com.App")
        XCTAssertEqual(short("com.example.App"), "c.e.App")
        XCTAssertEqual(short("com.example.orders.OrderService"), "…orders.OrderService")
        XCTAssertEqual(short("a.b.c."), "a.b.c")
    }
}
