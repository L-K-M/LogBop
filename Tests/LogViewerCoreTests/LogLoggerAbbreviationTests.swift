import LogViewerCore
import XCTest

final class LogLoggerAbbreviationTests: XCTestCase {
    private func abbreviated(_ logger: String, _ maxLength: Int) -> String {
        LogEntry(id: 0, logger: logger, message: "message").abbreviatedLogger(maxLength: maxLength)
    }

    func testLoggersThatFitStayUnchanged() {
        XCTAssertEqual(abbreviated("org.apache.felix.scr", 28), "org.apache.felix.scr")
        XCTAssertEqual(abbreviated("com.adobe.cq.social.ugc.impl", 28), "com.adobe.cq.social.ugc.impl")
        XCTAssertEqual(abbreviated("", 28), "")
    }

    func testPackagesShortenFromTheLeftOneAtATime() {
        XCTAssertEqual(abbreviated("com.example.app.PaymentService", 28), "c.example.app.PaymentService")
        XCTAssertEqual(abbreviated("com.example.app.PaymentService", 22), "c.e.app.PaymentService")
        XCTAssertEqual(abbreviated("com.day.cq.dam.core.impl.AssetMoveListener", 30), "c.d.c.d.c.i.AssetMoveListener")
    }

    func testClassNameStandsAloneWhenAbbreviatedPackagesDoNotFit() {
        XCTAssertEqual(abbreviated("com.example.app.PaymentService", 18), "PaymentService")
        XCTAssertEqual(abbreviated("org.apache.sling.servlets.resolver.internal.SlingServletResolver", 28),
                       "SlingServletResolver")
        XCTAssertEqual(abbreviated("org.apache.sling.engine.impl.SlingRequestProcessorImpl", 28),
                       "SlingRequestProcessorImpl")
        XCTAssertEqual(abbreviated("com.day.cq.dam.core.impl.AssetMoveListener", 28), "AssetMoveListener")
    }

    func testNamesLongerThanTheLimitAreLeftForTheViewToTruncate() {
        XCTAssertEqual(abbreviated("main", 3), "main")
        XCTAssertEqual(abbreviated("com.example.SlingRequestProcessorImpl", 10), "SlingRequestProcessorImpl")
    }

    func testEmptyComponentsNeverLeaveAnEmptyClassName() {
        XCTAssertEqual(abbreviated("com.example.", 5), "example")
        XCTAssertEqual(abbreviated("org..apache.Felix", 14), "o.apache.Felix")
    }

    func testManyComponentsAbbreviateInLinearTime() {
        // A 60 KB dotted token fits in one header line. Rejoining it for every
        // shortened package would stall row rendering for seconds.
        let logger = String(repeating: "a.", count: 30_000) + "Worker"
        XCTAssertEqual(abbreviated(logger, 28), "Worker")
    }

    func testLengthCountsCharactersNotScalars() {
        // "e\u{301}" is one Character built from two Unicode scalars.
        XCTAssertEqual(abbreviated("e\u{301}cole.Classe", 12), "e\u{301}cole.Classe")
        XCTAssertEqual(abbreviated("e\u{301}cole.Classe", 8), "e\u{301}.Classe")
    }
}
