import LogViewerCore
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogTextTests: XCTestCase {
    private let escape = "\u{1B}"

    func testPlainRowsKeepTheStringFastPath() {
        let raw = "09.10.2026 14:23:45.123 *INFO* [main] a.B plain"
        XCTAssertFalse(ANSIText.containsControlSequences(raw))
        XCTAssertEqual(String(LogText.attributed(raw, highlight: nil, scheme: .dark).characters), raw)
    }

    func testStylesAndSearchHighlightsShareTheVisibleText() {
        let raw = "\(escape)[1;31mERR\(escape)[0m build \(escape)[32mfailed\(escape)[0m in 2s"
        let highlight = try! NSRegularExpression(pattern: "fail|err", options: .caseInsensitive)
        let attributed = LogText.attributed(raw, highlight: highlight, scheme: .dark)
        XCTAssertEqual(String(attributed.characters), "ERR build failed in 2s")
        let runs = Array(attributed.runs)
        XCTAssertEqual(runs.map { String(attributed[$0.range].characters) }, ["ERR", " build ", "fail", "ed", " in 2s"])
        XCTAssertNotNil(runs[0].foregroundColor)
        XCTAssertEqual(runs[0].inlinePresentationIntent, .stronglyEmphasized)
        XCTAssertNotNil(runs[0].backgroundColor)
        XCTAssertNil(runs[1].foregroundColor)
        XCTAssertNil(runs[1].backgroundColor)
        XCTAssertNotNil(runs[2].foregroundColor)
        XCTAssertNotNil(runs[2].backgroundColor)
        XCTAssertNotNil(runs[3].foregroundColor)
        XCTAssertNil(runs[3].backgroundColor)
    }

    func testHighlightingStopsAfterTheFirstFiftyMatches() throws {
        let regex = try NSRegularExpression(pattern: "x")
        let source = String(repeating: "x ", count: 80)
        let attributed = LogText.attributed(source, highlight: regex, scheme: .light)

        XCTAssertEqual(attributed.runs.filter { $0.backgroundColor != nil }.count, 50)
        XCTAssertNil(attributed.runs.last?.backgroundColor)
    }

    func testCacheDistinguishesRegexOptions() throws {
        let sensitive = try NSRegularExpression(pattern: "error")
        let insensitive = try NSRegularExpression(pattern: "error", options: .caseInsensitive)
        XCTAssertNil(LogText.attributed("ERROR", highlight: sensitive, scheme: .light).runs.first?.backgroundColor)
        XCTAssertNotNil(LogText.attributed("ERROR", highlight: insensitive, scheme: .light).runs.first?.backgroundColor)
    }

    func testPrettyInspectorKeepsHeaderAndTrace() throws {
        let message = #"{"b":2,"a":1}"#
        let header = "09.10.2026 14:23:45.123 *WARNING* [main] a.B "
        let details = ["  at a.B.method(B.java:20)", "Caused by: a.B.Exception"]
        let entry = LogEntry(id: 0, message: message, details: details, originalHeader: header + message)
        let formatted = try XCTUnwrap(LogJSON.prettyPrinted(message))

        XCTAssertEqual(LogText.inspectorLines(for: entry, formattedMessage: formatted), [header + formatted] + details)
        XCTAssertEqual(LogText.inspectorLines(for: entry, formattedMessage: nil), [header + message] + details)
        XCTAssertEqual(entry.fullText, ([header + message] + details).joined(separator: "\n"))
    }

    func testResetAttributesAfterColoredText() {
        let attributed = LogText.attributed("\(escape)[4;9mx\(escape)[0my", highlight: nil, scheme: .light)
        let runs = Array(attributed.runs)
        XCTAssertEqual(runs.map { String(attributed[$0.range].characters) }, ["x", "y"])
        XCTAssertEqual(runs[0].underlineStyle, .single)
        XCTAssertEqual(runs[0].strikethroughStyle, .single)
        XCTAssertNil(runs[1].underlineStyle)
        XCTAssertNil(runs[1].strikethroughStyle)
    }
}
