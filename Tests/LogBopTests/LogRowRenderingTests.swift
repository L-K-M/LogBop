import AppKit
import SwiftUI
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

    @MainActor
    func testLoggerCapacityMatchesTheRenderedColumnFont() {
        func renderedWidth(_ count: Int, _ metrics: LogRow.Metrics) -> CGFloat {
            NSHostingView(rootView: Text(String(repeating: "W", count: count)).font(metrics.font).fixedSize())
                .fittingSize.width
        }

        for scale in [0.7, 1, 1.15 * 1.15, 2] as [CGFloat] {
            let metrics = LogRow.Metrics(textScale: scale)
            // 70 and 230 are the column's limits; 131 and 204 are its widths
            // in a 655 pt and a 1020 pt window. They are whole points because
            // `fittingSize` rounds the text's width up to one.
            for width in [70, 131, 204, 230] as [CGFloat] {
                let capacity = metrics.characterCapacity(for: width)
                XCTAssertGreaterThan(capacity, 0)
                XCTAssertLessThanOrEqual(renderedWidth(capacity, metrics), width, "scale \(scale), width \(width)")
                XCTAssertGreaterThan(renderedWidth(capacity + 1, metrics), width, "scale \(scale), width \(width)")
            }
        }
        XCTAssertLessThan(LogRow.Metrics(textScale: 2).characterCapacity(for: 204),
                          LogRow.Metrics().characterCapacity(for: 204))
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

    func testFollowConfigurationChangesWhenTheSameWrappedTailRowGrows() {
        let capture = UUID()
        func configuration(message: String) -> LogListFollowBridge.Configuration {
            LogListFollowBridge.Configuration(diagnostics: nil, enabled: true, count: 1, tailID: 0,
                                              tailLayout: .init(wrap: true, expanded: false, detailsCount: 0,
                                                                message: message),
                                              captureID: capture)
        }

        let grown = configuration(message: "tail message has grown")
        XCTAssertNotEqual(configuration(message: "tail message"), grown)
        XCTAssertTrue(grown.needsFollow)
    }
}
