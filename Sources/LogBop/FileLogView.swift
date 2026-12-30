import AppKit
import LogViewerCore
import LogViewerUI
import SwiftUI

struct FileLogView: View {
    let session: FileLogSession
    @Bindable var viewState: LogViewState
    /// The window hosting this view, which owns the save panel and export
    /// alerts. `NSApp.keyWindow` can be a different window, or none. Without
    /// a host, as in previews and view tests, both run as standalone windows.
    var hostWindow: () -> NSWindow? = { nil }
    @Environment(\.colorScheme) private var colorScheme
    @State private var filter = LogFilter()
    @State private var query = LogQuery()
    @State private var selection: LogEntry.ID?
    @State private var expanded: Set<LogEntry.ID> = []
    @State private var focusRequest = 0
    @State private var pendingMatch: MatchDirection?
    @State private var showGoToTime = false
    @State private var goToTimeInput = ""
    @State private var goToTimeMessage: String?
    @State private var toast: ToastState?

    private enum MatchDirection { case next, previous }
    private struct ToastState: Equatable {
        let text: String
        let systemImage: String
    }

    var body: some View {
        VStack(spacing: 0) {
            MemphisStripe()
            controls
            Divider()
            if viewState.showsTimeline {
                LogTimelineView(filter: filter) { id in
                    if rowsAreCurrent { navigate(to: id) }
                }
                .disabled(!rowsAreCurrent)
                .background(MemphisPalette.panel(colorScheme))
                Divider()
            }
            VSplitView {
                entriesView
                    .frame(minHeight: 115, maxHeight: .infinity)
                    .layoutPriority(1)
                if let entry = inspectedEntry {
                    LogEntryInspector(entry: entry, query: $query, onClose: { selection = nil }) {
                        // Copies the text the pane shows, so it needs no current-rows guard.
                        Button("Copy Entry") { LogCopyCoordinator.shared.copy { entry.fullText } }
                    }
                    .frame(minHeight: 88, idealHeight: 170, maxHeight: .infinity)
                    .background(MemphisPalette.panel(colorScheme))
                }
            }
            Divider()
            LogStatusBar(status: session.status, visibleCount: filter.isFiltering ? nil : filter.entries.count,
                         totalCount: session.entries.count, omitsOlderEntries: session.trimmed,
                         fileSize: session.fileSize, entriesPerSecond: session.entriesPerSecond,
                         pulse: session.revision)
        }
        .environment(\.logViewerTheme, .memphis)
        .task { await session.read() }
        .onChange(of: session.revision, initial: true) { _, _ in refresh() }
        .onChange(of: query) { _, _ in
            pendingMatch = nil
            refresh()
        }
        .onChange(of: viewState.levelPresetRequest) { _, _ in
            var updated = query
            updated.levels = viewState.requestedLevelPreset.selection
            query = updated
        }
        .onChange(of: viewState.clearFiltersRequest) { _, _ in resetFilters() }
        .onChange(of: session.findNextRequest) { _, _ in requestMatch(.next) }
        .onChange(of: session.findPreviousRequest) { _, _ in requestMatch(.previous) }
        .onChange(of: session.goToTimeRequest) { _, _ in presentGoToTime() }
        .onChange(of: navigationReady) { _, ready in
            if ready, let direction = pendingMatch { requestMatch(direction) }
        }
        .onChange(of: session.captureID) { _, _ in
            selection = nil
            expanded.removeAll()
            pendingMatch = nil
            viewState.resetArrivalCount()
            refresh()
        }
        .onDisappear { filter.stop() }
        .sheet(isPresented: $showGoToTime) {
            GoToTimeSheet(input: $goToTimeInput, message: goToTimeMessage,
                          onSubmit: submitGoToTime, onCancel: { showGoToTime = false })
        }
    }

    private func presentGoToTime() {
        goToTimeInput = goToTimeReference?.timeOfDay ?? ""
        goToTimeMessage = nil
        showGoToTime = true
    }

    /// The selected structured row, or the header of the newest visible row, supplies
    /// the day for a time-only target.
    private var goToTimeReference: LogEntry? {
        if let selection, let entry = filter.displayedEntry(id: selection), entry.isStructured { return entry }
        return LogTimeNavigation.newestHeader(in: session.entries, visibleIDs: filteredIDs)
    }

