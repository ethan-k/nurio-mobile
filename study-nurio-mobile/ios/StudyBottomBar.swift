import UIKit

@MainActor
protocol StudyBottomBarDelegate: AnyObject {
    func bottomBar(_ bar: StudyBottomBar, didTap index: Int)
}

/// Floating capsule tab bar, ported from the customer app's NurioBottomBar.
/// Unlike the customer bar its tabs come from the page, so they can change.
final class StudyBottomBar: UIView {
    weak var delegate: StudyBottomBarDelegate?

    private let capsule: UIVisualEffectView
    private let selectionPill = UIView()
    private var buttons: [ItemButton] = []
    private(set) var items: [StudyTabBarReport.Item] = []
    private var selectedIndex: Int?
    private var isCompact = false
    private(set) var isVisible = false

    override init(frame: CGRect) {
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            capsule = UIVisualEffectView(effect: glass)
            capsule.cornerConfiguration = .capsule()
        } else {
            capsule = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
            capsule.clipsToBounds = true
        }
        super.init(frame: frame)

        addSubview(capsule)
        capsule.isHidden = true
        accessibilityElementsHidden = true
        selectionPill.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        selectionPill.isUserInteractionEnabled = false
        capsule.contentView.addSubview(selectionPill)
        addInteraction(UILargeContentViewerInteraction())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("StudyBottomBar must be created programmatically.")
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let safeBounds = bounds.inset(by: safeAreaInsets)
        let metrics = BottomBarMetrics(isCompact: isCompact, itemCount: buttons.count, containerWidth: safeBounds.width,
                                       bottomSafeAreaInset: safeAreaInsets.bottom)
        capsule.bounds.size = metrics.capsuleSize
        capsule.center = CGPoint(x: safeBounds.midX,
                                 y: bounds.maxY - metrics.bottomGap - metrics.capsuleSize.height / 2)
        if #unavailable(iOS 26.0) {
            capsule.layer.cornerRadius = capsule.bounds.height / 2
            let scale = traitCollection.displayScale
            capsule.layer.borderWidth = scale > 0 ? 1 / scale : 1
            capsule.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        }

        guard !buttons.isEmpty else { return }
        let itemWidth = capsule.bounds.width / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * itemWidth, y: 0,
                                  width: itemWidth, height: capsule.bounds.height)
            button.updateIcon(pointSize: metrics.iconSize)
        }
        if let selectedIndex, buttons.indices.contains(selectedIndex) {
            selectionPill.isHidden = false
            selectionPill.frame = buttons[selectedIndex].frame.insetBy(dx: 5, dy: 5)
            selectionPill.layer.cornerRadius = selectionPill.bounds.height / 2
        } else {
            selectionPill.isHidden = true
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsLayout()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isVisible else { return false }
        let shape = UIBezierPath(roundedRect: capsule.bounds, cornerRadius: capsule.bounds.height / 2)
        return shape.contains(convert(point, to: capsule))
    }

    /// Rebuilds the buttons only when the tab set changes, so the pill can animate between tabs.
    func setItems(_ newItems: [StudyTabBarReport.Item], selectedIndex newSelection: Int?, animated: Bool) {
        if newItems.map(\.key) != items.map(\.key) || newItems.map(\.label) != items.map(\.label) {
            buttons.forEach { $0.removeFromSuperview() }
            buttons = newItems.enumerated().map { index, item in
                let button = ItemButton(item: item)
                button.tag = index
                button.addTarget(self, action: #selector(itemTapped(_:)), for: .touchUpInside)
                capsule.contentView.addSubview(button)
                return button
            }
            accessibilityElements = buttons
            selectedIndex = nil
            items = newItems
            UIView.performWithoutAnimation { setNeedsLayout(); layoutIfNeeded() }
        }
        items = newItems
        for (button, item) in zip(buttons, newItems) { button.unseen = item.unseen }

        guard newSelection != selectedIndex else { return }
        selectedIndex = newSelection
        for (index, button) in buttons.enumerated() { button.isSelected = index == newSelection }
        animateLayout(animated: animated)
    }

    func setCompact(_ compact: Bool, animated: Bool) {
        guard compact != isCompact else { return }
        isCompact = compact
        animateLayout(animated: animated)
    }

    func setVisible(_ visible: Bool, animated: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        accessibilityElementsHidden = !visible
        layoutIfNeeded()
        // Slide instead of fading: a visual effect view at partial alpha can lose its glass.
        let offscreen = bounds.maxY - (capsule.center.y - capsule.bounds.height / 2) + 8
        let updates = {
            self.capsule.transform = visible ? .identity : CGAffineTransform(translationX: 0, y: offscreen)
        }
        let finish = { (_: Bool) in
            if !self.isVisible { self.capsule.isHidden = true }
        }
        if visible {
            if capsule.isHidden { capsule.transform = CGAffineTransform(translationX: 0, y: offscreen) }
            capsule.isHidden = false
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.25, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
                           animations: updates, completion: finish)
        } else {
            updates()
            finish(true)
        }
    }

    private func animateLayout(animated: Bool) {
        setNeedsLayout()
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.layoutIfNeeded()
            }
        } else {
            UIView.performWithoutAnimation {
                self.layoutIfNeeded()
            }
        }
    }

    @objc private func itemTapped(_ sender: UIButton) {
        delegate?.bottomBar(self, didTap: sender.tag)
    }

    private final class ItemButton: UIButton {
        private let item: StudyTabBarReport.Item
        private let icon = UIImageView()
        private let dot = UIView()

        var unseen = false {
            didSet {
                dot.isHidden = !unseen
                accessibilityValue = unseen ? NSLocalizedString("tab_unseen_badge", comment: "New content badge") : nil
            }
        }

        override var isSelected: Bool {
            didSet {
                accessibilityTraits = isSelected ? [.button, .selected] : [.button]
            }
        }

        init(item: StudyTabBarReport.Item) {
            self.item = item
            super.init(frame: .zero)
            isAccessibilityElement = true
            accessibilityLabel = item.label
            accessibilityTraits = [.button]
            showsLargeContentViewer = true
            largeContentTitle = item.label
            tintColor = .label
            icon.contentMode = .scaleAspectFit
            icon.isUserInteractionEnabled = false
            addSubview(icon)
            dot.backgroundColor = .systemBlue
            dot.isUserInteractionEnabled = false
            dot.bounds.size = CGSize(width: 7, height: 7)
            dot.layer.cornerRadius = 3.5
            dot.isHidden = true
            addSubview(dot)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("ItemButton must be created programmatically.")
        }

        func updateIcon(pointSize: CGFloat) {
            let symbol = isSelected ? "\(item.symbol).fill" : item.symbol
            let image = UIImage(systemName: symbol) ?? UIImage(systemName: item.symbol)
            let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            icon.image = image?.withConfiguration(configuration).withRenderingMode(.alwaysTemplate)
            icon.bounds.size = icon.image?.size ?? .zero
            icon.center = CGPoint(x: bounds.midX, y: bounds.midY)
            largeContentImage = image
            scalesLargeContentImage = true
            dot.center = CGPoint(x: icon.frame.maxX + 1, y: icon.frame.minY + 1)
        }
    }
}
