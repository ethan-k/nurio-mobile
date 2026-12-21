import XCTest

@testable import NurioPartner

final class PartnerRouteTests: XCTestCase {
  func testScansOnlyUnambiguousPartnerCodes() {
    for path in [
      "/activate?token=a_B--z", "/scan?token=abc%2BZ%2F%3D", "/activate?lang=ko&token=x",
    ] {
      let address = "https://partner.nurio.kr" + path
      XCTAssertEqual(PartnerRoute.scan(address)?.absoluteString, address)
    }
    for address in [
      "https://partner.nurio.kr/activate", "https://partner.nurio.kr/scan?token=",
      "https://partner.nurio.kr/scan?token=x&token=y",
      "https://partner.nurio.kr/scan?token=x&lang=ja",
      "https://partner.nurio.kr/scan?token=x#abc",
      "https://partner.nurio.kr/report.csv?token=x",
      "https://partner.nurio.kr/%73can?token=x",
      "https://partner.nurio.kr/scan?token=%0A",
      "https://partner.nurio.kr/scan?token=%20",
      "https://partner.nurio.kr/scan?token=%26url%3D",
      "https://partner.nurio.kr/scan?token=x&",
    ] {
      XCTAssertNil(PartnerRoute.scan(address), address)
    }
  }
  func testRejectsUntrustedNavigationAndCodes() {
    for origin in [
      "https://partner.nurio.kr.evil.org", "https://nurio.kr", "http://partner.nurio.kr",
      "https://user@partner.nurio.kr", "https://partner.nurio.kr:9999", "file://partner.nurio.kr",
    ] {
      let address = origin + "/activate?token=x"
      XCTAssertFalse(PartnerRoute.accepts(URL(string: address)!))
      XCTAssertNil(PartnerRoute.scan(address))
    }
    XCTAssertTrue(PartnerRoute.accepts(PartnerRoute.start))
  }
  func testExportIsRestrictedToPartnerCSV() {
    XCTAssertTrue(
      PartnerRoute.isReport(URL(string: "https://partner.nurio.kr/report.csv?from=2026-12-01")!))
    XCTAssertFalse(PartnerRoute.isReport(URL(string: "https://nurio.kr/report.csv")!))
    XCTAssertFalse(PartnerRoute.isReport(URL(string: "https://partner.nurio.kr/report.csv/")!))
  }
}