    private var filteredIDs: Set<LogEntry.ID>? {
        query.isEmpty ? nil : Set(filter.entries.map(\.id))
    }

    private func submitGoToTime() {
        guard navigationReady else {
            goToTimeMessage = "The log is still filtering. Try again when the results appear."
            return
        }
        let reference = goToTimeReference?.timestamp
        guard let target = LogTimeNavigation.target(for: goToTimeInput, referenceTimestamp: reference) else {
            goToTimeMessage = "Enter a time such as 14:23, 14:23:45.123 or 30.11.2026 14:23."
            return
        }
        let visibleIDs = filteredIDs
        guard let match = LogTimeNavigation.firstID(atOrAfter: target, in: session.entries,
                                                    visibleIDs: visibleIDs) else {
            if visibleIDs?.isEmpty == true {
                goToTimeMessage = "The filter hides every entry."
            } else if let newest = LogTimeNavigation.newestHeader(in: session.entries, visibleIDs: visibleIDs) {
                goToTimeMessage = "No visible entry at or after \(goToTimeInput). The newest one is at \(newest.timeOfDay)."
            } else {
                goToTimeMessage = "This log has no parsed timestamps."
            }
            return
        }
        showGoToTime = false
        navigate(to: match)
    }

    private var entriesView: some View {
        VStack(spacing: 0) {
            entryList
            if let preview = session.preview {
                LiveTailStrip(text: preview)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let toast {
                BopToast(text: toast.text, systemImage: toast.systemImage)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toast)
    }

    private var entryList: some View {
        LogEntryList(entries: filter.entries, captureID: session.captureID, highlight: filter.highlight,
                     follow: viewState.follow && rowsAreCurrent, wrap: viewState.wrap,
                     selectedEntry: selectedEntry, textScale: viewState.textScale, showsRowSeparators: false,
                     jumpRequest: viewState.jumpRequest, focusRequest: focusRequest,
                     selection: userSelection,
                     expanded: $expanded, onCopy: copyEntry, onKeyboardCopy: copyEntry,
                     onCopyContext: rowsAreCurrent ? copyContext : nil,
                     onCopyJSON: rowsAreCurrent ? copyEntryJSON : nil,
                     onFilterLogger: {
                         guard rowsAreCurrent, !$0.isEmpty else { return }
                         var updated = query
                         updated.logger = $0
                         updated.loggerIsExact = true
                         query = updated
                     }, onFilterThread: {
                         guard rowsAreCurrent, !$0.isEmpty else { return }
                         var updated = query
                         updated.thread = $0
                         query = updated
                     }, onSearch: {
                         guard rowsAreCurrent else { return }
                         var updated = query
                         updated.text = $0
                         updated.isRegex = false
                         query = updated
                     }, onUserScrolledAway: {
                         viewState.setFollow(false, tailID: session.entries.last?.id)
                     }) {
            EmptyView()
        }
        .scrollContentBackground(.hidden)
        .background(MemphisPalette.logSurface(colorScheme))
        .disabled(!rowsAreCurrent)
        .overlay {
            if !query.isValid || filter.entries.isEmpty { emptyState }
        }
        .overlay(alignment: .bottomTrailing) {
            if !viewState.follow {
                let arrivals = viewState.missedCount(tailID: session.entries.last?.id)
                Button(action: viewState.jumpToLatest) {
                    Label(arrivals > 0 ? "\(arrivals) new \(arrivals == 1 ? "entry" : "entries")" : "Jump to Latest",
                          systemImage: "arrow.down.to.line")
                }
                .buttonStyle(MemphisProminentButtonStyle(accent: MemphisPalette.aqua,
                                                         backdrop: MemphisPalette.logSurface(colorScheme)))
                .help("Jump to the newest entry (⌘↓)")
                .accessibilityIdentifier("log-jump-to-latest")
                .padding(12)
            }
        }
    }

    /// The entry list writes this binding for user changes (click, arrow keys,
    /// Escape), so picking an older row pauses follow here rather than in
    /// `onChange(of: selection)`: Find Next, `refresh()` and capture resets
    /// assign `selection` directly and stay out of it, and the pause lands
    /// in the same update that opens the inspector, before the shortened
    /// list could pin the tail again.
    private var userSelection: Binding<LogEntry.ID?> {
        Binding(get: { selection }, set: { id in
            viewState.userDidSelect(id, displayedTailID: filter.entries.last?.id,
                                    sessionTailID: session.entries.last?.id)
            selection = id
        })
    }

    private var navigationReady: Bool {
        filter.isApplied(query, captureID: session.captureID, revision: session.revision)
    }

    private func requestMatch(_ direction: MatchDirection) {
        guard !query.text.isEmpty else {
            session.findRequest += 1
            return
        }
        guard query.isValid else { return }
        guard navigationReady else {
            pendingMatch = direction
            return
        }
        pendingMatch = nil
        guard let step = LogMatchNavigation.step(in: filter.entries, from: selection, forward: direction == .next) else {
            NSSound.beep()
            return
        }
        if step.wrapped {
            showToast(direction == .next ? "Wrapped to first match" : "Wrapped to last match",
                      systemImage: "arrow.uturn.backward")
        }
        navigate(to: step.id)
    }

    private func navigate(to id: LogEntry.ID) {
        viewState.setFollow(false, tailID: session.entries.last?.id)
        selection = id
        focusRequest += 1
    }

    /// Shows a brief, non-interactive confirmation and speaks it.
    private func showToast(_ text: String, systemImage: String) {
        let next = ToastState(text: text, systemImage: systemImage)
        toast = next
        AccessibilityNotification.Announcement(text).post()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1_200))
            if toast == next { toast = nil }
        }
    }

    /// "3 of 17" while the selection is a match, otherwise "17 matches".
    private var matchPositionText: String {
        let total = filter.entries.count
        guard !query.text.isEmpty else { return "" }
        if let selection {
            let index = LogProjection.lowerBound(filter.entries, id: selection)
            if index < total, filter.entries[index].id == selection {
                return "\(index + 1) of \(total)"
            }
        }
        return "\(total) \(total == 1 ? "match" : "matches")"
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
                if !query.text.isEmpty {
                    Text(matchPositionText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("Match position")
                }
                Toggle(isOn: $viewState.showsTimeline) { Image(systemName: "chart.bar.xaxis") }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.aqua))
                    .help("Show the log timeline to find bursts and jump to their entries")
                    .accessibilityLabel("Show Log Timeline")
                    .accessibilityIdentifier("show-log-timeline")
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
                    .fixedSize(horizontal: true, vertical: false)
                TextField("Logger", text: Binding(get: { query.logger }, set: {
                    guard $0 != query.logger else { return }
                    query.logger = $0
                    query.loggerIsExact = false
                }))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 160)
                    .help("Show entries whose logger contains this text, ignoring case")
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
                if !query.thread.isEmpty {
                    HStack(spacing: 4) {
                        Text("Thread:")
                        Text(query.thread)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 120)
                        Button {
                            query.thread = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Clear thread filter")
                    }
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(MemphisPalette.yellow.opacity(0.25), in: Capsule())
                    .help(query.thread)
                }
                Spacer()
                Toggle(isOn: Binding(get: { viewState.follow }, set: {
                    viewState.setFollow($0, tailID: session.entries.last?.id)
                })) { Image(systemName: "arrow.down.to.line") }
                    .toggleStyle(MemphisToggleStyle(accent: MemphisPalette.aqua))
                    .help("Follow new entries. Scrolling up or selecting an older row pauses follow.")
                    .accessibilityLabel("Follow new entries")
                Toggle(isOn: $viewState.wrap) { Image(systemName: "text.word.spacing") }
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
            patternProblem(regexError, hint: query.isComplex ? Self.simplifyPatternHint : "Edit the pattern to continue.")
        } else if filter.isFiltering {
            ProgressView("Filtering log…")
        } else if filter.isRegexTooSlow {
            patternProblem("Regular expression is too slow for this log", hint: Self.simplifyPatternHint)
        } else if !session.entries.isEmpty {
            ContentUnavailableView {
                Label("No matching entries", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(Self.filterDescription(for: query))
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

    private func patternProblem(_ title: String, hint: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.magnifyingglass")
        } description: {
            Text(hint)
        } actions: {
            Button("Reset Filters", action: resetFilters)
        }
    }

    private static let simplifyPatternHint = "Simplify the pattern or switch to literal search."

    private var regexError: String {
        query.isComplex ? "Regular expression is too complex" : "Invalid regular expression"
    }

    /// The empty-state sentence naming the filters that hide every entry.
    static func filterDescription(for query: LogQuery) -> String {
        var filters: [String] = []
        if !query.text.isEmpty {
            let kind = query.isRegex ? "pattern" : "text"
            filters.append("\(kind) \(quotedFilter(query.text))")
        }
        if !query.logger.isEmpty {
            let kind = query.loggerIsExact ? "logger" : "logger containing"
            filters.append("\(kind) \(quotedFilter(query.logger))")
        }
        if !query.thread.isEmpty {
            filters.append("thread \(quotedFilter(query.thread))")
        }
        if query.levels.count < LogLevel.allCases.count {
            // The unknown level's chip label is an em dash, which reads as
            // stray punctuation in a sentence. Use the level filter's spoken
            // name instead.
            let levels = LogLevel.allCases.filter { query.levels.contains($0) }
                .map { $0 == .unknown ? "Unclassified" : $0.label }
            filters.append(levels.isEmpty ? "no levels selected" : "levels \(levels.joined(separator: ", "))")
        }
        return filters.isEmpty ? "Adjust your search or filters." : "Active filters include \(filters.joined(separator: " and "))."
    }

    private static func quotedFilter(_ value: String) -> String {
        let end = value.index(value.startIndex, offsetBy: 80, limitedBy: value.endIndex) ?? value.endIndex
        return "“\(value[..<end])\(end < value.endIndex ? "…" : "")”"
    }

    private func resetFilters() {
        var updated = query
        updated.text = ""
        updated.logger = ""
        updated.loggerIsExact = false
        updated.thread = ""
        updated.levels = Set(LogLevel.allCases)
        query = updated
    }

    /// The selected row while the displayed rows apply the requested query.
    /// The list, keyboard copy and row actions use it.
    private var selectedEntry: LogEntry? {
        rowsAreCurrent ? inspectedEntry : nil
    }

    /// The selected row as displayed, which may lag a pending query. Showing
    /// it keeps the inspector, its state and the split in place while a
    /// filter edit is debounced and scanned. A capture change closes the pane
    /// by clearing `selection`, and an applied result without the row hides
    /// it through this lookup.
    private var inspectedEntry: LogEntry? {
        guard let selection else { return nil }
        return filter.displayedEntry(id: selection)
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
        guard LogCopyCoordinator.shared.copyContext(entry, in: session.entries) != nil else {
            NSSound.beep()
            return
        }
    }

    private func copyEntryJSON(_ entry: LogEntry) {
        guard rowsAreCurrent else { return }
        LogCopyCoordinator.shared.copy { try? entry.jsonString() }
    }

    private var rowsAreCurrent: Bool { filter.isApplied(query, captureID: session.captureID) }

    private var canExport: Bool { rowsAreCurrent && !filter.entries.isEmpty }

    /// The suggested export name. Unfiltered exports still get a suffix:
    /// the bare source name would only be rejected after the overwrite prompt.
    static func exportFileName(for source: URL, query: LogQuery) -> String {
        source.deletingPathExtension().lastPathComponent + (query.isEmpty ? "-export.log" : "-filtered.log")
    }

    private func save() {
        guard canExport else { return }
        let entries = filter.entries
        let original = session.url
        let hostWindow = self.hostWindow
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Self.exportFileName(for: session.url, query: query)
        let export: (NSApplication.ModalResponse) -> Void = { response in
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
                    // The window may have closed while the export ran.
                    let alert = NSAlert(error: error)
                    if let window = hostWindow() { alert.beginSheetModal(for: window, completionHandler: nil) }
                    else { alert.runModal() }
                }
            }
        }
        if let window = hostWindow() { panel.beginSheetModal(for: window, completionHandler: export) }
        else { panel.begin(completionHandler: export) }
    }
}

private struct GoToTimeSheet: View {
    @Binding var input: String
    let message: String?
    let onSubmit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Go to Time")
                .font(.headline)
            Text("Jump to the first visible entry at or after a logged time.")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("14:23:45.123", text: $input)
                .textFieldStyle(.roundedBorder)
                .onSubmit(onSubmit)
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Go", action: onSubmit)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

private enum ExportError: LocalizedError {
    case sourceFile

    var errorDescription: String? { "Choose a different file for the export." }
}
