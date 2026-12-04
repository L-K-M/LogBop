import XCTest
@testable import LogViewerCore

final class LogTimelineTests: XCTestCase {
    func testUsesElapsedTimeAndLeavesQuietIntervalsEmpty() throws {
        let start = "04.12.2026 14:00:00.000"
        let end = "04.12.2026 14:12:00.000"
        let entries = [
            entry(0, .info, start), entry(1, .warn, "04.12.2026 14:09:00.000"),
            entry(2, .error, "04.12.2026 14:10:00.000"), entry(3, .error, end),
        ]
        let timeline = try XCTUnwrap(LogTimeline.build(entries: entries, bucketCount: 4))
        XCTAssertEqual(timeline.axis, .time(start: try XCTUnwrap(LogTimestamp.civilMilliseconds(start)),
                                            end: try XCTUnwrap(LogTimestamp.civilMilliseconds(end))))
        XCTAssertEqual(timeline.buckets.map(\.counts), [[.info: 1], [:], [:], [.warn: 1, .error: 2]])
        XCTAssertEqual(timeline.buckets.map(\.jumpEntryID), [0, nil, nil, 2])
        XCTAssertEqual(timeline.peak, 2)
    }

    func testMixedAndOutOfOrderTimesCountEveryEntry() throws {
        let entries = [
            entry(0, .unknown), entry(1, .info, "05.12.2026 00:01:00.000"), entry(2, .warn),
            entry(3, .debug, "04.12.2026 23:59:00.000"), entry(4, .error, "invalid date"),
        ]
        let timeline = try XCTUnwrap(LogTimeline.build(entries: entries, bucketCount: 2))
        XCTAssertEqual(timeline.buckets.map(\.counts), [[.debug: 1, .error: 1], [.unknown: 1, .info: 1, .warn: 1]])
        XCTAssertEqual(timeline.buckets.map(\.jumpEntryID), [4, 2])
    }

    func testUntimedOrIdenticalTimestampsUseDisplayedEntryOrder() throws {
        for time in ["", "04.12.2026 14:00:00.000"] {
            let entries = [entry(10, .info, time), entry(11, .warn, time), entry(50, .warn, time),
                           entry(70, .debug, time), entry(72, .error, time)]
            let timeline = try XCTUnwrap(LogTimeline.build(entries: entries, bucketCount: 2))
            XCTAssertEqual(timeline.axis, .entryOrder(count: 5))
            XCTAssertEqual(timeline.buckets.map(\.counts), [[.info: 1, .warn: 2], [.debug: 1, .error: 1]])
            XCTAssertEqual(timeline.buckets.map(\.jumpEntryID), [11, 72])
        }
    }

    func testPlainISOHeadersUseLoggedTimeAtMillisecondPrecision() throws {
        let entries = [
            LogEntry(id: 1, level: .info, message: "2026-12-04T14:10:00.123456Z Started"),
            LogEntry(id: 2, level: .warn, message: "2026-12-04 14:10:00,124+00:00 Slow"),
            LogEntry(id: 3, level: .error, message: "2026-12-04T14:10:00.125Z Failed"),
        ]
        let timeline = try XCTUnwrap(LogTimeline.build(entries: entries))
        let start = try XCTUnwrap(LogTimestamp.civilMilliseconds("04.12.2026 14:10:00.123"))
        XCTAssertEqual(timeline.axis, .time(start: start, end: start + 2))
        XCTAssertEqual(timeline.buckets.map(\.counts), [[.info: 1], [.warn: 1, .error: 1]])
        XCTAssertEqual(timeline.buckets.map(\.jumpEntryID), [1, 3])
    }

    func testBucketCountIsBoundedAndCancelledWorkDoesNotPublish() throws {
        let entries = (0..<1_000).map { entry($0, .unknown) }
        XCTAssertNil(LogTimeline.build(entries: []))
        XCTAssertEqual(LogTimeline.build(entries: entries, bucketCount: 0)?.buckets.count, 1)
        XCTAssertEqual(LogTimeline.build(entries: entries, bucketCount: .max)?.buckets.count, 128)
        var checks = 0
        XCTAssertNil(LogTimeline.build(entries: entries, isCancelled: {
            checks += 1
            return checks == 3
        }))
    }

    private func entry(_ id: Int, _ level: LogLevel, _ timestamp: String = "") -> LogEntry {
        LogEntry(id: id, timestamp: timestamp, level: level, message: "Synthetic entry", isStructured: !timestamp.isEmpty)
    }
}
