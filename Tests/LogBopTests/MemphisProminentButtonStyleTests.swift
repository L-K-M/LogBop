import AppKit
import SwiftUI
import XCTest
@testable import LogBop

/// The welcome window's Open Log Files button and the viewer's Jump to Latest
/// pill used `.borderedProminent`, which swaps its tint for the system's
/// inactive bezel when the window is not key. The forced ink label then sat
/// on a near-ink fill in the welcome hero.
@MainActor
final class MemphisProminentButtonStyleTests: XCTestCase {
    /// WCAG AA for normal-size text.
    private static let minimumContrast = 4.5
    /// Room for 8-bit rounding when matching a rendered fill.
    private static let fillTolerance = 0.03

    func testInkKeepsContrastOnTheFillInEveryWindowState() throws {
        let ink = try srgb(MemphisPalette.ink)
        let backdrops = [MemphisPalette.ink, MemphisPalette.logSurface(.light), MemphisPalette.logSurface(.dark)]
        for accent in [MemphisPalette.yellow, MemphisPalette.aqua] {
            for state in [ControlActiveState.key, .active, .inactive] {
                let opacity = MemphisProminentButtonStyle.fillOpacity(state: state, isEnabled: true)
                for backdrop in backdrops {
                    let fill = composite(try srgb(accent), opacity: opacity, over: try srgb(backdrop))
                    XCTAssertGreaterThanOrEqual(contrast(ink, fill), Self.minimumContrast,
                                                "\(accent) at \(opacity) over \(backdrop)")
                }
            }
        }
    }

    func testFillDimsInInactiveWindowsAndFurtherWhenDisabled() {
        let inactive = MemphisProminentButtonStyle.fillOpacity(state: .inactive, isEnabled: true)
        XCTAssertEqual(MemphisProminentButtonStyle.fillOpacity(state: .key, isEnabled: true), 1)
        XCTAssertEqual(MemphisProminentButtonStyle.fillOpacity(state: .active, isEnabled: true), 1)
        XCTAssertLessThan(inactive, 1)
        for state in [ControlActiveState.key, .active, .inactive] {
            XCTAssertLessThan(MemphisProminentButtonStyle.fillOpacity(state: state, isEnabled: false), inactive)
        }
    }

