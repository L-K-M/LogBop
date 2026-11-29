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
    func testAccumulatorPreservesTheRawHeaderForAnUnrecognizedLevel() {
        let line = "09.10.2026 14:23:45.123 *VERBOSE* [main] com.example.App Chatty detail"
        var capture = LogAccumulator(format: .aem)
        capture.append(lines: [line])
        XCTAssertEqual(capture.entries.first?.level, .unknown)
        XCTAssertEqual(capture.entries.first?.headerLine, line)
        XCTAssertEqual(capture.entries.first?.fullText, line)
    }

}
