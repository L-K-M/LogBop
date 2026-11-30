import AppKit
import LogViewerCore
import LogViewerUI
import SwiftUI
import XCTest
@testable import LogBop

/// Checks level colors against WCAG 2 contrast ratios, resolved the way AppKit draws them.
final class LogViewerThemeTests: XCTestCase {
    /// WCAG 1.4.3 minimum for the 10 to 11 pt labels on pills, badges and the inspector.
    private let minimumTextContrast = 4.5
    /// WCAG 1.4.11 minimum for a shape that has to stand out from its surroundings.
    private let minimumShapeContrast = 3.0
    private let schemes: [ColorScheme] = [.light, .dark]

    /// Each theme is measured on the backgrounds it is drawn on: the system window and list
    /// backgrounds for library hosts, and the Memphis panels and log surface in LogBop.
    private let themes = [
        ThemeUnderTest(name: "standard", theme: .standard,
                       panel: { _ in Color(nsColor: .windowBackgroundColor) },
                       surface: { _ in Color(nsColor: .controlBackgroundColor) }),
        ThemeUnderTest(name: "memphis", theme: .memphis,
                       panel: MemphisPalette.panel, surface: MemphisPalette.logSurface),
    ]

    func testActivePillLabelsMeetTextContrast() throws {
        try forEachStyle { themeUnderTest, level, scheme, style in
            let panel = try resolve(themeUnderTest.panel(scheme), in: scheme)
            let fill = try resolve(style.accentFill, in: scheme).composited(over: panel)
            let label = try resolve(style.onAccent, in: scheme).composited(over: fill)
            assertContrast(label, on: fill, atLeast: minimumTextContrast,
                           "\(themeUnderTest.name) \(level) active pill, \(scheme)")
        }
    }

    func testBadgeLabelsMeetTextContrast() throws {
        try forEachStyle { themeUnderTest, level, scheme, style in
            let surface = try resolve(themeUnderTest.surface(scheme), in: scheme)
            let fill = try resolve(style.badgeFill, in: scheme).composited(over: surface)
            let label = try resolve(style.badgeText, in: scheme).composited(over: fill)
            assertContrast(label, on: fill, atLeast: minimumTextContrast,
                           "\(themeUnderTest.name) \(level) badge, \(scheme)")
        }
    }

    func testLevelTextMeetsTextContrastOnPanelAndListSurface() throws {
        try forEachStyle { themeUnderTest, level, scheme, style in
            for (backgroundName, background) in [("panel", themeUnderTest.panel(scheme)),
                                                 ("surface", themeUnderTest.surface(scheme))] {
                let resolvedBackground = try resolve(background, in: scheme)
                let text = try resolve(style.text, in: scheme).composited(over: resolvedBackground)
                assertContrast(text, on: resolvedBackground, atLeast: minimumTextContrast,
                               "\(themeUnderTest.name) \(level) text on \(backgroundName), \(scheme)")
            }
        }
    }

    /// The checks above resolve the system backgrounds of the machine running the tests. macOS 14
    /// and 15 draw the light window background at (236, 236, 236), darker than later releases, so
    /// pin it: the standard theme has to stay legible on the oldest macOS the package supports.
    func testStandardLevelTextMeetsTextContrastOnOldestLightWindowBackground() throws {
        let windowBackground = SRGBColor(red: 236 / 255, green: 236 / 255, blue: 236 / 255, alpha: 1)
        for level in LogLevel.allCases {
            let style = LogViewerTheme.standard.style(for: level, in: .light)
            let text = try resolve(style.text, in: .light).composited(over: windowBackground)
            assertContrast(text, on: windowBackground, atLeast: minimumTextContrast,
                           "standard \(level) text on the macOS 14 light window background")
        }
    }

    /// The badge is what marks an ERROR row in a long list, so its fill has to read as a shape.
    func testMemphisErrorBadgeStandsOutFromListSurface() throws {
        for scheme in schemes {
            let style = LogViewerTheme.memphis.style(for: .error, in: scheme)
            let surface = try resolve(MemphisPalette.logSurface(scheme), in: scheme)
            let fill = try resolve(style.badgeFill, in: scheme).composited(over: surface)
            assertContrast(fill, on: surface, atLeast: minimumShapeContrast, "memphis error badge fill, \(scheme)")
        }
    }

