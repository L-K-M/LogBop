import AppKit
import LogViewerCore
import LogViewerUI
import SwiftUI

struct FileLogView: View {
    let session: FileLogSession
    let viewState: LogViewState
    @Environment(\.colorScheme) private var colorScheme
    @State private var filter = LogFilter()
    @State private var query = LogQuery()
    @State private var selection: LogEntry.ID?
    @State private var expanded: Set<LogEntry.ID> = []
    private var follow: Bool { viewState.follow }
    private var wrap: Bool { viewState.wrap }

    init(session: FileLogSession, viewState: LogViewState? = nil) {
        self.session = session
        self.viewState = viewState ?? LogViewState()
    }

    var body: some View {
        VStack(spacing: 0) {
            MemphisStripe()
            controls
            Divider()
            VSplitView {
                entriesView
                    .frame(minHeight: 115, maxHeight: .infinity)
                    .layoutPriority(1)
                if let entry = selectedEntry {
                    LogEntryInspector(entry: entry, query: $query, onClose: { selection = nil }) {
                        Button("Copy Entry") { copy(entry.fullText) }
                    }
                    .frame(minHeight: 88, idealHeight: 170, maxHeight: .infinity)
                    .background(MemphisPalette.panel(colorScheme))
                }
            }
            Divider()
            statusBar
        }
        .task { await session.read() }
        .onChange(of: session.revision, initial: true) { _, _ in refresh() }
        .onChange(of: query) { _, _ in refresh() }
        .onChange(of: viewState.jumpRequest) { _, _ in refresh() }
        .onDisappear { filter.stop() }
    }

    private var entriesView: some View {
        LogEntryList(entries: filter.entries, captureID: session.captureID, highlight: filter.highlight,
                     follow: follow, wrap: wrap, textScale: viewState.textScale,
                     jumpRequest: viewState.jumpRequest,
                     selectedEntry: selectedEntry, selection: $selection,
                     expanded: $expanded, onCopy: { copy($0.fullText) },
                     onFilterLogger: {
                         guard !$0.isEmpty else { return }
                         query.logger = $0
                         query.loggerIsExact = true
                     }, onSearch: { message in
                         // Search the whole message in literal mode: a 60
                         // character prefix silently narrowed the query and a
                         // leftover regex mode could turn it into a syntax
                         // error.
                         query.text = message
                         query.isRegex = false
                     }) {
            EmptyView()
        }
        .scrollContentBackground(.hidden)
        .background(MemphisPalette.logSurface(colorScheme))
        .overlay {
            if filter.entries.isEmpty { emptyState }
        }
        .overlay(alignment: .bottomTrailing) { missedEntriesPill }
    }

