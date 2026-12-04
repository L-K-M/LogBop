import AppKit
import LogViewerCore
import SwiftUI

public struct LogLevelFilter: View {
    @Environment(\.logViewerTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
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
        HStack(spacing: 4) {
            ForEach(availableLevels, id: \.self) { level in
                levelButton(level)
            }
        }
    }

    private func levelButton(_ level: LogLevel) -> some View {
        let active = levels.contains(level)
        let style = theme.style(for: level, in: colorScheme)
        let count = counts[level, default: 0]
        let symbol = level == .unknown ? "?" : String(level.label.prefix(1))
        let identifier = level == .unknown ? "unknown" : level.label.lowercased()
        let action = "\(active ? "Hide" : "Show") \(level.diagnosticAccessibilityName.lowercased()) entries"
        let exactCount = "\(count.formatted()) \(count == 1 ? "entry" : "entries")."
        let option = "Option-click to show only this level."
        let help = [exactCount, action, option, countScope].compactMap { $0 }.joined(separator: " ")
        return Button {
            // Option-click is the solo gesture; a plain click keeps toggling so
            // the pills stay a multi-select control.
            if NSEvent.modifierFlags.contains(.option) {
                levels = LogLevelSelection.solo(level, current: levels)
            } else if active {
                levels.remove(level)
            } else {
                levels.insert(level)
            }
        } label: {
            HStack(spacing: 3) {
                Text(symbol).font(.caption.weight(.bold))
                    .strikethrough(!active)
                // The slot is as wide as its widest usual value, so the pills,
                // and the logger field after them, stay put as counts arrive.
                ZStack(alignment: .trailing) {
                    Text(verbatim: Self.countSlotTemplate).hidden()
                    Text(verbatim: Self.compactCount(count))
                        .opacity(count == 0 ? 0.5 : 1)
                }
                .font(.caption2.monospacedDigit())
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(active ? style.accentFill : Color.clear, in: Capsule())
            .foregroundStyle(active ? style.onAccent : style.text)
            // strokeBorder keeps the outline within the pill; stroke would straddle its edge.
            .overlay(Capsule().strokeBorder(active ? Color.clear : style.text).allowsHitTesting(false))
            // A plain button needs a hit area for the transparent interior of a hidden level.
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Show Only \(level.diagnosticAccessibilityName)") { levels = [level] }
            if level != .error && level != .unknown {
                Button("Show \(level.diagnosticAccessibilityName) and More Severe") {
                    levels = LogLevelSelection.atLeast(level)
                }
            }
            Button("Show All Levels") { levels = Set(LogLevel.allCases) }
        }
        .accessibilityAction(named: Text("Show Only \(level.diagnosticAccessibilityName)")) {
            levels = [level]
        }
        .accessibilityAction(named: Text("Show All Levels")) { levels = Set(LogLevel.allCases) }
        .accessibilityLabel(level.diagnosticAccessibilityName)
        .accessibilityValue("\(count) \(count == 1 ? "entry" : "entries"), \(active ? "shown" : "hidden")")
        .accessibilityHint(countScope ?? "")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("log-level-" + identifier)
        .help(help)
    }

    /// The widest `compactCount` below 100,000. Larger counts widen their pill.
    private static let countSlotTemplate = "9.9k"

    /// A short pill count: exact below 1,000, then one floored decimal below
    /// 10 units ("1.2k", never "10.0k"), then whole units ("40k", "12M").
    /// The pill's help and accessibility value keep the exact count.
    /// Not `.notation(.compactName)`: German and Swiss locales don't abbreviate
    /// thousands ("40’000"), which would overflow the slot.
    static func compactCount(_ count: Int) -> String {
        guard count >= 1_000 else { return String(count) }

        let (unit, suffix) = count >= 1_000_000 ? (1_000_000, "M") : (1_000, "k")
        let whole = count / unit
        guard whole < 10 else { return "\(whole)\(suffix)" }

        return "\(whole).\(count % unit / (unit / 10))\(suffix)"
    }
}

public struct LogRow: View {
    private static let verticalPadding: CGFloat = 1
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.logViewerTheme) private var theme
    var entry: LogEntry
    var highlight: NSRegularExpression?
    var wrap: Bool
    var expanded: Bool
    var toggle: () -> Void
    var onMessageExpansionChange: (Bool) -> Void
    var loggerWidth: CGFloat
    var columns: LogRowColumns
    var dateSeparator: String?
    var metrics: Metrics

