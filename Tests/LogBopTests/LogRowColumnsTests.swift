import LogViewerCore
import XCTest
@testable import LogViewerUI

final class LogRowColumnsTests: XCTestCase {
    private let unleveled = LogEntry(id: 1, message: "ready listening on :8080")
    private let leveled = LogEntry(id: 2, level: .error, message: "java.lang.IllegalStateException: boom")
    private let structured = LogEntry(id: 3, timestamp: "30.11.2026 09:12:03.607", level: .info, thread: "main",
                                      logger: "com.example.App", message: "Started", isStructured: true)

    func testAnyStructuredEntryReservesTheMetadataColumns() {
        XCTAssertEqual(LogRowColumns([unleveled, leveled, structured]), .metadata)

        var unknownLevel = structured
        unknownLevel.level = .unknown
        XCTAssertEqual(LogRowColumns([unknownLevel]), .metadata)
    }

    func testAnyLeveledPlainEntryReservesTheLevelColumn() {
        XCTAssertEqual(LogRowColumns([unleveled, leveled, unleveled]), .levelAndMessage)
    }

    func testUnleveledPlainEntriesShowOnlyTheMessage() {
        XCTAssertEqual(LogRowColumns([unleveled, unleveled]), .message)
        XCTAssertEqual(LogRowColumns([]), .message)
    }

    @MainActor
    func testStandaloneRowDerivesItsColumnsFromItsEntry() {
        func columns(_ entry: LogEntry) -> LogRowColumns {
            LogRow(entry: entry, highlight: nil, wrap: false, expanded: false, toggle: {}).columns
        }

        XCTAssertEqual(columns(structured), .metadata)
        XCTAssertEqual(columns(leveled), .levelAndMessage)
        XCTAssertEqual(columns(unleveled), .message)
    }
}