    /// Once following is off, the newest entries keep arriving. Without a count
    /// there is no way to tell how far behind the viewport is, and no way back
    /// except re-enabling the toggle.
    @ViewBuilder private var missedEntriesPill: some View {
        let missed = viewState.missedCount(tailID: session.entries.last?.id)
        if !follow, missed > 0 {
            Button {
                viewState.jumpToLatest()
            } label: {
                Label("\(missed) new \(missed == 1 ? "entry" : "entries")", systemImage: "arrow.down.to.line")
                    .font(.callout.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(MemphisPalette.aqua)
            .controlSize(.large)
            .padding(.trailing, 18)
            .padding(.bottom, 16)
            .accessibilityIdentifier("log-jump-to-latest")
            .help("Jump to the newest entry (⌘↓)")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                LogSearchField(text: $query.text,
                               prompt: query.isRegex ? "Regular expression" : "Search messages and stack traces",
                               focusRequest: session.findRequest)
                    .overlay {
                        if !filter.regexValid {
                            RoundedRectangle(cornerRadius: 5).stroke(.red, lineWidth: 1.5).allowsHitTesting(false)
                        }
                    }
                    .help(filter.regexValid ? "Find (⌘F)" : "Invalid regular expression")
                Toggle(isOn: $query.isRegex) { Text(".*").monospaced() }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.pink))
                    .help("Regular expression")
                    .accessibilityLabel("Regular expression")
                Toggle(isOn: $query.caseSensitive) { Text("Aa") }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.yellow))
                    .help("Case sensitive")
                    .accessibilityLabel("Case sensitive")
                Menu {
                    Button("Copy Visible Entries") {
                        guard canExport else { return }
                        copy(filter.entries.map(\.fullText).joined(separator: "\n"))
                    }
                        .disabled(!canExport)
                    Button("Save Visible Entries…", action: save)
                        .disabled(!canExport)
                    Divider()
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([session.url]) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 30)
                .accessibilityLabel("Log actions")
                .help("Copy, save or reveal the log")
            }
            HStack(spacing: 10) {
                LogLevelFilter(levels: $query.levels, counts: session.counts, showsUnknown: true,
                               countScope: "Counts cover the newest 20,000 retained entries. Hover a button for the exact number.")
                TextField("Logger", text: Binding(get: { query.logger }, set: {
                    guard $0 != query.logger else { return }
                    query.logger = $0
                    query.loggerIsExact = false
                }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 160)
                    .help("Filter logs with structured logger names")
                if query.loggerIsExact {
                    Button {
                        query.loggerIsExact = false
                    } label: {
                        Image(systemName: "equal.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Exact logger filter")
                    .help("Exact logger filter. Click to match part of the logger name.")
                }
                Spacer()
                Toggle(isOn: Binding(get: { viewState.follow }, set: { viewState.setFollow($0, tailID: session.entries.last?.id) })) {
                    Image(systemName: "arrow.down.to.line")
                }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.aqua))
                    .help("Scroll to new matching entries (⌥⌘F)")
                    .accessibilityLabel("Follow new entries")
                Toggle(isOn: Binding(get: { viewState.wrap }, set: { viewState.wrap = $0 })) {
                    Image(systemName: "text.word.spacing")
                }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.pink))
                    .help("Wrap long lines (⌥⌘W)")
                    .accessibilityLabel("Wrap long lines")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(MemphisPalette.panel(colorScheme))
    }

    @ViewBuilder private var emptyState: some View {
        if !filter.regexValid {
            ContentUnavailableView("Invalid regular expression", systemImage: "exclamationmark.magnifyingglass",
                                   description: Text("Edit the pattern to continue."))
                .overlay(alignment: .bottom) { resetFiltersButton }
        } else if filter.isFiltering {
            ProgressView("Filtering log…")
        } else if !session.entries.isEmpty {
            // Say which filter is responsible and offer a one-click way out:
            // "adjust your filters" left the reader guessing which of the five
            // level buttons, the logger field and the search box to touch.
            ContentUnavailableView("No matching entries", systemImage: "line.3.horizontal.decrease.circle",
                                   description: Text(activeFilterDescription))
                .overlay(alignment: .bottom) { resetFiltersButton }
        } else {
            switch session.status {
            case .opening, .reading:
                ProgressView("Reading log…")
            case .failed(let message):
                ContentUnavailableView("Couldn’t read the log", systemImage: "exclamationmark.triangle",
                                       description: Text(message))
            case .watching:
                // A file that holds nothing but blank lines is indistinguishable
                // from one that has not been written to yet, and the reader
                // deserves to be told which.
                ContentUnavailableView("No log entries yet", systemImage: "text.alignleft",
                                       description: Text("The file is open and being followed. Blank lines are not shown as entries."))
            case .waitingForFile:
                ContentUnavailableView("Waiting for the log file", systemImage: "clock",
                                       description: Text("LogBop will start reading when the file appears."))
            }
        }
    }

    /// One line naming what is currently hiding rows.
    private var activeFilterDescription: String {
        var parts: [String] = []
        if !query.text.isEmpty { parts.append(query.isRegex ? "the regular expression" : "“\(query.text)”") }
        if !query.logger.isEmpty {
            parts.append(query.loggerIsExact ? "logger “\(query.logger)”" : "loggers containing “\(query.logger)”")
        }
        if query.levels.count < LogLevel.allCases.count {
            let shown = LogLevel.filterable.filter { query.levels.contains($0) }.map(\.label)
                + (query.levels.contains(.unknown) ? ["unclassified"] : [])
            parts.append("only \(shown.joined(separator: ", ")) entries")
        }
        guard !parts.isEmpty else { return "Adjust your search or filters." }
        return "Showing nothing for \(parts.joined(separator: ", and "))."
    }

    private var resetFiltersButton: some View {
        Button("Reset Search and Filters") {
            query = LogQuery()
        }
        .buttonStyle(.borderedProminent)
        .tint(MemphisPalette.pink)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            switch session.status {
            case .opening, .reading:
                Label("Reading", systemImage: "hourglass")
            case .watching:
                Label("Watching file", systemImage: "dot.radiowaves.left.and.right")
                    .fontWeight(.semibold)
                    .foregroundStyle(MemphisPalette.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(MemphisPalette.aqua, in: RoundedRectangle(cornerRadius: 4))
            case .waitingForFile:
                Label("Waiting for file", systemImage: "clock")
            case .failed(let message):
                Label("Read failed", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).help(message)
            }
            Text(filter.isFiltering ? "Filtering…" : "\(filter.entries.count) of \(session.entries.count) entries")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if session.trimmed {
                Text("Older entries omitted").foregroundStyle(.secondary)
            }
            Spacer()
            Text(session.url.path)
                .lineLimit(1)
                .truncationMode(.head)
                .foregroundStyle(.tertiary)
                .help(session.url.path)
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(MemphisPalette.panel(colorScheme))
    }

    private var selectedEntry: LogEntry? {
        guard let selection else { return nil }
        let entries = session.entries
        let index = LogProjection.lowerBound(entries, id: selection)
        return index < entries.count && entries[index].id == selection ? entries[index] : nil
    }

    private func refresh() {
        if let selection, selectedEntry == nil { self.selection = nil; expanded.remove(selection) }
        if let first = session.entries.first?.id { expanded = expanded.filter { $0 >= first } }
        filter.update(session.entries, revision: session.revision, captureID: session.captureID, query: query)
    }

    private func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private var canExport: Bool {
        !filter.entries.isEmpty && filter.isApplied(query, captureID: session.captureID)
    }

    private func save() {
        guard canExport else { return }
        let entries = filter.entries
        let original = session.url
        let panel = NSSavePanel()
        panel.nameFieldStringValue = session.url.deletingPathExtension().lastPathComponent + "-filtered.log"
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let destination = panel.url else { return }
            Task {
                do {
                    try await Task.detached(priority: .userInitiated) {
                        let identityKey: Set<URLResourceKey> = [.fileResourceIdentifierKey]
                        let identity = try? original.resourceValues(forKeys: identityKey).fileResourceIdentifier
                        let destinationID = try? destination.resourceValues(forKeys: identityKey).fileResourceIdentifier
                        guard original.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath(),
                              identity?.isEqual(destinationID) != true else { throw ExportError.sourceFile }
                        let text = entries.map(\.fullText).joined(separator: "\n") + "\n"
                        try Data(text.utf8).write(to: destination, options: .atomic)
                    }.value
                } catch {
                    NSAlert(error: error).beginSheetModal(for: window, completionHandler: nil)
                }
            }
        }
    }
}

private enum ExportError: LocalizedError {
    case sourceFile

    var errorDescription: String? { "Choose a different file for the export." }
}
