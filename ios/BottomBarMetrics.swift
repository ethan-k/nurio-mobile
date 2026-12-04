import Foundation

struct BottomBarMetrics {
    private static let expandedHeight: CGFloat = 59
    static let maximumAvatarSize: CGFloat = 30

    let capsuleSize: CGSize
    let iconSize: CGFloat
    let avatarSize: CGFloat
    let bottomGap: CGFloat
    let reservedFootprint: CGFloat

    init(isCompact: Bool, containerWidth: CGFloat, bottomSafeAreaInset: CGFloat) {
        let compactScale: CGFloat = 0.85
        let minimumWidth: CGFloat = 5 * 44
        // Reduce the side margins in narrow windows to preserve the button hit areas.
        let expandedWidth = min(460, containerWidth, max(minimumWidth / compactScale, containerWidth - 46))
        let height: CGFloat = isCompact ? 44 : Self.expandedHeight
        let width = isCompact ? max(min(containerWidth, minimumWidth), expandedWidth * compactScale) : expandedWidth

        capsuleSize = CGSize(width: width, height: height)
        iconSize = isCompact ? 19 : 22
        avatarSize = isCompact ? 25 : Self.maximumAvatarSize
        reservedFootprint = Self.expandedFootprint(bottomSafeAreaInset: bottomSafeAreaInset)
        // The bottom edge stays put, so the whole bar gets shorter while scrolling down.
        bottomGap = reservedFootprint - Self.expandedHeight
    }

    static func expandedFootprint(bottomSafeAreaInset: CGFloat) -> CGFloat {
        expandedHeight + (bottomSafeAreaInset > 0 ? 23 : 8)
    }
}
