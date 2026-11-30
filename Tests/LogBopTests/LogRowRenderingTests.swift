import AppKit
import XCTest
@testable import LogViewerUI

final class LogRowRenderingTests: XCTestCase {
    @MainActor
    func testQuietRowsRestoreOriginalTableGridStyle() {
        let original = NSTableView()
        let replacement = NSTableView()
        original.gridStyleMask = [.solidHorizontalGridLineMask]
        replacement.gridStyleMask = [.solidVerticalGridLineMask]
        let style = LogListRowSeparators.GridStyle()

        style.hide(on: original)
        style.hide(on: original)
        XCTAssertEqual(original.gridStyleMask, [])

        style.hide(on: replacement)
        XCTAssertEqual(original.gridStyleMask, [.solidHorizontalGridLineMask])
        XCTAssertEqual(replacement.gridStyleMask, [])

        style.restore()
        XCTAssertEqual(replacement.gridStyleMask, [.solidVerticalGridLineMask])
    }

    func testTailLayoutChangesWhenWrappedMessageExpandsOrScales() {
        let collapsed = LogListFollowBridge.TailLayout(wrap: true, expanded: false, detailsCount: 0)
        var expanded = collapsed
        expanded.messageExpanded = true
        XCTAssertNotEqual(collapsed, expanded)
        var larger = collapsed
        larger.textScale = 1.5
        XCTAssertNotEqual(collapsed, larger)
    }
}
