import AppKit
import LogViewerCore
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogRowRenderingTests: XCTestCase {
    @MainActor
    func testBlankDetailsAddNoStackTraceDisclosure() {
        _ = NSApplication.shared
        // The disclosure is the only trailing content, so it shows up in the
        // row's ideal width.
        func idealWidth(details: [String]) -> CGFloat {
            let entry = LogEntry(id: 0, message: "Completed 200 OK in 10ms", details: details)
            let row = LogRow(entry: entry, highlight: nil, wrap: false, expanded: false, toggle: {})
            return NSHostingView(rootView: row).fittingSize.width
        }

        let withoutDetails = idealWidth(details: [])
        XCTAssertEqual(idealWidth(details: ["", " ", "\u{1B}[0m"]), withoutDetails)
        XCTAssertGreaterThan(idealWidth(details: ["    at A.b(A.java:1)", ""]), withoutDetails)
    }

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

    /// An unprefixed exception line: its guessed level is its only severity cue.
    private static let plainException = LogEntry(id: 1, level: .error, message: "java.lang.IllegalStateException: boom",
                                                 details: ["\tat a.B.c(B.java:1)", "\tat a.B.c(B.java:1)"])

    @MainActor
    func testPlainRowDrawsItsLevelAsAFullBadge() async throws {
        let snapshot = try await Snapshot(LogRow(entry: Self.plainException, highlight: nil, wrap: false,
                                                 expanded: false, toggle: {}))

        // ERROR is the label the level column is sized for, so its badge
        // fills the column. A squeezed badge keeps only its 8 pt padding.
        let levelWidth = LogRow.Metrics().levelWidth
        let badge = try XCTUnwrap(snapshot.leadingShapeWidth(crossing: 2), "No level badge was drawn")
        XCTAssertGreaterThanOrEqual(badge, levelWidth - 2)
        XCTAssertLessThanOrEqual(badge, levelWidth + 1, "The measurement ran past the badge")
    }

    @MainActor
    func testTraceToggleShowsItsLineCountBesideTheChevron() async throws {
        let snapshot = try await Snapshot(LogRow(entry: Self.plainException, highlight: nil, wrap: false,
                                                 expanded: false, toggle: {}))

        // The toggle sits alone at the trailing edge. `.titleAndIcon` draws
        // the chevron first, so a second mark to its right is the count.
        XCTAssertGreaterThanOrEqual(snapshot.markCount(inTrailing: 120), 2,
                                    "The trace toggle drew its chevron without the line count")
    }

    @MainActor
    func testPlainRowMessagesShareOneLeftEdge() async throws {
        let entries = [LogEntry(id: 1, level: .warn, message: "Mounted /data"),
                       LogEntry(id: 2, message: "Mounted /data")]
        var trailingEdges: [CGFloat] = []
        for entry in entries {
            // Configure each row as LogEntryList does, from the whole list.
            let row = LogRow(entry: entry, highlight: nil, wrap: false, expanded: false, loggerWidth: 230,
                             columns: LogRowColumns(entries), metrics: LogRow.Metrics(), toggle: {})
            let snapshot = try await Snapshot(row)
            trailingEdges.append(try XCTUnwrap(snapshot.rightmostInk(), "Row \(entry.id) drew nothing"))
        }

        // Identical messages end at the same x only if they start there.
        XCTAssertEqual(trailingEdges[0], trailingEdges[1], accuracy: 1)
    }

    /// An sRGB rendering of a view on white, measured in points.
    private struct Snapshot {
        private let scale: CGFloat
        private let width: Int
        private let height: Int
        private let pixels: [UInt8]

        @MainActor
        init(_ content: some View, size: CGSize = CGSize(width: 700, height: 40)) async throws {
            _ = NSApplication.shared
            let host = NSHostingView(rootView: content.frame(width: size.width, height: size.height)
                .background(Color.white))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [],
                                  backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host

            // Measure once two renders agree, so an update still pending on
            // the run loop is never measured half-applied.
            var frame = try Self.render(host)
            let deadline = ContinuousClock.now + .seconds(2)
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
                let next = try Self.render(host)
                if next.pixels == frame.pixels { break }
                frame = next
            }
            // The window supplies the light appearance and the backing scale.
            withExtendedLifetime(window) {}
            width = frame.width
            height = frame.height
            pixels = frame.pixels
            scale = CGFloat(frame.width) / size.width
        }

        /// Renders `view` and converts it to 8-bit sRGB RGBA, since the cached
        /// rep uses the screen's color space and pixel format.
        @MainActor
        private static func render(_ view: NSView) throws -> (width: Int, height: Int, pixels: [UInt8]) {
            view.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            let image = try XCTUnwrap(rep.cgImage)
            let sRGB = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
                                                  bitsPerComponent: 8, bytesPerRow: image.width * 4, space: sRGB,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let data = try XCTUnwrap(context.data)
            let pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self),
                                                   count: image.width * image.height * 4))
            return (image.width, image.height, pixels)
        }

        /// Any pixel visibly darker or more saturated than the background.
        private func isInk(_ x: Int, _ y: Int) -> Bool {
            let index = (y * width + x) * 4
            return pixels[index..<index + 3].contains { $0 < 216 }
        }

        private func column(at point: CGFloat) -> Int {
            min(width - 1, max(0, Int((point * scale).rounded(.down))))
        }

        /// Width of the leftmost shape that crosses `x` points, measured on
        /// its middle scanline. Glyphs on a badge fill keep the run unbroken.
        func leadingShapeWidth(crossing x: CGFloat) -> CGFloat? {
            let crossing = column(at: x)
            let rows = (0..<height).filter { isInk(crossing, $0) }
            guard let top = rows.first, let bottom = rows.last else { return nil }
            let middle = (top + bottom) / 2
            guard let start = (0..<width).first(where: { isInk($0, middle) }) else { return nil }
            let end = (start..<width).first { !isInk($0, middle) } ?? width
            return CGFloat(end - start) / scale
        }

        /// Separate marks, such as glyphs, within the trailing `points`.
        func markCount(inTrailing points: CGFloat) -> Int {
            let columns = (column(at: CGFloat(width) / scale - points)..<width).filter { x in
                (0..<height).contains { isInk(x, $0) }
            }
            guard !columns.isEmpty else { return 0 }
            // Each gap between inked columns starts another mark.
            return 1 + zip(columns, columns.dropFirst()).filter { $1 - $0 > 1 }.count
        }

        /// The right edge of the rightmost mark, in points.
        func rightmostInk() -> CGFloat? {
            (0..<width).last { x in (0..<height).contains { isInk(x, $0) } }.map { CGFloat($0 + 1) / scale }
        }
    }
}
