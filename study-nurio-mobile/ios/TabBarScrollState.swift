import Foundation

struct TabBarScrollState {
    private(set) var isCompact = false
    private var referenceOffset: CGFloat?
    private let threshold: CGFloat = 24
    private let topTolerance: CGFloat = 8

    /// Offset is measured from the adjusted top of the scroll view.
    mutating func update(offset: CGFloat, maximumOffset: CGFloat, isUserScrolling: Bool) {
        guard offset >= 0, offset <= maximumOffset else {
            // Discard the bounce and start from a fresh offset on reentry.
            referenceOffset = nil
            return
        }

        if offset <= topTolerance {
            isCompact = false
            referenceOffset = offset
            return
        }

        guard isUserScrolling, let referenceOffset else {
            self.referenceOffset = offset
            return
        }

        let distance = isCompact ? referenceOffset - offset : offset - referenceOffset
        if distance >= threshold {
            isCompact.toggle()
            self.referenceOffset = offset
        } else {
            // Use the most recent peak or trough so jitter cannot accumulate.
            self.referenceOffset = isCompact ? max(referenceOffset, offset) : min(referenceOffset, offset)
        }
    }
}
