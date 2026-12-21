import XCTest

@testable import NurioHost

final class HostRouteTests: XCTestCase {
  func testOnlyHostAndLoginRoutesStayInside() {
    for path in [
      "/auth/login", "/auth/logout", "/signup", "/hosts/events", "/events/1", "/hosts/dashboard",
      "/ko/hosts/events/51/edit",
      "/en/events/51/manage/games", "/login?return_to=/hosts/events",
    ] {
      XCTAssertTrue(HostRoute.accepts(URL(string: "https://nurio.kr" + path)!), path)
    }
    for address in [
      "https://nurio.kr/admin", "https://nurio.kr/hosts/events/../admin", "https://nurio.kr/events",
      "http://nurio.kr/hosts/events", "https://nurio.kr.example.com/hosts/events",
      "https://nurio.kr:8080/login",
    ] {
      XCTAssertFalse(HostRoute.accepts(URL(string: address)!), address)
    }
  }

  func testScannerOnlyPromptsOnHostEvents() {
    XCTAssertTrue(
      HostRoute.isScanner(
        URL(string: "https://nurio.kr/ko/events/116/attendance/scanner?mode=express")!))
    XCTAssertFalse(
      HostRoute.isScanner(URL(string: "https://example.org/events/116/attendance/scanner")!))
    XCTAssertFalse(HostRoute.isScanner(HostRoute.start))
  }
}
