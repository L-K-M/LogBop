import LogViewerCore
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogTextTests: XCTestCase {
    private let escape = "\u{1B}"
    /// Keeps assertions about highlighted ranges independent of machine load.
    private let generousBudget: Duration = .seconds(60)

    func testPlainRowsKeepTheStringFastPath() {
        let raw = "09.10.2026 14:23:45.123 *INFO* [main] a.B plain"
        XCTAssertFalse(ANSIText.containsControlSequences(raw))
        XCTAssertEqual(String(LogText.attributed(raw, highlight: nil, scheme: .dark).characters), raw)
    }

    func testStylesAndSearchHighlightsShareTheVisibleText() {
        let raw = "\(escape)[1;31mERR\(escape)[0m build \(escape)[32mfailed\(escape)[0m in 2s"
        let highlight = try! NSRegularExpression(pattern: "fail|err", options: .caseInsensitive)
        let attributed = LogText.attributed(raw, highlight: highlight, scheme: .dark, budget: generousBudget)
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
        let attributed = LogText.attributed(source, highlight: regex, scheme: .light, budget: generousBudget)

        XCTAssertEqual(attributed.runs.filter { $0.backgroundColor != nil }.count, 50)
        XCTAssertNil(attributed.runs.last?.backgroundColor)
    }

    func testSlowHighlightStopsAtTheDeadlineAndKeepsEarlierMatches() throws {
        // `^OK` matches at once. Every later start then tries exponentially
        // many ways to split the run of a's, which takes seconds unbounded.
        let regex = try NSRegularExpression(pattern: "^OK|(?:a|[a]a)+b", options: .caseInsensitive)
        let tail = " " + String(repeating: "a", count: 34) + "!"

        let start = ContinuousClock.now
        let attributed = LogText.attributed("OK" + tail, highlight: regex, scheme: .light, budget: .milliseconds(20))
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(100))

        let runs = Array(attributed.runs)
        XCTAssertEqual(runs.map { String(attributed[$0.range].characters) }, ["OK", tail])
        XCTAssertNotNil(runs.first?.backgroundColor)
        XCTAssertNil(runs.last?.backgroundColor)
    }

    func testOneDeadlineCoversAllLinesOfARenderedTrace() throws {
        // Each line takes tens of milliseconds unbounded. Once the deadline
        // passes, the remaining lines must not be searched at all.
        let regex = try NSRegularExpression(pattern: "^OK|(?:a|[a]a)+b", options: .caseInsensitive)
        let lines = Array(repeating: "OK " + String(repeating: "a", count: 26) + "!", count: 120)

        let start = ContinuousClock.now
        _ = LogText.lines(lines, highlight: regex, scheme: .light)
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(100))
    }

    func testCacheDistinguishesRegexOptions() throws {
        let sensitive = try NSRegularExpression(pattern: "error")
        let insensitive = try NSRegularExpression(pattern: "error", options: .caseInsensitive)
        XCTAssertNil(LogText.attributed("ERROR", highlight: sensitive, scheme: .light).runs.first?.backgroundColor)
        XCTAssertNotNil(LogText.attributed("ERROR", highlight: insensitive, scheme: .light, budget: generousBudget)
                            .runs.first?.backgroundColor)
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

    func testTraceLinesAreStyledByKind() throws {
        let lines = [
            "java.lang.IllegalStateException: Payment gateway returned 502",
            "\tat org.apache.sling.engine.impl.X.y(X.java:1)",
            "\tat com.example.shop.Cart.add(Cart.java:42)",
            "\t... 42 more",
        ]
        let attributed = LogText.attributedLines(lines, highlight: nil, scheme: .light, traceAccent: .red)
        func run(containing text: String) throws -> AttributedString.Runs.Element {
            try XCTUnwrap(attributed.runs.first { String(attributed[$0.range].characters).contains(text) })
        }

        let exception = try run(containing: "IllegalStateException")
        XCTAssertEqual(exception.inlinePresentationIntent, .stronglyEmphasized)
        XCTAssertNotNil(exception.foregroundColor)

        let framework = try run(containing: "org.apache.sling")
        XCTAssertNotNil(framework.foregroundColor)
        XCTAssertNil(framework.inlinePresentationIntent)

        let app = try run(containing: "com.example.shop.Cart")
        XCTAssertNil(app.foregroundColor)
        XCTAssertNil(app.inlinePresentationIntent)
    }

    /// A structured entry keeps its raw header, which can end in a reset
    /// escape, so the raw header does not end with the parsed message. The
    /// formatted message must still replace the message, not follow it.
    func testPrettyInspectorSplicesAnANSIRawHeaderWithoutDuplicatingTheMessage() throws {
        let message = #"{"b":2,"a":1}"#
        let rawHeader = "\(escape)[31m09.10.2026 14:23:45.123 *ERROR* [main] a.B \(message)\(escape)[0m"
        let entry = LogEntry(id: 0, timestamp: "09.10.2026 14:23:45.123", level: .error, thread: "main",
                             logger: "a.B", message: message, details: [], isStructured: true,
                             originalHeader: rawHeader, levelToken: "ERROR")
        let formatted = try XCTUnwrap(LogJSON.prettyPrinted(message))

        let lines = LogText.inspectorLines(for: entry, formattedMessage: formatted)
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].hasPrefix("09.10.2026 14:23:45.123 *ERROR* [main] a.B "), lines[0])
        XCTAssertTrue(lines[0].hasSuffix(formatted), lines[0])
        XCTAssertEqual(entry.fullText, rawHeader)
    }

    /// A host can supply a raw header independent of the message; that header
    /// stays on its own line beside the formatted message.
    func testPrettyInspectorKeepsAnUnrelatedHostHeaderSeparate() throws {
        let message = #"{"a":1}"#
        let entry = LogEntry(id: 0, message: message, originalHeader: "custom header")
        let formatted = try XCTUnwrap(LogJSON.prettyPrinted(message))

        XCTAssertEqual(LogText.inspectorLines(for: entry, formattedMessage: formatted), ["custom header", formatted])
    }
}
