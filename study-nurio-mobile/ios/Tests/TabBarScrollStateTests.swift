import XCTest
@testable import NurioStudy

final class TabBarScrollStateTests: XCTestCase {
    func testCompactsAfterTwentyFourPointsDownAndExpandsAfterTwentyFourPointsUp() {
        var state = TabBarScrollState()

        state.update(offset: 0, maximumOffset: 300, isUserScrolling: false)
        state.update(offset: 23, maximumOffset: 300, isUserScrolling: true)
        XCTAssertFalse(state.isCompact)
        state.update(offset: 24, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)

        state.update(offset: 80, maximumOffset: 300, isUserScrolling: true)
        state.update(offset: 57, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)
        state.update(offset: 56, maximumOffset: 300, isUserScrolling: true)
        XCTAssertFalse(state.isCompact)
    }

    func testAlternatingSmallDeltasNeverChangeTheCurrentMode() {
        var state = TabBarScrollState()
        state.update(offset: 80, maximumOffset: 300, isUserScrolling: false)

        for offset: CGFloat in [84, 79, 84, 79, 84, 79, 84] {
            state.update(offset: offset, maximumOffset: 300, isUserScrolling: true)
            XCTAssertFalse(state.isCompact)
        }

        state.update(offset: 103, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)
        for offset: CGFloat in [98, 102, 98, 102, 98, 102, 98] {
            state.update(offset: offset, maximumOffset: 300, isUserScrolling: true)
            XCTAssertTrue(state.isCompact)
        }
    }

    func testReturningNearTopExpandsBeforeReachingTheUpwardThreshold() {
        var state = TabBarScrollState()
        state.update(offset: 0, maximumOffset: 300, isUserScrolling: false)
        state.update(offset: 24, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)

        state.update(offset: 8, maximumOffset: 300, isUserScrolling: true)
        XCTAssertFalse(state.isCompact)
    }

    func testPullToRefreshAndBottomBounceDoNotCountAsScrollDirection() {
        var state = TabBarScrollState()
        state.update(offset: 0, maximumOffset: 300, isUserScrolling: false)
        state.update(offset: -55, maximumOffset: 300, isUserScrolling: true)
        state.update(offset: 0, maximumOffset: 300, isUserScrolling: true)
        XCTAssertFalse(state.isCompact)

        state.update(offset: 300, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)
        state.update(offset: 340, maximumOffset: 300, isUserScrolling: true)
        state.update(offset: 300, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)
    }

    func testProgrammaticScrollDoesNotDriveDirectionAndRebasesTheNextGesture() {
        var state = TabBarScrollState()
        state.update(offset: 0, maximumOffset: 300, isUserScrolling: false)
        state.update(offset: 300, maximumOffset: 300, isUserScrolling: false)
        XCTAssertFalse(state.isCompact)

        state.update(offset: 80, maximumOffset: 300, isUserScrolling: false)
        state.update(offset: 104, maximumOffset: 300, isUserScrolling: true)
        XCTAssertTrue(state.isCompact)
        state.update(offset: 30, maximumOffset: 300, isUserScrolling: false)
        XCTAssertTrue(state.isCompact)
        state.update(offset: 0, maximumOffset: 300, isUserScrolling: false)
        XCTAssertFalse(state.isCompact)
    }
}
