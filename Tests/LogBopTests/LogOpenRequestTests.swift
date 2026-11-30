import Foundation
import XCTest
@testable import LogBop

final class LogOpenRequestTests: XCTestCase {
    func testRoutesRegularFilesAndFoldersBySource() throws {
        try withDirectory { folder in
            let file = folder.appendingPathComponent("app.log")
            try Data().write(to: file)

            XCTAssertEqual(LogOpenRequest.resolve(file, from: .drop), .follow(file.standardizedFileURL))
            XCTAssertEqual(LogOpenRequest.resolve(file, from: .recent), .follow(file.standardizedFileURL))
            XCTAssertEqual(LogOpenRequest.resolve(folder, from: .drop), .browse(folder.standardizedFileURL))
            XCTAssertEqual(LogOpenRequest.resolve(folder, from: .folderShortcut), .browse(folder.standardizedFileURL))
            XCTAssertNil(LogOpenRequest.resolve(folder, from: .recent))
            XCTAssertNil(LogOpenRequest.resolve(file, from: .folderShortcut))
        }
    }

    func testExplicitMissingFileCanBeFollowedButStaleRecentAndDropAreRejected() throws {
        try withDirectory { folder in
            let file = folder.appendingPathComponent("pending.log")

            XCTAssertEqual(LogOpenRequest.resolve(file, from: .explicitFile), .follow(file.standardizedFileURL))
            XCTAssertNil(LogOpenRequest.resolve(file, from: .recent))
            XCTAssertNil(LogOpenRequest.resolve(file, from: .drop))
        }
    }

    func testSymlinkIsValidatedThroughItsTargetButKeptAsASeparatePath() throws {
        try withDirectory { folder in
            let file = folder.appendingPathComponent("server.log")
            let replacement = folder.appendingPathComponent("server-new.log")
            let link = folder.appendingPathComponent("current.log")
            try Data().write(to: file)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

            XCTAssertEqual(LogOpenRequest.resolve(link, from: .drop), .follow(link.standardizedFileURL))
            XCTAssertNotEqual(LogOpenRequest.resolve(link, from: .drop), LogOpenRequest.resolve(file, from: .drop))

            try Data().write(to: replacement)
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: replacement)
            XCTAssertEqual(LogOpenRequest.resolve(link, from: .recent), .follow(link.standardizedFileURL))

            try FileManager.default.removeItem(at: replacement)
            XCTAssertNil(LogOpenRequest.resolve(link, from: .recent))
            XCTAssertEqual(LogOpenRequest.resolve(link, from: .explicitFile), .follow(link.standardizedFileURL))
        }
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }
}
