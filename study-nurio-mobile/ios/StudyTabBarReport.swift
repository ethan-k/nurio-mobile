import Foundation

/// What the page says about its own bottom navigation (`#study-bottom-navigation`).
/// The web nav stays the source of truth for which tabs a learner has.
struct StudyTabBarReport: Equatable {
    struct Item: Equatable {
        let key: String
        let label: String
        let unseen: Bool

        var symbol: String {
            switch key {
            case "home": return "house"
            case "pair_practice": return "person.2"
            case "chat": return "bubble.left.and.bubble.right"
            case "ai_practice": return "mic"
            case "activity": return "calendar"
            case "profile": return "person.crop.circle"
            default: return "circle"
            }
        }
    }

    let visible: Bool
    let pageLoaded: Bool
    let items: [Item]
    let activeIndex: Int?

    init?(body: Any) {
        guard let fields = body as? [String: Any], let visible = fields["visible"] as? Bool else { return nil }

        var items: [Item] = []
        var activeIndex: Int?
        for entry in fields["items"] as? [[String: Any]] ?? [] {
            guard let key = entry["key"] as? String, !key.isEmpty,
                  let label = entry["label"] as? String else { continue }
            if entry["active"] as? Bool == true { activeIndex = items.count }
            items.append(Item(key: key, label: label, unseen: entry["unseen"] as? Bool ?? false))
        }

        self.visible = visible && !items.isEmpty
        pageLoaded = fields["pageLoaded"] as? Bool ?? false
        self.items = self.visible ? items : []
        self.activeIndex = self.visible ? activeIndex : nil
    }
}
