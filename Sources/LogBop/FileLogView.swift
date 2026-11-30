import AppKit
import LogViewerCore
import LogViewerUI
import SwiftUI

struct FileLogView: View {
    let session: FileLogSession
    @Environment(\.colorScheme) private var colorScheme
    @State private var filter = LogFilter()
    @State private var query = LogQuery()
    @State private var selection: LogEntry.ID?
    @State private var expanded: Set<LogEntry.ID> = []
    @State private var follow = true
    @State private var wrap = true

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
                        Button("Copy Entry") { copyEntry(entry) }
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
        .onChange(of: session.captureID) { _, _ in
            selection = nil
            expanded.removeAll()
            refresh()
        }
        .onDisappear { filter.stop() }
    }

    private var entriesView: some View {
        VStack(spacing: 0) {
            entryList
            if let preview = session.preview {
                LiveTailStrip(text: preview)
            }
        }
    }

    private var entryList: some View {
        LogEntryList(entries: filter.entries, captureID: session.captureID, highlight: filter.highlight,
                     follow: follow && rowsAreCurrent, wrap: wrap, selectedEntry: selectedEntry, selection: $selection,
                     expanded: $expanded, onCopy: copyEntry, onKeyboardCopy: copyEntry,
                     onCopyContext: rowsAreCurrent ? copyContext : nil,
                     onCopyJSON: rowsAreCurrent ? copyEntryJSON : nil,
                     onFilterLogger: {
                         guard rowsAreCurrent, !$0.isEmpty else { return }
                         var updated = query
                         updated.logger = $0
                         updated.loggerIsExact = true
                         query = updated
                     }, onSearch: {
                         guard rowsAreCurrent else { return }
                         var updated = query
                         updated.text = $0
                         updated.isRegex = false
                         query = updated
                     }) {
            EmptyView()
        }
        .scrollContentBackground(.hidden)
        .background(MemphisPalette.logSurface(colorScheme))
        .disabled(!rowsAreCurrent)
        .overlay {
            if !query.isValid || filter.entries.isEmpty { emptyState }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                LogSearchField(text: $query.text,
                               prompt: query.isRegex ? "Regular expression" : "Search messages and stack traces",
                               focusRequest: session.findRequest)
                    .overlay {
                        if !query.isValid {
                            RoundedRectangle(cornerRadius: 5).stroke(.red, lineWidth: 1.5).allowsHitTesting(false)
                        }
                    }
                    .help(query.isValid ? "Find (⌘F)" : regexError)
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
                        LogCopyCoordinator.shared.copyEntries(filter.entries)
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
                               countScope: "Counts cover all retained entries.")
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
                Toggle(isOn: $follow) { Image(systemName: "arrow.down.to.line") }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.aqua))
                    .help("Scroll to new matching entries")
                    .accessibilityLabel("Follow new entries")
                Toggle(isOn: $wrap) { Image(systemName: "text.word.spacing") }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.pink))
                    .help("Wrap long lines")
                    .accessibilityLabel("Wrap long lines")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(MemphisPalette.panel(colorScheme))
    }

    @ViewBuilder private var emptyState: some View {
        if !query.isValid {
            ContentUnavailableView {
                Label(regexError, systemImage: "exclamationmark.magnifyingglass")
            } description: {
                Text(query.isComplex ? "Simplify the pattern or switch to literal search." : "Edit the pattern to continue.")
            } actions: {
                Button("Reset Filters", action: resetFilters)
            }
        } else if filter.isFiltering {
            ProgressView("Filtering log…")
        } else if !session.entries.isEmpty {
            ContentUnavailableView {
                Label("No matching entries", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(filterDescription)
            } actions: {
                Button("Reset Filters", action: resetFilters)
            }
        } else {
            switch session.status {
            case .opening, .reading:
                ProgressView("Reading log…")
            case .failed(let message):
                ContentUnavailableView("Couldn’t read the log", systemImage: "exclamationmark.triangle",
                                       description: Text(message))
            case .watching:
                ContentUnavailableView("No log entries yet", systemImage: "text.alignleft",
                                       description: Text("The file is open and being followed."))
            case .waitingForFile:
                ContentUnavailableView("Waiting for the log file", systemImage: "clock",
                                       description: Text("LogBop will start reading when the file appears."))
            }
        }
    }

    private var regexError: String {
        query.isComplex ? "Regular expression is too complex" : "Invalid regular expression"
    }

    private var filterDescription: String {
        var filters: [String] = []
        if !query.text.isEmpty {
            let kind = query.isRegex ? "pattern" : "text"
            filters.append("\(kind) \(quotedFilter(query.text))")
        }
        if !query.logger.isEmpty {
            let kind = query.loggerIsExact ? "logger" : "logger containing"
            filters.append("\(kind) \(quotedFilter(query.logger))")
        }
        if query.levels.count < LogLevel.allCases.count {
            let levels = LogLevel.allCases.filter { query.levels.contains($0) }.map(\.label)
            filters.append(levels.isEmpty ? "no levels selected" : "levels \(levels.joined(separator: ", "))")
        }
        return filters.isEmpty ? "Adjust your search or filters." : "Active filters include \(filters.joined(separator: " and "))."
    }

    private func quotedFilter(_ value: String) -> String {
        let end = value.index(value.startIndex, offsetBy: 80, limitedBy: value.endIndex) ?? value.endIndex
        return "“\(value[..<end])\(end < value.endIndex ? "…" : "")”"
    }

    private func resetFilters() {
        var updated = query
        updated.text = ""
        updated.logger = ""
        updated.loggerIsExact = false
        updated.levels = Set(LogLevel.allCases)
        query = updated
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
            if let size = session.fileSize {
                Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .file))
                    .foregroundStyle(.secondary)
                    .help("File size")
            }
            if session.entriesPerSecond > 0.5 {
                BopMeter(rate: session.entriesPerSecond)
                Text("\(session.entriesPerSecond, specifier: "%.0f") entries/s")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("New entries per second")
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
        guard rowsAreCurrent, let selection else { return nil }
        let entries = filter.entries
        let index = LogProjection.lowerBound(entries, id: selection)
        return index < entries.count && entries[index].id == selection ? entries[index] : nil
    }

    private func refresh() {
        let entries = session.entries
        if let selection {
            let index = LogProjection.lowerBound(entries, id: selection)
            if index == entries.count || entries[index].id != selection {
                self.selection = nil
                expanded.remove(selection)
            }
        }
        if let first = entries.first?.id { expanded = expanded.filter { $0 >= first } }
        filter.update(entries, revision: session.revision, captureID: session.captureID, query: query)
    }

    private func copyEntry(_ entry: LogEntry) {
        guard rowsAreCurrent else { return }
        LogCopyCoordinator.shared.copy { entry.fullText }
    }

    private func copyContext(_ entry: LogEntry) {
        guard rowsAreCurrent else { return }
        LogCopyCoordinator.shared.copyContext(around: entry.id, in: session.entries)
    }

    private func copyEntryJSON(_ entry: LogEntry) {
        guard rowsAreCurrent else { return }
        LogCopyCoordinator.shared.copy { try? entry.jsonString() }
    }

    private var rowsAreCurrent: Bool { filter.isApplied(query, captureID: session.captureID) }

    private var canExport: Bool { rowsAreCurrent && !filter.entries.isEmpty }

    private func save() {
        guard canExport else { return }
        let entries = filter.entries
        let original = session.url
        let panel = NSSavePanel()
        panel.nameFieldStringValue = session.url.deletingPathExtension().lastPathComponent + "-filtered.log"
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let destination = panel.url else { return }
            Task { @MainActor in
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
