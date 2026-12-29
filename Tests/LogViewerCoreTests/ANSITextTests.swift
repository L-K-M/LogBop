import Foundation
import LogViewerCore
import XCTest

final class ANSITextTests: XCTestCase {
    private let escape = "\u{1B}"

    func testPlainTextIsOneRunWithoutEscapes() {
        let plain = ANSIText("Repository session opened 🪩 with a\ttab")
        XCTAssertEqual(plain.text, "Repository session opened 🪩 with a\ttab")
        XCTAssertEqual(plain.runs.map(\.text), ["Repository session opened 🪩 with a\ttab"])
        XCTAssertEqual(plain.runs.first?.style, ANSIText.Style())
        XCTAssertFalse(ANSIText.containsControlSequences(plain.text))
    }

    func testColorsResetAndEmptyParametersFollowTheSelectGraphicRenditionRules() {
        let styled = ANSIText("\(escape)[31mred\(escape)[0m plain\(escape)[1;32;44mbold green on blue")
        XCTAssertEqual(styled.text, "red plainbold green on blue")
        XCTAssertEqual(styled.runs.map(\.text), ["red", " plain", "bold green on blue"])
        XCTAssertEqual(styled.runs[0].style.foreground, .indexed(1))
        XCTAssertEqual(styled.runs[1].style, ANSIText.Style())
        XCTAssertEqual(styled.runs[2].style, ANSIText.Style(foreground: .indexed(2), background: .indexed(4), isBold: true))
        let resets = ANSIText("\(escape)[31ma\(escape)[mb\(escape)[;32mc")
        XCTAssertEqual(resets.runs.map(\.style.foreground), [.indexed(1), nil, .indexed(2)])
    }

    func testExtendedColorsAndAttributeResets() {
        let styled = ANSIText("\(escape)[38;5;196m\(escape)[48;2;10;20;30m\(escape)[1;2;3;4;9;7mtxt\(escape)[21;23;24;29;27mdim\(escape)[39;49mend")
        XCTAssertEqual(styled.text, "txtdimend")
        XCTAssertEqual(styled.runs[0].style, ANSIText.Style(foreground: .indexed(196), background: .rgb(10, 20, 30), isBold: true,
                                                            isDim: true, isItalic: true, isUnderlined: true, isInverse: true,
                                                            isStruckThrough: true))
        XCTAssertEqual(styled.runs[1].style, ANSIText.Style(foreground: .indexed(196), background: .rgb(10, 20, 30)))
        XCTAssertEqual(styled.runs[2].style, ANSIText.Style())
    }

    func testBrightColorsAndMalformedExtendedColorsAreTolerated() {
        func foreground(_ text: String) -> ANSIText.Color? { ANSIText(text).runs.first?.style.foreground }
        XCTAssertEqual(foreground("\(escape)[91mx"), .indexed(9))
        XCTAssertEqual(ANSIText("\(escape)[107mx").runs.first?.style.background, .indexed(15))
        XCTAssertEqual(foreground("\(escape)[38mx"), nil)
        XCTAssertEqual(foreground("\(escape)[38;5mx"), nil)
        XCTAssertEqual(foreground("\(escape)[38;2;1;2mx"), nil)
        XCTAssertEqual(foreground("\(escape)[38:5:12mx"), .indexed(12))
        XCTAssertEqual(foreground("\(escape)[38;5;999mx"), .indexed(255))
        XCTAssertEqual(foreground("\(escape)[38;2;300;20;30mx"), .rgb(255, 20, 30))
    }

    func testOtherSequencesAndControlCharactersAreRemoved() {
        let text = "a\(escape)]0;title\u{7}b\(escape)]8;;http://x\(escape)\\c\(escape)[2Jd\(escape)(Be\(escape)Mf\u{0}g\u{8}h\(escape)[31m\(escape)[32\n\(escape)["
        let styled = ANSIText(text)
        XCTAssertEqual(styled.text, "abcdefgh\n")
        XCTAssertTrue(ANSIText.containsControlSequences(text))
        XCTAssertEqual(styled.runs.map(\.text), ["a", "b", "c", "d", "e", "f", "g", "h", "\n"])
        XCTAssertEqual(styled.runs.map(\.style.foreground), [nil, nil, nil, nil, nil, nil, nil, nil, .indexed(1)])
    }

