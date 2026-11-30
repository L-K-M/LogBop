import LogViewerCore
import XCTest
@testable import LogViewerUI

final class LogLevelSelectionTests: XCTestCase {
    func testSoloSelectsOneLevel() {
        XCTAssertEqual(LogLevelSelection.solo(.error, current: Set(LogLevel.allCases)), [.error])
    }

    func testSoloingTheSoloedLevelRestoresEveryLevel() {
        XCTAssertEqual(LogLevelSelection.solo(.warn, current: [.warn]), Set(LogLevel.allCases))
    }

    func testSoloFromAPartialSelectionReplacesIt() {
        XCTAssertEqual(LogLevelSelection.solo(.debug, current: [.error, .warn]), [.debug])
    }

    func testThresholdSelectsThatLevelAndMoreSevereOnes() {
        XCTAssertEqual(LogLevelSelection.atLeast(.warn), [.warn, .error])
        XCTAssertEqual(LogLevelSelection.atLeast(.info), [.info, .warn, .error])
    }

    func testThresholdAtErrorIsOnlyError() {
        XCTAssertEqual(LogLevelSelection.atLeast(.error), [.error])
    }

    func testThresholdExcludesUnclassified() {
        XCTAssertFalse(LogLevelSelection.atLeast(.trace).contains(.unknown))
        XCTAssertEqual(LogLevelSelection.atLeast(.trace), Set(LogLevel.filterable))
    }
}
