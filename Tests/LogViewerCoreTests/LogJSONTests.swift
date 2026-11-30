import LogViewerCore
import XCTest

final class LogJSONTests: XCTestCase {
    func testPrettyPrintsAnObjectWithSortedKeys() throws {
        let pretty = try XCTUnwrap(LogJSON.prettyPrinted("{\"b\":2,\"a\":1}"))
        let a = try XCTUnwrap(pretty.range(of: "\"a\""))
        let b = try XCTUnwrap(pretty.range(of: "\"b\""))
        XCTAssertLessThan(a.lowerBound, b.lowerBound)
        XCTAssertTrue(pretty.contains("\n"))
    }

    func testPrettyPrintsAnArray() throws {
        let pretty = try XCTUnwrap(LogJSON.prettyPrinted("[1,2,3]"))
        XCTAssertTrue(pretty.contains("1"))
        XCTAssertTrue(pretty.contains("\n"))
    }

    func testAcceptsSurroundingWhitespace() throws {
        XCTAssertNotNil(LogJSON.prettyPrinted("  {\"a\":1} \n"))
    }

    func testRejectsPlainTextAndMalformedJSON() {
        XCTAssertNil(LogJSON.prettyPrinted("not json"))
        XCTAssertNil(LogJSON.prettyPrinted("{broken"))
        XCTAssertNil(LogJSON.prettyPrinted(""))
    }
}
