import AppKit
import SwiftUI
import XCTest
@testable import LogBop

final class LogStatusBarTests: XCTestCase {
    func testRateShowsOneDecimalBelowTenAndPluralizes() {
        XCTAssertEqual(LogStatusBar.rateText(0.6), "0.6 entry/s")
        XCTAssertEqual(LogStatusBar.rateText(1.4), "1.4 entry/s")
        XCTAssertEqual(LogStatusBar.rateText(1.6), "1.6 entries/s")
        XCTAssertEqual(LogStatusBar.rateText(12), "12 entries/s")
    }

    /// A footer that changes height resizes the list above it, which resets
    /// follow pinning and makes the tail hop.
    @MainActor
    func testHeightIsTheSameInEveryState() {
        _ = NSApplication.shared
        let statuses: [FileLogSession.Status] = [.opening, .reading, .watching, .waitingForFile,
                                                 .failed("The file couldn’t be opened.")]
        var heights: [String: CGFloat] = [:]
        for status in statuses {
            for rate in [0, 40.0] {
                let bar = LogStatusBar(status: status, visibleCount: rate > 0 ? 1_234 : nil, totalCount: 40_000,
                                       omitsOlderEntries: rate > 0, fileSize: 48_000, entriesPerSecond: rate)
                heights["\(status), \(rate) entries/s"] = NSHostingView(rootView: bar).fittingSize.height
            }
        }

        XCTAssertEqual(Set(heights.values), [24], "Heights by state: \(heights)")
    }
}
