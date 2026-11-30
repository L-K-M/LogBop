import Foundation
import XCTest
@testable import LogBop

final class LogLocationTests: XCTestCase {
    func testKnownSystemPathsUseFilesOrFolderShortcuts() throws {
        try withRoots { home, system in
            let installer = try file("var/log/install.log", in: system)
            let userLogs = try directory("Library/Logs", in: home)
            _ = try directory("var/log/system.log", in: system)

            let locations = LogLocation.available(home: home, systemRoot: system)
            XCTAssertEqual(locations.first, .console)
            XCTAssertEqual(locations.first { $0.title == "Installer Log" }?.destination, .file(installer))
            XCTAssertEqual(locations.first { $0.title == "User Logs" }?.destination, .folder(userLogs))
            XCTAssertEqual(locations.first { $0.title == "User Logs" }?.detail, "~/Library/Logs")
            XCTAssertNil(locations.first { $0.title == "System Log" })
        }
    }

    func testChromeShowsTheDebugFileWhenItExistsAndBrowsesTheProfileOtherwise() throws {
        try withRoots { home, system in
            let chromePath = "Library/Application Support/Google/Chrome"
            let profile = try directory(chromePath, in: home)

            let withoutLog = LogLocation.available(home: home, systemRoot: system)
            let folder = try XCTUnwrap(withoutLog.first { $0.title == "Google Chrome" })
            XCTAssertEqual(folder.destination, .folder(profile))
            XCTAssertTrue(folder.help.contains("when file logging is enabled"))
            XCTAssertNil(withoutLog.first { $0.title == "Google Chrome Beta" })

            let debug = try file(chromePath + "/chrome_debug.log", in: home)
            let withLog = LogLocation.available(home: home, systemRoot: system)
            let browserRows = withLog.filter { $0.title == "Google Chrome" }
            XCTAssertEqual(browserRows.map(\.destination), [.file(debug)])
            XCTAssertEqual(browserRows.first?.detail, "~/Library/Application Support/Google/Chrome/chrome_debug.log")
        }
    }

    func testAppFoldersAndDockerDaemonLogAppearByAvailability() throws {
        try withRoots { home, system in
            let code = try directory("Library/Application Support/Code/logs", in: home)
            let dockerLogs = try directory("Library/Containers/com.docker.docker/Data/log", in: home)
            _ = try file("Library/Logs/zoom.us", in: home)

            let withoutDaemonLog = LogLocation.available(home: home, systemRoot: system)
            XCTAssertEqual(withoutDaemonLog.first { $0.title == "Visual Studio Code" }?.destination, .folder(code))
            XCTAssertEqual(withoutDaemonLog.first { $0.title == "Docker Desktop" }?.destination, .folder(dockerLogs))
            XCTAssertNil(withoutDaemonLog.first { $0.title == "Zoom" })

            let daemonLog = try file("vm/init.log", in: dockerLogs)
            let withDaemonLog = LogLocation.available(home: home, systemRoot: system)
            XCTAssertEqual(withDaemonLog.first { $0.title == "Docker Desktop" }?.destination, .file(daemonLog))
        }
    }

    func testCrashReportsServiceLogsAndDeveloperFoldersAppearByAvailability() throws {
        try withRoots { home, system in
            let reports = try directory("Library/Logs/DiagnosticReports", in: home)
            let systemReports = try directory("Library/Logs/DiagnosticReports", in: system)
            _ = try directory("Library/Logs/CoreSimulator", in: home)
            _ = try file("opt/homebrew/bin/brew", in: system)
            let redis = try file("opt/homebrew/var/log/redis.log", in: system)
            let postgres16 = try file("opt/homebrew/var/log/postgresql@16.log", in: system)
            let postgres17 = try file("opt/homebrew/var/log/postgresql@17.log", in: system)
            let serviceLogs = try directory("opt/homebrew/var/log", in: system)
            _ = try directory(".colima/_lima", in: home)

            let locations = LogLocation.available(home: home, systemRoot: system)
            XCTAssertEqual(locations.first { $0.title == "Crash Reports" }?.destination, .folder(reports))
            XCTAssertEqual(locations.first { $0.title == "Crash Reports" }?.group, .system)
            XCTAssertEqual(locations.first { $0.title == "System Crash Reports" }?.destination, .folder(systemReports))
            XCTAssertEqual(locations.first { $0.title == "Simulator Logs" }?.detail, "~/Library/Logs/CoreSimulator")
            XCTAssertEqual(locations.first { $0.title == "Redis" }?.destination, .file(redis))
            XCTAssertEqual(locations.first { $0.title == "Redis" }?.group, .apps)
            XCTAssertEqual(locations.first { $0.title == "PostgreSQL" }?.destination, .file(postgres17))
            XCTAssertNotEqual(locations.first { $0.title == "PostgreSQL" }?.destination, .file(postgres16))
            XCTAssertEqual(locations.first { $0.title == "Homebrew Services" }?.destination, .folder(serviceLogs))
            XCTAssertEqual(locations.first { $0.title == "Colima" }?.destination, .folder(home.appendingPathComponent(".colima/_lima", isDirectory: true)))
            XCTAssertNil(locations.first { $0.title == "JetBrains IDEs" })
        }
    }

    func testHomebrewBuildLogsAndUnmarkedUsrLocalAreNotServiceLogs() throws {
        try withRoots { home, system in
            _ = try file("Library/Logs/Homebrew/redis.log", in: home)
            _ = try file("usr/local/var/log/redis.log", in: system)

            let locations = LogLocation.available(home: home, systemRoot: system)

            XCTAssertNil(locations.first { $0.title == "Redis" })
            XCTAssertNil(locations.first { $0.title == "Homebrew Services" })
        }
    }

    func testMissingLocationsLeaveConsoleAvailable() throws {
        try withRoots { home, system in
            XCTAssertEqual(LogLocation.available(home: home, systemRoot: system), [.console])
        }
    }

    private func withRoots(_ body: (URL, URL) throws -> Void) throws {
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: sandbox) }
        try body(directory("home", in: sandbox), directory("system", in: sandbox))
    }

    private func directory(_ path: String, in root: URL) throws -> URL {
        let url = root.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func file(_ path: String, in root: URL) throws -> URL {
        let url = root.appendingPathComponent(path, isDirectory: false)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        return url
    }
}
