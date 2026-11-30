import LogViewerCore
import SwiftUI

/// Level colors for `LogLevelFilter`, `LogEntryList` rows and `LogEntryInspector`.
///
/// Set one with `.environment(\.logViewerTheme, theme)`. Views without one use ``standard``.
public struct LogViewerTheme: Sendable {
    private let levelStyle: @Sendable (LogLevel, ColorScheme) -> LogLevelStyle

    /// Creates a theme that picks each level's colors for the current color scheme.
    public init(levelStyle: @escaping @Sendable (LogLevel, ColorScheme) -> LogLevelStyle) {
        self.levelStyle = levelStyle
    }

    public func style(for level: LogLevel, in colorScheme: ColorScheme) -> LogLevelStyle {
        levelStyle(level, colorScheme)
    }

    /// System hues as tinted fills behind primary labels, so hosts get legible pills and badges
    /// without a palette of their own.
    public static let standard = LogViewerTheme { level, colorScheme in
        let hue = systemHue(for: level)
        return LogLevelStyle(badgeFill: hue.opacity(0.25), badgeText: .primary,
                             accentFill: hue.opacity(0.22), onAccent: .primary,
                             text: increasedContrastHue(for: level, in: colorScheme))
    }

    private static func systemHue(for level: LogLevel) -> Color {
        switch level {
        case .error: return .red
        case .warn: return .orange
        case .info: return .blue
        case .debug: return .purple
        case .trace: return .gray
        case .unknown: return .secondary
        }
    }

    /// The increased-contrast system colors from Apple's Human Interface Guidelines. As text on a
    /// white window the regular hues reach only 2.3 to 4.2:1, short of the 4.5:1 that the
    /// inspector label and inactive pills need.
    ///
    /// Light WARN and TRACE are a little darker than Apple's (201, 52, 0) and (108, 108, 112),
    /// which reach only 4.47 and 4.43:1 on the (236, 236, 236) window background of macOS 14
    /// and 15. These reach about 5:1 there.
    private static func increasedContrastHue(for level: LogLevel, in colorScheme: ColorScheme) -> Color {
        let isDark = colorScheme == .dark
        switch level {
        case .error: return isDark ? sRGB(255, 105, 97) : sRGB(215, 0, 21)
        case .warn: return isDark ? sRGB(255, 179, 64) : sRGB(189, 48, 0)
        case .info: return isDark ? sRGB(64, 156, 255) : sRGB(0, 64, 221)
        case .debug: return isDark ? sRGB(218, 143, 255) : sRGB(137, 68, 171)
        case .trace, .unknown: return isDark ? sRGB(174, 174, 178) : sRGB(100, 100, 104)
        }
    }

    private static func sRGB(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }
}
