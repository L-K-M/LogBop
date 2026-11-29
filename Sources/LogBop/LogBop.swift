import AppKit
import Observation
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
        switch menuItem.action {
        case #selector(find(_:)):
            return NSApp.keyWindow is LogWindow
        case #selector(toggleFollow(_:)):
            menuItem.state = (NSApp.keyWindow as? LogWindow)?.state.follow == true ? .on : .off
            return NSApp.keyWindow is LogWindow
        case #selector(toggleWrap(_:)):
            menuItem.state = (NSApp.keyWindow as? LogWindow)?.state.wrap == true ? .on : .off
            return NSApp.keyWindow is LogWindow
        case #selector(jumpToLatest(_:)):
            return NSApp.keyWindow is LogWindow
        default:
            return true
        }
    }

    @objc private func toggleFollow(_ sender: NSMenuItem) {
        guard let window = NSApp.keyWindow as? LogWindow else { return }
        window.state.follow.toggle()
        sender.state = window.state.follow ? .on : .off
    }

    @objc private func toggleWrap(_ sender: NSMenuItem) {
        guard let window = NSApp.keyWindow as? LogWindow else { return }
        window.state.wrap.toggle()
        sender.state = window.state.wrap ? .on : .off
    }

    @objc private func jumpToLatest(_ sender: Any?) {
        guard let window = NSApp.keyWindow as? LogWindow else { return }
        window.state.follow = true
        window.state.jumpToLatestRequest += 1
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

        let view = submenu("View", in: bar)
        let follow = view.addItem(withTitle: "Follow New Entries", action: #selector(toggleFollow(_:)), keyEquivalent: "f")
        follow.keyEquivalentModifierMask = [.command, .shift]
        follow.target = self
        let wrap = view.addItem(withTitle: "Wrap Long Lines", action: #selector(toggleWrap(_:)), keyEquivalent: "w")
        wrap.keyEquivalentModifierMask = [.command, .shift]
        wrap.target = self
        view.addItem(.separator())
        let jump = view.addItem(withTitle: "Jump to Latest", action: #selector(jumpToLatest(_:)), keyEquivalent: "j")
        jump.keyEquivalentModifierMask = [.command, .shift]
        jump.target = self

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
    let state = LogWindowState()

    init(url: URL) {
        session = FileLogSession(url: url)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 660),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = url.lastPathComponent
        subtitle = url.deletingLastPathComponent().path
        representedURL = url
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 655, height: 370)
        contentView = NSHostingView(rootView: FileLogView(session: session, state: state))
    }
}

/// Per-window view state that the app menu can reach without walking the view tree.
@MainActor @Observable
final class LogWindowState {
    var follow = true
    var wrap = true
    var jumpToLatestRequest = 0
}
