import AppKit
import Foundation
import XCTest
@testable import LogBop

final class RecentLogFilesTests: XCTestCase {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "LogBopRecentFilesTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    func testRecordsMostRecentFirstAndDeduplicatesStandardizedPaths() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            let first = URL(fileURLWithPath: "/tmp/logbop-first.log")
            let second = URL(fileURLWithPath: "/tmp/logbop-second.log")
            recent.record(URL(fileURLWithPath: "/tmp/./logbop-first.log"))
            recent.record(second)
            recent.record(first)
            XCTAssertEqual(recent.urls.map(\.lastPathComponent), [first.lastPathComponent, second.lastPathComponent])
        }
    }

    func testKeepsAtMostTenEntriesAndClears() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            for index in 0..<13 {
                recent.record(URL(fileURLWithPath: "/tmp/logbop-\(index).log"))
            }
            XCTAssertEqual(recent.urls.count, 10)
            XCTAssertEqual(recent.urls.first?.lastPathComponent, "logbop-12.log")
            XCTAssertEqual(recent.urls.last?.lastPathComponent, "logbop-3.log")
            recent.clear()
            XCTAssertTrue(recent.urls.isEmpty)
        }
    }

    func testRemovesOnlyTheUnavailablePath() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            let available = URL(fileURLWithPath: "/tmp/logbop-available.log")
            recent.record(available)
            recent.record(URL(fileURLWithPath: "/tmp/logbop-stale.log"))
            recent.remove(URL(fileURLWithPath: "/tmp/./logbop-stale.log"))
            XCTAssertEqual(recent.urls, [available.standardizedFileURL])
        }
    }

    func testDoesNotRecordExistingDirectories() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("LogBopRecentDirectory-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let alias = directory.appendingPathComponent("alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: directory)
            recent.record(directory)
            recent.record(alias)
            XCTAssertTrue(recent.urls.isEmpty)
        }
    }

    /// Seeds keys literally, not through `windowFrameName(for:)`, so the
    /// tests pin the format of frames that existing installs already saved.
    private func seedWindowFrames(forPaths paths: [String], in defaults: UserDefaults) {
        for path in paths {
            defaults.set("100 100 1020 660 0 0 1512 949 ", forKey: "NSWindow Frame LogBop.window." + path)
        }
    }

    func testFramesOfFilesNeitherRecentNorOpenAreStale() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            seedWindowFrames(forPaths: ["/tmp/logbop-a.log", "/tmp/logbop-b.log", "/tmp/logbop-c.log"], in: defaults)
            defaults.set("100 100 400 300 0 0 1512 949 ", forKey: "NSWindow Frame Other")
            recent.record(URL(fileURLWithPath: "/tmp/logbop-a.log"))
            let open: Set<URL> = [URL(fileURLWithPath: "/tmp/logbop-c.log")]
            XCTAssertEqual(recent.staleWindowFrameNames(keepingOpen: open), ["LogBop.window./tmp/logbop-b.log"])
        }
    }

    func testClearingMakesFramesStaleExceptForOpenFiles() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            seedWindowFrames(forPaths: ["/tmp/logbop-a.log", "/tmp/logbop-b.log"], in: defaults)
            let open = URL(fileURLWithPath: "/tmp/logbop-a.log")
            recent.record(open)
            recent.record(URL(fileURLWithPath: "/tmp/logbop-b.log"))
            XCTAssertEqual(recent.staleWindowFrameNames(keepingOpen: []), [])
            recent.clear()
            XCTAssertEqual(recent.staleWindowFrameNames(keepingOpen: []),
                           ["LogBop.window./tmp/logbop-a.log", "LogBop.window./tmp/logbop-b.log"])
            XCTAssertEqual(recent.staleWindowFrameNames(keepingOpen: [open]), ["LogBop.window./tmp/logbop-b.log"])
        }
    }

    func testFrameOfPathEvictedFromHistoryIsStale() throws {
        try withDefaults { defaults in
            let recent = RecentLogFiles(defaults: defaults)
            let paths = (0...10).map { "/tmp/logbop-\($0).log" }
            seedWindowFrames(forPaths: paths, in: defaults)
            for path in paths {
                recent.record(URL(fileURLWithPath: path))
            }
            XCTAssertEqual(recent.staleWindowFrameNames(keepingOpen: []), ["LogBop.window./tmp/logbop-0.log"])
        }
    }

    /// AppKit's `NSWindow Frame <name>` key is a convention, not API. A real
    /// window guards the format the scan relies on. It has to use standard
    /// defaults, the only domain AppKit saves frames to, so the name is
    /// unique and removed again.
    @MainActor
    func testAppKitSavesFramesUnderTheScannedKey() throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: "/tmp/logbop-frame-\(UUID().uuidString).log")
        let name = RecentLogFiles.windowFrameName(for: url)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 300), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer {
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: name)
        }
        XCTAssertTrue(window.setFrameAutosaveName(name))
        // AppKit writes the frame on the first change after naming the window.
        window.setFrame(NSRect(x: 120, y: 120, width: 420, height: 320), display: false)

        let recent = RecentLogFiles(defaults: .standard)
        XCTAssertTrue(recent.staleWindowFrameNames(keepingOpen: []).contains(name))
        XCTAssertFalse(recent.staleWindowFrameNames(keepingOpen: [url]).contains(name))
        NSWindow.removeFrame(usingName: name)
        XCTAssertFalse(recent.staleWindowFrameNames(keepingOpen: []).contains(name))
    }
}
