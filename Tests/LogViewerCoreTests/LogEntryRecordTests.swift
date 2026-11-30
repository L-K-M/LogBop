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
        XCTAssertEqual(record.level, "—")
        let encoded = try JSONSerialization.jsonObject(with: Data(entry.jsonString().utf8))
        let fields = try XCTUnwrap(encoded as? [String: Any])
        XCTAssertNil(fields["timestamp"])
        XCTAssertNil(fields["thread"])
        XCTAssertNil(fields["logger"])
        XCTAssertEqual(fields["message"] as? String, "plain text")
    }
}
