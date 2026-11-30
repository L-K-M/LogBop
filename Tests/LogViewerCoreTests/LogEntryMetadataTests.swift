import LogViewerCore
import XCTest

final class LogEntryMetadataTests: XCTestCase {
    func testDayLabelRequiresAValidStructuredTimestamp() {
        func label(_ timestamp: String, structured: Bool = true) -> String? {
            LogEntry(id: 0, timestamp: timestamp, message: "message", isStructured: structured).dayLabel
        }

        XCTAssertEqual(label("29.11.2026 23:59:59.999"), "29.11.2026")
        XCTAssertEqual(label("30.11.2026 00:00:00"), "30.11.2026")
        XCTAssertEqual(label("29.02.2024 12:00:00"), "29.02.2024")
        XCTAssertNil(label("29.02.2026 12:00:00"))
        XCTAssertNil(label("2026-11-30invalid"))
        XCTAssertNil(label("30.11.2026 00:00:00", structured: false))
    }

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
