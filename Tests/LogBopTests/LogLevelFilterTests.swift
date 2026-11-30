import AppKit
import LogViewerCore
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogLevelFilterTests: XCTestCase {
    func testCompactCountAbbreviatesThousandsWithoutRoundingUp() {
        XCTAssertEqual(LogLevelFilter.compactCount(0), "0")
        XCTAssertEqual(LogLevelFilter.compactCount(999), "999")
        XCTAssertEqual(LogLevelFilter.compactCount(1_000), "1.0k")
        XCTAssertEqual(LogLevelFilter.compactCount(1_234), "1.2k")
        XCTAssertEqual(LogLevelFilter.compactCount(9_999), "9.9k")
        XCTAssertEqual(LogLevelFilter.compactCount(10_000), "10k")
        XCTAssertEqual(LogLevelFilter.compactCount(44_000), "44k")
        XCTAssertEqual(LogLevelFilter.compactCount(999_999), "999k")
        XCTAssertEqual(LogLevelFilter.compactCount(1_234_567), "1.2M")
        XCTAssertEqual(LogLevelFilter.compactCount(12_345_678), "12M")
    }

    /// The logger field sits right after the pills, so their width must not
    /// change as the first entries arrive or as counts gain digits.
    @MainActor
    func testWidthDoesNotChangeAsCountsArrive() {
        _ = NSApplication.shared
        func width(_ counts: [LogLevel: Int]) -> CGFloat {
            let filter = LogLevelFilter(levels: .constant(Set(LogLevel.allCases)), counts: counts, showsUnknown: true)
            return NSHostingView(rootView: filter).fittingSize.width
        }
        let empty = width([:])

        XCTAssertEqual(width([.error: 1_234, .info: 40_000]), empty)
        XCTAssertEqual(width([.error: 7, .warn: 99, .info: 999, .debug: 9_999, .trace: 12_345, .unknown: 1]), empty)
    }
}
