import LogViewerCore
import XCTest

final class LogRegexSafetyTests: XCTestCase {
    func testAllowsOrdinaryPatterns() {
        for pattern in ["foo", "^foo.*bar$", "a+b", "a?", "a{2,4}", "a{2,}", "[a-z]+",
                        "(foo|bar)+", "(?:abc)", "\\.(\\d+)", ".*?", "\\d++",
                        "(?i)error", "(?=error)", "(?<=error)", "error|warn", "colou?r",
                        "(abc|abd)+", "(error|warn)+", "(a{2})+", "(a+)?", "(a+){0,1}",
                        "(?:[A-Z]{2}[0-9]{3}){2}", "(a+){1,1}", "(a{02,002}){2}"] {
            XCTAssertTrue(LogRegexSafety.isSafe(pattern), pattern)
        }
    }

    func testRejectsNestedQuantifiers() {
        for pattern in ["(a+)+", "(a*)*", "((a+))*", "(?:a+){2}", "(?=a+)+", "(a+)+b", "(a|aa+)+",
                        "(a|a)+b", "(a|aa)+$", "(ab|a)*", "(?:a|a)+", "(x|xx)+y", "((a|aa))+", "(|a)+", "(a|)+"] {
            XCTAssertFalse(LogRegexSafety.isSafe(pattern), pattern)
        }
    }

    func testRejectsVeryLongPatterns() {
        XCTAssertFalse(LogRegexSafety.isSafe(String(repeating: "a", count: LogRegexSafety.maximumPatternLength + 1)))
    }

    func testComplexQueryHasNoMatcher() {
        let complex = LogQuery(text: "(a+)+", isRegex: true)
        XCTAssertTrue(complex.isComplex)
        XCTAssertNil(complex.regex)
        XCTAssertFalse(complex.isValid)
        XCTAssertFalse(complex.matches(LogEntry(id: 0, message: "aaaa")))

        let literal = LogQuery(text: "(a+)+")
        XCTAssertFalse(literal.isComplex)
        XCTAssertNotNil(literal.regex)

        let ordinary = LogQuery(text: "error", isRegex: true)
        XCTAssertFalse(ordinary.isComplex)
        XCTAssertTrue(ordinary.matches(LogEntry(id: 0, message: "an error occurred")))
    }

    func testInvalidSyntaxIsDistinctFromComplexity() {
        let invalid = LogQuery(text: "((a+)+", isRegex: true)
        XCTAssertFalse(invalid.isComplex)
        XCTAssertFalse(invalid.isValid)
        XCTAssertNil(invalid.regex)
    }

    func testQueryCompilesABoundedNestedPattern() {
        let query = LogQuery(text: "(?:[A-Z]{2}[0-9]{3}){2}", isRegex: true)
        XCTAssertTrue(query.isValid)
        XCTAssertFalse(query.isComplex)
        XCTAssertTrue(query.matches(LogEntry(id: 0, message: "AB123CD456")))
    }
}
