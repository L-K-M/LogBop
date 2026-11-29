import LogViewerCore
import SwiftUI
import XCTest
@testable import LogViewerUI

final class LogTextTests: XCTestCase {
    private let escape = "\u{1B}"

    func testPlainRowsKeepTheStringFastPath() {
        LogText.text("plain", highlight: nil, scheme: .dark)
        XCTAssertFalse(ANSIText.containsControlSequences("09.10.2026 14:23:45.123 *INFO* [main] a.B plain"))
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
