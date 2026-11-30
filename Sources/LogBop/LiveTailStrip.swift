import SwiftUI

/// The unterminated last line, shown until its line ending arrives.
struct LiveTailStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(colorScheme == .dark
                      ? MemphisPalette.aqua
                      : Color(red: 0, green: 118 / 255, blue: 128 / 255))
                .frame(width: 6, height: 6)
                // Dip once each time the line changes, then rest at full
                // opacity. An endless pulse would present a finished line as
                // live and keep an idle window animating every frame.
                .phaseAnimator([1.0, 0.45], trigger: reduceMotion ? nil : text) { dot, opacity in
                    dot.opacity(opacity)
                } animation: { _ in
                    .easeInOut(duration: 0.45)
                }
                .accessibilityHidden(true)
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(MemphisPalette.panel(colorScheme))
        .help("This line has no line ending yet. It joins the list when one arrives.")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Live tail")
        .accessibilityValue(text)
    }
}