    /// A standalone row reserves only the columns its own entry needs.
    public init(entry: LogEntry, highlight: NSRegularExpression?, wrap: Bool, expanded: Bool, toggle: @escaping () -> Void) {
        self.init(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded, loggerWidth: 230,
                  columns: LogRowColumns([entry]), metrics: Metrics(), toggle: toggle)
    }

    init(entry: LogEntry, highlight: NSRegularExpression?, wrap: Bool, expanded: Bool,
         loggerWidth: CGFloat, columns: LogRowColumns, metrics: Metrics, toggle: @escaping () -> Void,
         onMessageExpansionChange: @escaping (Bool) -> Void = { _ in }, dateSeparator: String? = nil) {
        self.entry = entry
        self.highlight = highlight
        self.wrap = wrap
        self.expanded = expanded
        self.loggerWidth = loggerWidth
        self.columns = columns
        self.metrics = metrics
        self.dateSeparator = dateSeparator
        self.toggle = toggle
        self.onMessageExpansionChange = onMessageExpansionChange
    }

    public var body: some View {
        // Trailing blank details stay in the entry but disclose nothing, so
        // the chevron, its count and the double-click all use this count.
        let traceLineCount = entry.significantDetailCount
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
                switch columns {
                case .metadata:
                    timeColumn
                    levelColumn
                    loggerColumn
                case .levelAndMessage:
                    levelColumn
                case .message:
                    EmptyView()
                }
                message
                    .font(metrics.font)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if traceLineCount > 0 {
                    Button(action: toggle) {
                        Label("\(traceLineCount)", systemImage: expanded ? "chevron.down" : "chevron.right")
                            .font(.caption)
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderless)
                    // The greedy message would squeeze the count to nothing.
                    .fixedSize()
                    .accessibilityLabel("\(expanded ? "Hide" : "Show") stack trace, \(traceLineCount) \(traceLineCount == 1 ? "line" : "lines")")
                    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                    .accessibilityIdentifier("log-stack-trace-\(entry.id)")
                    .help(entry.rootCause ?? "Stack trace")
                }
            }
            if expanded {
                let preview = entry.details.prefix(120)
                VStack(alignment: .leading, spacing: 3) {
                    LogText.lines(Array(preview), highlight: highlight, scheme: colorScheme,
                                  traceAccent: theme.style(for: .error, in: colorScheme).text)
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
        .padding(.vertical, Self.verticalPadding)
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if traceLineCount > 0 { toggle() }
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

    /// Always framed: the priority-1 message squeezes an unframed badge to its padding.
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
        let style = theme.style(for: entry.level, in: colorScheme)
        return Text(entry.level.label)
            .font(metrics.levelFont)
            .lineLimit(1)
            .foregroundStyle(style.badgeText)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(style.badgeFill, in: RoundedRectangle(cornerRadius: 4))
            .accessibilityLabel(entry.level.diagnosticAccessibilityName)
    }

    /// Use the same font metrics for drawing and reserving fixed columns.
    struct Metrics {
        let font: Font
        let levelFont: Font
        let detailFont: Font
        let timeWidth: CGFloat
        let levelWidth: CGFloat
        /// The height of a row showing one line of text, before list insets.
        let singleLineRowHeight: CGFloat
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
            // The time, logger and message columns all use this font.
            let lineHeight = ceil(timeFont.ascender - timeFont.descender + timeFont.leading)
            singleLineRowHeight = lineHeight + 2 * LogRow.verticalPadding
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
    @Environment(\.logViewerTheme) private var theme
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
                    Text(entry.level.label).font(.caption.weight(.bold))
                        .foregroundStyle(theme.style(for: entry.level, in: colorScheme).text)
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
                        .textSelection(.enabled)
                        .help(entry.thread)
                }
                if !entry.logger.isEmpty {
                    Text(entry.logger)
                        .font(.caption.monospaced())
                        .foregroundStyle(theme.style(for: .info, in: colorScheme).text)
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
                if !entry.thread.isEmpty {
                    Button("Filter Thread") { query.thread = entry.thread }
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
                let error = theme.style(for: .error, in: colorScheme)
                Label("Root cause: \(cause)", systemImage: "scope")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .help(cause)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(error.accentFill.opacity(0.14))
                            .overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(error.text)
                                    .frame(width: 3)
                                    .padding(.vertical, 3)
                            }
                    }
            }
            if let notice = entry.detailRetentionNotice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                let lines = LogText.inspectorLines(for: entry, formattedMessage: showFormattedMessage ? formattedMessage : nil)
                LogText.lines(lines, highlight: query.regex, scheme: colorScheme,
                              highlightDetails: query.includeDetails,
                              traceAccent: theme.style(for: .error, in: colorScheme).text)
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
