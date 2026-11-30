import LogViewerCore
import LogViewerUI
import SwiftUI

extension LogViewerTheme {
    /// Level colors from the Memphis palette, measured on `MemphisPalette.panel` and `logSurface`.
    ///
    /// Ink reads at 5.3:1 or better on every accent, and level text at 4.6:1 or better on both
    /// backgrounds (`LogViewerThemeTests` checks each pair). ERROR and WARN badges are solid so
    /// they stand out in a long list; the quieter levels keep a light tint behind primary text.
    static let memphis = LogViewerTheme { level, colorScheme in
        let accent = memphisAccent(for: level)
        let badgeFill: Color
        let badgeText: Color
        switch level {
        case .error, .warn:
            badgeFill = accent
            badgeText = MemphisPalette.ink
        case .info, .debug, .trace, .unknown:
            badgeFill = accent.opacity(0.25)
            badgeText = .primary
        }
        return LogLevelStyle(badgeFill: badgeFill, badgeText: badgeText, accentFill: accent,
                             onAccent: MemphisPalette.ink, text: memphisText(for: level, in: colorScheme))
    }

    private static func memphisAccent(for level: LogLevel) -> Color {
        switch level {
        case .error: return MemphisPalette.pink
        case .warn: return MemphisPalette.yellow
        case .info: return MemphisPalette.aqua
        case .debug: return sRGB(184, 153, 255)
        case .trace, .unknown: return sRGB(200, 196, 210)
        }
    }

    /// Accent hues darkened to read on the light panel, and kept close to the accents on the dark one.
    private static func memphisText(for level: LogLevel, in colorScheme: ColorScheme) -> Color {
        let isDark = colorScheme == .dark
        switch level {
        case .error: return isDark ? sRGB(255, 110, 180) : sRGB(196, 20, 110)
        case .warn: return isDark ? MemphisPalette.yellow : sRGB(140, 98, 0)
        case .info: return isDark ? MemphisPalette.aqua : sRGB(0, 118, 128)
        case .debug: return isDark ? sRGB(176, 150, 255) : sRGB(106, 60, 214)
        case .trace, .unknown: return isDark ? sRGB(170, 166, 182) : sRGB(96, 92, 108)
        }
    }

    private static func sRGB(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }
}