    /// The root cause is the most important line in the inspector: primary text on a light
    /// error fill, with a leading rule that has to read as a shape in both appearances.
    func testInspectorRootCauseCalloutMeetsContrast() throws {
        try forEachStyle { themeUnderTest, level, scheme, style in
            guard level == .error else { return }
            let panel = try resolve(themeUnderTest.panel(scheme), in: scheme)
            let fill = try resolve(style.accentFill.opacity(0.14), in: scheme).composited(over: panel)
            let rule = try resolve(style.text, in: scheme).composited(over: fill)
            assertContrast(rule, on: fill, atLeast: minimumShapeContrast,
                           "\(themeUnderTest.name) root cause rule, \(scheme)")
            let text = try resolve(Color.primary, in: scheme).composited(over: fill)
            assertContrast(text, on: fill, atLeast: minimumTextContrast,
                           "\(themeUnderTest.name) root cause text, \(scheme)")
        }
    }

    /// The inspector logger uses the theme's information text color, which stays legible on
    /// the light panel where `.teal` measured about 2.2:1.
    func testInspectorLoggerMeetsContrast() throws {
        try forEachStyle { themeUnderTest, level, scheme, style in
            guard level == .info else { return }
            let panel = try resolve(themeUnderTest.panel(scheme), in: scheme)
            let text = try resolve(style.text, in: scheme).composited(over: panel)
            assertContrast(text, on: panel, atLeast: minimumTextContrast,
                           "\(themeUnderTest.name) inspector logger, \(scheme)")
        }
    }

    func testViewsWithoutThemeUseStandardTheme() {
        let theme = EnvironmentValues().logViewerTheme
        for scheme in schemes {
            for level in LogLevel.allCases {
                XCTAssertEqual(theme.style(for: level, in: scheme), LogViewerTheme.standard.style(for: level, in: scheme),
                               "\(level), \(scheme)")
            }
        }
    }

    private func forEachStyle(
        _ check: (ThemeUnderTest, LogLevel, ColorScheme, LogLevelStyle) throws -> Void
    ) throws {
        for themeUnderTest in themes {
            for scheme in schemes {
                for level in LogLevel.allCases {
                    try check(themeUnderTest, level, scheme, themeUnderTest.theme.style(for: level, in: scheme))
                }
            }
        }
    }

    /// Resolves dynamic colors such as `.primary` for the scheme's appearance, the way AppKit draws them.
    private func resolve(_ color: Color, in scheme: ColorScheme) throws -> SRGBColor {
        let appearance = try XCTUnwrap(NSAppearance(named: scheme == .dark ? .darkAqua : .aqua))
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB)
        }
        let color = try XCTUnwrap(resolved, "\(color) has no sRGB representation")
        return SRGBColor(red: Double(color.redComponent), green: Double(color.greenComponent),
                         blue: Double(color.blueComponent), alpha: Double(color.alphaComponent))
    }

    private func assertContrast(_ foreground: SRGBColor, on background: SRGBColor, atLeast minimum: Double,
                                _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        let ratio = foreground.contrastRatio(with: background)
        XCTAssertGreaterThanOrEqual(ratio, minimum, "\(context): \(String(format: "%.2f", ratio)):1",
                                    file: file, line: line)
    }

    private struct ThemeUnderTest {
        let name: String
        let theme: LogViewerTheme
        let panel: (ColorScheme) -> Color
        let surface: (ColorScheme) -> Color
    }

    /// Gamma-encoded sRGB components from 0 to 1, as drawn in an sRGB window.
    private struct SRGBColor {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double

        /// Source-over blending, which is how a translucent fill or label lands on its background.
        func composited(over background: SRGBColor) -> SRGBColor {
            func blend(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
            return SRGBColor(red: blend(red, background.red), green: blend(green, background.green),
                             blue: blend(blue, background.blue), alpha: 1)
        }

        func contrastRatio(with other: SRGBColor) -> Double {
            let lighter = max(relativeLuminance, other.relativeLuminance)
            let darker = min(relativeLuminance, other.relativeLuminance)
            return (lighter + 0.05) / (darker + 0.05)
        }

        /// WCAG 2 relative luminance.
        private var relativeLuminance: Double {
            func linear(_ channel: Double) -> Double {
                channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
    }
}
