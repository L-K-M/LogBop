@testable import LogBop
import XCTest

@MainActor
final class LogViewStateTests: XCTestCase {
    func testJumpRequestsScrollEvenWhileAlreadyFollowing() {
        let state = LogViewState()
        state.jumpToLatest()
        XCTAssertTrue(state.follow)
        XCTAssertEqual(state.jumpRequest, 1)
        state.jumpToLatest()
        XCTAssertEqual(state.jumpRequest, 2)
    }

    func testPausedArrivalCountStartsFromTheCurrentTail() {
        let state = LogViewState()
        state.setFollow(false, tailID: 100)
        XCTAssertFalse(state.follow)
        XCTAssertEqual(state.missedCount(tailID: 103), 3)
        state.resetArrivalCount()
        XCTAssertEqual(state.missedCount(tailID: 2), 3)
        state.setFollow(true, tailID: 2)
        XCTAssertTrue(state.follow)
        XCTAssertEqual(state.missedCount(tailID: 2), 0)
    }
}
