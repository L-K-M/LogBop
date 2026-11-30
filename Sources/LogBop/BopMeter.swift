import SwiftUI

/// A tiny live "bop meter" for the status bar, animating with the entry rate.
/// Static bars when the user prefers reduced motion.
struct BopMeter: View {
    var rate: Double
    /// Bumped on each publication so the bars answer live input instead of
    /// running a free timer.
    var pulse: Int = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var energized = false
    @State private var settle: Task<Void, Never>?

    var body: some View {
        bars(level: Self.level(forRate: rate), energized: energized)
            .frame(height: 10)
            .accessibilityHidden(true)
            .onChange(of: pulse) { _, _ in
                guard !reduceMotion else { return }
                settle?.cancel()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { energized = true }
                settle = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { energized = false }
                }
            }
    }

    private func bars(level: Double, energized: Bool) -> some View {
        let colors = Self.colors(for: colorScheme)
        let factors: [Double] = [1.0, 0.8, 0.95, 0.7]
        return HStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                let height = max(2, 10 * level * factors[index] * (energized ? 1 : 0.3))
                RoundedRectangle(cornerRadius: 1)
                    .fill(colors[index])
                    .frame(width: 3, height: height)
            }
        }
    }

    /// Maps a rate to 0...1 so normal rates stay visible.
    ///
    /// A linear `rate / 200` hides everything below about 50 entries/s behind
    /// the bar floor. The logarithmic map keeps the meter alive from the
    /// first entry while still saturating at 200 entries/s.
    static func level(forRate rate: Double) -> Double {
        guard rate > 0 else { return 0 }
        return min(1, 0.25 + 0.75 * log1p(rate) / log1p(200))
    }

    private static func colors(for scheme: ColorScheme) -> [Color] {
        scheme == .dark
            ? [MemphisPalette.pink, MemphisPalette.aqua, MemphisPalette.yellow, MemphisPalette.violet]
            : [Color(red: 196 / 255, green: 20 / 255, blue: 110 / 255),
               Color(red: 140 / 255, green: 98 / 255, blue: 0),
               Color(red: 0, green: 118 / 255, blue: 128 / 255),
               Color(red: 106 / 255, green: 60 / 255, blue: 214 / 255)]
    }
}
