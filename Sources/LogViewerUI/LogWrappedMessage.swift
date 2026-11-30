import SwiftUI

/// Compares the full and four-line versions of the same text at the same
/// width, so glyph widths, explicit newlines and styling agree with rendering.
struct LogWrappedMessage: View {
    let text: Text
    let wrap: Bool
    let onExpansionChange: (Bool) -> Void

    /// The hidden measuring copy only has to distinguish "fits in the four
    /// displayed lines" from "does not". Clipping it at five lines gives the
    /// same verdict as an unlimited copy without laying out the whole message:
    /// a shorter message clips to its full height, and a longer one is taller
    /// than the four-line copy by at least one line.
    private static let measuringLineLimit = 5

    @State private var expanded = false
    @State private var heights = Heights()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !wrap {
                message(lineLimit: 1)
            } else if expanded {
                message(lineLimit: nil)
            } else {
                message(lineLimit: 4)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: HeightsKey.self, value: Heights(limited: geometry.size.height))
                        }
                    }
                    .background(alignment: .topLeading) {
                        message(lineLimit: Self.measuringLineLimit)
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: HeightsKey.self, value: Heights(full: geometry.size.height))
                                }
                            }
                            .hidden()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            }
            if wrap && (expanded || heights.isTruncated) {
                Button(expanded ? "Show Less" : "Show All") {
                    expanded.toggle()
                    onExpansionChange(expanded)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .accessibilityLabel(expanded ? "Show less of the log message" : "Show the full log message")
            }
        }
        .onPreferenceChange(HeightsKey.self) { heights = $0 }
    }

    private func message(lineLimit: Int?) -> some View {
        text
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    private struct Heights: Equatable {
        var limited: CGFloat?
        var full: CGFloat?

        var isTruncated: Bool {
            guard let limited, let full else { return false }
            return full > limited + 0.5
        }
    }

    private struct HeightsKey: PreferenceKey {
        static let defaultValue = Heights()

        static func reduce(value: inout Heights, nextValue: () -> Heights) {
            let next = nextValue()
            if let limited = next.limited { value.limited = limited }
            if let full = next.full { value.full = full }
        }
    }
}
