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
        let exactCount = "\(count.formatted()) \(count == 1 ? "entry" : "entries")."
        let help = [exactCount, action, countScope].compactMap { $0 }.joined(separator: " ")
        return Button {
            if active { levels.remove(level) } else { levels.insert(level) }
        } label: {
            HStack(spacing: 3) {
                Text(symbol).font(.caption.weight(.bold))
                    .strikethrough(!active)
                if count > 0 {
                    Text(count > 999 ? "999+" : "\(count)").font(.caption2.monospacedDigit())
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
    @Environment(\.colorScheme) private var colorScheme
    var entry: LogEntry
    var highlight: NSRegularExpression?
    var wrap: Bool
    var expanded: Bool
    var toggle: () -> Void
    var onMessageExpansionChange: (Bool) -> Void
    var loggerWidth: CGFloat
    var showMetadata: Bool
    var dateSeparator: String?
    var metrics: Metrics

    public init(entry: LogEntry, highlight: NSRegularExpression?, wrap: Bool, expanded: Bool, toggle: @escaping () -> Void) {
        self.init(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded, loggerWidth: 230,
                  showMetadata: entry.isStructured, metrics: Metrics(), toggle: toggle)
    }

    init(entry: LogEntry, highlight: NSRegularExpression?, wrap: Bool, expanded: Bool,
         loggerWidth: CGFloat, showMetadata: Bool, metrics: Metrics, toggle: @escaping () -> Void,
         onMessageExpansionChange: @escaping (Bool) -> Void = { _ in }, dateSeparator: String? = nil) {
        self.entry = entry
        self.highlight = highlight
        self.wrap = wrap
        self.expanded = expanded
        self.loggerWidth = loggerWidth
        self.showMetadata = showMetadata
        self.metrics = metrics
        self.dateSeparator = dateSeparator
        self.toggle = toggle
        self.onMessageExpansionChange = onMessageExpansionChange
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let dateSeparator {
                Text(dateSeparator)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.4), in: Capsule())
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if showMetadata {
                    timeColumn
                    levelColumn
                    loggerColumn
                } else if entry.level != .unknown {
                    severity
                }
                message
                    .font(metrics.font)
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
                    LogText.lines(Array(preview), highlight: highlight, scheme: colorScheme)
                        .font(metrics.detailFont)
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
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if !entry.details.isEmpty { toggle() }
        })
    }

    private var message: some View {
        let text = LogText.text(entry.message, highlight: highlight, scheme: colorScheme)
        return LogWrappedMessage(text: text, wrap: wrap, onExpansionChange: onMessageExpansionChange)
    }

    private var timeColumn: some View {
        Text(entry.isStructured ? entry.timeOfDay : "")
            .font(metrics.font)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(width: metrics.timeWidth, alignment: .leading)
            .accessibilityHidden(!entry.isStructured)
    }

    @ViewBuilder private var levelColumn: some View {
        if entry.isStructured || entry.level != .unknown {
            severity.frame(width: metrics.levelWidth, alignment: .leading)
        } else {
            Color.clear.frame(width: metrics.levelWidth, height: 0)
                .accessibilityHidden(true)
        }
    }

    private var loggerColumn: some View {
        // Shorten packages to the column's capacity so that head truncation
        // only reaches a class name that is longer than the column itself.
        let capacity = metrics.characterCapacity(for: loggerWidth)
        return Text(entry.isStructured ? entry.abbreviatedLogger(maxLength: capacity) : "")
            .font(metrics.font)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.head)
            .frame(width: loggerWidth, alignment: .leading)
            .help(entry.isStructured ? entry.logger + " · [" + entry.thread + "]" : "")
            .accessibilityHidden(!entry.isStructured)
    }

    private var severity: some View {
        Text(entry.level.label)
            .font(metrics.levelFont)
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(entry.level.color.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityLabel(entry.level.diagnosticAccessibilityName)
    }

    /// Use the same font metrics for drawing and reserving fixed columns.
    struct Metrics {
        let font: Font
        let levelFont: Font
        let detailFont: Font
        let timeWidth: CGFloat
        let levelWidth: CGFloat
        /// The width of every character in `font`, which is monospaced.
        private let advance: CGFloat

        init(textScale: CGFloat = 1) {
            let scale = textScale.isFinite ? min(2, max(0.7, textScale)) : 1
            let size = NSFont.preferredFont(forTextStyle: .callout).pointSize * scale
            let levelSize = NSFont.preferredFont(forTextStyle: .caption2).pointSize * scale
            let detailSize = NSFont.preferredFont(forTextStyle: .caption1).pointSize * scale
            font = .system(size: size, design: .monospaced)
            levelFont = .system(size: levelSize, weight: .bold, design: .monospaced)
            detailFont = .system(size: detailSize, design: .monospaced)
            let timeFont = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            let badgeFont = NSFont.monospacedSystemFont(ofSize: levelSize, weight: .bold)
            timeWidth = ceil(("00:00:00.000" as NSString).size(withAttributes: [.font: timeFont]).width) + 2
            levelWidth = ceil(("ERROR" as NSString).size(withAttributes: [.font: badgeFont]).width) + 8
            advance = ("0" as NSString).size(withAttributes: [.font: timeFont]).width
        }

        /// How many characters drawn in `font` fit in `width` without truncation.
        func characterCapacity(for width: CGFloat) -> Int {
            guard width.isFinite, width > 0 else { return 0 }
            return Int(width / advance)
        }
    }
}

public struct LogEntryInspector<CopyAction: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var formattedMessage: String?
    @State private var showFormattedMessage = false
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
                if formattedMessage != nil {
                    Button(showFormattedMessage ? "Show Raw JSON" : "Format JSON") {
                        showFormattedMessage.toggle()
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
                let lines = LogText.inspectorLines(for: entry, formattedMessage: showFormattedMessage ? formattedMessage : nil)
                LogText.lines(lines, highlight: query.regex, scheme: colorScheme,
                              highlightDetails: query.includeDetails)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .onChange(of: entry.message, initial: true) { _, message in
            formattedMessage = LogJSON.prettyPrinted(message)
        }
        .onChange(of: entry.id) { _, _ in showFormattedMessage = false }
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
