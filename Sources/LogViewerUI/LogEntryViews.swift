import AppKit
import LogViewerCore
import SwiftUI

public struct LogLevelFilter: View {
    @Binding var levels: Set<LogLevel>
    var counts: [LogLevel: Int]
    var showsUnknown: Bool
    var countScope: String?

    public init(levels: Binding<Set<LogLevel>>, counts: [LogLevel: Int], showsUnknown: Bool, countScope: String? = nil) {
        self._levels = levels
        self.counts = counts
        self.showsUnknown = showsUnknown
        self.countScope = countScope
    }

    public init(levels: Binding<Set<LogLevel>>, counts: [LogLevel: Int]) {
        self.init(levels: levels, counts: counts, showsUnknown: false)
    }

    public var body: some View {
        let availableLevels = showsUnknown ? LogLevel.filterable + [.unknown] : LogLevel.filterable
        HStack(spacing: 2) {
            ForEach(availableLevels, id: \.self) { level in
                levelButton(level)
            }
        }
    }

    private func levelButton(_ level: LogLevel) -> some View {
        let active = levels.contains(level)
        let count = counts[level, default: 0]
        let symbol = level == .unknown ? "?" : String(level.label.prefix(1))
        let identifier = level == .unknown ? "unknown" : level.label.lowercased()
        let action = "\(active ? "Hide" : "Show") \(level.diagnosticAccessibilityName.lowercased()) entries"
        let help = countScope.map { "\(action). \($0)" } ?? action
        return Button {
            if active { levels.remove(level) } else { levels.insert(level) }
        } label: {
            HStack(spacing: 3) {
                Text(symbol).font(.caption.weight(.bold))
                    .strikethrough(!active)
                if count > 0 {
                    Text(count > 999 ? "999+" : "\(count)").font(.caption2.monospacedDigit())
                        .help(count > 999 ? "\(count) entries" : "")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(active ? level.color.opacity(0.22) : Color.clear, in: Capsule())
            .foregroundStyle(active ? level.color : .secondary)
            .overlay(Capsule().stroke(level.color.opacity(active ? 0.5 : 0.2)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(level.diagnosticAccessibilityName)
        .accessibilityValue("\(count) \(count == 1 ? "entry" : "entries"), \(active ? "shown" : "hidden")")
        .accessibilityHint(countScope ?? "")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("log-level-" + identifier)
        .help(help)
    }
}

public struct LogRow: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    var entry: LogEntry
    var highlight: NSRegularExpression?
    var wrap: Bool
    var expanded: Bool
    var toggle: () -> Void
    var loggerWidth: CGFloat

    /// When the displayed rows mix plain and structured entries, every row
    /// reserves the same three columns so the message has one left edge.
    var showsColumns: Bool

    /// Multiplier on the system text style, so the reader can make the log
    /// denser or roomier without giving up Dynamic Type.
    var textScale: CGFloat

    public init(entry: LogEntry, highlight: NSRegularExpression?, wrap: Bool, expanded: Bool, toggle: @escaping () -> Void) {
        self.init(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded, loggerWidth: 230, toggle: toggle)
    }

    init(entry: LogEntry, highlight: NSRegularExpression?, wrap: Bool, expanded: Bool,
         loggerWidth: CGFloat, showsColumns: Bool = true, textScale: CGFloat = 1,
         toggle: @escaping () -> Void) {
        self.entry = entry
        self.highlight = highlight
        self.wrap = wrap
        self.expanded = expanded
        self.loggerWidth = loggerWidth
        self.showsColumns = showsColumns
        self.textScale = textScale
        self.toggle = toggle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if entry.isStructured {
                    // Fixed columns keep level, logger and message aligned from row to row.
                    Text(entry.timeOfDay)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: Self.timeColumnWidth(scale: textScale), alignment: .leading)
                    severity
                        .frame(width: 47, alignment: .leading)
                    // Truncate at the head: the class name is the useful end of a logger.
                    Text(entry.shortLogger)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .frame(width: loggerWidth, alignment: .leading)
                        .help(entry.logger + " · [" + entry.thread + "]")
                } else if showsColumns {
                    // Reserve the same three columns. Without this a mixed file
                    // puts plain rows at the list's left inset and structured
                    // rows ~150 pt further right, so the eye re-anchors on every
                    // other line.
                    Color.clear.frame(width: Self.timeColumnWidth(scale: textScale))
                    levelMark.frame(width: 47, alignment: .leading)
                    Color.clear.frame(width: loggerWidth)
                } else if entry.level != .unknown {
                    levelMark
                }
                Text(highlighted(entry.message))
                    .font(Self.messageFont(scale: textScale))
                    .lineLimit(wrap ? nil : 1)
                    .textSelection(.enabled)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if !entry.details.isEmpty {
                    Button(action: toggle) {
                        Label("\(entry.details.count)", systemImage: expanded ? "chevron.down" : "chevron.right")
                            .font(.caption)
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(expanded ? "Hide" : "Show") stack trace, \(entry.details.count) \(entry.details.count == 1 ? "line" : "lines")")
                    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                    .accessibilityIdentifier("log-stack-trace-\(entry.id)")
                    .help(entry.rootCause ?? "Stack trace")
                }
            }
            if expanded {
                let preview = entry.details.prefix(120)
                VStack(alignment: .leading, spacing: 3) {
                    Text(highlighted(preview.joined(separator: "\n")))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    if preview.count < entry.details.count {
                        Text("Showing \(preview.count) of \(entry.details.count) retained lines. Select the entry to see all retained lines.")
                            .font(.caption)
                    }
                    if let notice = entry.detailRetentionNotice {
                        Text(notice)
                            .font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.leading, 24)
            }
        }
        .padding(.vertical, 1)
    }

    private var severity: some View {
        Text(entry.level.label)
            .font(.system(.caption2, design: .monospaced).weight(.bold))
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(entry.level.color.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityLabel(entry.level.diagnosticAccessibilityName)
    }

    /// The compact level indicator for rows without parsed metadata: the chip
    /// for readers who asked not to rely on colour, a short bar otherwise.
    @ViewBuilder private var levelMark: some View {
        if entry.level == .unknown {
            Color.clear.frame(width: 3, height: 12)
        } else if differentiateWithoutColor {
            severity
        } else {
            RoundedRectangle(cornerRadius: 2)
                .fill(entry.level.color)
                .frame(width: 3, height: 12)
                .accessibilityLabel(entry.level.diagnosticAccessibilityName)
        }
    }

    /// Row message type. A scale on top of the system text style keeps Dynamic
    /// Type working while letting the reader choose the density.
    static func messageFont(scale: CGFloat) -> Font {
        .system(size: NSFont.preferredFont(forTextStyle: .callout).pointSize * scale, design: .monospaced)
    }

    /// Width of "00:00:00.000" in the row's monospaced-digit body font, measured once.
    static func timeColumnWidth(scale: CGFloat = 1) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
        let measured = NSFont.monospacedDigitSystemFont(
            ofSize: font.pointSize * scale, weight: .regular)
        return ceil(("00:00:00.000" as NSString).size(withAttributes: [.font: measured]).width) + 2
    }

    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard let highlight else { return attributed }
        let range = NSRange(text.startIndex..., in: text)
        for match in highlight.matches(in: text, range: range).prefix(50) {
            guard let swiftRange = Range(match.range, in: text),
                  let lower = AttributedString.Index(swiftRange.lowerBound, within: attributed),
                  let upper = AttributedString.Index(swiftRange.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].backgroundColor = .yellow.opacity(0.45)
            attributed[lower..<upper].foregroundColor = .primary
        }
        return attributed
    }
}

public struct LogEntryInspector<CopyAction: View>: View {
    var entry: LogEntry
    @Binding var query: LogQuery
    var onClose: () -> Void
    var copyAction: CopyAction

    public init(entry: LogEntry, query: Binding<LogQuery>, onClose: @escaping () -> Void,
                @ViewBuilder copyAction: () -> CopyAction) {
        self.entry = entry
        self._query = query
        self.onClose = onClose
        self.copyAction = copyAction()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if entry.level != .unknown {
                    Text(entry.level.label).font(.caption.weight(.bold)).foregroundStyle(entry.level.color)
                }
                if !entry.timestamp.isEmpty {
                    Text(entry.timestamp).font(.caption.monospaced())
                }
                if !entry.thread.isEmpty {
                    Text(entry.thread)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(entry.thread)
                }
                if !entry.logger.isEmpty {
                    Text(entry.logger)
                        .font(.caption.monospaced())
                        .foregroundStyle(.teal)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(entry.logger)
                }
                Spacer()
                if !entry.logger.isEmpty {
                    Button("Filter Logger") {
                        query.logger = entry.logger
                        query.loggerIsExact = !entry.logger.isEmpty
                    }
                }
                copyAction
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Close entry details")
                    .accessibilityLabel("Close entry details")
            }
            .controlSize(.small)
            if let cause = entry.rootCause {
                Label("Root cause: \(cause)", systemImage: "scope")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .help(cause)
            }
            if let notice = entry.detailRetentionNotice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                Text(entry.fullText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
    }
}

private extension LogEntry {
    var detailRetentionNotice: String? {
        switch omittedDetailCount {
        case 0: return nil
        case 1: return "1 additional line exceeded the retention limit."
        default: return "\(omittedDetailCount) additional lines exceeded the retention limit."
        }
    }
}

private extension LogLevel {
    var diagnosticAccessibilityName: String {
        switch self {
        case .error: return "Error"
        case .warn: return "Warning"
        case .info: return "Information"
        case .debug: return "Debug"
        case .trace: return "Trace"
        case .unknown: return "Unclassified"
        }
    }
}

extension LogLevel {
    var color: Color {
        switch self {
        case .error: return .red
        case .warn: return .orange
        case .info: return .blue
        case .debug: return .purple
        case .trace: return .gray
        case .unknown: return .secondary
        }
    }
}
