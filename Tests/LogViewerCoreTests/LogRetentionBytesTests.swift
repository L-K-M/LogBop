import LogViewerCore
import XCTest

final class LogRetentionBytesTests: XCTestCase {
    private let header = "09.10.2026 14:23:45.123 *INFO* [main] com.example.App One"

    func testAutomaticHeaderBytesAreCountedOnce() {
        // The budget is above the raw header but below the header plus its
        // parsed fields, so double counting would evict the entry.
        var capture = LogAccumulator(format: .automatic, maximumTextBytes: header.utf8.count * 3 / 2)
        capture.append(lines: [header])
        XCTAssertEqual(capture.droppedCount, 0)
        XCTAssertEqual(capture.entries.count, 1)
    }

    func testByteBudgetStillTrimsWhenExceeded() {
        var capture = LogAccumulator(format: .automatic, maximumTextBytes: header.utf8.count / 2)
        capture.append(lines: [header])
        XCTAssertEqual(capture.entries.count, 0)
        XCTAssertEqual(capture.droppedCount, 1)
    }

    func testAutomaticHeaderPlusDetailsAreCountedOnce() {
        let detail = "    at com.example.App.run(App.java:1)"
        let rawBytes = header.utf8.count + detail.utf8.count
        var capture = LogAccumulator(format: .automatic, maximumTextBytes: rawBytes * 3 / 2)
        capture.append(lines: [header, detail])
        XCTAssertEqual(capture.droppedCount, 0)
        XCTAssertEqual(capture.entries.first?.details, [detail])
    }

    func testAEMEntriesStillCountParsedFields() {
        // `.aem` has no raw header, so the parsed fields are the retained text.
        // The budget covers the parsed fields but not a reconstructed header.
        let parsedFields = 23 + 4 + 15 + 3
        var capture = LogAccumulator(format: .aem, maximumTextBytes: parsedFields + 5)
        capture.append(lines: [header])
        XCTAssertEqual(capture.entries.count, 1)
    }
}
