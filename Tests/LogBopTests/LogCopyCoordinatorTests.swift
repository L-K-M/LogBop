import AppKit
import LogViewerCore
import XCTest
@testable import LogBop

final class LogCopyCoordinatorTests: XCTestCase {
    @MainActor
    func testNewestWindowCopyWinsWhenTheOldFormatterFinishesLater() async {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let coordinator = LogCopyCoordinator(pasteboard: pasteboard)
        let slow = DeferredCopy()

        let olderWindowCopy = coordinator.copy { await slow.format() }
        await slow.waitUntilStarted()
        let newerWindowCopy = coordinator.copy { "newer window's selection" }
        await newerWindowCopy.value
        XCTAssertEqual(pasteboard.string(forType: .string), "newer window's selection")

        await slow.complete("older window's visible rows")
        await olderWindowCopy.value
        XCTAssertEqual(pasteboard.string(forType: .string), "newer window's selection")
    }

    @MainActor
    func testNativeClipboardCopyWinsOverAnOutstandingLogCopy() async {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let coordinator = LogCopyCoordinator(pasteboard: pasteboard)
        let slow = DeferredCopy()

        let logCopy = coordinator.copy { await slow.format() }
        await slow.waitUntilStarted()
        pasteboard.clearContents()
        pasteboard.setString("native text selection", forType: .string)

        await slow.complete("older visible rows")
        await logCopy.value
        XCTAssertEqual(pasteboard.string(forType: .string), "native text selection")
    }

    @MainActor
    func testContextUsesRetainedRowsAroundAnIDAndKeepsTheirOrder() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let coordinator = LogCopyCoordinator(pasteboard: pasteboard)
        let retained = (0..<16).map { LogEntry(id: $0 * 2, message: "row \($0)") }

        let copy = try XCTUnwrap(coordinator.copyContext(entry(id: 14), in: retained))
        await copy.value
        XCTAssertEqual(pasteboard.string(forType: .string), (2...12).map { "row \($0)" }.joined(separator: "\n"))

        let nearEnd = try XCTUnwrap(coordinator.copyContext(entry(id: 30), in: retained))
        await nearEnd.value
        let endText = (10...15).map { "row \($0)" }.joined(separator: "\n")
        XCTAssertEqual(pasteboard.string(forType: .string), endText)

        XCTAssertNil(coordinator.copyContext(entry(id: 13), in: retained))
        XCTAssertEqual(pasteboard.string(forType: .string), endText)
    }

    @MainActor
    func testEvictedContextCopiesTheEntryAndItsSurvivingSuccessors() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let coordinator = LogCopyCoordinator(pasteboard: pasteboard)
        let retained = (10...20).map { LogEntry(id: $0, message: "row \($0)") }
        let clicked = LogEntry(id: 7, message: "row 7")

        let copy = try XCTUnwrap(coordinator.copyContext(clicked, in: retained))
        await copy.value
        XCTAssertEqual(pasteboard.string(forType: .string), [7, 10, 11, 12].map { "row \($0)" }.joined(separator: "\n"))
    }
}

private func entry(id: Int) -> LogEntry { LogEntry(id: id, message: "row \(id)") }

private actor DeferredCopy {
    private var result: CheckedContinuation<String?, Never>?
    private var started: CheckedContinuation<Void, Never>?

    func format() async -> String? {
        await withCheckedContinuation { continuation in
            result = continuation
            started?.resume()
            started = nil
        }
    }

    func waitUntilStarted() async {
        if result != nil { return }
        await withCheckedContinuation { started = $0 }
    }

    func complete(_ text: String) {
        result?.resume(returning: text)
        result = nil
    }
}