    func testAnsiSearchMatchesTheVisibleHeaderAndDetailsButKeepsRawExport() {
        let message = "error \(escape)[31mopening\(escape)[0m file"
        let detail = "at subsys.\(escape)[1mstart\(escape)[0m"
        let entry = LogEntry(id: 1, timestamp: "09.10.2026 14:23:45.123", level: .error, thread: "main",
                             logger: "a.B", message: message, details: [detail], isStructured: true)

        func assertMatch(_ text: String, regex: Bool = false, details: Bool = false, expected: Bool = true) {
            var query = LogQuery()
            query.text = text
            query.isRegex = regex
            query.includeDetails = details
            var projection = LogProjection()
            projection.update([entry], query: query)
            XCTAssertEqual(query.matches(entry), expected, text)
            XCTAssertEqual(!projection.entries.isEmpty, expected, text)
        }

        assertMatch("] a.B error opening")
        assertMatch(#"^09.*a\.B error opening file$"#, regex: true)
        assertMatch("^at subsys.start$", regex: true, details: true)
        assertMatch("subsys.start", details: true)
        assertMatch("subsys.start", expected: false)
        assertMatch("[31m", expected: false)
        XCTAssertEqual(entry.fullText, entry.headerLine + "\n" + detail)
        XCTAssertTrue(entry.headerLine.hasSuffix(message))
    }

    func testStyleChangeBeforeCombiningMarkKeepsTheMarkInTheNewRun() {
        let styled = ANSIText("cafe\(escape)[31m\u{301} opened")
        XCTAssertEqual(Array(styled.text.utf8), Array("cafe\u{301} opened".utf8))
        XCTAssertEqual(styled.runs.map(\.text), ["cafe", "\u{301} opened"])
        XCTAssertEqual(styled.runs.map(\.style.foreground), [nil, .indexed(1)])
    }

    func testEscapesBetweenScalarsPreserveVisibleBytes() {
        let text = "e\u{301} 👩🏽\u{200D}💻 ✈\u{FE0F} 中文"
        let scalars = text.unicodeScalars
        for code in ["[0m", "[2K", "(B", "]0;title\(escape)\\", "]0;title\u{7}"] {
            for split in scalars.indices {
                let raw = String(scalars[..<split]) + escape + code + String(scalars[split...])
                XCTAssertEqual(Array(ANSIText.visibleText(in: raw).utf8), Array(text.utf8),
                               "Escape \(code.debugDescription) at byte \(String(scalars[..<split]).utf8.count)")
            }
        }
    }

    func testStyledHeaderKeepsCombiningMarkInSearchAndExport() throws {
        let line = "09.10.2026 14:23:45.123 *INFO* [main] com.example.App cafe\(escape)[0m\u{301}"
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append([line])
        let entry = try XCTUnwrap(buffer.accumulator.entries.first)
        var query = LogQuery()
        query.text = "cafe\u{301}"
        XCTAssertTrue(query.matches(entry))
        let record = try JSONDecoder().decode(LogEntryRecord.self, from: Data(entry.jsonString().utf8))
        XCTAssertEqual(Array(record.message.utf8), Array(query.text.utf8))
        XCTAssertEqual(Array(entry.headerLine.utf8), Array(line.utf8))
        XCTAssertEqual(Array(entry.fullText.utf8), Array(line.utf8))
    }

    func testMalformedEscapesKeepAdjacentUnicodeAndLines() {
        XCTAssertEqual(ANSIText.visibleText(in: "a\(escape)[3🪩b"), "a🪩b")
        XCTAssertEqual(ANSIText.visibleText(in: "a\(escape)]unfinished\nnext"), "a]unfinished\nnext")
        XCTAssertEqual(ANSIText.visibleText(in: "a\(escape)[?25hb"), "ab")
        XCTAssertEqual(ANSIText("\(escape)[38;2;1;2mx").runs.first?.style, ANSIText.Style())
    }

    func testStyleSurvivesUnrelatedSequences() {
        let styled = ANSIText("\(escape)[35ma\(escape)[2Kb")
        XCTAssertEqual(styled.runs.map(\.text), ["a", "b"])
        XCTAssertEqual(styled.runs.map(\.style.foreground), [.indexed(5), .indexed(5)])
    }
}
