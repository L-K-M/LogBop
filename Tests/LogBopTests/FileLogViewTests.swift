@testable import LogBop
import LogViewerCore
import XCTest

@MainActor
final class FileLogViewTests: XCTestCase {
    func testFilterDescriptionNamesTheUnknownLevelInWords() {
        var query = LogQuery()
        query.levels.remove(.info)

        XCTAssertEqual(FileLogView.filterDescription(for: query),
                       "Active filters include levels TRACE, DEBUG, WARN, ERROR, Unclassified.")
    }

    func testFilterDescriptionCombinesTextLoggerAndLevels() {
        var query = LogQuery(text: "timeout", levels: [.error])
        query.logger = "com.example"

        XCTAssertEqual(FileLogView.filterDescription(for: query),
                       "Active filters include text “timeout” and logger containing “com.example” and levels ERROR.")
        query.thread = "[main] worker"
        XCTAssertEqual(FileLogView.filterDescription(for: query),
                       "Active filters include text “timeout” and logger containing “com.example” and thread “[main] worker” and levels ERROR.")
        XCTAssertEqual(FileLogView.filterDescription(for: LogQuery()), "Adjust your search or filters.")
        XCTAssertEqual(FileLogView.filterDescription(for: LogQuery(levels: [])),
                       "Active filters include no levels selected.")
    }

    func testExportFileNameMarksOnlyFilteredExports() {
        let source = URL(fileURLWithPath: "/var/log/error.log")

        XCTAssertEqual(FileLogView.exportFileName(for: source, query: LogQuery()), "error-export.log")
        XCTAssertEqual(FileLogView.exportFileName(for: source, query: LogQuery(text: "timeout")), "error-filtered.log")
        XCTAssertEqual(FileLogView.exportFileName(for: source, query: LogQuery(logger: "sling")), "error-filtered.log")
        XCTAssertEqual(FileLogView.exportFileName(for: source, query: LogQuery(levels: [.error])), "error-filtered.log")
    }
}
