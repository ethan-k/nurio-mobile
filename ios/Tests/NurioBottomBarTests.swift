import UIKit
import XCTest
@testable import Nurio

@MainActor
final class NurioBottomBarTests: XCTestCase {
    private final class Delegate: NurioBottomBarDelegate {
        var tappedIndex: Int?

        func bottomBar(_ bar: NurioBottomBar, didTap index: Int) {
            tappedIndex = index
        }
    }

    func testTappingAnItemReportsItsIndex() throws {
        let bar = makeBar()
        let delegate = Delegate()
        bar.delegate = delegate

        let buttons = try XCTUnwrap(bar.accessibilityElements as? [UIButton])
        XCTAssertEqual(buttons.count, 6)
        buttons[3].sendActions(for: .touchUpInside)

        XCTAssertEqual(delegate.tappedIndex, 3)
    }

    func testCompactingShrinksTheCapsuleAndKeepsAccessibleHitAreas() throws {
        let bar = makeBar()
        let buttons = try XCTUnwrap(bar.accessibilityElements as? [UIButton])
        let expandedItemWidth = buttons[0].bounds.width
        XCTAssertEqual(buttons[0].bounds.height, 59)
        XCTAssertTrue(bar.point(inside: CGPoint(x: 30, y: 762.5), with: nil))

        bar.setCompact(true, animated: false)

        XCTAssertEqual(buttons[0].bounds.height, 44)
        XCTAssertFalse(bar.point(inside: CGPoint(x: 220, y: 740), with: nil))
        XCTAssertTrue(bar.point(inside: CGPoint(x: 220, y: 790), with: nil))
        XCTAssertEqual(buttons[0].bounds.width, expandedItemWidth * 0.85, accuracy: 0.001)
        XCTAssertFalse(bar.point(inside: CGPoint(x: 30, y: 762.5), with: nil))
        for button in buttons {
            XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
            XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
        }
    }

    func testSelectionUpdatesTheButtonTraitsAndKeepsTheLargeContentTitle() throws {
        let bar = makeBar()
        let buttons = try XCTUnwrap(bar.accessibilityElements as? [UIButton])
        XCTAssertTrue(buttons[0].accessibilityTraits.contains(.selected))

        bar.setSelectedIndex(2, animated: false)

        XCTAssertFalse(buttons[0].accessibilityTraits.contains(.selected))
        XCTAssertTrue(buttons[2].accessibilityTraits.contains([.button, .selected]))
        XCTAssertEqual(buttons[2].accessibilityLabel, "Meet")
        XCTAssertTrue(buttons[2].showsLargeContentViewer)
        XCTAssertEqual(buttons[2].largeContentTitle, "Meet")
    }

    func testTouchesOutsideTheRoundedEndsReachTheContentBelow() {
        let bar = makeBar()

        XCTAssertTrue(bar.point(inside: CGPoint(x: 60, y: 762.5), with: nil))
        XCTAssertFalse(bar.point(inside: CGPoint(x: 24, y: 734), with: nil))
        XCTAssertFalse(bar.point(inside: CGPoint(x: 416, y: 791), with: nil))
    }

    func testHidingSlidesTheGlassAwayWithoutFadingIt() throws {
        let bar = makeBar()
        let capsule = try XCTUnwrap(bar.subviews.first)

        bar.setVisible(false, animated: false)

        XCTAssertEqual(capsule.alpha, 1)
        XCTAssertTrue(capsule.isHidden)
        XCTAssertGreaterThan(capsule.frame.minY, bar.bounds.maxY)
        XCTAssertFalse(bar.point(inside: CGPoint(x: 60, y: 762.5), with: nil))

        bar.setVisible(true, animated: false)

        XCTAssertFalse(capsule.isHidden)
        XCTAssertEqual(capsule.transform, .identity)
        XCTAssertTrue(bar.point(inside: CGPoint(x: 60, y: 762.5), with: nil))
    }

    private func makeBar() -> NurioBottomBar {
        let bar = NurioBottomBar(items: ["Home", "Events", "Meet", "Chat", "Clubs", "Profile"].map {
            .init(title: $0, symbol: "circle")
        })
        bar.frame = CGRect(x: 0, y: 0, width: 440, height: 800)
        bar.layoutIfNeeded()
        return bar
    }
}
