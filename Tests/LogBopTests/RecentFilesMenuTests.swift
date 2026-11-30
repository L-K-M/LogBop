import AppKit
import XCTest
@testable import LogBop

@MainActor
final class RecentFilesMenuTests: XCTestCase {
    private final class FindTarget: NSObject {
        private(set) var finds = 0

        @objc func find(_ sender: Any?) {
            finds += 1
        }
    }

    private final class PopulationSpy: NSObject, NSMenuDelegate {
        private(set) var updates = 0

        func menuNeedsUpdate(_ menu: NSMenu) {
            updates += 1
        }
    }

    private var defaults: UserDefaults?
    private var suite = ""

    override func setUp() async throws {
        _ = NSApplication.shared
        suite = "LogBopRecentFilesMenuTests." + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults?.removePersistentDomain(forName: suite)
    }

    private func recentFiles(_ paths: [String]) throws -> RecentLogFiles {
        let recent = RecentLogFiles(defaults: try XCTUnwrap(defaults))
        // `record` puts each path first, so record oldest first.
        for path in paths.reversed() { recent.record(URL(fileURLWithPath: path)) }
        return recent
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "---" : $0.title }
    }

    func testShortcutsReachLaterMenusWithoutProbingRecentFiles() throws {
        var probes: [URL] = []
        let recentMenu = RecentFilesMenu(
            recentFiles: try recentFiles(["/tmp/logbop-menu-recent.log"]),
            isOpen: { _ in false },
            isAvailable: { probes.append($0); return true },
            open: { _ in }
        )

        // File precedes Edit in the menu bar, so ⌘F passes Open Recent first.
        let bar = NSMenu()
        let file = NSMenu(title: "File")
        let recent = NSMenu(title: "Open Recent")
        recent.delegate = recentMenu
        file.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "").submenu = recent
        // A delegated menu without the opt-out shows that this event takes
        // the populating path, so the probe assertion below is meaningful.
        let control = NSMenu(title: "Control")
        let spy = PopulationSpy()
        control.delegate = spy
        file.addItem(withTitle: "Control", action: nil, keyEquivalent: "").submenu = control
        bar.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
        let edit = NSMenu(title: "Edit")
        let target = FindTarget()
        edit.addItem(withTitle: "Find…", action: #selector(FindTarget.find(_:)), keyEquivalent: "f").target = target
        bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit

        // AppKit populates delegated menus only while matching an event backed
        // by a Carbon event, as keyboard input is. `NSEvent.keyEvent(with:…)`
        // skips that path, so build the event from a CGEvent instead.
        let keyDown = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: true)) // kVK_ANSI_F
        keyDown.flags = .maskCommand
        let event = try XCTUnwrap(NSEvent(cgEvent: keyDown))

        XCTAssertTrue(bar.performKeyEquivalent(with: event))
        XCTAssertEqual(target.finds, 1)
        XCTAssertGreaterThan(spy.updates, 0)
        XCTAssertEqual(probes, [])
    }

    func testListsOpenAndAvailableFilesAndDockMenuMatches() throws {
        let open = URL(fileURLWithPath: "/tmp/logbop-menu-open.log")
        let available = URL(fileURLWithPath: "/tmp/logbop-menu-available.log")
        let missing = URL(fileURLWithPath: "/tmp/logbop-menu-missing.log")
        var probes: [URL] = []
        let recentMenu = RecentFilesMenu(
            recentFiles: try recentFiles([open.path, missing.path, available.path]),
            isOpen: { $0 == open },
            isAvailable: { probes.append($0); return $0 == available },
            open: { _ in }
        )

        let menu = NSMenu(title: "Open Recent")
        recentMenu.menuNeedsUpdate(menu)

        let expected = [open.lastPathComponent, available.lastPathComponent, "---", "Clear Menu"]
        XCTAssertEqual(titles(menu), expected)
        XCTAssertEqual(menu.items.first?.toolTip, open.path)
        // A file that is already open is listed without touching its path.
        XCTAssertEqual(probes, [missing, available])
        XCTAssertEqual(titles(recentMenu.makeDockMenu()), expected)
    }

    func testExplainsEmptyAndUnavailableHistory() throws {
        let emptyMenu = RecentFilesMenu(recentFiles: try recentFiles([]), isOpen: { _ in false }, isAvailable: { _ in true }, open: { _ in })
        let empty = emptyMenu.makeDockMenu()
        XCTAssertEqual(titles(empty), ["No Recent Files"])
        XCTAssertEqual(empty.items.first?.isEnabled, false)

        let staleMenu = RecentFilesMenu(
            recentFiles: try recentFiles(["/tmp/logbop-menu-stale.log"]),
            isOpen: { _ in false },
            isAvailable: { _ in false },
            open: { _ in }
        )
        let stale = staleMenu.makeDockMenu()
        XCTAssertEqual(titles(stale), ["No Recent Files Available", "---", "Clear Menu"])
        XCTAssertEqual(stale.items.first?.isEnabled, false)
    }

    func testChoosingAnItemOpensItAndClearMenuForgetsHistory() throws {
        let url = URL(fileURLWithPath: "/tmp/logbop-menu-chosen.log")
        let recent = try recentFiles([url.path])
        var opened: [URL] = []
        var clears = 0
        let recentMenu = RecentFilesMenu(recentFiles: recent, isOpen: { _ in false }, isAvailable: { _ in true },
                                         open: { opened.append($0) }, didClear: { clears += 1 })

        let menu = recentMenu.makeDockMenu()
        menu.performActionForItem(at: 0)
        XCTAssertEqual(opened, [url])
        XCTAssertEqual(clears, 0)

        menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { $0.title == "Clear Menu" }))
        XCTAssertEqual(recent.urls, [])
        // The app forgets the saved window frames of the cleared files here.
        XCTAssertEqual(clears, 1)
    }
}
