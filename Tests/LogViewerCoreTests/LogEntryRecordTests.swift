import Foundation
import LogViewerCore
import XCTest

final class LogEntryRecordTests: XCTestCase {
    func testStructuredEntryEncodesAllFieldsAsJSON() throws {
        let line = "09.10.2026 14:23:45.123 *ERROR* [main] com.example.App Failed"
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append([line, "java.lang.RuntimeException: boom", "    at com.example.App.run(App.java:9)"])
        let entry = try XCTUnwrap(buffer.accumulator.entries.first)

        let json = try entry.jsonString()
        let data = try XCTUnwrap(json.data(using: .utf8))
        let record = try JSONDecoder().decode(LogEntryRecord.self, from: data)
        XCTAssertEqual(record, entry.record)
        XCTAssertEqual(record.id, entry.id)
        XCTAssertEqual(record.timestamp, "09.10.2026 14:23:45.123")
        XCTAssertEqual(record.level, "ERROR")
        XCTAssertEqual(record.thread, "main")
        XCTAssertEqual(record.logger, "com.example.App")
        XCTAssertEqual(record.message, "Failed")
        XCTAssertEqual(record.details.count, 2)
    }

    func testPlainEntryOmitsEmptyFields() throws {
        let entry = LogEntry(id: 7, message: "plain text")
        let record = entry.record
        XCTAssertNil(record.timestamp)
        XCTAssertNil(record.thread)
        XCTAssertNil(record.logger)
        XCTAssertEqual(record.level, "UNKNOWN")
        XCTAssertNil(record.levelToken)
        let encoded = try JSONSerialization.jsonObject(with: Data(entry.jsonString().utf8))
        let fields = try XCTUnwrap(encoded as? [String: Any])
        XCTAssertNil(fields["timestamp"])
        XCTAssertNil(fields["thread"])
        XCTAssertNil(fields["logger"])
        XCTAssertNil(fields["levelToken"])
        XCTAssertEqual(fields["message"] as? String, "plain text")
    }

    func testRecordPreservesLoggedFATALToken() throws {
        let line = "09.10.2026 14:23:45.123 *FATAL* [main] com.example.App Failed"
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append([line])
        let entry = try XCTUnwrap(buffer.accumulator.entries.first)

        XCTAssertEqual(entry.record.level, "ERROR")
        XCTAssertEqual(entry.record.levelToken, "FATAL")
    }

    func testRecordUsesMachineReadableUnknownLevelAndPreservesToken() throws {
        let line = "09.10.2026 14:23:45.123 *AUDIT* [main] com.example.App Reviewed"
        var buffer = LogBuffer(accumulator: LogAccumulator(format: .automatic))
        buffer.append([line])
        let entry = try XCTUnwrap(buffer.accumulator.entries.first)

        XCTAssertEqual(entry.record.level, "UNKNOWN")
        XCTAssertEqual(entry.record.levelToken, "AUDIT")
        XCTAssertFalse(try entry.jsonString().contains("—"))
    }

    func testDecodesRecordJSONWithoutLevelToken() throws {
        let json = #"{"id":1,"level":"INFO","message":"hello","details":[],"omittedDetailCount":0}"#

        let record = try JSONDecoder().decode(LogEntryRecord.self, from: Data(json.utf8))

        XCTAssertNil(record.levelToken)
    }
}
