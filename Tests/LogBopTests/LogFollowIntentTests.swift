import AppKit
@testable import LogViewerUI
import XCTest

@MainActor
final class LogFollowIntentTests: XCTestCase {
    private final class Rows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var count: Int
        /// A row grown the way an expanded entry grows.
        var tallRow: Int?
        init(count: Int) { self.count = count }
        func numberOfRows(in tableView: NSTableView) -> Int { count }
        func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? { "row \(row)" }

        /// As the delegate, makes the table view-based like SwiftUI's List,
        /// so `isAtBottom` finds realized row views.
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            NSTextField(labelWithString: "row \(row)")
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { row == tallRow ? 220 : 20 }
    }

    /// Lets the harness carry the viewport past the end of the table, as an
    /// elastic bounce does in the middle of a gesture.
    private final class ElasticClipView: NSClipView {
        var allowsBounce = false

        override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
            allowsBounce ? proposedBounds : super.constrainBoundsRect(proposedBounds)
        }
    }

    /// Hosts a plain table, its scroll view and the bridge's marker in an
    /// off-screen window, and drives the real follow coordinator.
    @MainActor
    private final class BridgeHarness {
        let rows = Rows(count: 50)
        let table = NSTableView()
        private(set) var pauses = 0
        private let window: NSWindow
        private let scrollView: NSScrollView
        private let clip = ElasticClipView()
        private let marker: LogListFollowBridge.MarkerView
        private let coordinator = LogListFollowBridge.Coordinator()
        private var settled = false

        init() {
            _ = NSApplication.shared
            let viewport = NSRect(x: 0, y: 0, width: 300, height: 100)
            window = NSWindow(contentRect: viewport.offsetBy(dx: -20_000, dy: -20_000), styleMask: [],
                              backing: .buffered, defer: false)
            // Plain style leaves no padding below the tail row, so every step up
            // leaves the bottom and only the policy decides whether follow pauses.
            table.style = .plain
            table.headerView = nil
            table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("text")))
            table.dataSource = rows
            table.delegate = rows
            scrollView = NSScrollView(frame: viewport)
            scrollView.contentView = clip
            scrollView.documentView = table
            marker = LogListFollowBridge.MarkerView(frame: viewport)
            let content = NSView(frame: viewport)
            content.addSubview(scrollView)
            content.addSubview(marker)
            window.contentView = content
            window.orderFrontRegardless()
        }

        var isVisible: Bool { window.isVisible }

        /// The top of the viewport in table coordinates.
        var top: CGFloat { clip.bounds.minY }

        /// Starts a fresh follow and waits for its last bottom correction.
        func followTail() async throws {
            settled = false
            let diagnostics = LogFollowDiagnostics(interval: UUID()) { [weak self] event in
                if case .bottomCorrected(1) = event { self?.settled = true }
            }
            coordinator.configure(marker: marker,
                                  configuration: .init(diagnostics: diagnostics, enabled: true, count: rows.count,
                                                       tailID: rows.count - 1,
                                                       tailLayout: .init(wrap: false, expanded: false, detailsCount: 0),
                                                       captureID: UUID()),
                                  fallback: { XCTFail("the bridge must find the table") },
                                  onUserScrolledAway: { [weak self] in self?.pauses += 1 })
            let deadline = ContinuousClock.now + .seconds(10)
            while !settled, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(settled, "the bridge did not finish following the tail")
        }

        /// Moves the viewport as a live scroll does, past the end of the table
        /// if asked (an elastic bounce), and posts the notification.
        func scroll(to top: CGFloat) {
            clip.allowsBounce = true
            clip.setBoundsOrigin(NSPoint(x: clip.bounds.minX, y: top))
            clip.allowsBounce = false
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scrollView)
        }

        /// Grows a row the way expanding an older entry does, which changes
        /// nothing the bridge follows.
        func grow(row: Int) {
            rows.tallRow = row
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
            }
            table.layoutSubtreeIfNeeded()
        }

        func close() {
            coordinator.stop()
            window.orderOut(nil)
        }
    }

    func testScrollUpPausesFollow() {
        XCTAssertFalse(FollowScrollPolicy(baseline: nil, progress: 100).didScrollUp)
        XCTAssertFalse(FollowScrollPolicy(baseline: 100, progress: 100).didScrollUp)
        XCTAssertFalse(FollowScrollPolicy(baseline: 100, progress: 108).didScrollUp,
                       "content growth moves progress forward and must not pause")
        XCTAssertTrue(FollowScrollPolicy(baseline: 100, progress: 40).didScrollUp)
        XCTAssertFalse(FollowScrollPolicy(baseline: 100, progress: 99.5).didScrollUp,
                       "sub-pixel jitter is not intent")

        XCTAssertTrue(pausesFollow([100, 99.5, 99, 98.5]), "a slow drag accumulates upward travel")
        XCTAssertFalse(pausesFollow([100, 99.5, 100, 99.5, 100]), "jitter in place never accumulates")
        XCTAssertFalse(pausesFollow([100, 108, 107.5]), "a small step back from a new high is jitter")
        XCTAssertTrue(pausesFollow([100, 108, 106.5]), "travel counts from the highest progress")
    }

    /// Folds live-scroll progress through the policy as the follow bridge
    /// does, and reports whether any notification would pause follow.
    private func pausesFollow(_ sequence: [CGFloat]) -> Bool {
        var baseline: CGFloat?
        for progress in sequence {
            let intent = FollowScrollPolicy(baseline: baseline, progress: progress)
            if intent.didScrollUp { return true }
            baseline = intent.nextBaseline
        }
        return false
    }

    /// Drives the real bridge with live-scroll notifications for one-point
    /// moves, which a comparison with only the previous notification ignores.
    func testBridgeAccumulatesSlowLiveScrollFromTheTail() async throws {
        let harness = BridgeHarness()
        defer { harness.close() }
        try XCTSkipUnless(harness.isVisible, "the bridge follows only in a visible window")

        try await harness.followTail()
        harness.scroll(to: harness.top - 1)
        XCTAssertEqual(harness.pauses, 0, "one point away from the tail is not yet intent")
        harness.scroll(to: harness.top - 1)
        XCTAssertEqual(harness.pauses, 1, "one-point steps accumulate past the pause distance")

        // A shorter list moves the tail up. The bridge's own scroll must lower
        // the baseline, or the next small move would pause against the old one.
        let pausesBeforeShrinking = harness.pauses
        harness.rows.count = 40
        harness.table.reloadData()
        try await harness.followTail()
        harness.scroll(to: harness.top - 1)
        XCTAssertEqual(harness.pauses, pausesBeforeShrinking, "the bridge's own scroll resets the baseline")
    }

    /// An elastic bounce carries the viewport past the end of the table. It
    /// must not lift the baseline: once an older row pushes the tail out of
    /// view, scrolling down would otherwise read as scrolling away.
    func testBounceAtTheTailDoesNotRaiseTheBaseline() async throws {
        let harness = BridgeHarness()
        defer { harness.close() }
        try XCTSkipUnless(harness.isVisible, "the bridge follows only in a visible window")

        try await harness.followTail()
        let tail = harness.top
        harness.scroll(to: tail + 30)
        XCTAssertEqual(harness.top, tail + 30, "the viewport bounces past the end of the table")
        harness.scroll(to: tail)
        harness.grow(row: 45)
        XCTAssertFalse(LogListFollowBridge.isAtBottom(harness.table, expectedCount: harness.rows.count),
                       "the grown row pushes the tail out of view")
        harness.scroll(to: tail + 1)
        XCTAssertEqual(harness.pauses, 0, "scrolling down after a bounce is not scrolling away")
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
