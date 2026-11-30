import AppKit
import SwiftUI
import XCTest
@testable import LogBop

/// Hosts the real viewer and selects rows through the table backing its List,
/// so SwiftUI writes the selection binding the way it does for a click.
@MainActor
final class FileLogViewSelectionTests: XCTestCase {
    private static let entryCount = 400
    /// Long enough for the follow bridge's yield and two 16 ms corrections
    /// to have run, with room for a loaded machine.
    private static let settleTime = Duration.milliseconds(300)

    func testSelectingAnOlderRowWhileFollowingPausesAndKeepsItVisible() async throws {
        try await withViewer { viewer in
            let row = viewer.table.rows(in: viewer.table.visibleRect).location + 1
            guard try await viewer.select(row) else { return }
            XCTAssertFalse(viewer.state.follow)
            XCTAssertTrue(viewer.isFullyVisible(row), "the shortened list must not pin the tail again")

            try viewer.append(lines: 20)
            guard try await Self.waitFor("the list shows the arrivals", {
                viewer.table.numberOfRows == Self.entryCount + 20
            }) else { return }
            try await Task.sleep(for: Self.settleTime)
            XCTAssertTrue(viewer.isFullyVisible(row), "arrivals must not move the selected row")
            XCTAssertEqual(viewer.state.missedCount(tailID: viewer.session.entries.last?.id), 20)

            viewer.state.jumpToLatest()
            try await Self.waitFor("the newest row is visible again") {
                viewer.isFullyVisible(viewer.table.numberOfRows - 1)
            }
        }
    }

    func testSelectingTheNewestRowKeepsFollowing() async throws {
        try await withViewer { viewer in
            let row = Self.entryCount - 1
            guard try await viewer.select(row) else { return }
            XCTAssertTrue(viewer.state.follow)
            try await Self.waitFor("the newest row is visible") { viewer.isFullyVisible(row) }
        }
    }

    func testSelectingARowNearTheBottomWhileFollowingKeepsItVisible() async throws {
        try await withViewer { viewer in
            let row = viewer.lastFullyVisibleRow - 2
            guard try await viewer.select(row) else { return }
            XCTAssertFalse(viewer.state.follow)
            try await Self.waitFor("row \(row) is visible") { viewer.isFullyVisible(row) }
        }
    }

    func testOpeningTheInspectorWhilePausedRevealsARowNearTheBottom() async throws {
        try await withViewer { viewer in
            viewer.state.setFollow(false, tailID: viewer.session.entries.last?.id)
            let row = viewer.lastFullyVisibleRow - 2
            guard try await viewer.select(row) else { return }
            try await Self.waitFor("row \(row) is visible") { viewer.isFullyVisible(row) }
        }
    }

    @MainActor
    private struct Viewer {
        let url: URL
        let session: FileLogSession
        let state: LogViewState
        let table: NSTableView

        var lastFullyVisibleRow: Int {
            let visible = table.rows(in: table.visibleRect)
            return (visible.location..<visible.location + visible.length).last(where: isFullyVisible) ?? -1
        }

        /// Allows half a point of overshoot: content-sized rows can end a
        /// fraction of a point past the rounded viewport.
        func isFullyVisible(_ row: Int) -> Bool {
            let frame = table.rect(ofRow: row)
            let visible = table.visibleRect
            return !frame.isEmpty && frame.minY >= visible.minY - 0.5 && frame.maxY <= visible.maxY + 0.5
        }

        /// Returns once the inspector has opened, shortened the list, and
        /// the follow bridge has had time to react.
        func select(_ row: Int, file: StaticString = #filePath, line: UInt = #line) async throws -> Bool {
            let height = table.visibleRect.height
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            guard try await FileLogViewSelectionTests.waitFor("the inspector shortens the list", file: file, line: line, {
                table.visibleRect.height < height
            }) else { return false }
            try await Task.sleep(for: FileLogViewSelectionTests.settleTime)
            return true
        }

        func append(lines: Int) throws {
            let file = try FileHandle(forWritingTo: url)
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: Data((0..<lines).map { "INFO: arrival \($0)\n" }.joined().utf8))
        }
    }

    private func withViewer(_ run: (Viewer) async throws -> Void) async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("selection.log")
        try Data((0..<Self.entryCount).map { "INFO: line \($0)\n" }.joined().utf8).write(to: url)

        let session = FileLogSession(url: url, pollInterval: .milliseconds(20))
        let state = LogViewState()
        let host = NSHostingView(rootView: FileLogView(session: session, viewState: state))
        // Borderless and off screen: the follow bridge needs an ordered-in
        // window, but the test should not flash one on the desktop.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 900, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        var table: NSTableView?
        guard try await Self.waitFor("the viewer shows its newest row", {
            table = Self.table(in: host, rowCount: Self.entryCount)
            return table.map { $0.rows(in: $0.visibleRect).contains(Self.entryCount - 1) } ?? false
        }), let table else { return }
        XCTAssertTrue(state.follow)
        try await run(Viewer(url: url, session: session, state: state, table: table))
    }

    private static func table(in view: NSView, rowCount: Int) -> NSTableView? {
        if let table = view as? NSTableView, table.numberOfRows == rowCount { return table }
        for child in view.subviews {
            if let table = table(in: child, rowCount: rowCount) { return table }
        }
        return nil
    }

    /// Polls `condition` and records a failure at the call site after five seconds.
    @discardableResult
    private static func waitFor(_ description: String, file: StaticString = #filePath, line: UInt = #line,
                                _ condition: () -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting until \(description)", file: file, line: line)
                return false
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return true
    }
}
