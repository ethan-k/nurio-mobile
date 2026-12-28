import XCTest
@testable import Nurio

final class BottomBarMetricsTests: XCTestCase {
    func testExpandedMetricsOnPhoneWithHomeIndicator() {
        let metrics = BottomBarMetrics(isCompact: false, containerWidth: 440, bottomSafeAreaInset: 34)

        XCTAssertEqual(metrics.capsuleSize, CGSize(width: 394, height: 59))
        XCTAssertEqual(metrics.iconSize, 22)
        XCTAssertEqual(metrics.avatarSize, 30)
        XCTAssertEqual(metrics.bottomGap, 23)
        XCTAssertEqual(metrics.reservedFootprint, 82)
    }

    func testCompactBarIsMuchShorterAndKeepsItsBottomEdge() {
        for safeAreaInset: CGFloat in [0, 34] {
            let expanded = BottomBarMetrics(isCompact: false, containerWidth: 440, bottomSafeAreaInset: safeAreaInset)
            let compact = BottomBarMetrics(isCompact: true, containerWidth: 440, bottomSafeAreaInset: safeAreaInset)

            XCTAssertEqual(compact.capsuleSize.width, expanded.capsuleSize.width * 0.85, accuracy: 0.001)
            XCTAssertEqual(compact.capsuleSize.height, 44)
            XCTAssertEqual(compact.iconSize, 19)
            XCTAssertEqual(compact.avatarSize, 25)
            XCTAssertEqual(compact.bottomGap, expanded.bottomGap)
            XCTAssertEqual(expanded.capsuleSize.height + expanded.bottomGap
                           - (compact.capsuleSize.height + compact.bottomGap), 15)
            XCTAssertEqual(compact.reservedFootprint, expanded.reservedFootprint)
        }
    }

    func testExpandedMetricsOnPhoneWithoutHomeIndicator() {
        let metrics = BottomBarMetrics(isCompact: false, containerWidth: 375, bottomSafeAreaInset: 0)

        XCTAssertEqual(metrics.capsuleSize, CGSize(width: 329, height: 59))
        XCTAssertEqual(metrics.bottomGap, 8)
        XCTAssertEqual(metrics.reservedFootprint, 67)
    }

    func testLimitsWidthOnWideScreens() {
        let expanded = BottomBarMetrics(isCompact: false, containerWidth: 1024, bottomSafeAreaInset: 20)
        let compact = BottomBarMetrics(isCompact: true, containerWidth: 1024, bottomSafeAreaInset: 20)

        XCTAssertEqual(expanded.capsuleSize.width, 460)
        XCTAssertEqual(compact.capsuleSize.width, 391)
    }

    func testNarrowPhonesKeepSixHitAreasOf44Points() {
        for compact in [false, true] {
            let metrics = BottomBarMetrics(isCompact: compact, containerWidth: 320, bottomSafeAreaInset: 0)

            XCTAssertGreaterThanOrEqual(metrics.capsuleSize.width / 6, 44)
            XCTAssertLessThanOrEqual(metrics.capsuleSize.width, 320)
        }
    }

    func testProfilePhotoIsLargerThanTheIconsAndRenderedAtFullSize() {
        for compact in [false, true] {
            let metrics = BottomBarMetrics(isCompact: compact, containerWidth: 440, bottomSafeAreaInset: 34)

            XCTAssertGreaterThan(metrics.avatarSize, metrics.iconSize + 4)
            XCTAssertLessThanOrEqual(metrics.avatarSize, BottomBarMetrics.maximumAvatarSize)
        }
    }
}
