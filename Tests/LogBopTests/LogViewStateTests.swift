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

    func testTextSizeIsBoundedAndScopedToTheWindow() {
        let active = LogViewState()
        let inactive = LogViewState()

        active.increaseTextSize()
        XCTAssertEqual(active.textScale, 1.15, accuracy: 0.001)
        XCTAssertEqual(inactive.textScale, 1)
        active.decreaseTextSize()
        XCTAssertEqual(active.textScale, 1, accuracy: 0.001)

        for _ in 0..<20 { active.increaseTextSize() }
        XCTAssertEqual(active.textScale, 2)
        for _ in 0..<20 { active.decreaseTextSize() }
        XCTAssertEqual(active.textScale, 0.7, accuracy: 0.001)

        active.resetTextSize()
        XCTAssertEqual(active.textScale, 1)
        XCTAssertEqual(inactive.textScale, 1)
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

    func testSelectingAnOlderRowPausesFollowFromTheSessionTail() {
        let state = LogViewState()
        state.userDidSelect(5, displayedTailID: 9, sessionTailID: 12)
        XCTAssertFalse(state.follow)
        XCTAssertEqual(state.missedCount(tailID: 14), 2)
    }

    func testSelectingTheDisplayedTailOrNothingKeepsFollowing() {
        let state = LogViewState()
        state.userDidSelect(9, displayedTailID: 9, sessionTailID: 12)
        XCTAssertTrue(state.follow)
        state.userDidSelect(nil, displayedTailID: 9, sessionTailID: 12)
        XCTAssertTrue(state.follow)
        XCTAssertEqual(state.missedCount(tailID: 14), 0)
    }

    func testSelectingWhilePausedKeepsTheArrivalBaseline() {
        let state = LogViewState()
        state.setFollow(false, tailID: 12)
        state.userDidSelect(5, displayedTailID: 13, sessionTailID: 13)
        XCTAssertFalse(state.follow)
        XCTAssertEqual(state.missedCount(tailID: 14), 2)
    }
}
