import Foundation

/// One bottom tab. The website's bottom navigation supplies the list, so tabs change without an app release.
struct CustomerTab: Codable, Equatable {
    static let allowedCount = 2...6

    let key: String
    let path: String
    let title: String
    let icon: String

    /// Used until a page has reported its own list.
    static let standard = ["home", "events", "meet", "chat", "clubs", "profile"].map { key in
        CustomerTab(key: key, path: "/\(key)",
                    title: NSLocalizedString("tab_\(key)", comment: "Customer tab title"), icon: key)
    }

    static func launchIndex(in tabs: [CustomerTab]) -> Int {
        tabs.firstIndex { $0.key == "meet" } ?? 0
    }

    var symbol: String {
        switch icon {
        case "home": return "house"
        case "events": return "safari"
        case "meet": return "hand.wave"
        case "chat": return "bubble.left.and.bubble.right"
        case "clubs": return "person.3"
        case "profile": return "person.crop.circle"
        case "calendar", "ticket", "heart", "star", "gift", "book", "map", "bell": return icon
        case "games": return "gamecontroller"
        default: return "square.grid.2x2"
        }
    }

    func startURL(baseURL: URL) -> URL {
        URL(string: path, relativeTo: baseURL)!.absoluteURL
    }

    /// Rejects the whole list when any part is unusable, so a bad page cannot break the bar.
    static func list(from value: Any?) -> [CustomerTab]? {
        guard let entries = value as? [[String: Any]] else { return nil }
        let tabs = entries.compactMap { entry -> CustomerTab? in
            guard let key = entry["key"] as? String, let path = entry["path"] as? String,
                  let title = entry["title"] as? String, let icon = entry["icon"] as? String else { return nil }
            // Without the page's language prefix, the server keeps choosing the member's own language.
            return CustomerTab(key: key, path: LocalePath.stripLocalePrefix(path), title: title, icon: icon)
        }
        return tabs.count == entries.count && isUsable(tabs) ? tabs : nil
    }

    static func isUsable(_ tabs: [CustomerTab]) -> Bool {
        allowedCount.contains(tabs.count) && Set(tabs.map(\.key)).count == tabs.count && tabs.allSatisfy { tab in
            !tab.key.isEmpty && !tab.title.isEmpty && tab.path.hasPrefix("/") && !tab.path.hasPrefix("//") &&
                !tab.path.contains("\\") && URL(string: tab.path) != nil
        }
    }
}

/// Keeps the last reported list for the next launch, so tabs never move while the app is open.
struct CustomerTabStore {
    private static let key = "customerTabs"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [CustomerTab] {
        guard let data = defaults.data(forKey: Self.key),
              let tabs = try? JSONDecoder().decode([CustomerTab].self, from: data),
              CustomerTab.isUsable(tabs) else { return CustomerTab.standard }
        return tabs
    }

    func save(_ tabs: [CustomerTab]) {
        guard let data = try? JSONEncoder().encode(tabs) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
