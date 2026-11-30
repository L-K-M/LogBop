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
}
