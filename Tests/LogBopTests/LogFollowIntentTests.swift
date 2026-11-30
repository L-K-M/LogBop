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

    func testShrinkingRevealsOnlyASelectedRowThatItHid() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        let table = NSTableView()
        table.style = .plain
        table.rowHeight = 20
        table.intercellSpacing = .zero
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text")))
        let source = Rows(count: 20)
        table.dataSource = source
        scrollView.documentView = table
        table.reloadData()
        table.layoutSubtreeIfNeeded()

        func visibleTop(afterShrinkingWithRowSelected row: Int, previousHeight: CGFloat = 100) -> CGFloat {
            scrollView.setFrameSize(NSSize(width: 300, height: 100))
            scrollView.layoutSubtreeIfNeeded()
            table.scroll(.zero)
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            scrollView.setFrameSize(NSSize(width: 300, height: 60))
            scrollView.layoutSubtreeIfNeeded()
            LogListFollowBridge.revealSelectedRow(table, previousHeight: previousHeight)
            return table.visibleRect.minY
        }

        XCTAssertEqual(visibleTop(afterShrinkingWithRowSelected: 4), 40, "row 4 was in the strip the list lost")
        XCTAssertEqual(visibleTop(afterShrinkingWithRowSelected: 1), 0, "row 1 is still visible")
        XCTAssertEqual(visibleTop(afterShrinkingWithRowSelected: 7), 0, "row 7 was already out of view")
        // Rows sized to their content can end a fraction of a point past the
        // viewport, which AppKit rounds: that row was still on screen.
        XCTAssertEqual(visibleTop(afterShrinkingWithRowSelected: 4, previousHeight: 99.96), 40,
                       "row 4 ended within a fraction of a point of the old viewport")
    }

    func testPausedBridgeRevealsTheSelectionOnlyAfterASameWidthShrink() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        window.contentView = content
        let scrollView = NSScrollView(frame: content.bounds)
        let table = NSTableView()
        table.style = .plain
        table.rowHeight = 20
        table.intercellSpacing = .zero
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text")))
        let source = Rows(count: 20)
        table.dataSource = source
        scrollView.documentView = table
        content.addSubview(scrollView)
        // The bridge's marker sits behind the list with the same frame.
        let marker = LogListFollowBridge.MarkerView(frame: content.bounds)
        content.addSubview(marker)
        table.reloadData()
        table.layoutSubtreeIfNeeded()

        let coordinator = LogListFollowBridge.Coordinator()
        defer { coordinator.stop() }
        coordinator.configure(marker: marker,
                              configuration: .init(diagnostics: nil, enabled: false, count: 20, tailID: 19,
                                                   tailLayout: .init(wrap: false, expanded: false, detailsCount: 0),
                                                   captureID: UUID()),
                              fallback: {})
        coordinator.layoutSettled(marker)

        func visibleTop(afterShrinkingTo size: NSSize) async throws -> CGFloat {
            for view in [scrollView, marker] as [NSView] { view.setFrameSize(content.bounds.size) }
            scrollView.layoutSubtreeIfNeeded()
            coordinator.layoutSettled(marker)
            table.scroll(.zero)
            table.selectRowIndexes(IndexSet(integer: 4), byExtendingSelection: false)
            for view in [scrollView, marker] as [NSView] { view.setFrameSize(size) }
            scrollView.layoutSubtreeIfNeeded()
            coordinator.layoutSettled(marker)
            try await Task.sleep(for: .milliseconds(50))
            return table.visibleRect.minY
        }

        let sameWidth = try await visibleTop(afterShrinkingTo: NSSize(width: 300, height: 60))
        XCTAssertEqual(sameWidth, 40, "row 4 was in the strip the list lost")
        let newWidth = try await visibleTop(afterShrinkingTo: NSSize(width: 280, height: 60))
        XCTAssertEqual(newWidth, 0, "a new width can rewrap rows, so their frames no longer tell")
    }
}
