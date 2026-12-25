import Foundation

/// The countdown content the server sends. The labels arrive in the member's
/// nurio language, which can differ from the language of the iPhone.
struct EventCountdown: Codable, Hashable {
    /// The current title; the activity's own attributes keep the one it started with.
    var title: String?
    /// Seconds since 1970.
    var startsAt: Int
    /// Date and time, already formatted.
    var when: String
    var place: String?
    var startsInLabel: String
    var startedLabel: String
    var url: String

    var startDate: Date {
        Date(timeIntervalSince1970: TimeInterval(startsAt))
    }

    /// What the system timer text counts through, or nil once the meetup started.
    func timerInterval(now: Date) -> ClosedRange<Date>? {
        now < startDate ? now...startDate : nil
    }

    /// Opens the meetup inside the app, through the app's own `nurio://open` link.
    var openURL: URL? {
        var components = URLComponents()
        components.scheme = "nurio"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: url)]
        return components.url
    }
}
