import AppKit

/// Builds File ▸ Open Recent and the Dock menu from the same recent-file list.
///
/// Populating checks each closed recent file with `isAvailable`, which
/// touches the filesystem on the main thread and can block on an unreachable
/// network volume.
@MainActor
final class RecentFilesMenu: NSObject, NSMenuDelegate {
    private let recentFiles: RecentLogFiles
    private let isOpen: (URL) -> Bool
    private let isAvailable: (URL) -> Bool
    private let open: (URL) -> Void
    private let didClear: () -> Void

    /// - Parameters:
    ///   - isOpen: Whether a window already shows the file; open files are listed without probing.
    ///   - isAvailable: Whether a closed recent file can still be opened.
    ///   - open: Opens a chosen recent file.
    ///   - didClear: Runs after Clear Menu empties the history, so the app can forget what it
    ///     keeps for those files.
    init(
        recentFiles: RecentLogFiles,
        isOpen: @escaping (URL) -> Bool,
        isAvailable: @escaping (URL) -> Bool = { LogOpenRequest.resolve($0, from: .recent) != nil },
        open: @escaping (URL) -> Void,
        didClear: @escaping () -> Void = {}
    ) {
        self.recentFiles = recentFiles
        self.isOpen = isOpen
        self.isAvailable = isAvailable
        self.open = open
        self.didClear = didClear
    }

    /// Returns a freshly populated menu for `applicationDockMenu(_:)`.
    func makeDockMenu() -> NSMenu {
        let menu = NSMenu(title: "Open Recent")
        populate(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populate(menu)
    }

    // Without this answer AppKit populates the menu, and so probes every
    // recent file, for each shortcut that reaches File, such as ⌘F or ⌘G.
    // Recent items have no key equivalents, so there is never a match.
    func menuHasKeyEquivalent(
        _ menu: NSMenu,
        for event: NSEvent,
        target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool {
        false
    }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        let saved = recentFiles.urls
        let available = saved.filter { url in isOpen(url) || isAvailable(url) }
        if available.isEmpty {
            let title = saved.isEmpty ? "No Recent Files" : "No Recent Files Available"
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
        }
        for url in available {
            let item = menu.addItem(withTitle: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            item.representedObject = url
            item.toolTip = url.path
            item.target = self
        }
        if !saved.isEmpty {
            menu.addItem(.separator())
            menu.addItem(withTitle: "Clear Menu", action: #selector(clearRecentFiles(_:)), keyEquivalent: "").target = self
        }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        open(url)
    }

    @objc private func clearRecentFiles(_ sender: Any?) {
        recentFiles.clear()
        didClear()
    }
}
