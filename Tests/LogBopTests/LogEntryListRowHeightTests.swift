import AppKit
import LogViewerCore
import SwiftUI
import XCTest
@testable import LogViewerUI

/// Measures rows in the table that backs the hosted list, not row views
/// laid out on their own: the table decides the final row height.
@MainActor
final class LogEntryListRowHeightTests: XCTestCase {
    func testOneLineRowsFitTheirContent() async throws {
        let entries = [entry(0, "Bundle com.example.core started"), entry(1, "Request processed in 18ms")]
        let (heights, _) = try await rowGeometry(of: entries)
        let row = LogRow(entry: entries[1], highlight: nil, wrap: true, expanded: false, loggerWidth: 160,
                         columns: .metadata, metrics: LogRow.Metrics(), toggle: {})
        let content = NSHostingView(rootView: row.frame(width: 600)).fittingSize.height
        // The list adds a 1 pt inset above and below each row.
        XCTAssertEqual(heights[1], content + 2, accuracy: 1, "A one-line row must not be padded to a fixed floor")
    }

    func testWrappedRowsGrowByWholeLines() async throws {
        for scale: CGFloat in [0.7, 1, 2] {
            // The first entry carries the date separator; measure the rows below it.
            let entries = [entry(0, "Bundle com.example.core started"), entry(1, "one"),
                           entry(2, "one\ntwo"), entry(3, "one\ntwo\nthree")]
            let (heights, _) = try await rowGeometry(of: entries, textScale: scale)
            let text = Text(verbatim: "one").font(LogRow.Metrics(textScale: scale).font)
            let lineHeight = NSHostingView(rootView: text).fittingSize.height
            for row in 2...3 {
                XCTAssertEqual(heights[row] - heights[row - 1], lineHeight, accuracy: 1,
                               "Each line must add one line height at text scale \(scale): \(heights)")
            }
        }
    }

    /// The table assumes its minimum row height for rows it has not measured.
    /// With a token minimum, long logs follow and scroll on estimates far
    /// below the real rows, so the minimum has to track a one-line row.
    func testUnmeasuredRowsAreEstimatedAtOneLine() async throws {
        for scale: CGFloat in [0.7, 1, 2] {
            // Short enough to stay on one line at twice the text size.
            let entries = [entry(0, "Bundle com.example.core started"), entry(1, "Cache warmed")]
            let (heights, estimate) = try await rowGeometry(of: entries, textScale: scale)
            XCTAssertEqual(estimate, heights[1], accuracy: 1, "Row estimate at text scale \(scale)")
        }
    }

    private func entry(_ id: Int, _ message: String) -> LogEntry {
        LogEntry(id: id, timestamp: "30.11.2026 09:12:0\(id).000", level: .info, thread: "main",
                 logger: "com.example.app.PaymentService", message: message, isStructured: true)
    }

    /// Returns each row's measured height and the table's estimate for rows
    /// it has not measured.
    private func rowGeometry(of entries: [LogEntry], textScale: CGFloat = 1, file: StaticString = #filePath,
                             line: UInt = #line) async throws -> (heights: [CGFloat], estimate: CGFloat) {
        _ = NSApplication.shared
        let list = LogEntryList(entries: entries, captureID: UUID(), highlight: nil, follow: false, wrap: true,
                                selectedEntry: nil, textScale: textScale, selection: .constant(nil),
                                expanded: .constant([]), onCopy: { _ in }, onFilterLogger: { _ in },
                                onSearch: { _ in }) { EmptyView() }
        let host = NSHostingView(rootView: list)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }

        // Wait until every row is realized and two passes agree, so the
        // heights are the table's measured ones rather than its estimates.
        var previous: [CGFloat]?
        var settled: (heights: [CGFloat], estimate: CGFloat)?
        let deadline = ContinuousClock.now + .seconds(5)
        while settled == nil, ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            if let table = table(in: host), table.numberOfRows == entries.count,
               entries.indices.allSatisfy({ table.rowView(atRow: $0, makeIfNecessary: false) != nil }) {
                let heights = entries.indices.map { table.rect(ofRow: $0).height }
                if heights == previous { settled = (heights, table.rowHeight) }
                previous = heights
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try XCTUnwrap(settled, "The list's rows did not settle", file: file, line: line)
    }

    private func table(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        return view.subviews.lazy.compactMap { self.table(in: $0) }.first
    }
}
