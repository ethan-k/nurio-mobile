import XCTest
@testable import Nurio

final class CustomerTabTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "CustomerTabTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testLaunchSelectsMeetOrTheFirstAvailableTab() {
        XCTAssertEqual(CustomerTab.launchIndex(in: CustomerTab.standard), 2)
        XCTAssertEqual(CustomerTab.launchIndex(in: CustomerTab.standard.filter { $0.key != "meet" }), 0)
    }

    func testUsesTheStandardTabsBeforeAnyReport() {
        XCTAssertEqual(CustomerTabStore(defaults: defaults).load().map(\.key),
                       ["home", "events", "meet", "chat", "clubs", "profile"])
    }

    func testSavedTabsAreUsedOnTheNextLaunch() throws {
        let tabs = try XCTUnwrap(CustomerTab.list(from: [entry("events"), entry("games", path: "/play"), entry("profile")]))
        CustomerTabStore(defaults: defaults).save(tabs)

        let loaded = CustomerTabStore(defaults: defaults).load()

        XCTAssertEqual(loaded.map(\.key), ["events", "games", "profile"])
        XCTAssertEqual(loaded[1].startURL(baseURL: URL(string: "https://nurio.kr")!).absoluteString, "https://nurio.kr/play")
        XCTAssertEqual(loaded[1].symbol, "gamecontroller")
    }

    func testDamagedSavedTabsFallBackToTheStandardTabs() {
        defaults.set(Data("broken".utf8), forKey: "customerTabs")

        XCTAssertEqual(CustomerTabStore(defaults: defaults).load(), CustomerTab.standard)
    }

    func testRejectsUnusableLists() {
        XCTAssertNil(CustomerTab.list(from: nil))
        XCTAssertNil(CustomerTab.list(from: [entry("home")]))
        XCTAssertNil(CustomerTab.list(from: (0..<7).map { entry("tab\($0)") }))
        XCTAssertNil(CustomerTab.list(from: [entry("home"), entry("home")]))
        XCTAssertNil(CustomerTab.list(from: [entry("home"), ["key": "events"]]))
        for path in ["", "home", "//example.org", "https://example.org", "/\\example.org"] {
            XCTAssertNil(CustomerTab.list(from: [entry("home"), entry("events", path: path)]), path)
        }
    }

    func testDropsThePageLanguageFromLinks() {
        let tabs = CustomerTab.list(from: [entry("home", path: "/ko/home"), entry("events", path: "/en/events?a=1")])

        XCTAssertEqual(tabs?.map(\.path), ["/home", "/events?a=1"])
    }

    func testUnknownIconsUseAGenericSymbol() {
        XCTAssertEqual(CustomerTab(key: "new", path: "/new", title: "New", icon: "new").symbol, "square.grid.2x2")
    }

    func testReportCarriesTheTabs() {
        let report = TabBarReport(body: ["visible": true, "tabs": [entry("home"), entry("chat")]])

        XCTAssertEqual(report?.tabs?.map(\.key), ["home", "chat"])
        XCTAssertNil(TabBarReport(body: ["visible": true])?.tabs)
        XCTAssertEqual(TabBarReport(body: ["visible": true, "tabs": "bad"])?.visible, true)
    }

    private func entry(_ key: String, path: String? = nil) -> [String: Any] {
        ["key": key, "path": path ?? "/\(key)", "title": key.capitalized, "icon": key]
    }
}
