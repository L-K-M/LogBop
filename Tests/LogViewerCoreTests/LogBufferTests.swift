import LogViewerCore
import XCTest

final class LogBufferTests: XCTestCase {
    func testCountsCoverTheFullRetainedHistoryBeyondTwentyThousand() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        for index in 0..<25_000 {
            buffer.append(["INFO: line \(index)"])
        }
        XCTAssertEqual(buffer.accumulator.entries.count, 25_000)
        XCTAssertEqual(buffer.counts[.info], 25_000)
        XCTAssertEqual(buffer.counts.values.reduce(0, +), 25_000)
    }

    func testCountsFollowRetentionDrops() {
        var buffer = LogBuffer(accumulator: LogAccumulator(maximumEntries: 3, format: .automatic))
        for line in ["ERROR: a", "WARN: b", "INFO: c", "DEBUG: d", "TRACE: e"] {
            buffer.append([line])
        }
        XCTAssertEqual(buffer.accumulator.entries.map { $0.message }, ["INFO: c", "DEBUG: d", "TRACE: e"])
        XCTAssertEqual(buffer.counts[.info, default: 0], 1)
        XCTAssertEqual(buffer.counts[.debug, default: 0], 1)
        XCTAssertEqual(buffer.counts[.trace, default: 0], 1)
        XCTAssertEqual(buffer.counts[.error, default: 0], 0)
        XCTAssertEqual(buffer.counts[.warn, default: 0], 0)
        XCTAssertEqual(buffer.counts.values.reduce(0, +), buffer.accumulator.entries.count)
    }

    func testByteBudgetDropsStayInSyncWithCounts() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic, maximumTextBytes: 26))
        buffer.append(["ERROR: old", "INFO: recent", "WARN: newest"])
        XCTAssertEqual(buffer.accumulator.entries.map(\.message), ["INFO: recent", "WARN: newest"])
        XCTAssertNil(buffer.counts[.error])
        XCTAssertEqual(buffer.counts[.info], 1)
        XCTAssertEqual(buffer.counts[.warn], 1)
        XCTAssertEqual(buffer.counts.values.reduce(0, +), buffer.accumulator.entries.count)
    }

    func testRemoveAllResetsHistoryAndCountsBeforeSubsequentAppends() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append(["ERROR: one", "INFO: two"])
        XCTAssertEqual(buffer.counts, [.error: 1, .info: 1])
        buffer.removeAll()
        XCTAssertTrue(buffer.accumulator.entries.isEmpty)
        XCTAssertTrue(buffer.counts.isEmpty)
        buffer.append(["WARN: three"])
        XCTAssertEqual(buffer.counts, [.warn: 1])
    }
}
