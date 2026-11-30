import LogViewerCore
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

    func testLeavingABoundReturnsExactlyToTheActualTextSize() {
        let state = LogViewState()
        for _ in 0..<5 { state.increaseTextSize() }
        XCTAssertEqual(state.textScale, 2)
        for _ in 0..<5 { state.decreaseTextSize() }
        XCTAssertEqual(state.textScale, 1, accuracy: 0.000_001)
        XCTAssertTrue(state.isActualTextSize)
    }

    func testTextSizeCommandsAreAvailableOnlyWhenTheyChangeTheScale() {
        let state = LogViewState()
        XCTAssertTrue(state.canIncreaseTextSize)
        XCTAssertTrue(state.canDecreaseTextSize)
        XCTAssertTrue(state.isActualTextSize)

        for _ in 0..<20 { state.increaseTextSize() }
        XCTAssertFalse(state.canIncreaseTextSize)
        XCTAssertTrue(state.canDecreaseTextSize)
        XCTAssertFalse(state.isActualTextSize)

        for _ in 0..<20 { state.decreaseTextSize() }
        XCTAssertTrue(state.canIncreaseTextSize)
        XCTAssertFalse(state.canDecreaseTextSize)
        XCTAssertFalse(state.isActualTextSize)

        state.resetTextSize()
        XCTAssertTrue(state.canIncreaseTextSize)
        XCTAssertTrue(state.canDecreaseTextSize)
        XCTAssertTrue(state.isActualTextSize)
    }

    func testTextSizeRoundTripsReturnToTheSameCommandState() {
        let state = LogViewState()
        for steps in 1...4 {
            for _ in 0..<steps { state.increaseTextSize() }
            XCTAssertFalse(state.isActualTextSize)
            for _ in 0..<steps { state.decreaseTextSize() }
            XCTAssertTrue(state.isActualTextSize, "\(steps) steps up and back")
        }

        // Four steps down from the largest size and back up land a few ulps
        // below the bound, which must still count as the largest size.
        for _ in 0..<20 { state.increaseTextSize() }
        for _ in 0..<4 { state.decreaseTextSize() }
        for _ in 0..<4 { state.increaseTextSize() }
        XCTAssertFalse(state.canIncreaseTextSize)

        for _ in 0..<20 { state.decreaseTextSize() }
        for _ in 0..<4 { state.increaseTextSize() }
        for _ in 0..<4 { state.decreaseTextSize() }
        XCTAssertFalse(state.canDecreaseTextSize)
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

    func testLevelPresetRequestsCarryThePreset() {
        let state = LogViewState()
        state.applyLevelPreset(.warningsAndAbove)
        XCTAssertEqual(state.levelPresetRequest, 1)
        XCTAssertEqual(state.requestedLevelPreset.selection, [.warn, .error])
        state.applyLevelPreset(.all)
        XCTAssertEqual(state.levelPresetRequest, 2)
        XCTAssertEqual(state.requestedLevelPreset.selection, Set(LogLevel.allCases))
    }

    func testClearFiltersRequestCounts() {
        let state = LogViewState()
        state.requestClearFilters()
        state.requestClearFilters()
        XCTAssertEqual(state.clearFiltersRequest, 2)
    }
}
