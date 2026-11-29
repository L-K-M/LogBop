import LogViewerCore
import SwiftUI

/// A virtualized, selectable log list with native follow and expandable traces.
public struct LogEntryList<TailMarker: View>: View {
    let entries: [LogEntry]
    let captureID: UUID
    let highlight: NSRegularExpression?
    let follow: Bool
    let wrap: Bool
    /// Incremented by an explicit "jump to latest", so the follow bridge
    /// re-runs even when nothing else about the tail changed.
    let jumpRequest: Int
    /// Multiplier on the system text style for the rows.
    let textScale: CGFloat
    let selectedEntry: LogEntry?
    let diagnostics: LogFollowDiagnostics?
    @Binding var selection: LogEntry.ID?
    @Binding var expanded: Set<LogEntry.ID>
    let onCopy: (LogEntry) -> Void
    let onFilterLogger: (String) -> Void
    let onSearch: (String) -> Void
    let tailMarker: () -> TailMarker

    /// Set when the displayed rows contain at least one structured entry, so
    /// plain rows reserve the same columns instead of starting at the inset.
    var showsColumns: Bool { entries.contains(where: \.isStructured) }

    public init(entries: [LogEntry], captureID: UUID, highlight: NSRegularExpression?,
                follow: Bool, wrap: Bool, textScale: CGFloat = 1, jumpRequest: Int = 0,
                selectedEntry: LogEntry?, diagnostics: LogFollowDiagnostics? = nil,
                selection: Binding<LogEntry.ID?>, expanded: Binding<Set<LogEntry.ID>>,
                onCopy: @escaping (LogEntry) -> Void, onFilterLogger: @escaping (String) -> Void,
                onSearch: @escaping (String) -> Void, @ViewBuilder tailMarker: @escaping () -> TailMarker) {
        self.entries = entries
        self.captureID = captureID
        self.highlight = highlight
        self.follow = follow
        self.wrap = wrap
        self.textScale = textScale
        self.jumpRequest = jumpRequest
        self.selectedEntry = selectedEntry
        self.diagnostics = diagnostics
        self._selection = selection
        self._expanded = expanded
        self.onCopy = onCopy
        self.onFilterLogger = onFilterLogger
        self.onSearch = onSearch
        self.tailMarker = tailMarker
    }

    public var body: some View {
        GeometryReader { geometry in
            list(loggerWidth: min(230, max(70, geometry.size.width * 0.2)))
        }
    }

    private func list(loggerWidth: CGFloat) -> some View {
        let tail = entries.last
        let tailExpanded = tail.map { expanded.contains($0.id) } ?? false
        return ScrollViewReader { proxy in
            List(entries, selection: $selection) { entry in
                LogRow(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded.contains(entry.id),
                       loggerWidth: loggerWidth, showsColumns: showsColumns, textScale: textScale) {
                    if expanded.contains(entry.id) { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                }
                .overlay(alignment: .bottomLeading) {
                    if follow && entry.id == tail?.id { tailMarker() }
                }
                .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                .contextMenu {
                    Button("Copy Entry") { onCopy(entry) }
                    if !entry.logger.isEmpty {
                        Button("Show Only \(entry.shortLogger)") { onFilterLogger(entry.logger) }
                    }
                    Button("Search for This Message") { onSearch(entry.message) }
                }
            }
            .listStyle(.plain)
            .font(.system(.callout, design: .monospaced))
            .onExitCommand { selection = nil }
            .onCopyCommand {
                guard let selectedEntry else { return [] }
                return [NSItemProvider(object: selectedEntry.fullText as NSString)]
            }
            .background {
                LogListFollowBridge(diagnostics: diagnostics, enabled: follow, expectedCount: entries.count, tailID: tail?.id,
                                    tailLayout: .init(wrap: wrap, expanded: tailExpanded, detailsCount: tail?.details.count ?? 0),
                                    captureID: captureID, jumpRequest: jumpRequest) {
                    if let tail { proxy.scrollTo(tail.id, anchor: .bottom) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
