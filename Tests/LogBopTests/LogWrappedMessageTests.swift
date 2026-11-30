import AppKit
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogWrappedMessageTests: XCTestCase {
    @MainActor
    func testWrappingOffersExpansionForRenderedOverflow() async throws {
        _ = NSApplication.shared
        let longText = Text(verbatim: String(repeating: "Wide 🧪 全 ", count: 40))
        let font: Font = .system(size: 18, weight: .bold, design: .monospaced)
        let width: CGFloat = 180
        let limited = NSHostingView(rootView: longText.font(font).lineLimit(4).frame(width: width))
        let wrapped = NSHostingView(rootView: LogWrappedMessage(text: longText, wrap: true, onExpansionChange: { _ in })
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
        XCTAssertGreaterThan(wrapped.fittingSize.height, limitedHeight)
    }
}
