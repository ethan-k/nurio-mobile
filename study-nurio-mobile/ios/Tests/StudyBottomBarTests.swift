import XCTest
@testable import NurioStudy

final class StudyTabBarReportTests: XCTestCase {
    func testParsesItemsAndActiveTab() {
        let report = StudyTabBarReport(body: [
            "visible": true,
            "pageLoaded": true,
            "items": [
                ["key": "home", "label": "Home", "active": false, "unseen": false],
                ["key": "chat", "label": "Chat", "active": true],
                ["key": "activity", "label": "Activities", "unseen": true],
            ],
        ])

        XCTAssertEqual(report?.visible, true)
        XCTAssertEqual(report?.pageLoaded, true)
        XCTAssertEqual(report?.items.map(\.key), ["home", "chat", "activity"])
        XCTAssertEqual(report?.items.map(\.unseen), [false, false, true])
        XCTAssertEqual(report?.activeIndex, 1)
    }

    func testHiddenReportNeedsNoItems() {
        let report = StudyTabBarReport(body: ["visible": false])

        XCTAssertEqual(report?.visible, false)
        XCTAssertEqual(report?.pageLoaded, false)
        XCTAssertEqual(report?.items.isEmpty, true)
    }

    func testVisibleReportWithoutItemsIsTreatedAsHidden() {
        let report = StudyTabBarReport(body: ["visible": true, "items": []])

        XCTAssertEqual(report?.visible, false)
    }

    func testRejectsMalformedBodies() {
        XCTAssertNil(StudyTabBarReport(body: "visible"))
        XCTAssertNil(StudyTabBarReport(body: ["items": []]))
    }

    func testSkipsItemsWithoutKeyOrLabel() {
        let report = StudyTabBarReport(body: [
            "visible": true,
            "items": [["key": "home"], ["key": "chat", "label": "Chat"], ["label": "Nameless"]],
        ])

        XCTAssertEqual(report?.items.map(\.key), ["chat"])
    }

    func testMapsKnownKeysToSymbolsAndFallsBackForUnknownOnes() {
        XCTAssertEqual(StudyTabBarReport.Item(key: "home", label: "", unseen: false).symbol, "house")
        XCTAssertEqual(StudyTabBarReport.Item(key: "ai_practice", label: "", unseen: false).symbol, "mic")
        XCTAssertEqual(StudyTabBarReport.Item(key: "profile", label: "", unseen: false).symbol, "person.crop.circle")
        XCTAssertEqual(StudyTabBarReport.Item(key: "new_tab", label: "", unseen: false).symbol, "circle")
    }
}

final class BottomBarMetricsTests: XCTestCase {
    func testExpandedMetricsOnPhoneWithHomeIndicator() {
        let metrics = BottomBarMetrics(isCompact: false, itemCount: 5, containerWidth: 440, bottomSafeAreaInset: 34)

        XCTAssertEqual(metrics.capsuleSize, CGSize(width: 394, height: 59))
        XCTAssertEqual(metrics.iconSize, 22)
        XCTAssertEqual(metrics.bottomGap, 23)
        XCTAssertEqual(metrics.reservedFootprint, 82)
    }

    func testCompactBarIsShorterAndKeepsItsBottomEdge() {
        for safeAreaInset: CGFloat in [0, 34] {
            let expanded = BottomBarMetrics(isCompact: false, itemCount: 5, containerWidth: 440, bottomSafeAreaInset: safeAreaInset)
            let compact = BottomBarMetrics(isCompact: true, itemCount: 5, containerWidth: 440, bottomSafeAreaInset: safeAreaInset)

            XCTAssertEqual(compact.capsuleSize.width, expanded.capsuleSize.width * 0.85, accuracy: 0.001)
            XCTAssertEqual(compact.capsuleSize.height, 44)
            XCTAssertEqual(compact.bottomGap, expanded.bottomGap)
            XCTAssertEqual(compact.reservedFootprint, expanded.reservedFootprint)
        }
    }

    func testSixItemsKeepA44PointHitAreaWhenCompactOnASmallPhone() {
        let compact = BottomBarMetrics(isCompact: true, itemCount: 6, containerWidth: 320, bottomSafeAreaInset: 0)

        XCTAssertGreaterThanOrEqual(compact.capsuleSize.width / 6, 44)
        XCTAssertLessThanOrEqual(compact.capsuleSize.width, 320)
    }

    func testLimitsWidthOnWideScreens() {
        let expanded = BottomBarMetrics(isCompact: false, itemCount: 4, containerWidth: 1024, bottomSafeAreaInset: 20)

        XCTAssertEqual(expanded.capsuleSize.width, 460)
    }
}
