import SwiftUI

/// An ink label on an accent capsule, for the one prominent action on a surface.
///
/// `.borderedProminent` swaps its tint for the system's inactive bezel when
/// the window is not key, which left the welcome hero's ink label on a
/// near-ink fill (1.03:1), and it leaves the label color to the system,
/// which can draw white on aqua. This style keeps the accent in every window
/// state and always draws ink, which keeps at least 6.7:1 on every enabled
/// fill over the ink hero or either log surface, and 5.9:1 while pressed.
struct MemphisProminentButtonStyle: ButtonStyle {
    /// Muted enough to read as a background window, opaque enough that ink
    /// keeps 6.7:1 on aqua over the dark log surface and 8:1 on yellow over
    /// the ink hero.
    private static let inactiveFillOpacity = 0.78
    /// Disabled controls are exempt from contrast minimums.
    private static let disabledFillOpacity = 0.4

    let accent: Color
    /// The color the button sits on. Dimmed fills mix the accent into it, so
    /// nothing behind the button shows through, such as log rows under the
    /// Jump pill.
    let backdrop: Color
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.isEnabled) private var isEnabled

    /// The accent's opacity over the backdrop. Key and active windows show the
    /// full accent; other states dim it rather than fall back to the system's
    /// inactive bezel.
    static func fillOpacity(state: ControlActiveState, isEnabled: Bool) -> Double {
        guard isEnabled else { return disabledFillOpacity }
        return state == .key || state == .active ? 1 : inactiveFillOpacity
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(MemphisPalette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background {
                shape.fill(backdrop)
                shape.fill(accent.opacity(Self.fillOpacity(state: controlActiveState, isEnabled: isEnabled)))
                if configuration.isPressed {
                    shape.fill(MemphisPalette.ink.opacity(0.08))
                }
                // A 1 pt filled ring: `strokeBorder` left stray vertical marks
                // beside a capsule's ends in offscreen renders.
                shape.subtracting(shape.inset(by: 1)).fill(MemphisPalette.ink.opacity(0.25))
            }
            // Clicks land anywhere on the capsule, and the keyboard focus ring follows it.
            .contentShape([.interaction, .focusEffect], shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
