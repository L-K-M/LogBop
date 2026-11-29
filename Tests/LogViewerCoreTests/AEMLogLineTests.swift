import LogViewerCore
import XCTest

final class AEMLogLineTests: XCTestCase {
    func testParsesNestedBracketsAndUnicodeFields() throws {
        let header = try XCTUnwrap(AEMLogLine.parse(
            "09.10.2026 14:23:45.123 *WARNING* [réseau [GET /é]] app.Réseau Connexion fermée 🪩"
        ))
        XCTAssertEqual(header.timestamp, "09.10.2026 14:23:45.123")
        XCTAssertEqual(header.level, .warn)
        XCTAssertEqual(header.thread, "réseau [GET /é]")
        XCTAssertEqual(header.logger, "app.Réseau")
        XCTAssertEqual(header.message, "Connexion fermée 🪩")
    }

    func testRejectsMalformedCandidatesAndAcceptsAnEmptyMessage() throws {
        XCTAssertNil(AEMLogLine.parse(""))
        XCTAssertNil(AEMLogLine.parse("09.10.2026 14:23:45.123 *"))
        XCTAssertNil(AEMLogLine.parse("09/10/2026 14:23:45.123 *INFO* [main] logger message"))
        XCTAssertNil(AEMLogLine.parse("09.10.2026 14:23:45.123 *LONGLEVEL* [main] logger message"))
        XCTAssertNil(AEMLogLine.parse("09.10.2026 14:23:45.123 *INFO* [main [nested] logger message"))
        let header = try XCTUnwrap(AEMLogLine.parse("09.10.2026 14:23:45.123 *INFO* [main] logger"))
        XCTAssertEqual(header.message, "")

        let boundedLevel = try XCTUnwrap(AEMLogLine.parse("09.10.2026 14:23:45.123 *WARNINGX* [main] logger"))
        XCTAssertEqual(boundedLevel.level, .unknown)
    }

    func testRejectsOutOfRangeTimestampFields() throws {
        for text in [
            "99.99.9999 99:99:99.999 *INFO* [main] logger message",
            "31.04.2024 00:00:00 *INFO* [main] logger message",
            "29.02.1900 00:00:00 *INFO* [main] logger message",
            "01.01.1970 24:00:00 *INFO* [main] logger message",
            "01.01.1970 00:60:00 *INFO* [main] logger message",
            "01.01.1970 00:00:60 *INFO* [main] logger message",
            "00.01.1970 00:00:00 *INFO* [main] logger message",
            "01.00.1970 00:00:00 *INFO* [main] logger message",
            "01.01.0000 00:00:00 *INFO* [main] logger message",
        ] {
            XCTAssertNil(AEMLogLine.parse(text), text)
        }
    }
}
