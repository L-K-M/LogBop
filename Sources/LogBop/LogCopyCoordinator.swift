import AppKit
import LogViewerCore

@MainActor
final class LogCopyCoordinator {
    static let shared = LogCopyCoordinator(pasteboard: .general)

    private let pasteboard: NSPasteboard
    private var formatter: Task<String?, Never>?
    private var generation = UUID()

    init(pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    @discardableResult
    func copy(format: @escaping @Sendable () async -> String?) -> Task<Void, Never> {
        formatter?.cancel()
        let request = UUID()
        generation = request
        let pasteboardVersion = pasteboard.changeCount
        let formatter = Task<String?, Never>.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil }
            return await format()
        }
        self.formatter = formatter

        return Task { [weak self] in
            let text = await formatter.value
            guard let self, generation == request else { return }
            self.formatter = nil
            // Native text controls can copy directly, outside this coordinator.
            guard !formatter.isCancelled, pasteboard.changeCount == pasteboardVersion, let text else { return }
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }
    }

    @discardableResult
    func copyEntries<Entries: Sequence & Sendable>(_ entries: Entries) -> Task<Void, Never> where Entries.Element == LogEntry {
        copy {
            var text = ""
            var separator = ""
            for entry in entries {
                guard !Task.isCancelled else { return nil }
                text.append(separator)
                text.append(entry.fullText)
                separator = "\n"
            }
            return text
        }
    }

    /// Copies the clicked entry with up to five entries of surrounding context.
    ///
    /// The clicked row can be older than the retained history: a publication
    /// may evict it between the menu opening and the action running. Capture IDs
    /// are consecutive and eviction only removes the front, so an evicted entry
    /// is copied first, followed by its surviving successors up to five IDs
    /// later. A missing ID inside the retained range returns nil.
    @discardableResult
    func copyContext(_ entry: LogEntry, in entries: [LogEntry]) -> Task<Void, Never>? {
        let index = LogProjection.lowerBound(entries, id: entry.id)
        if index < entries.count, entries[index].id == entry.id {
            let contextCount = 5
            let start = max(0, index - contextCount)
            let end = min(entries.count, index + contextCount + 1)
            return copyEntries(entries[start..<end])
        }
        guard let first = entries.first, entry.id < first.id else { return nil }
        let limit = entry.id + 5
        return copyEntries([entry] + entries.prefix { $0.id <= limit })
    }
}
