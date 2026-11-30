import SwiftUI

/// The viewer footer. It keeps one height in every state: a footer that grows
/// or shrinks resizes the list above it, which resets follow pinning and makes
/// the tail hop. The file path lives in the window title, subtitle and proxy icon.
struct LogStatusBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let status: FileLogSession.Status
    /// Entries that pass the filter, or nil while the filter is still running.
    let visibleCount: Int?
    let totalCount: Int
    let omitsOlderEntries: Bool
    let fileSize: UInt64?
    let entriesPerSecond: Double
    /// The publication counter that makes the meter answer live input.
    let pulse: Int

    init(status: FileLogSession.Status, visibleCount: Int?, totalCount: Int, omitsOlderEntries: Bool,
         fileSize: UInt64?, entriesPerSecond: Double, pulse: Int = 0) {
        self.status = status
        self.visibleCount = visibleCount
        self.totalCount = totalCount
        self.omitsOlderEntries = omitsOlderEntries
        self.fileSize = fileSize
        self.entriesPerSecond = entriesPerSecond
        self.pulse = pulse
    }

    private static let height: CGFloat = 24
    /// A neutral Memphis gray for a file that doesn't exist yet. Ink text on it reaches 9.7:1.
    private static let waitingGray = Color(red: 200 / 255, green: 196 / 255, blue: 210 / 255)

    var body: some View {
        HStack(spacing: 10) {
            statusChip
            Text(visibleCount.map { "\($0.formatted()) of \(totalCount.formatted()) entries" } ?? "Filtering…")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if omitsOlderEntries {
                Text("Older entries omitted").foregroundStyle(.secondary)
            }
            if let fileSize {
                Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: fileSize), countStyle: .file))
                    .foregroundStyle(.secondary)
                    .help("File size")
            }
            if entriesPerSecond > 0.5 {
                BopMeter(rate: entriesPerSecond, pulse: pulse)
                Text(Self.rateText(entriesPerSecond))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("New entries per second")
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(MemphisPalette.panel(colorScheme))
    }

    @ViewBuilder private var statusChip: some View {
        switch status {
        case .opening, .reading:
            chip("Reading", systemImage: "hourglass", color: MemphisPalette.yellow)
        case .watching:
            chip("Watching file", systemImage: "dot.radiowaves.left.and.right", color: MemphisPalette.aqua)
        case .waitingForFile:
            chip("Waiting for file", systemImage: "clock", color: Self.waitingGray)
        case .failed(let message):
            chip("Read failed", systemImage: "exclamationmark.triangle", color: MemphisPalette.pink)
                .help(message)
        }
    }

    private func chip(_ title: LocalizedStringKey, systemImage: String, color: Color) -> some View {
        Label(title, systemImage: systemImage)
            .fontWeight(.semibold)
            .foregroundStyle(MemphisPalette.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color, in: RoundedRectangle(cornerRadius: 4))
    }

    /// The live rate: one decimal below ten entries/s, whole above.
    static func rateText(_ rate: Double) -> String {
        let rounded = rate.rounded()
        let value = rate < 10
            ? rate.formatted(.number.precision(.fractionLength(1)))
            : rounded.formatted()
        return "\(value) \(rounded == 1 ? "entry" : "entries")/s"
    }
}
