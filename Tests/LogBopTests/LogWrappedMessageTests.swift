import AppKit
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogWrappedMessageTests: XCTestCase {
    @MainActor
    func testWrappingOffersExpansionForRenderedOverflow() async throws {
        try await assertRenderedOverflow(String(repeating: "Wide 🧪 全 ", count: 40))
    }

    @MainActor
    func testExplicitBlankLineCountsTowardTheFourLineLimit() async throws {
        // These five logical lines fit horizontally. The empty third line
        // is what makes the final line require the expansion affordance.
        try await assertRenderedOverflow("a\nbb\n\nccc\ndddd")
    }

    @MainActor
    func testExpansionStillOfferedWhenTheMessageExceedsTheMeasuringClip() async throws {
        // The overflow probe clips its hidden measuring copy, so a message
        // taller than that clip must still be detected as truncated.
        try await assertRenderedOverflow(String(repeating: "Wide 🧪 全 ", count: 20))
    }

    @MainActor
    private func assertRenderedOverflow(_ message: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        _ = NSApplication.shared
        let text = Text(verbatim: message)
        let font: Font = .system(size: 18, weight: .bold, design: .monospaced)
        let width: CGFloat = 180
        let limited = NSHostingView(rootView: text.font(font).lineLimit(4).frame(width: width))
        let wrapped = NSHostingView(rootView: LogWrappedMessage(text: text, wrap: true, onExpansionChange: { _ in })
            .font(font).frame(width: width))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 300), styleMask: [],
                              backing: .buffered, defer: false)
        window.contentView = wrapped
        let limitedHeight = limited.fittingSize.height
        let deadline = ContinuousClock.now + .seconds(2)
        while wrapped.fittingSize.height <= limitedHeight, ContinuousClock.now < deadline {
            wrapped.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        // The expansion affordance adds a line below the clamped message.
        XCTAssertGreaterThan(wrapped.fittingSize.height, limitedHeight, file: file, line: line)
    }
}