    func testOpenLogFilesStaysReadableWhenTheWindowIsNotKey() async throws {
        let hero = try srgb(MemphisPalette.ink)
        let yellow = try srgb(MemphisPalette.yellow)
        // The hero's text column: right of the 210 pt artwork, above the stripe at 176 pt.
        let textColumn = CGRect(x: 210, y: 0, width: MemphisWelcome.size.width - 210, height: 176)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for state in [nil, ControlActiveState.key] {
                let opacity = MemphisProminentButtonStyle.fillOpacity(state: state ?? .inactive, isEnabled: true)
                try await assertProminentButton(
                    in: MemphisWelcome(openFiles: {}, openLocation: { _ in }, openDroppedFiles: { _ in }),
                    size: MemphisWelcome.size, appearance: appearance, injecting: state,
                    filledWith: composite(yellow, opacity: opacity, over: hero), within: textColumn)
            }
        }
    }

    func testJumpToLatestKeepsAquaAndAnInkLabelInEveryWindowState() async throws {
        let size = CGSize(width: 900, height: 560)
        // The pill floats in the bottom-trailing corner of the entry list.
        let corner = CGRect(x: size.width / 2, y: size.height * 0.6, width: size.width / 2, height: size.height * 0.4)
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("missing.log")
        let aqua = try srgb(MemphisPalette.aqua)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let surface = try srgb(MemphisPalette.logSurface(appearance == .darkAqua ? .dark : .light))
            for state in [nil, ControlActiveState.key] {
                let viewState = LogViewState()
                viewState.setFollow(false, tailID: nil)
                let opacity = MemphisProminentButtonStyle.fillOpacity(state: state ?? .inactive, isEnabled: true)
                try await assertProminentButton(
                    in: FileLogView(session: FileLogSession(url: missing), viewState: viewState),
                    size: size, appearance: appearance, injecting: state,
                    filledWith: composite(aqua, opacity: opacity, over: surface), within: corner)
            }
        }
    }

    /// The Jump pill floats over log rows: a dimmed fill must not let them show through.
    func testDimmedFillHidesWhatIsBehindTheButton() async throws {
        let size = CGSize(width: 320, height: 120)
        let surface = try srgb(MemphisPalette.logSurface(.light))
        let opacity = MemphisProminentButtonStyle.fillOpacity(state: .inactive, isEnabled: true)
        let pill = ZStack {
            Color.red
            Button {} label: { Label("Jump to Latest", systemImage: "arrow.down.to.line") }
                .buttonStyle(MemphisProminentButtonStyle(accent: MemphisPalette.aqua,
                                                         backdrop: MemphisPalette.logSurface(.light)))
        }
        try await assertProminentButton(
            in: pill, size: size, appearance: .aqua, injecting: nil,
            filledWith: composite(try srgb(MemphisPalette.aqua), opacity: opacity, over: surface),
            within: CGRect(origin: .zero, size: size))
    }

    func testReturnStillOpensLogFiles() async throws {
        var opened = 0
        let host = NSHostingView(rootView: MemphisWelcome(openFiles: { opened += 1 }, openLocation: { _ in },
                                                          openDroppedFiles: { _ in }))
        let window = offscreenWindow(showing: host, size: MemphisWelcome.size, appearance: .aqua)
        defer { dismiss(window) }
        let returnKey = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36))

        // The shortcut exists once SwiftUI has built the view graph.
        let deadline = ContinuousClock.now + .seconds(5)
        var handled = false
        while !handled, ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            handled = window.performKeyEquivalent(with: returnKey)
            if !handled { try await Task.sleep(for: .milliseconds(50)) }
        }
        XCTAssertTrue(handled)
        XCTAssertEqual(opened, 1)
    }

    // MARK: - Rendering

    /// Renders `content` in a borderless window, which can never become key,
    /// so controls see the inactive state unless `state` injects another one.
    /// The button is the area in `region` (points, top-left origin) painted
    /// with `fill`. A button that fell back to a system bezel matches nothing.
    private func assertProminentButton(
        in content: some View, size: CGSize, appearance: NSAppearance.Name, injecting state: ControlActiveState?,
        filledWith fill: SIMD3<Double>, within region: CGRect, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        let host: NSView = if let state {
            NSHostingView(rootView: content.environment(\.controlActiveState, state))
        } else {
            NSHostingView(rootView: content)
        }
        let window = offscreenWindow(showing: host, size: size, appearance: appearance)
        defer { dismiss(window) }
        let context = "\(appearance.rawValue), \(state.map { "injected \($0)" } ?? "window not key")"

        // SwiftUI draws after layout, so poll until the button shows up.
        let deadline = ContinuousClock.now + .seconds(5)
        var colors: (fill: SIMD3<Double>, label: SIMD3<Double>)?
        while colors == nil, ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            colors = try buttonColors(filledWith: fill, within: region, of: host)
            if colors == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        guard let found = colors else {
            return XCTFail("\(context): nothing in \(region) is filled with \(fill)", file: file, line: line)
        }
        XCTAssertGreaterThanOrEqual(contrast(found.label, found.fill), Self.minimumContrast,
                                    "\(context): label \(found.label) on \(found.fill)", file: file, line: line)
    }

    private func offscreenWindow(showing view: NSView, size: CGSize, appearance: NSAppearance.Name) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -30000, y: -30000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        // Composites in gamma-encoded sRGB, like `composite(_:opacity:over:)`,
        // and leaves sRGB samples in the bitmaps that `cacheDisplay` fills.
        window.colorSpace = .sRGB
        window.contentView = view
        window.alphaValue = 0
        window.orderFrontRegardless()
        return window
    }

    private func dismiss(_ window: NSWindow) {
        window.close()
        // Tears down the hosted view graph, which cancels its tasks.
        window.contentView = nil
    }

    /// Returns the mean of the pixels in `region` that match `fill` and,
    /// inside their bounds, the title color: the one that contrasts most
    /// with the fill where only the title is drawn.
    private func buttonColors(
        filledWith fill: SIMD3<Double>, within region: CGRect, of host: NSView
    ) throws -> (fill: SIMD3<Double>, label: SIMD3<Double>)? {
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / host.bounds.width
        let pixels = region.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
            .intersection(CGRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        guard !pixels.isEmpty else { return nil }

        var matched: [SIMD3<Double>] = []
        var bounds = CGRect.null
        for y in Int(pixels.minY)..<Int(pixels.maxY) {
            for x in Int(pixels.minX)..<Int(pixels.maxX) {
                let color = try srgb(x: x, y: y, in: rep)
                let delta = color - fill
                guard max(abs(delta.x), abs(delta.y), abs(delta.z)) < Self.fillTolerance else { continue }
                matched.append(color)
                bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        // A button is a dense area at least 20 pt tall, not stray matching pixels.
        guard bounds.height >= 20 * scale, Double(matched.count) >= 0.4 * bounds.width * bounds.height else {
            return nil
        }
        let measured = matched.reduce(.zero, +) / Double(matched.count)

        // Clear of the rounded ends and the edges, so only fill and label
        // remain. The labels lead with a symbol, so the trailing half holds
        // only the title and an ink symbol cannot stand in for unreadable text.
        let interior = bounds.insetBy(dx: bounds.height / 2, dy: bounds.height / 4)
        let title = interior.divided(atDistance: interior.width / 2, from: .maxXEdge).slice
        var label = measured
        for y in Int(title.minY)..<Int(title.maxY) {
            for x in Int(title.minX)..<Int(title.maxX) {
                let color = try srgb(x: x, y: y, in: rep)
                if contrast(color, measured) > contrast(label, measured) { label = color }
            }
        }
        return (measured, label)
    }

    // MARK: - Color math

    /// The samples are in the window's sRGB, but `colorAt` reports them as
    /// calibrated (generic) RGB, so converting them would shift them.
    private func srgb(x: Int, y: Int, in rep: NSBitmapImageRep) throws -> SIMD3<Double> {
        let color = try XCTUnwrap(rep.colorAt(x: x, y: y))
        return SIMD3(Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent))
    }

    private func srgb(_ color: Color) throws -> SIMD3<Double> {
        let converted = try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB))
        return SIMD3(Double(converted.redComponent), Double(converted.greenComponent),
                     Double(converted.blueComponent))
    }

    /// Source-over in gamma-encoded sRGB, which is how the window composites.
    private func composite(_ top: SIMD3<Double>, opacity: Double, over bottom: SIMD3<Double>) -> SIMD3<Double> {
        top * opacity + bottom * (1 - opacity)
    }

    /// WCAG 2 contrast ratio.
    private func contrast(_ first: SIMD3<Double>, _ second: SIMD3<Double>) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private func luminance(_ color: SIMD3<Double>) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
    }
}
