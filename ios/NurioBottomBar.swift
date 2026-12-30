import UIKit

@MainActor
protocol NurioBottomBarDelegate: AnyObject {
    func bottomBar(_ bar: NurioBottomBar, didTap index: Int)
}

final class NurioBottomBar: UIView {
    struct Item {
        let title: String
        let symbol: String
    }

    weak var delegate: NurioBottomBarDelegate?

    private let capsule: UIVisualEffectView
    private let selectionPill = UIView()
    private let buttons: [ItemButton]
    private var selectedIndex = 0
    private var isCompact = false
    private(set) var isVisible = true

    init(items: [Item]) {
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect()
            glass.isInteractive = true
            capsule = UIVisualEffectView(effect: glass)
            capsule.cornerConfiguration = .capsule()
        } else {
            capsule = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
            capsule.clipsToBounds = true
        }
        buttons = items.map(ItemButton.init)
        super.init(frame: .zero)

        addSubview(capsule)
        selectionPill.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        selectionPill.isUserInteractionEnabled = false
        capsule.contentView.addSubview(selectionPill)
        for (index, button) in buttons.enumerated() {
            button.tag = index
            button.addTarget(self, action: #selector(itemTapped(_:)), for: .touchUpInside)
            capsule.contentView.addSubview(button)
        }
        buttons[selectedIndex].isSelected = true
        accessibilityElements = buttons
        addInteraction(UILargeContentViewerInteraction())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("NurioBottomBar must be created programmatically.")
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let safeBounds = bounds.inset(by: safeAreaInsets)
        let metrics = BottomBarMetrics(isCompact: isCompact, containerWidth: safeBounds.width,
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

        let itemWidth = capsule.bounds.width / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * itemWidth, y: 0,
                                  width: itemWidth, height: capsule.bounds.height)
            button.updateIcon(pointSize: metrics.iconSize, avatarSize: metrics.avatarSize)
        }
        selectionPill.frame = buttons[selectedIndex].frame.insetBy(dx: 5, dy: 5)
        selectionPill.layer.cornerRadius = selectionPill.bounds.height / 2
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

    func setCompact(_ compact: Bool, animated: Bool) {
        guard compact != isCompact else { return }
        isCompact = compact
        animateLayout(animated: animated)
    }

    func setSelectedIndex(_ index: Int, animated: Bool) {
        guard index != selectedIndex else { return }
        buttons[selectedIndex].isSelected = false
        selectedIndex = index
        buttons[index].isSelected = true
        animateLayout(animated: animated)
    }

    func setVisible(_ visible: Bool, animated: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        accessibilityElementsHidden = !visible
        // Slide instead of fading: a visual effect view at partial alpha can lose its glass.
        let offscreen = bounds.maxY - (capsule.center.y - capsule.bounds.height / 2) + 8
        let updates = {
            self.capsule.transform = visible ? .identity : CGAffineTransform(translationX: 0, y: offscreen)
        }
        let finish = { (_: Bool) in
            if !self.isVisible { self.capsule.isHidden = true }
        }
        if visible { capsule.isHidden = false }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.25, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
                           animations: updates, completion: finish)
        } else {
            updates()
            finish(true)
        }
    }

    func setAvatar(_ image: UIImage?, selectedImage: UIImage?, at index: Int) {
        guard buttons.indices.contains(index) else { return }
        buttons[index].avatar = image
        buttons[index].selectedAvatar = selectedImage
        setNeedsLayout()
    }

    func setBadge(_ count: Int, at index: Int) {
        guard buttons.indices.contains(index) else { return }
        buttons[index].badgeCount = count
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
        private let item: Item
        private let icon = UIImageView()
        private let badge = UILabel()
        var avatar: UIImage?
        var selectedAvatar: UIImage?

        var badgeCount = 0 {
            didSet {
                guard badgeCount != oldValue else { return }
                badge.text = badgeCount > 99 ? "99+" : "\(badgeCount)"
                badge.isHidden = badgeCount <= 0
                accessibilityValue = badgeCount > 0 ? badge.text : nil
                setNeedsLayout()
            }
        }

        override var isSelected: Bool {
            didSet {
                accessibilityTraits = isSelected ? [.button, .selected] : [.button]
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard !badge.isHidden else { return }
            let height: CGFloat = 18
            let width = max(height, badge.intrinsicContentSize.width + 10)
            badge.bounds.size = CGSize(width: width, height: height)
            badge.layer.cornerRadius = height / 2
            badge.center = CGPoint(x: icon.frame.maxX + width / 2 - 8, y: icon.frame.minY + 2)
        }

        init(item: Item) {
            self.item = item
            super.init(frame: .zero)
            isAccessibilityElement = true
            accessibilityLabel = item.title
            showsLargeContentViewer = true
            largeContentTitle = item.title
            tintColor = .label
            icon.contentMode = .scaleAspectFit
            icon.isUserInteractionEnabled = false
            addSubview(icon)
            badge.isHidden = true
            badge.isUserInteractionEnabled = false
            badge.backgroundColor = .systemRed
            badge.textColor = .white
            badge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
            badge.textAlignment = .center
            badge.clipsToBounds = true
            addSubview(badge)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("ItemButton must be created programmatically.")
        }

        func updateIcon(pointSize: CGFloat, avatarSize: CGFloat) {
            if let image = isSelected ? selectedAvatar : avatar {
                icon.image = image
                icon.bounds.size = CGSize(width: avatarSize, height: avatarSize)
                largeContentImage = image
                scalesLargeContentImage = false
            } else {
                let symbol = isSelected ? "\(item.symbol).fill" : item.symbol
                let image = UIImage(systemName: symbol) ?? UIImage(systemName: item.symbol)
                let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
                icon.image = image?.withConfiguration(configuration).withRenderingMode(.alwaysTemplate)
                icon.bounds.size = icon.image?.size ?? .zero
                largeContentImage = image
                scalesLargeContentImage = true
            }
            icon.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}
