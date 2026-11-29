import AppKit
@testable import LogViewerUI
import XCTest

@MainActor
final class LogFollowIntentTests: XCTestCase {
    private final class Rows: NSObject, NSTableViewDataSource {
        let count: Int
        init(count: Int) { self.count = count }
        func numberOfRows(in tableView: NSTableView) -> Int { count }
        func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? { "row \(row)" }
    }

    func testScrollUpPausesFollow() {
        XCTAssertFalse(FollowScrollPolicy(previousProgress: nil, progress: 100).didScrollUp)
        XCTAssertFalse(FollowScrollPolicy(previousProgress: 100, progress: 100).didScrollUp)
        XCTAssertFalse(FollowScrollPolicy(previousProgress: 100, progress: 108).didScrollUp,
                       "content growth moves progress forward and must not pause")
        XCTAssertTrue(FollowScrollPolicy(previousProgress: 100, progress: 40).didScrollUp)
        XCTAssertFalse(FollowScrollPolicy(previousProgress: 100, progress: 99.5).didScrollUp,
                       "sub-pixel jitter is not intent")
    }

    func testIsAtBottomIgnoresCountMismatches() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        let table = NSTableView()
        table.rowHeight = 20
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text")))
        let source = Rows(count: 20)
        table.dataSource = source
        scrollView.documentView = table
        table.reloadData()
        table.layoutSubtreeIfNeeded()
        XCTAssertTrue(LogListFollowBridge.isAtBottom(table, expectedCount: 19))
        XCTAssertTrue(LogListFollowBridge.isAtBottom(table, expectedCount: 0))
    }
}
