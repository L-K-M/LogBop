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

    @discardableResult
    func copyContext(around id: LogEntry.ID, in entries: [LogEntry]) -> Task<Void, Never>? {
        let index = LogProjection.lowerBound(entries, id: id)
        guard index < entries.count, entries[index].id == id else { return nil }
        let contextCount = 5
        let start = max(0, index - contextCount)
        let end = min(entries.count, index + contextCount + 1)
        return copyEntries(entries[start..<end])
    }
}
