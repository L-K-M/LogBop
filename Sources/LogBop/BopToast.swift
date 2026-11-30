import SwiftUI

/// A small, auto-dismissing feedback capsule.
///
/// It carries no buttons (an auto-dismissing control is hard to reach),
/// keeps ink on the yellow accent, and is posted as a VoiceOver
/// announcement by the caller.
struct BopToast: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(MemphisPalette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(MemphisPalette.yellow, in: Capsule())
            .overlay(Capsule().strokeBorder(MemphisPalette.ink.opacity(0.25)))
            .shadow(color: MemphisPalette.ink.opacity(0.2), radius: 4, y: 2)
            .accessibilityLabel(text)
    }
}
