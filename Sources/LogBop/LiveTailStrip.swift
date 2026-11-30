import SwiftUI

/// The unterminated tail, shown while the writer is still appending to it.
struct LiveTailStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    let text: String
    @State private var pulsing = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(MemphisPalette.aqua)
                .frame(width: 6, height: 6)
                .opacity(pulsing || reduceMotion ? 1 : 0.3)
                .onAppear {
                    if !reduceMotion {
                        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                            pulsing = true
                        }
                    }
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Live tail")
        .accessibilityValue(text)
    }
}
