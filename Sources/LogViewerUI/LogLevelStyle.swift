import SwiftUI

/// The colors for one log level in one color scheme.
///
/// Each foreground is read on the background named with it: `badgeText` on
/// `badgeFill`, `onAccent` on `accentFill`, and `text` directly on the host's
/// panels and list surface.
public struct LogLevelStyle: Equatable, Sendable {
    /// The background of a row's level badge, drawn over the list surface. It may be translucent.
    public let badgeFill: Color
    /// The label of a row's level badge.
    public let badgeText: Color
    /// The fill of an active level filter pill, drawn over the panel. It may be translucent.
    public let accentFill: Color
    /// The label of an active level filter pill.
    public let onAccent: Color
    /// Level text and outlines drawn straight on a panel or the list surface: the inspector's
    /// level label and inactive level filter pills.
    public let text: Color

    public init(badgeFill: Color, badgeText: Color, accentFill: Color, onAccent: Color, text: Color) {
        self.badgeFill = badgeFill
        self.badgeText = badgeText
        self.accentFill = accentFill
        self.onAccent = onAccent
        self.text = text
    }
}
