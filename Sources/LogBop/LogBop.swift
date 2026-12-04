import AppKit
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
private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSDraggingDestination {
    private var logWindows: [URL: LogWindow] = [:]
    private var welcome: NSWindow?
    private var cascadePoint: NSPoint?
    private let recentFiles = RecentLogFiles()
    private lazy var recentFilesMenu = RecentFilesMenu(
        recentFiles: recentFiles,
        isOpen: { [weak self] url in self?.logWindows[url] != nil },
        open: { [weak self] url in self?.openLogs([url], from: .recent) },
        // Cleared files leave the history, so their window frames go too.
        didClear: { [weak self] in self?.forgetStaleWindowFrames() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        // Catches frames saved before pruning existed and frames re-saved by
        // windows that stayed open through Clear Menu.
        forgetStaleWindowFrames()
        if logWindows.isEmpty { showWelcome(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        openLogs(urls, from: .explicitFile)
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        recentFilesMenu.makeDockMenu()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            if logWindows.isEmpty {
                showWelcome(nil)
            } else {
                for window in logWindows.values.sorted(by: { $0.session.url.path < $1.session.url.path }) {
                    window.deminiaturize(nil)
                    window.makeKeyAndOrderFront(nil)
                }
            }
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? LogWindow {
            logWindows.removeValue(forKey: window.session.url)
            if logWindows.isEmpty { cascadePoint = nil }
        } else if notification.object as? NSWindow === welcome {
            welcome = nil
        }
    }

    @objc private func openFiles(_ sender: Any?) {
        chooseLogFiles()
    }

    private func chooseLogFiles(in directory: URL? = nil) {
        let panel = NSOpenPanel()
        if let directory { panel.directoryURL = directory }
        panel.message = "Choose one or more log files."
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            self?.openLogs(panel.urls, from: .explicitFile)
        }
    }

    @discardableResult
    private func openLogs(_ urls: [URL], from source: LogOpenRequest.Source) -> Bool {
        var openedFile = false
        var folderToBrowse: URL?
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL
            if source != .folderShortcut, logWindows[path] != nil {
                showLog(path)
                openedFile = true
                continue
            }
            switch LogOpenRequest.resolve(path, from: source) {
            case .follow(let file):
                showLog(file)
                openedFile = true
            case .browse(let folder):
                // A multi-item drop can include several folders. One file
                // picker starts in the first one.
                if folderToBrowse == nil { folderToBrowse = folder }
            case nil:
                if source == .recent { showUnavailableRecentFile(path) }
            }
        }
        if let folderToBrowse { chooseLogFiles(in: folderToBrowse) }
        return openedFile || folderToBrowse != nil
    }

    func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) ? .copy : []
    }

    func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        return openLogs(urls, from: .drop)
    }

    @objc private func find(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.session.findRequest += 1
    }

    @objc private func findNext(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.session.findNextRequest += 1
    }

    @objc private func findPrevious(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.session.findPreviousRequest += 1
    }

    @objc private func goToTime(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.session.goToTimeRequest += 1
    }

    @objc private func toggleFollow(_ sender: Any?) {
        guard let window = NSApp.keyWindow as? LogWindow else { return }
        window.viewState.setFollow(!window.viewState.follow, tailID: window.session.entries.last?.id)
    }

    @objc private func toggleWrap(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.wrap.toggle()
    }

    @objc private func toggleTimeline(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.showsTimeline.toggle()
    }

    @objc private func jumpToLatest(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.jumpToLatest()
    }

    @objc private func increaseTextSize(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.increaseTextSize()
    }

    @objc private func decreaseTextSize(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.decreaseTextSize()
    }

    @objc private func resetTextSize(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.resetTextSize()
    }

    @objc private func applyLevelPreset(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let preset = item.representedObject as? LevelPreset,
              let window = NSApp.keyWindow as? LogWindow else { return }
        window.viewState.applyLevelPreset(preset)
    }

    @objc private func clearFilters(_ sender: Any?) {
        (NSApp.keyWindow as? LogWindow)?.viewState.requestClearFilters()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let window = NSApp.keyWindow as? LogWindow
        switch menuItem.action {
        case #selector(find(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)), #selector(goToTime(_:)),
             #selector(jumpToLatest(_:)):
            return window != nil
        case #selector(increaseTextSize(_:)):
            return window?.viewState.canIncreaseTextSize == true
        case #selector(decreaseTextSize(_:)):
            return window?.viewState.canDecreaseTextSize == true
        case #selector(resetTextSize(_:)):
            return window?.viewState.isActualTextSize == false
        case #selector(toggleFollow(_:)):
            menuItem.state = window?.viewState.follow == true ? .on : .off
            return window != nil
        case #selector(toggleWrap(_:)):
            menuItem.state = window?.viewState.wrap == true ? .on : .off
            return window != nil
        case #selector(toggleTimeline(_:)):
            menuItem.state = window?.viewState.showsTimeline == true ? .on : .off
            return window != nil
        case #selector(applyLevelPreset(_:)), #selector(clearFilters(_:)):
            return window != nil
        default:
            return true
        }
    }

    private func showLog(_ url: URL) {
        recentFiles.record(url)
        // Recording can evict the oldest path. Prune once this window counts
        // as open, so its own frame survives even if the path wasn't recorded.
        defer { forgetStaleWindowFrames() }
        if let window = logWindows[url] {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = LogWindow(url: url)
        window.delegate = self
        cascadePoint = window.restoreOrPlace(cascadingFrom: cascadePoint)
        logWindows[url] = window
        window.makeKeyAndOrderFront(nil)
        welcome?.close()
    }

    @objc private func showWelcome(_ sender: Any?) {
        if let welcome {
            welcome.deminiaturize(nil)
            welcome.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: MemphisWelcome.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "LogBop"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: MemphisWelcome(
            openFiles: { [weak self] in self?.chooseLogFiles() },
            openLocation: { [weak self] destination in self?.openLocation(destination) },
            openDroppedFiles: { [weak self] urls in self?.openLogs(urls, from: .drop) }
        ))
        window.contentMinSize = MemphisWelcome.minimumSize
        window.center()
        window.makeKeyAndOrderFront(nil)
        welcome = window
    }

    private func openLocation(_ destination: LogLocation.Destination) {
        switch destination {
        case .file(let url):
            openLogs([url], from: .explicitFile)
        case .folder(let url):
            openLogs([url], from: .folderShortcut)
        case .console:
            let workspace = NSWorkspace.shared
            if let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.Console"), workspace.open(url) { return }
            let alert = NSAlert()
            alert.messageText = "Couldn’t open Console"
            if let welcome { alert.beginSheetModal(for: welcome, completionHandler: nil) }
            else { alert.runModal() }
        }
    }

    /// Removes saved frames of files that are neither recent nor open, so a
    /// path that leaves the history also leaves defaults.
    private func forgetStaleWindowFrames() {
        for name in recentFiles.staleWindowFrameNames(keepingOpen: Set(logWindows.keys)) {
            NSWindow.removeFrame(usingName: name)
        }
    }

    private func showUnavailableRecentFile(_ url: URL) {
        recentFiles.remove(url)
        forgetStaleWindowFrames()
        let alert = NSAlert()
        alert.messageText = "The recent log file is unavailable"
        alert.informativeText = url.path
        if let window = NSApp.keyWindow { alert.beginSheetModal(for: window, completionHandler: nil) }
        else { alert.runModal() }
    }

    private func installMenus() {
        let bar = NSMenu()
        NSApp.mainMenu = bar
        let app = submenu("LogBop", in: bar)
        app.addItem(withTitle: "About LogBop", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide LogBop", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit LogBop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu("File", in: bar)
        file.addItem(withTitle: "Open…", action: #selector(openFiles(_:)), keyEquivalent: "o").target = self
        let recent = submenu("Open Recent", in: file)
        recent.delegate = recentFilesMenu
        recentFilesMenu.menuNeedsUpdate(recent)
        let locations = file.addItem(withTitle: "Log Locations", action: #selector(showWelcome(_:)), keyEquivalent: "o")
        locations.keyEquivalentModifierMask = [.command, .shift]
        locations.target = self
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = submenu("Edit", in: bar)
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let findMenu = submenu("Find", in: edit)
        findMenu.addItem(withTitle: "Find…", action: #selector(find(_:)), keyEquivalent: "f").target = self
        findMenu.addItem(withTitle: "Find Next", action: #selector(findNext(_:)), keyEquivalent: "g").target = self
        let previous = findMenu.addItem(withTitle: "Find Previous", action: #selector(findPrevious(_:)), keyEquivalent: "g")
        previous.keyEquivalentModifierMask = [.command, .shift]
        previous.target = self
        findMenu.addItem(withTitle: "Go to Time…", action: #selector(goToTime(_:)), keyEquivalent: "l").target = self

        let view = submenu("View", in: bar)
        let follow = view.addItem(withTitle: "Follow New Entries", action: #selector(toggleFollow(_:)), keyEquivalent: "f")
        follow.keyEquivalentModifierMask = [.command, .shift]
        follow.target = self
        let wrap = view.addItem(withTitle: "Wrap Long Lines", action: #selector(toggleWrap(_:)), keyEquivalent: "w")
        wrap.keyEquivalentModifierMask = [.command, .shift]
        wrap.target = self
        view.addItem(withTitle: "Show Log Timeline", action: #selector(toggleTimeline(_:)), keyEquivalent: "").target = self
        let levels = submenu("Levels", in: view)
        for preset in LevelPreset.allCases {
            let item = levels.addItem(withTitle: preset.title, action: #selector(applyLevelPreset(_:)),
                                      keyEquivalent: preset.keyEquivalent)
            item.keyEquivalentModifierMask = .command
            item.target = self
            item.representedObject = preset
        }
        levels.addItem(.separator())
        levels.addItem(withTitle: "Clear Filters", action: #selector(clearFilters(_:)), keyEquivalent: "6").target = self
        view.addItem(.separator())
        let arrow = UnicodeScalar(NSDownArrowFunctionKey).map(String.init) ?? ""
        view.addItem(withTitle: "Jump to Latest", action: #selector(jumpToLatest(_:)), keyEquivalent: arrow).target = self
        view.addItem(.separator())
        view.addItem(withTitle: "Increase Text Size", action: #selector(increaseTextSize(_:)), keyEquivalent: "+").target = self
        view.addItem(withTitle: "Decrease Text Size", action: #selector(decreaseTextSize(_:)), keyEquivalent: "-").target = self
        view.addItem(withTitle: "Actual Text Size", action: #selector(resetTextSize(_:)), keyEquivalent: "0").target = self

        let window = submenu("Window", in: bar)
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        let help = submenu("Help", in: bar)
        help.addItem(withTitle: "LogBop Help", action: #selector(showHelp(_:)), keyEquivalent: "?").target = self
        NSApp.helpMenu = help
    }

    @objc private func showHelp(_ sender: Any?) {
        guard let url = URL(string: "https://github.com/L-K-M/LogBop#logbop") else { return }
        NSWorkspace.shared.open(url)
    }

    private func submenu(_ name: String, in bar: NSMenu) -> NSMenu {
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: name)
        item.submenu = menu
        bar.addItem(item)
        return menu
    }
}

@MainActor
private final class LogWindow: NSWindow {
    let session: FileLogSession
    let viewState = LogViewState()

    init(url: URL) {
        session = FileLogSession(url: url)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 660),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = url.lastPathComponent
        // The footer no longer repeats the path. The subtitle names the folder
        // compactly, and the proxy icon's menu keeps the full path.
        subtitle = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        representedURL = url
        isReleasedWhenClosed = false
        registerForDraggedTypes([.fileURL])
        contentMinSize = NSSize(width: 655, height: 370)
        contentView = NSHostingView(rootView: FileLogView(session: session, viewState: viewState,
                                                          hostWindow: { [weak self] in self }))
    }

    func restoreOrPlace(cascadingFrom point: NSPoint?) -> NSPoint {
        let name = RecentLogFiles.windowFrameName(for: session.url)
        let nextPoint: NSPoint
        if setFrameUsingName(name) {
            if let screen {
                setFrame(constrainFrameRect(frame, to: screen), display: false)
            } else {
                center()
            }
            nextPoint = cascadeTopLeft(from: .zero)
        } else if let point {
            nextPoint = cascadeTopLeft(from: point)
        } else {
            center()
            nextPoint = cascadeTopLeft(from: .zero)
        }
        setFrameAutosaveName(name)
        return nextPoint
    }
}
