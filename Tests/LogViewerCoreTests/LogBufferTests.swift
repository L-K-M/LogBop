import LogViewerCore
import XCTest

final class LogBufferTests: XCTestCase {
    func testRemoveAllResetsEntriesAndCounts() {
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append(["ERROR: one", "INFO: two"])
        XCTAssertEqual(buffer.counts[.error], 1)
        XCTAssertEqual(buffer.counts[.info], 1)

        buffer.removeAll()
        XCTAssertTrue(buffer.accumulator.entries.isEmpty)
        XCTAssertTrue(buffer.counts.isEmpty)

        buffer.append(["WARN: three"])
        XCTAssertEqual(buffer.counts[.warn], 1)
        XCTAssertNil(buffer.counts[.error])
    }
}
