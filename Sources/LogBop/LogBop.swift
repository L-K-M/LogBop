import AppKit
import LogViewerUI
import SwiftUI

@main
struct LogBop {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var logWindows: [URL: LogWindow] = [:]
    private var welcome: NSWindow?
    private var cascadePoint = NSPoint.zero
    /// Recently opened log paths, newest first, capped and user-clearable.
    private var recentURLs: [URL] = RecentLogs.load()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        if logWindows.isEmpty { showWelcome(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        RecentLogs.save(recentURLs)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL { showLog(url) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            if let window = logWindows.values.first {
                window.deminiaturize(nil)
                window.makeKeyAndOrderFront(nil)
            } else if let welcome {
                // Same deminiaturization a log window gets, or clicking the Dock
                // icon raises a welcome window that stays minimized.
                welcome.deminiaturize(nil)
                welcome.makeKeyAndOrderFront(nil)
            } else {
                showWelcome(nil)
            }
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? LogWindow {
            logWindows.removeValue(forKey: window.session.url)
            if logWindows.isEmpty { cascadePoint = .zero }
        } else if notification.object as? NSWindow === welcome {
            welcome = nil
        }
    }

    @objc private func openFiles(_ sender: Any?) {
        chooseLogFiles()
    }

    @objc private func openRecent(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let url = item.representedObject as? URL else { return }
        showLog(url)
    }

    @objc private func clearRecent(_ sender: Any?) {
        recentURLs.removeAll()
        RecentLogs.save(recentURLs)
        installMenus()
    }

    private func chooseLogFiles(in directory: URL? = nil) {
        let panel = NSOpenPanel()
        if let directory { panel.directoryURL = directory }
        panel.message = "Choose one or more log files."
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            for url in panel.urls { self?.showLog(url) }
        }
    }

    @objc private func find(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.session.findRequest += 1
    }

    /// Opens a dropped or recent file through the same path as File → Open.
    func openDroppedFiles(_ urls: [URL]) {
        for url in urls where url.isFileURL { showLog(url) }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let window = NSApp.keyWindow as? LogWindow else {
            // View and Find commands need a focused log window; the rest of the
            // menu stays enabled so the welcome window and Finder stay usable.
            let logWindowOnly: [Selector] = [#selector(toggleFollow(_:)), #selector(toggleWrap(_:)),
                                            #selector(jumpToLatest(_:)), #selector(biggerText(_:)),
                                            #selector(smallerText(_:)), #selector(actualTextSize(_:)),
                                            #selector(find(_:))]
            guard let action = menuItem.action else { return true }
            return !logWindowOnly.contains(action)
        }
        switch menuItem.action {
        case #selector(toggleFollow(_:)):
            menuItem.state = window.viewState.follow ? .on : .off
        case #selector(toggleWrap(_:)):
            menuItem.state = window.viewState.wrap ? .on : .off
        default: break
        }
        return true
    }

    @objc private func toggleFollow(_ sender: Any?) {
        guard let window = NSApp.keyWindow as? LogWindow else { return }
        window.viewState.setFollow(!window.viewState.follow, tailID: window.session.entries.last?.id)
    }

    @objc private func toggleWrap(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.wrap.toggle()
    }

    @objc private func jumpToLatest(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.jumpToLatest()
    }


    @objc private func biggerText(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.zoom(by: 1.15)
    }

    @objc private func smallerText(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.zoom(by: 1 / 1.15)
    }

    @objc private func actualTextSize(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.resetTextSize()
    }

    private func showLog(_ url: URL) {
        let url = url.standardizedFileURL
        if let window = logWindows[url] {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = LogWindow(url: url)
        window.delegate = self
        cascadePoint = window.cascadeTopLeft(from: cascadePoint)
        logWindows[url] = window
        window.makeKeyAndOrderFront(nil)
        noteRecent(url)
        welcome?.close()
    }

    /// Records a successful open and refreshes the File menu so the Open Recent
    /// submenu stays in step.
    private func noteRecent(_ url: URL) {
        let standardized = url.standardizedFileURL
        recentURLs.removeAll { $0 == standardized }
        recentURLs.insert(standardized, at: 0)
        if recentURLs.count > RecentLogs.limit { recentURLs.removeLast(recentURLs.count - RecentLogs.limit) }
        RecentLogs.save(recentURLs)
        NSDocumentController.shared.noteNewRecentDocumentURL(standardized)
        installMenus()
    }

    private func recentItem(title: String, keyEquivalent: String, url: URL?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: url == nil ? #selector(clearRecent(_:)) : #selector(openRecent(_:)),
                              keyEquivalent: keyEquivalent)
        item.target = self
        item.representedObject = url
        item.toolTip = url?.path
        return item
    }

    private func recentMenuItems() -> [NSMenuItem] {
        guard !recentURLs.isEmpty else {
            let item = NSMenuItem(title: "No Recent Logs", action: nil, keyEquivalent: "")
            item.isEnabled = false
            return [item]
        }
        var items = recentURLs.prefix(RecentLogs.limit).enumerated().map { index, url in
            recentItem(title: url.lastPathComponent, keyEquivalent: index < 9 ? "\(index + 1)" : "", url: url)
        }
        items.append(.separator())
        items.append(recentItem(title: "Clear Menu", keyEquivalent: "", url: nil))
        return items
    }

    @objc private func showWelcome(_ sender: Any?) {
        if let welcome {
            welcome.deminiaturize(nil)
            welcome.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: MemphisWelcome.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.contentMinSize = NSSize(width: 520, height: 420)
        window.title = "LogBop"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = WelcomeHostingView(rootView: MemphisWelcome(
            openFiles: { [weak self] in self?.chooseLogFiles() },
            openLocation: { [weak self] destination in self?.openLocation(destination) },
            openDropped: { [weak self] urls in self?.openDroppedFiles(urls) }
        ))
        window.center()
        window.makeKeyAndOrderFront(nil)
        welcome = window
    }

    private func openLocation(_ destination: LogLocation.Destination) {
        switch destination {
        case .file(let url):
            showLog(url)
        case .folder(let url):
            chooseLogFiles(in: url)
        case .console:
            let workspace = NSWorkspace.shared
            if let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.Console"), workspace.open(url) { return }
            let alert = NSAlert()
            alert.messageText = "Couldn’t open Console"
            if let welcome { alert.beginSheetModal(for: welcome, completionHandler: nil) }
            else { alert.runModal() }
        }
    }

    private func installMenus() {
        let bar = NSMenu()
        NSApp.mainMenu = bar
        let app = submenu("LogBop", in: bar)
        app.addItem(withTitle: "About LogBop", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit LogBop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu("File", in: bar)
        file.addItem(withTitle: "Open…", action: #selector(openFiles(_:)), keyEquivalent: "o").target = self
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recentSubmenu = NSMenu(title: "Open Recent")
        for item in recentMenuItems() { recentSubmenu.addItem(item) }
        recent.submenu = recentSubmenu
        file.addItem(recent)
        let locations = file.addItem(withTitle: "Log Locations", action: #selector(showWelcome(_:)), keyEquivalent: "o")
        locations.keyEquivalentModifierMask = [.command, .shift]
        locations.target = self
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let view = submenu("View", in: bar)
        let followItem = view.addItem(withTitle: "Follow New Entries", action: #selector(toggleFollow(_:)), keyEquivalent: "f")
        followItem.keyEquivalentModifierMask = [.command, .option]
        followItem.target = self
        let wrapItem = view.addItem(withTitle: "Wrap Long Lines", action: #selector(toggleWrap(_:)), keyEquivalent: "w")
        wrapItem.keyEquivalentModifierMask = [.command, .option]
        wrapItem.target = self
        view.addItem(.separator())
        let jump = view.addItem(withTitle: "Jump to Latest", action: #selector(jumpToLatest(_:)), keyEquivalent: "")
        jump.keyEquivalent = String(UnicodeScalar(NSDownArrowFunctionKey)!)
        jump.keyEquivalentModifierMask = [.command]
        jump.target = self
        view.addItem(.separator())
        let bigger = view.addItem(withTitle: "Bigger Text", action: #selector(biggerText(_:)), keyEquivalent: "+")
        bigger.target = self
        let smaller = view.addItem(withTitle: "Smaller Text", action: #selector(smallerText(_:)), keyEquivalent: "-")
        smaller.target = self
        let actual = view.addItem(withTitle: "Actual Size", action: #selector(actualTextSize(_:)), keyEquivalent: "0")
        actual.target = self

        let edit = submenu("Edit", in: bar)
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Find…", action: #selector(find(_:)), keyEquivalent: "f").target = self

        let window = submenu("Window", in: bar)
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
    }

    private func submenu(_ name: String, in bar: NSMenu) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: name)
        item.submenu = menu
        bar.addItem(item)
        return menu
    }
}

@MainActor
private final class LogWindow: NSWindow {
    let session: FileLogSession
    let viewState: LogViewState

    init(url: URL) {
        session = FileLogSession(url: url)
        viewState = LogViewState()
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 660),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = url.lastPathComponent
        subtitle = url.deletingLastPathComponent().path
        representedURL = url
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 655, height: 370)
        contentView = DropTargetHostingView(rootView: FileLogView(session: session, viewState: viewState))
    }
}

/// Hosting view for the welcome window that accepts dropped log files.
@MainActor
private final class WelcomeHostingView: NSHostingView<MemphisWelcome> {}

/// Hosting view that accepts dropped log files, so a file can be dropped
/// anywhere over the window instead of going through the picker.
@MainActor
private final class DropTargetHostingView: NSHostingView<FileLogView> {
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        accepts(sender) ? .copy : []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard accepts(sender), let urls = sender.draggingPasteboard
            .readObjects(forClasses: [NSURL.self], options: nil)?.compactMap({ $0 as? URL }), !urls.isEmpty else {
            return false
        }
        (NSApp.delegate as? AppDelegate)?.openDroppedFiles(urls.filter(\.isFileURL))
        return true
    }

    private func accepts(_ sender: any NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: nil)
    }
}

/// A capped, user-clearable list of recently opened logs.
private enum RecentLogs {
    static let limit = 10
    private static let key = "recentLogPaths"

    static func load() -> [URL] {
        (UserDefaults.standard.array(forKey: key) as? [String])?
            .map { URL(fileURLWithPath: $0) } ?? []
    }

    static func save(_ urls: [URL]) {
        UserDefaults.standard.set(urls.map(\.path), forKey: key)
    }
}
