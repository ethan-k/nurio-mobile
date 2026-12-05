import XCTest
import UIKit
@testable import Nurio

final class TabBarVisibilityTests: XCTestCase {
    private final class WebView {}

    func testUnreportedTabDefaultsToVisible() {
        let state = TabBarVisibility<WebView>()

        XCTAssertTrue(state.isVisible(for: nil))
        XCTAssertTrue(state.isVisible(for: WebView()))
    }

    func testSelectedMainWebViewAppliesHideAndRestore() {
        let main = WebView()
        var state = TabBarVisibility<WebView>()

        XCTAssertEqual(state.record(false, from: main, mainWebViews: [main], selectedWebView: main), false)
        XCTAssertFalse(state.isVisible(for: main))
        XCTAssertEqual(state.record(true, from: main, mainWebViews: [main], selectedWebView: main), true)
        XCTAssertTrue(state.isVisible(for: main))
    }

    func testBackgroundTabStoresItsLatestReportForSelection() {
        let selected = WebView()
        let background = WebView()
        let mainWebViews = [selected, background]
        var state = TabBarVisibility<WebView>()

        XCTAssertNil(state.record(true, from: background, mainWebViews: mainWebViews, selectedWebView: selected))
        XCTAssertNil(state.record(false, from: background, mainWebViews: mainWebViews, selectedWebView: selected))
        XCTAssertTrue(state.isVisible(for: selected))
        XCTAssertFalse(state.isVisible(for: background))
    }

    func testModalAndReplacedWebViewsAreIgnored() {
        let previousMain = WebView()
        let currentMain = WebView()
        let modal = WebView()
        var state = TabBarVisibility<WebView>()

        XCTAssertEqual(state.record(false, from: previousMain, mainWebViews: [previousMain], selectedWebView: previousMain), false)
        XCTAssertNil(state.record(true, from: previousMain, mainWebViews: [currentMain], selectedWebView: currentMain))
        XCTAssertNil(state.record(false, from: modal, mainWebViews: [currentMain], selectedWebView: currentMain))
        XCTAssertFalse(state.isVisible(for: previousMain))
        XCTAssertTrue(state.isVisible(for: modal))
        XCTAssertTrue(state.isVisible(for: currentMain))
    }
}

final class TabBarReportTests: XCTestCase {
    func testPageLoadIsOptionalOnVisibilityReports() {
        XCTAssertEqual(TabBarReport(body: ["visible": true, "pageLoaded": true])?.pageLoaded, true)
        XCTAssertEqual(TabBarReport(body: ["visible": true, "pageLoaded": false])?.pageLoaded, false)
        XCTAssertEqual(TabBarReport(body: ["visible": true])?.pageLoaded, false)
    }

    func testAvatarFieldDistinguishesMissingNullAndURL() {
        XCTAssertEqual(TabBarReport(body: ["visible": false])?.avatar, .unchanged)
        XCTAssertEqual(TabBarReport(body: ["visible": true, "avatarURL": NSNull()])?.avatar, .clear)

        let url = URL(string: "https://nurio.kr/rails/active_storage/avatar.png")!
        let report = TabBarReport(body: ["visible": true, "avatarURL": url.absoluteString])
        XCTAssertEqual(report?.avatar, .url(url))
        XCTAssertEqual(report?.visible, true)
    }

    func testMalformedAvatarFallsBackWithoutDiscardingVisibility() {
        for value: Any in ["", "/avatar.png", 42] {
            let report = TabBarReport(body: ["visible": false, "avatarURL": value])
            XCTAssertEqual(report?.avatar, .clear)
            XCTAssertEqual(report?.visible, false)
        }
        XCTAssertNil(TabBarReport(body: ["avatarURL": NSNull()]))
        XCTAssertNil(TabBarReport(body: ["visible": "true"]))
    }

    func testBadgeCountsAreReadOnlyWhenTheNavigationReportsThem() {
        let report = TabBarReport(body: ["visible": true, "chatUnreadCount": 2, "profileBadgeCount": 0])
        XCTAssertEqual(report?.badges, TabBarReport.Badges(chat: 2, profile: 0))
        XCTAssertNil(TabBarReport(body: ["visible": false])?.badges)
        XCTAssertEqual(TabBarReport(body: ["visible": true, "chatUnreadCount": "x"])?.badges,
                       TabBarReport.Badges(chat: 0, profile: 0))
    }
}

final class ProfileTabAvatarTests: XCTestCase {
    func testAllowsOnlyHTTPAndHTTPSOnAppAndStorageHosts() {
        let appURL = URL(string: "https://nurio.kr")!
        for value in ["https://nurio.kr/photo", "http://nurio.kr/photo", "https://storage.nurio.kr/photo?sig=abc"] {
            XCTAssertTrue(ProfileTabAvatar.allows(URL(string: value)!, appURL: appURL), value)
        }
        for value in ["file:///avatar.png", "ftp://nurio.kr/photo", "data:image/png;base64,AA",
                      "https://nurio.kr.example.org/photo", "https://study.nurio.kr/photo",
                      "https://storage.nurio.kr.example.org/photo", "https://user@nurio.kr/photo",
                      "https://nurio.kr:8443/photo"] {
            XCTAssertFalse(ProfileTabAvatar.allows(URL(string: value)!, appURL: appURL), value)
        }
        let localURL = URL(string: "http://localhost:3000")!
        XCTAssertTrue(ProfileTabAvatar.allows(localURL.appendingPathComponent("avatar.png"), appURL: localURL))
    }

    @MainActor
    func testIconsHaveEqualSizeAndScaleWithRingOnlyInSelectedImage() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
        let icon = ProfileTabAvatar.icon(from: photo, scale: 2)
        let selected = ProfileTabAvatar.icon(from: photo, scale: 2, ringColor: .red)
        for image in [icon, selected] {
            XCTAssertEqual(image.size, CGSize(width: 26, height: 26))
            XCTAssertEqual(image.scale, 2)
            XCTAssertEqual(image.renderingMode, .alwaysOriginal)
            XCTAssertEqual(try pixel(in: image, x: 26, y: 26), [0, 0, 255, 255])
            XCTAssertEqual(try pixel(in: image, x: 0, y: 0)[3], 0)
        }
        XCTAssertEqual(try pixel(in: icon, x: 1, y: 26)[3], 0)
        XCTAssertEqual(try pixel(in: selected, x: 1, y: 26), [255, 0, 0, 255])
    }

    @MainActor
    func testIconCanBeRenderedLargerWithTheRingOnTheEdge() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        let selected = ProfileTabAvatar.icon(from: photo, scale: 2, size: 30, ringColor: .red)

        XCTAssertEqual(selected.size, CGSize(width: 30, height: 30))
        XCTAssertEqual(try pixel(in: selected, x: 30, y: 30), [0, 0, 255, 255])
        XCTAssertEqual(try pixel(in: selected, x: 1, y: 30), [255, 0, 0, 255])
    }

    private func pixel(in image: UIImage, x: Int, y: Int) throws -> [UInt8] {
        let crop = try XCTUnwrap(image.cgImage?.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var rgba = [UInt8](repeating: 0, count: 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return rgba
    }
}
