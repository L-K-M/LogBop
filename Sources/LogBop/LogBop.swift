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
private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    private var logWindows: [URL: LogWindow] = [:]
    private var welcome: NSWindow?
    private var cascadePoint = NSPoint.zero
    private var recentMenu: NSMenu?
    private let recentKey = "LogBopRecentLogPaths"
    private let recentLimit = 10

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        if logWindows.isEmpty { showWelcome(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL { showLog(url) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            if let window = logWindows.values.first {
                window.deminiaturize(nil)
                window.makeKeyAndOrderFront(nil)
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

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(find(_:)) || NSApp.keyWindow is LogWindow
    }

    private func showLog(_ url: URL) {
        let url = url.standardizedFileURL
        noteRecent(url)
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
        welcome?.close()
    }

    @objc private func showWelcome(_ sender: Any?) {
        if let welcome { welcome.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: MemphisWelcome.size),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "LogBop"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: MemphisWelcome(
            openFiles: { [weak self] in self?.chooseLogFiles() },
            openLocation: { [weak self] destination in self?.openLocation(destination) }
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
        let recentItem = file.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Open Recent")
        recentItem.submenu = menu
        menu.delegate = self
        recentMenu = menu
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

    // MARK: Recent logs

    private func recentPaths() -> [String] {
        UserDefaults.standard.stringArray(forKey: recentKey) ?? []
    }

    private func noteRecent(_ url: URL) {
        let path = url.path
        var paths = recentPaths().filter { $0 != path }
        paths.insert(path, at: 0)
        if paths.count > recentLimit { paths.removeLast(paths.count - recentLimit) }
        UserDefaults.standard.set(paths, forKey: recentKey)
    }

    private func removeRecent(_ url: URL) {
        UserDefaults.standard.set(recentPaths().filter { $0 != url.path }, forKey: recentKey)
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let paths = recentPaths()
        guard !paths.isEmpty else {
            menu.addItem(withTitle: "No Recent Logs", action: nil, keyEquivalent: "").isEnabled = false
            return
        }
        for path in paths {
            let url = URL(fileURLWithPath: path)
            let item = menu.addItem(withTitle: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.toolTip = path
            item.isEnabled = FileManager.default.isReadableFile(atPath: url.resolvingSymlinksInPath().path)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Clear Menu", action: #selector(clearRecents(_:)), keyEquivalent: "").target = self
    }

    @objc private func openRecent(_ sender: Any?) {
        guard let url = (sender as? NSMenuItem)?.representedObject as? URL else { return }
        guard FileManager.default.isReadableFile(atPath: url.resolvingSymlinksInPath().path) else {
            removeRecent(url)
            let alert = NSAlert()
            alert.messageText = "The log file is no longer readable"
            alert.informativeText = url.path
            if let welcome { alert.beginSheetModal(for: welcome, completionHandler: nil) } else { alert.runModal() }
            return
        }
        showLog(url)
    }

    @objc private func clearRecents(_ sender: Any?) {
        UserDefaults.standard.removeObject(forKey: recentKey)
    }
}

@MainActor
private final class LogWindow: NSWindow {
    let session: FileLogSession

    init(url: URL) {
        session = FileLogSession(url: url)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 660),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = url.lastPathComponent
        subtitle = url.deletingLastPathComponent().path
        representedURL = url
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 655, height: 370)
        contentView = NSHostingView(rootView: FileLogView(session: session))
    }
}
