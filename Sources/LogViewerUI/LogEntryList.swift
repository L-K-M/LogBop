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
    let textScale: CGFloat
    let showsRowSeparators: Bool
    let selectedEntry: LogEntry?
    let diagnostics: LogFollowDiagnostics?
    let jumpRequest: Int
    let focusRequest: Int
    let onUserScrolledAway: (() -> Void)?
    @Binding var selection: LogEntry.ID?
    @Binding var expanded: Set<LogEntry.ID>
    @State private var expandedTailMessageID: LogEntry.ID?
    let onCopy: (LogEntry) -> Void
    let onKeyboardCopy: ((LogEntry) -> Void)?
    let onCopyContext: ((LogEntry) -> Void)?
    let onCopyJSON: ((LogEntry) -> Void)?
    let onFilterLogger: (String) -> Void
    let onFilterThread: ((String) -> Void)?
    let onSearch: (String) -> Void
    let tailMarker: () -> TailMarker

    public init(entries: [LogEntry], captureID: UUID, highlight: NSRegularExpression?,
                follow: Bool, wrap: Bool, selectedEntry: LogEntry?, diagnostics: LogFollowDiagnostics? = nil,
                textScale: CGFloat = 1, showsRowSeparators: Bool = true,
                jumpRequest: Int = 0, focusRequest: Int = 0,
                selection: Binding<LogEntry.ID?>, expanded: Binding<Set<LogEntry.ID>>,
                onCopy: @escaping (LogEntry) -> Void, onKeyboardCopy: ((LogEntry) -> Void)? = nil,
                onCopyContext: ((LogEntry) -> Void)? = nil, onCopyJSON: ((LogEntry) -> Void)? = nil,
                onFilterLogger: @escaping (String) -> Void,
                onFilterThread: ((String) -> Void)? = nil, onSearch: @escaping (String) -> Void,
                onUserScrolledAway: (() -> Void)? = nil,
                @ViewBuilder tailMarker: @escaping () -> TailMarker) {
        self.entries = entries
        self.captureID = captureID
        self.highlight = highlight
        self.follow = follow
        self.wrap = wrap
        self.textScale = textScale
        self.showsRowSeparators = showsRowSeparators
        self.selectedEntry = selectedEntry
        self.diagnostics = diagnostics
        self.jumpRequest = jumpRequest
        self.focusRequest = focusRequest
        self.onUserScrolledAway = onUserScrolledAway
        self._selection = selection
        self._expanded = expanded
        self.onCopy = onCopy
        self.onKeyboardCopy = onKeyboardCopy
        self.onCopyContext = onCopyContext
        self.onCopyJSON = onCopyJSON
        self.onFilterLogger = onFilterLogger
        self.onFilterThread = onFilterThread
        self.onSearch = onSearch
        self.tailMarker = tailMarker
    }

    public var body: some View {
        GeometryReader { geometry in
            list(loggerWidth: min(230, max(70, geometry.size.width * 0.2)))
        }
    }

    private func toggleExpanded(_ id: LogEntry.ID) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    @ViewBuilder private func contextMenu(for entry: LogEntry) -> some View {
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
        if let onFilterThread, entry.isStructured, !entry.thread.isEmpty {
            Button("Show Only This Thread") { onFilterThread(entry.thread) }
        }
        Button("Search for This Message") { onSearch(ANSIText.visibleText(in: entry.message)) }
    }

    private func dateSeparator(for entry: LogEntry) -> String? {
        guard let day = entry.dayLabel else { return nil }
        let index = LogProjection.lowerBound(entries, id: entry.id)
        // Compute only for realized dated rows. A plain row between dated
        // entries belongs to the preceding day and needs no separator.
        for previous in entries[..<index].reversed() {
            if let previousDay = previous.dayLabel { return day == previousDay ? nil : day }
        }
        return day
    }

    private func list(loggerWidth: CGFloat) -> some View {
        let tail = entries.last
        let metrics = LogRow.Metrics(textScale: textScale)
        let insets = EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6)
        let columns = LogRowColumns(entries)
        let tailExpanded = tail.map { expanded.contains($0.id) } ?? false
        return ScrollViewReader { proxy in
            let rows = List(entries, selection: $selection) { entry in
                LogListRow(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded.contains(entry.id),
                           loggerWidth: loggerWidth, columns: columns, metrics: metrics,
                           toggle: { toggleExpanded(entry.id) },
                           onMessageExpansionChange: { isExpanded in
                               if entry.id == tail?.id { expandedTailMessageID = isExpanded ? entry.id : nil }
                           }, dateSeparator: { dateSeparator(for: entry) }, menu: { contextMenu(for: entry) })
                .overlay(alignment: .bottomLeading) {
                    if follow && entry.id == tail?.id { tailMarker() }
                }
                .listRowInsets(insets)
                .listRowSeparator(showsRowSeparators ? .automatic : .hidden)
            }
            .listStyle(.plain)
            // The table's default 24 pt minimum pads one-line rows and makes
            // wrapped rows grow unevenly; a one-line minimum sizes rows to their
            // content. Not a token 1 pt: the table also assumes this height for
            // rows it has not measured, and follow and scrolling in long logs
            // depend on that estimate staying close to real rows.
            .environment(\.defaultMinListRowHeight, metrics.singleLineRowHeight + insets.top + insets.bottom)
            .font(.system(.callout, design: .monospaced))
            .onExitCommand { selection = nil }
            .onChange(of: focusRequest) { _, _ in
                if let selection { proxy.scrollTo(selection, anchor: .center) }
            }
            .onKeyPress(keys: [.upArrow, .pageUp, .home], phases: .down) { _ in
                if follow, entries.count > 1 { onUserScrolledAway?() }
                return .ignored
            }

            withCopyCommands(rows)
            .background {
                LogListFollowBridge(diagnostics: diagnostics, enabled: follow, expectedCount: entries.count, tailID: tail?.id,
                                    tailLayout: .init(wrap: wrap, expanded: tailExpanded, detailsCount: tail?.details.count ?? 0,
                                                      message: wrap ? tail?.message : nil,
                                                      messageExpanded: wrap && tail.map { $0.id == expandedTailMessageID } == true,
                                                      textScale: textScale),
                                    captureID: captureID, jumpRequest: jumpRequest, onUserScrolledAway: onUserScrolledAway) {
                    if let tail { proxy.scrollTo(tail.id, anchor: .bottom) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                if !showsRowSeparators {
                    LogListRowSeparators(count: entries.count)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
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

private struct LogListRow<Menu: View>: View {
    let entry: LogEntry
    let highlight: NSRegularExpression?
    let wrap: Bool
    let expanded: Bool
    let loggerWidth: CGFloat
    let columns: LogRowColumns
    let metrics: LogRow.Metrics
    let toggle: () -> Void
    let onMessageExpansionChange: (Bool) -> Void
    let dateSeparator: () -> String?
    let menu: () -> Menu

    var body: some View {
        LogRow(entry: entry, highlight: highlight, wrap: wrap, expanded: expanded, loggerWidth: loggerWidth,
               columns: columns, metrics: metrics, toggle: toggle,
               onMessageExpansionChange: onMessageExpansionChange, dateSeparator: dateSeparator())
            .contextMenu(menuItems: menu)
    }
}
