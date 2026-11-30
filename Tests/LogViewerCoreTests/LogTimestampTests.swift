import Foundation
@testable import LogViewerCore
import XCTest

final class LogTimestampTests: XCTestCase {
    /// The timestamps the parsing tests accept and reject, shared so `isValid` is held to the same lists.
    private static let wellFormedTimestamps = [
        "01.01.1970 00:00:00", "01.01.1970 01:00:00.125", "29.02.2000 00:00:00",
        "31.03.2024 01:59:59", "31.03.2024 03:00:00",
    ]
    private static let malformedTimestamps = [
        "01/01/1970 00:00:00", "01.01.1970 00:0A:00", "01.01.1970 00:00:00.12",
        "01.01.1970 00:00:00.001Z", "01.01.1970 00:00:00,001", "29.02.1900 00:00:00",
        "31.04.2024 00:00:00", "01.00.1970 00:00:00", "01.01.0000 00:00:00", "01.01.1970 24:00:00",
        "01.01.1970 00:60:00", "01.01.1970 00:00:60",
    ]

    func testParsesCivilDatesWithOptionalMilliseconds() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let east = try XCTUnwrap(TimeZone(secondsFromGMT: 3600))
        XCTAssertEqual(LogTimestamp.parse("01.01.1970 00:00:00", timeZone: utc),
                       Date(timeIntervalSince1970: 0))
        XCTAssertEqual(LogTimestamp.parse("01.01.1970 01:00:00.125", timeZone: east),
                       Date(timeIntervalSince1970: 0.125))
        XCTAssertEqual(LogTimestamp.parse("29.02.2000 00:00:00", timeZone: utc),
                       Date(timeIntervalSince1970: 951782400))
    }

    func testRejectsMalformedAndOutOfRangeTimestamps() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        for text in Self.malformedTimestamps {
            XCTAssertNil(LogTimestamp.parse(text, timeZone: utc), text)
        }
    }

    func testValidityMatchesWhatParsingAccepts() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        for text in Self.wellFormedTimestamps {
            XCTAssertNotNil(LogTimestamp.parse(text, timeZone: utc), text)
            XCTAssertTrue(LogTimestamp.isValid(text), text)
        }
        for text in Self.malformedTimestamps {
            XCTAssertFalse(LogTimestamp.isValid(text), text)
        }
    }

    func testUsesTheOffsetOnEachSideOfADaylightSavingChange() throws {
        let zurich = try XCTUnwrap(TimeZone(identifier: "Europe/Zurich"))
        XCTAssertEqual(LogTimestamp.parse("31.03.2024 01:59:59", timeZone: zurich),
                       Date(timeIntervalSince1970: 1_711_846_799))
        XCTAssertEqual(LogTimestamp.parse("31.03.2024 03:00:00", timeZone: zurich),
                       Date(timeIntervalSince1970: 1_711_846_800))
    }
}
