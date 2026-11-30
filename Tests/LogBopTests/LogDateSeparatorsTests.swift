import LogViewerCore
@testable import LogViewerUI
import XCTest
@testable import LogBop

final class LogDateSeparatorsTests: XCTestCase {
    private func entry(id: Int, day: String?) -> LogEntry {
        guard let day else { return LogEntry(id: id, message: "plain \(id)") }
        return LogEntry(id: id, timestamp: "\(day) 12:00:00.000", level: .info,
                        thread: "main", logger: "example.App", message: "message \(id)", isStructured: true)
    }

    private func separators(_ days: [String?]) -> [Int: String] {
        LogDateSeparators.separators(days.enumerated().map { entry(id: $0.offset, day: $0.element) })
    }

    func testEmptyListHasNoSeparators() {
        XCTAssertTrue(LogDateSeparators.separators([]).isEmpty)
    }

    func testFirstDatedEntryCarriesItsDay() {
        XCTAssertEqual(separators(["29.11.2026"]), [0: "29.11.2026"])
    }

    func testSameDayEntriesShareOneSeparator() {
        XCTAssertEqual(separators(["29.11.2026", "29.11.2026", "29.11.2026"]), [0: "29.11.2026"])
    }

    func testDayChangeAddsSeparator() {
        XCTAssertEqual(separators(["29.11.2026", "30.11.2026", "30.11.2026", "01.12.2026"]),
                       [0: "29.11.2026", 1: "30.11.2026", 3: "01.12.2026"])
    }

    func testUndatedEntriesInheritAndDoNotResetTheDay() {
        XCTAssertEqual(separators(["29.11.2026", nil, nil, "29.11.2026", nil, "30.11.2026"]),
                       [0: "29.11.2026", 5: "30.11.2026"])
    }

    func testLeadingUndatedEntriesHaveNoSeparator() {
        XCTAssertEqual(separators([nil, nil, "29.11.2026"]), [2: "29.11.2026"])
    }

    /// A single dated entry followed by a long plain run used to rescan the
    /// whole prefix for every realized row. The result must still be one separator.
    func testLongUndatedRunCostsOneSeparator() {
        var days: [String?] = ["29.11.2026"]
        days.append(contentsOf: Array(repeating: nil, count: 40_000))
        let result = separators(days)
        XCTAssertEqual(result, [0: "29.11.2026"])
    }
}
