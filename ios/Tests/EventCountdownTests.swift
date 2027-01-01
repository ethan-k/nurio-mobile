import XCTest
@testable import Nurio

final class EventCountdownTests: XCTestCase {
    private let serverState = """
        {"countdown":{"title":"Saturday Coffee Exchange","startsAt":1805104800,"when":"Sat, Mar 13, 7:00 PM","place":"Cafe Haru",
        "startsInLabel":"Starts in","startedLabel":"The meetup has started","url":"https://nurio.kr/events/42"}}
        """

    @available(iOS 16.1, *)
    private func decodeState(_ json: String) throws -> EventGroupAttributes.ContentState {
        try JSONDecoder().decode(EventGroupAttributes.ContentState.self, from: Data(json.utf8))
    }

    private func countdown() throws -> EventCountdown {
        guard #available(iOS 16.1, *) else { throw XCTSkip("Live Activities need iOS 16.1") }
        return try XCTUnwrap(decodeState(serverState).countdown)
    }

    func testShouldDecodeTheServersCountdown() throws {
        let countdown = try countdown()

        XCTAssertEqual(countdown.startDate, Date(timeIntervalSince1970: 1_805_104_800))
        XCTAssertEqual(countdown.when, "Sat, Mar 13, 7:00 PM")
        XCTAssertEqual(countdown.place, "Cafe Haru")
        XCTAssertEqual(countdown.title, "Saturday Coffee Exchange")
    }

    func testShouldStillDecodeAGroupFromAServerWithoutCountdowns() throws {
        guard #available(iOS 16.1, *) else { throw XCTSkip("Live Activities need iOS 16.1") }

        let state = try decodeState(#"{"groupName":"Table 3","topic":null}"#)

        XCTAssertEqual(state.groupName, "Table 3")
        XCTAssertNil(state.countdown)
    }

    func testShouldDecodeACountdownWithoutAPlace() throws {
        guard #available(iOS 16.1, *) else { throw XCTSkip("Live Activities need iOS 16.1") }

        let state = try decodeState(serverState.replacingOccurrences(of: #""place":"Cafe Haru","#, with: ""))

        XCTAssertNotNil(state.countdown)
        XCTAssertNil(state.countdown?.place)
    }

    func testShouldCountOnlyUntilTheStart() throws {
        let countdown = try countdown()
        let oneMinuteBefore = countdown.startDate.addingTimeInterval(-60)

        XCTAssertEqual(countdown.timerInterval(now: oneMinuteBefore), oneMinuteBefore...countdown.startDate)
        XCTAssertNil(countdown.timerInterval(now: countdown.startDate))
        XCTAssertNil(countdown.timerInterval(now: countdown.startDate.addingTimeInterval(60)))
    }

    func testShouldOpenTheMeetupPageInTheApp() throws {
        let openURL = try XCTUnwrap(countdown().openURL)

        let destination = AppRouteCoordinator.destinationURL(for: openURL, baseURL: URL(string: "https://nurio.kr")!)

        XCTAssertEqual(destination, URL(string: "https://nurio.kr/events/42"))
    }
}

final class EventCountdownPruningTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func snapshot(_ id: String, event: Int = 1, order: Int, countdown: Bool, staleDate: Date? = nil)
        -> EventGroupActivityPruning.Snapshot
    {
        .init(id: id, eventId: event, staleDate: staleDate, order: order, isCountdown: countdown)
    }

    func testShouldKeepTheGroupOverTheCountdownWhateverTheirOrder() {
        let snapshots = [snapshot("group", order: 0, countdown: false), snapshot("countdown", order: 1, countdown: true)]

        XCTAssertEqual(EventGroupActivityPruning.idsToEnd(snapshots, now: now), ["countdown"])
    }

    func testShouldKeepTheNewestCountdownWhenAMeetupMoved() {
        let snapshots = [snapshot("old", order: 0, countdown: true), snapshot("new", order: 1, countdown: true)]

        XCTAssertEqual(EventGroupActivityPruning.idsToEnd(snapshots, now: now), ["old"])
    }

    func testShouldEndACountdownOnceTheMeetupStarted() {
        XCTAssertEqual(
            EventGroupActivityPruning.idsToEnd([snapshot("done", order: 0, countdown: true, staleDate: now)], now: now),
            ["done"]
        )
    }

    func testShouldLeaveTheCountdownRunningWhenThePageHasNoGroup() {
        let snapshots = [
            snapshot("countdown", order: 0, countdown: true),
            snapshot("group", order: 1, countdown: false),
            snapshot("other", event: 2, order: 2, countdown: false),
        ]

        XCTAssertEqual(EventGroupActivityPruning.idsToEnd(syncing: 1, showsGroup: false, in: snapshots), ["group"])
    }

    func testShouldReplaceTheCountdownWithAFreshGroupActivity() {
        let snapshots = [snapshot("countdown", order: 0, countdown: true)]

        XCTAssertNil(EventGroupActivityPruning.survivor(for: 1, in: snapshots))
        XCTAssertEqual(EventGroupActivityPruning.idsToEnd(syncing: 1, showsGroup: true, in: snapshots), ["countdown"])
    }

    func testShouldKeepTheNewestGroupActivityWhenThePageShowsAGroup() {
        let snapshots = [
            snapshot("old", order: 0, countdown: false),
            snapshot("new", order: 1, countdown: false),
            snapshot("countdown", order: 2, countdown: true),
        ]

        XCTAssertEqual(EventGroupActivityPruning.idsToEnd(syncing: 1, showsGroup: true, in: snapshots), ["old", "countdown"])
    }
}

@MainActor
final class EventCountdownTokenTests: XCTestCase {
    private func withStore(_ body: (LiveActivityTokenStore, UserDefaults) throws -> Void) rethrows {
        let suiteName = "EventCountdownTokenTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try body(LiveActivityTokenStore(defaults: defaults, notificationCenter: NotificationCenter()), defaults)
    }

    func testShouldTellTheServerWhichActivityIsACountdown() {
        withStore { store, _ in
            store.updateActivityToken(Data([0x01]), activityId: "a", eventId: 7, isCountdown: true)
            store.updateActivityToken(Data([0x02]), activityId: "b", eventId: 7)

            XCTAssertEqual(
                store.payload(fcmToken: nil).tokens,
                [
                    .init(kind: "activity", token: "01", eventId: 7, countdown: true),
                    .init(kind: "activity", token: "02", eventId: 7, countdown: false),
                ])
        }
    }

    func testShouldReadTokensSavedByAnOlderAppVersion() {
        withStore { store, defaults in
            defaults.set(Data(#"{"a":{"token":"01","eventId":7}}"#.utf8), forKey: "liveActivity.activityTokens")

            XCTAssertEqual(store.payload(fcmToken: nil).tokens, [.init(kind: "activity", token: "01", eventId: 7, countdown: false)])
        }
    }
}
