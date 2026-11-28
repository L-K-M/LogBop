import LogViewerCore
import XCTest

final class AutomaticParsingTests: XCTestCase {
    func testMixedFileKeepsSeparatePlainEntriesAndOriginalHeaders() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        let header = "09.10.2026 14:23:45.123 *FATAL* [main] com.example.App Failed"
        let trace = "    at com.example.App.run(App.java:25)"
        buffer.append([header, "java.io.IOException: timeout", trace])
        buffer.append(["2026-10-09T14:23:46.004Z [INFO] Reconnecting", "plain text"])
        let entries = buffer.accumulator.entries
        XCTAssertEqual(entries.map(\.level), [.error, .info, .unknown])
        XCTAssertEqual(entries.first?.fullText, [header, "java.io.IOException: timeout", trace].joined(separator: "\n"))
        XCTAssertEqual(entries[1].message, "2026-10-09T14:23:46.004Z [INFO] Reconnecting")
        XCTAssertEqual(buffer.counts[.error], 1)

        var projection = LogProjection()
        projection.update(entries, query: LogQuery(text: "timeout"))
        XCTAssertEqual(projection.entries.map(\.id), [0])
    }

    func testPlainLevelWithStackTraceAndRotationBoundary() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append(["ERROR: Failed", "    at example.Main.run(Main.java:2)"])
        XCTAssertEqual(buffer.flush()?.details.count, 1)
        buffer.append(["Caused by: detached trace", "DEBUG: finished"])
        XCTAssertEqual(buffer.accumulator.entries.count, 3)
        XCTAssertEqual(buffer.accumulator.entries[0].details.count, 1)
        XCTAssertEqual(buffer.accumulator.entries.last?.level, .debug)
    }

    func testByteBudgetDropsOldEntriesAndKeepsCountsInSync() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic, maximumTextBytes: 26))
        buffer.append(["ERROR: old", "INFO: recent", "WARN: newest"])
        XCTAssertEqual(buffer.accumulator.entries.map(\.message), ["INFO: recent", "WARN: newest"])
        XCTAssertEqual(buffer.accumulator.droppedCount, 1)
        XCTAssertNil(buffer.counts[.error])
        XCTAssertEqual(buffer.counts[.info], 1)
        XCTAssertEqual(buffer.counts[.warn], 1)
    }
}
