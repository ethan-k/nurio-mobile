import UIKit
import XCTest

@testable import NurioPartner

final class PartnerSceneTests: XCTestCase {
  @MainActor
  func testScannerIsReachableFromPortal() throws {
    let scene = try XCTUnwrap(
      UIApplication.shared.connectedScenes.compactMap { $0.delegate as? PartnerScene }.first)
    let root = try XCTUnwrap(scene.window?.rootViewController as? PartnerContainer)
    root.view.layoutIfNeeded()
    XCTAssertGreaterThan(root.view.safeAreaInsets.top, 0)
    XCTAssertGreaterThan(root.view.safeAreaInsets.bottom, 0)
    try verifyLayout(root)
  }

  @MainActor
  func testLandscapeInsets() throws {
    let root = PartnerContainer(navigation: UINavigationController()) {}
    root.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    let scene = try XCTUnwrap(
      UIApplication.shared.connectedScenes.compactMap { $0.delegate as? PartnerScene }.first)
    let window = try XCTUnwrap(scene.window)
    window.addSubview(root.view)
    defer { root.view.removeFromSuperview() }
    root.additionalSafeAreaInsets = .init(top: 0, left: 59, bottom: 21, right: 59)
    root.view.layoutIfNeeded()
    XCTAssertGreaterThan(root.view.safeAreaInsets.left, 0)
    XCTAssertGreaterThan(root.view.safeAreaInsets.right, 0)
    try verifyLayout(root)
  }

  @MainActor
  private func verifyLayout(_ root: PartnerContainer) throws {
    let navigation = try XCTUnwrap(root.children.first as? UINavigationController)
    XCTAssertTrue(root.scan.isEnabled)
    XCTAssertTrue(root.scan.allControlEvents.contains(.touchUpInside))
    XCTAssertGreaterThanOrEqual(root.scan.frame.height, 44)
    XCTAssertTrue(root.view.safeAreaLayoutGuide.layoutFrame.contains(root.scan.frame))
    XCTAssertTrue(root.view.safeAreaLayoutGuide.layoutFrame.contains(navigation.view.frame))
    XCTAssertLessThan(navigation.view.frame.maxY, root.scan.frame.minY)
  }
}
