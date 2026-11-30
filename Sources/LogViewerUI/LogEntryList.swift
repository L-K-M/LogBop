import AppKit
import LogViewerCore
import SwiftUI

/// A virtualized, selectable log list with native follow and expandable traces.
public struct LogEntryList<TailMarker: View>: View {
    let entries: [LogEntry]
    let captureID: UUID
    let highlight: NSRegularExpression?
    let follow: Bool
    let wrap: Bool
    let selectedEntry: LogEntry?
    let diagnostics: LogFollowDiagnostics?
    @Binding var selection: LogEntry.ID?
    @Binding var expanded: Set<LogEntry.ID>
    let onCopy: (LogEntry) -> Void
    let onKeyboardCopy: ((LogEntry) -> Void)?
    let onCopyContext: ((LogEntry) -> Void)?
    let onCopyJSON: ((LogEntry) -> Void)?
    let onFilterLogger: (String) -> Void
    let onSearch: (String) -> Void
    let tailMarker: () -> TailMarker

    public init(entries: [LogEntry], captureID: UUID, highlight: NSRegularExpression?,
                follow: Bool, wrap: Bool, selectedEntry: LogEntry?, diagnostics: LogFollowDiagnostics? = nil,
                selection: Binding<LogEntry.ID?>, expanded: Binding<Set<LogEntry.ID>>,
                onCopy: @escaping (LogEntry) -> Void, onKeyboardCopy: ((LogEntry) -> Void)? = nil,
                onCopyContext: ((LogEntry) -> Void)? = nil, onCopyJSON: ((LogEntry) -> Void)? = nil,
                onFilterLogger: @escaping (String) -> Void,
                onSearch: @escaping (String) -> Void, @ViewBuilder tailMarker: @escaping () -> TailMarker) {
        self.entries = entries
        self.captureID = captureID
        self.highlight = highlight
        self.follow = follow
        self.wrap = wrap
        self.selectedEntry = selectedEntry
        self.diagnostics = diagnostics
        self._selection = selection
        self._expanded = expanded
        self.onCopy = onCopy
        self.onKeyboardCopy = onKeyboardCopy
        self.onCopyContext = onCopyContext
        self.onCopyJSON = onCopyJSON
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
            let rows = List(entries, selection: $selection) { entry in
                LogRow(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded.contains(entry.id),
                       loggerWidth: loggerWidth) {
                    if expanded.contains(entry.id) { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                }
                .overlay(alignment: .bottomLeading) {
                    if follow && entry.id == tail?.id { tailMarker() }
                }
                .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                .contextMenu {
                    Button("Copy Entry") { onCopy(entry) }
                    if let onCopyContext {
                        Button("Copy Surrounding Entries") { onCopyContext(entry) }
                    }
                    if let onCopyJSON, entry.isStructured {
                        Button("Copy as JSON") { onCopyJSON(entry) }
                    }
                    if !entry.logger.isEmpty {
                        Button("Show Only \(entry.shortLogger)") { onFilterLogger(entry.logger) }
                    }
                    Button("Search for This Message") { onSearch(String(entry.message.prefix(60))) }
                }
            }
            .listStyle(.plain)
            .font(.system(.callout, design: .monospaced))
            .onExitCommand { selection = nil }

            withCopyCommands(rows)
            .background {
                LogListFollowBridge(diagnostics: diagnostics, enabled: follow, expectedCount: entries.count, tailID: tail?.id,
                                    tailLayout: .init(wrap: wrap, expanded: tailExpanded, detailsCount: tail?.details.count ?? 0),
                                    captureID: captureID) {
                    if let tail { proxy.scrollTo(tail.id, anchor: .bottom) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func withCopyCommands<Content: View>(_ content: Content) -> some View {
        if let onKeyboardCopy {
            content.onCommand(#selector(NSText.copy(_:))) {
                if let selectedEntry { onKeyboardCopy(selectedEntry) }
            }
        } else {
            content.onCopyCommand {
                guard let selectedEntry else { return [] }
                return [NSItemProvider(object: selectedEntry.fullText as NSString)]
            }
        }
    }
}
