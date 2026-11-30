import SwiftUI

/// A tiny live "bop meter" for the status bar, animating with the entry rate.
/// Static bars when the user prefers reduced motion.
struct BopMeter: View {
    var rate: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let level = min(1, rate / 200)
        Group {
            if reduceMotion {
                bars(level: level, phase: 0)
            } else {
                TimelineView(.animation(minimumInterval: 0.15)) { context in
                    bars(level: level, phase: context.date.timeIntervalSince1970)
                }
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private func bars(level: Double, phase: TimeInterval) -> some View {
        let colors = [MemphisPalette.pink, MemphisPalette.aqua, MemphisPalette.yellow, MemphisPalette.violet]
        return HStack(spacing: 2) {
            ForEach(0..<4) { index in
                let wave = reduceMotion ? 1 : (0.55 + 0.45 * sin(phase * 5 + Double(index) * 1.7))
                RoundedRectangle(cornerRadius: 1)
                    .fill(colors[index])
                    .frame(width: 3, height: max(2, 10 * level * wave))
            }
        }
    }
}
