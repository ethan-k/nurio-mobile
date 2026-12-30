import Foundation

struct TabBarReport: Equatable {
    enum Avatar: Equatable {
        case unchanged
        case clear
        case url(URL)
    }

    struct Badges: Equatable {
        let chat: Int
        let profile: Int
    }

    let visible: Bool
    let pageLoaded: Bool
    let avatar: Avatar
    /// Nil when the page has no member navigation, so the last known counts stay.
    let badges: Badges?
    /// The website's current tabs. Nil when the page has none or they are unusable.
    let tabs: [CustomerTab]?

    init?(body: Any) {
        guard let fields = body as? [String: Any], let visible = fields["visible"] as? Bool else { return nil }
        self.visible = visible
        pageLoaded = fields["pageLoaded"] as? Bool ?? false
        tabs = CustomerTab.list(from: fields["tabs"])
        if visible {
            badges = Badges(chat: max(0, fields["chatUnreadCount"] as? Int ?? 0),
                            profile: max(0, fields["profileBadgeCount"] as? Int ?? 0))
        } else {
            badges = nil
        }
        if let value = fields["avatarURL"] {
            if let string = value as? String, let url = URL(string: string), url.scheme != nil {
                avatar = .url(url)
            } else {
                avatar = .clear
            }
        } else {
            avatar = .unchanged
        }
    }
}

struct TabBarVisibility<WebView: AnyObject> {
    private struct Report {
        weak var webView: WebView?
        let visible: Bool
    }

    private var reports: [ObjectIdentifier: Report] = [:]

    func isVisible(for webView: WebView?) -> Bool {
        guard let webView, let report = reports[ObjectIdentifier(webView)], report.webView === webView else {
            return true
        }
        return report.visible
    }

    mutating func record(
        _ visible: Bool,
        from webView: WebView,
        mainWebViews: [WebView],
        selectedWebView: WebView?
    ) -> Bool? {
        guard mainWebViews.contains(where: { $0 === webView }) else { return nil }

        // Hotwire can replace the main session's web view after a process termination.
        reports = reports.filter { $0.value.webView != nil }
        reports[ObjectIdentifier(webView)] = Report(webView: webView, visible: visible)
        return webView === selectedWebView ? visible : nil
    }
}
