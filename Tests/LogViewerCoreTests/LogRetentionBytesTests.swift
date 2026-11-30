import LogViewerCore
import XCTest

final class LogRetentionBytesTests: XCTestCase {
    private let header = "09.10.2026 14:23:45.123 *INFO* [main] com.example.App One"

    func testAutomaticHeadersAreCountedOnce() {
        var capture = LogAccumulator(format: .automatic, maximumTextBytes: header.utf8.count * 2)
        capture.append(lines: [header, header])
        XCTAssertEqual(capture.entries.count, 2)
        XCTAssertEqual(capture.droppedCount, 0)
    }

    func testAutomaticHeaderAndDetailsAreCountedOnce() {
        let detail = "    at com.example.App.run(App.java:1)"
        let rawBytes = header.utf8.count * 2 + detail.utf8.count
        var capture = LogAccumulator(format: .automatic, maximumTextBytes: rawBytes)
        capture.append(lines: [header, detail, header])
        XCTAssertEqual(capture.entries.count, 2)
        XCTAssertEqual(capture.entries.first?.details, [detail])
    }

    func testAEMUsesParsedFieldsIncludingTheSeverityToken() {
        let fieldBytes = 23 + 4 + 15 + 3 + 4
        var capture = LogAccumulator(format: .aem, maximumTextBytes: fieldBytes * 2)
        capture.append(lines: [header, header])
        XCTAssertEqual(capture.entries.count, 2)
        var narrowCapture = LogAccumulator(format: .aem, maximumTextBytes: fieldBytes * 2 - 1)
        narrowCapture.append(lines: [header, header])
        XCTAssertEqual(narrowCapture.entries.count, 1)
    }

    func testOversizedNewestEntryStaysUntilAnotherEntrySupersedesIt() {
        var capture = LogAccumulator(format: .automatic, maximumTextBytes: 20)
        let oversized = "ERROR: " + String(repeating: "x", count: 200)
        capture.append(lines: ["INFO: previous", oversized])
        XCTAssertEqual(capture.entries.map(\.message), [oversized])
        XCTAssertEqual(capture.droppedCount, 1)
        capture.append(lines: ["WARN: newest"])
        XCTAssertEqual(capture.entries.map(\.message), ["WARN: newest"])
        XCTAssertEqual(capture.droppedCount, 2)
    }
}
