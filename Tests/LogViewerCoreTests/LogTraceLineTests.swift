import LogViewerCore
import XCTest

final class LogTraceLineTests: XCTestCase {
    func testClassifiesTraceLines() {
        XCTAssertEqual(LogTraceLine.classify("\tat org.apache.sling.engine.impl.X.y(X.java:1)"), .frameworkFrame)
        XCTAssertEqual(LogTraceLine.classify("\tat java.base/java.lang.Thread.run(Thread.java:833)"), .frameworkFrame)
        XCTAssertEqual(LogTraceLine.classify("\tat com.example.shop.Cart.add(Cart.java:42)"), .appFrame)
        XCTAssertEqual(LogTraceLine.classify("    at app//com.example.Foo.bar(Foo.java:1)"), .appFrame)
        XCTAssertEqual(LogTraceLine.classify("Caused by: java.io.IOException: x"), .cause)
        XCTAssertEqual(LogTraceLine.classify("Suppressed: java.io.IOException: x"), .cause)
        XCTAssertEqual(LogTraceLine.classify("\t... 42 more"), .elided(42))
        XCTAssertEqual(LogTraceLine.classify("\t... 7 common frames omitted"), .elided(7))
        XCTAssertEqual(LogTraceLine.classify("java.lang.IllegalStateException: Payment gateway returned 502"), .exception)
        XCTAssertEqual(LogTraceLine.classify("at foo"), .other)
        XCTAssertEqual(LogTraceLine.classify("plain text"), .other)
    }

    func testFrameClassificationHonoursCustomPrefixes() {
        XCTAssertEqual(
            LogTraceLine.classify("\tat com.example.shop.Cart.add(Cart.java:42)", frameworkPrefixes: ["com.example."]),
            .frameworkFrame
        )
        XCTAssertEqual(
            LogTraceLine.classify("\tat org.apache.sling.X.y(X.java:1)", frameworkPrefixes: []),
            .appFrame
        )
    }
}
