import XCTest
@testable import LogBop

final class BopMeterTests: XCTestCase {
    func testLevelIsZeroAtRestAndSaturatesAtTwoHundred() {
        XCTAssertEqual(BopMeter.level(forRate: 0), 0)
        XCTAssertEqual(BopMeter.level(forRate: -1), 0)
        XCTAssertEqual(BopMeter.level(forRate: 200), 1, accuracy: 0.0001)
        XCTAssertEqual(BopMeter.level(forRate: 10_000), 1)
    }

    /// A linear rate/200 mapping hides every realistic rate behind the 2 pt
    /// bar floor, which is the defect this logarithmic map fixes.
    func testLevelKeepsNormalRatesVisible() {
        XCTAssertGreaterThan(BopMeter.level(forRate: 1), 0.3)
        XCTAssertGreaterThan(BopMeter.level(forRate: 10), 0.5)
        XCTAssertLessThan(BopMeter.level(forRate: 10), 1)
    }

    func testLevelIsMonotonic() {
        var previous = BopMeter.level(forRate: 0)
        for rate in stride(from: 1.0, through: 500.0, by: 1.0) {
            let next = BopMeter.level(forRate: rate)
            XCTAssertGreaterThanOrEqual(next, previous, "rate \(rate)")
            previous = next
        }
    }
}
