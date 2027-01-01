import Foundation

/// Decides which event-group Live Activities to end. Kept free of ActivityKit so
/// the rules are unit-testable: at most one activity per event and nothing past
/// its end time. The group replaces the countdown; otherwise the newest survives.
enum EventGroupActivityPruning {
    struct Snapshot: Equatable {
        let id: String
        let eventId: Int
        let staleDate: Date?
        /// Position in `Activity.activities`; a larger value means started later.
        let order: Int
        /// Counting down to the start instead of showing the group.
        var isCountdown = false
    }

    static func idsToEnd(_ snapshots: [Snapshot], now: Date) -> [String] {
        let expired = snapshots.filter { isExpired($0, now: now) }
        let live = snapshots.filter { !isExpired($0, now: now) }
        let duplicates = Dictionary(grouping: live, by: \.eventId).values.flatMap { group in
            group.sorted(by: outranks).dropFirst()
        }

        return (expired + duplicates).sorted { $0.order < $1.order }.map(\.id)
    }

    /// The group activity to keep for `eventId` (the newest), if any. A countdown
    /// is never reused for the group: iOS ends it eight hours after it began.
    static func survivor(for eventId: Int, in snapshots: [Snapshot]) -> Snapshot? {
        snapshots.filter { $0.eventId == eventId && !$0.isCountdown }.max { $0.order < $1.order }
    }

    /// The activities to end when the My Group page syncs `eventId`. A page
    /// without a group ends the group activity but leaves the countdown running.
    static func idsToEnd(syncing eventId: Int, showsGroup: Bool, in snapshots: [Snapshot]) -> [String] {
        let survivorId = showsGroup ? survivor(for: eventId, in: snapshots)?.id : nil
        return
            snapshots
            .filter { $0.eventId == eventId && $0.id != survivorId && (showsGroup || !$0.isCountdown) }
            .map(\.id)
    }

    private static func outranks(_ lhs: Snapshot, _ rhs: Snapshot) -> Bool {
        lhs.isCountdown == rhs.isCountdown ? lhs.order > rhs.order : !lhs.isCountdown
    }

    static func isExpired(_ snapshot: Snapshot, now: Date) -> Bool {
        guard let staleDate = snapshot.staleDate else { return false }
        return staleDate <= now
    }
}
