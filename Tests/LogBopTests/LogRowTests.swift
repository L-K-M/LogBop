import LogViewerCore
import XCTest
@testable import LogViewerUI

final class LogRowTests: XCTestCase {
    private func row(_ message: String, structured: Bool, width: CGFloat) -> LogRow {
        let entry = structured
            ? LogEntry(id: 0, timestamp: "09.10.2026 14:23:45.123", level: .info, thread: "main", logger: "com.example.App", message: message,
                       isStructured: true, originalHeader: message)
            : LogEntry(id: 0, message: message)
        return LogRow(entry: entry, highlight: nil, wrap: true, expanded: false, loggerWidth: 160, rowWidth: width, toggle: {})
    }

    func testShortMessagesNeverClampAndLongOnesEstimateFromTheAvailableWidth() {
        XCTAssertEqual(row("Repository session opened", structured: true, width: 1020).estimatedMessageLines, 1)
        let long = String(repeating: "x", count: 2_000)
        let narrow = row(long, structured: true, width: 655)
        let wide = row(long, structured: true, width: 1_400)
        XCTAssertLessThanOrEqual(row("plain", structured: false, width: 655).estimatedMessageLines, LogRow.messageLineLimit)
        XCTAssertGreaterThan(narrow.estimatedMessageLines, LogRow.messageLineLimit)
        XCTAssertGreaterThan(narrow.estimatedMessageLines, wide.estimatedMessageLines)
    }

    func testExplicitNewlinesCountAsLines() {
        XCTAssertEqual(row("a\nbb\n\nccc", structured: false, width: 1020).estimatedMessageLines, 4)
        XCTAssertGreaterThan(row(String(repeating: "line\n", count: 6), structured: false, width: 1_400).estimatedMessageLines,
                             LogRow.messageLineLimit)
    }
}
