import LogViewerCore
import XCTest

final class LogMatchNavigationTests: XCTestCase {
    private let ids = [2, 5, 9, 14]
    private var entries: [LogEntry] { ids.map { LogEntry(id: $0, message: "m\($0)") } }

    func testEmptyListHasNoMatch() {
        XCTAssertNil(LogMatchNavigation.adjacentID(in: [], to: nil, forward: true))
        XCTAssertNil(LogMatchNavigation.adjacentID(in: [], to: 3, forward: false))
    }

    func testNilSelectionStartsAtAnEnd() {
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: nil, forward: true), 2)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: nil, forward: false), 14)
    }

    func testAdjacentMatchWrapsAround() {
        let entries = entries
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 5, forward: true), 9)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 5, forward: false), 2)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 14, forward: true), 2)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 2, forward: false), 14)
    }

    func testSelectionOutsideTheFilteredListJumpsToTheNearestMatch() {
        let entries = entries
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 7, forward: true), 9)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 7, forward: false), 5)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 0, forward: true), 2)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 0, forward: false), 14)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 99, forward: true), 2)
        XCTAssertEqual(LogMatchNavigation.adjacentID(in: entries, to: 99, forward: false), 14)
    }
}
