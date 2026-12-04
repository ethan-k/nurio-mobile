import HotwireNative
import UIKit
import WebKit

final class NurioTabBarController: UITabBarController, NavigationHandler {
    private enum Tab: String, CaseIterable {
        case home
        case events
        case chat
        case clubs
        case profile

        var startURL: URL {
            switch self {
            case .home: return AppEnvironment.baseURL.appendingPathComponent("home")
            case .events: return AppEnvironment.eventsURL
            case .chat, .clubs, .profile: return AppEnvironment.baseURL.appendingPathComponent(rawValue)
            }
        }

        var title: String {
            NSLocalizedString("tab_\(rawValue)", comment: "Customer tab title")
        }

        var item: UITabBarItem {
            let symbol: String
            switch self {
            case .home: symbol = "house"
            case .events: symbol = "safari"
            case .chat: symbol = "bubble.left.and.bubble.right"
            case .clubs: symbol = "person.3"
            case .profile: symbol = "person.crop.circle"
            }

            let item = UITabBarItem(
                title: title,
                image: UIImage(systemName: symbol),
                selectedImage: UIImage(systemName: "\(symbol).fill")
            )
            item.accessibilityLabel = title
            return item
        }
    }

    private let makeNavigator: (Tab) -> Navigator
    private var navigators: [Int: Navigator] = [:]
    private var startedTabs: Set<Int> = []
    private var shouldScrollToTop = false
    private var tabBarVisibility = TabBarVisibility<WKWebView>()
    private var tabBarScroll = TabBarScrollState()
    private weak var observedScrollView: UIScrollView?
    private var scrollObservation: NSKeyValueObservation?
    private let profileTabItem = Tab.profile.item
    private let avatarCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 24
        return cache
    }()
    private var avatarURL: URL?
    private var avatarRequestID: UUID?
    private var avatarPhoto: UIImage?
    private weak var legacyInsetController: UIViewController?

    private var selectedMainWebView: WKWebView? {
        navigators[selectedIndex]?.session.webView
    }

    var activeNavigator: Navigator {
        let index = selectedIndex
        if let navigator = navigators[index] {
            return navigator
        }

        var controllers = viewControllers ?? []
        let navigator = makeNavigator(Tab.allCases[index])
        let rootController = navigator.rootViewController
        rootController.tabBarItem = controllers[index].tabBarItem
        navigators[index] = navigator
        controllers[index] = rootController
        setViewControllers(controllers, animated: false)
        selectedIndex = index
        return navigator
    }

    init(
        navigatorDelegate: NavigatorDelegate,
        navigationControllerDelegate: UINavigationControllerDelegate,
        microphonePermission: @escaping () -> MicrophoneCapturePolicy.SystemMicrophonePermission,
        showMicrophoneSettingsRecovery: @escaping () -> Void,
        showCameraSettingsRecovery: @escaping () -> Void
    ) {
        makeNavigator = { [weak navigatorDelegate, weak navigationControllerDelegate] tab in
            let navigator = Navigator(
                configuration: .init(name: "Nurio-\(tab.rawValue)", startLocation: tab.startURL),
                delegate: navigatorDelegate
            )
            navigator.webkitUIDelegate = MicrophoneCaptureWKUIController(
                delegate: navigator,
                trustedBaseURL: AppEnvironment.baseURL,
                microphonePermission: microphonePermission,
                showMicrophoneSettingsRecovery: showMicrophoneSettingsRecovery,
                showCameraSettingsRecovery: showCameraSettingsRecovery
            )

            let navigationController = navigator.rootViewController
            navigationController.setNavigationBarHidden(true, animated: false)
            navigationController.delegate = navigationControllerDelegate
            return navigator
        }

        super.init(nibName: nil, bundle: nil)
        viewControllers = Tab.allCases.map { tab in
            let placeholder = UINavigationController()
            placeholder.tabBarItem = tab == .profile ? profileTabItem : tab.item
            placeholder.setNavigationBarHidden(true, animated: false)
            return placeholder
        }
        selectedIndex = 0
        delegate = self
        // Monochrome: selected tab in the label color, others gray.
        tabBar.tintColor = .label
        tabBar.unselectedItemTintColor = .secondaryLabel
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior = .never
        }
        TabBarVisibilityMessageHandler.register(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("NurioTabBarController must be created programmatically.")
    }

    func start() {
        if startedTabs.insert(selectedIndex).inserted {
            let navigator = activeNavigator
            observeSelectedScrollView()
            navigator.start()
        }
    }

    func route(_ url: URL, options: VisitOptions?, parameters: [String: Any]?) {
        activeNavigator.route(url, options: options, parameters: parameters)
    }

    func route(_ proposal: VisitProposal) {
        activeNavigator.route(proposal)
    }

    fileprivate func reportTabBar(_ report: TabBarReport, from webView: WKWebView) {
        let mainWebViews = navigators.values.map { $0.session.webView }
        if let visibility = tabBarVisibility.record(
            report.visible,
            from: webView,
            mainWebViews: mainWebViews,
            selectedWebView: selectedMainWebView
        ) {
            applyTabBarVisibility(visibility)
            if report.pageLoaded {
                observeSelectedScrollView()
                resetTabBarScroll()
            }
        }
        if mainWebViews.contains(where: { $0 === webView }) {
            updateProfileAvatar(report.avatar)
        }
    }

    func mainNavigationWillShow(in navigationController: UINavigationController) {
        guard navigationController === navigators[selectedIndex]?.rootViewController else { return }
        observeSelectedScrollView()
        resetTabBarScroll()
    }

    private func observeSelectedScrollView() {
        let scrollView = selectedMainWebView?.scrollView
        guard scrollView !== observedScrollView else { return }

        scrollObservation = nil
        observedScrollView = scrollView
        // Hotwire owns the scroll view delegate and its refresh behavior.
        scrollObservation = scrollView?.observe(\.contentOffset) { [weak self] scrollView, _ in
            self?.updateTabBarScroll(from: scrollView)
        }
    }

    private func updateTabBarScroll(from scrollView: UIScrollView) {
        guard scrollView.window != nil,
              let navigator = navigators[selectedIndex],
              navigator.activeWebView.scrollView === scrollView,
              navigator.session.webView.scrollView === scrollView,
              tabBarVisibility.isVisible(for: navigator.session.webView) else { return }

        let insets = scrollView.adjustedContentInset
        var isUserScrolling = scrollView.isDragging || scrollView.isDecelerating
        if #available(iOS 17.4, *), scrollView.isScrollAnimating {
            isUserScrolling = false
        }
        let wasCompact = tabBarScroll.isCompact
        tabBarScroll.update(
            offset: scrollView.contentOffset.y + insets.top,
            maximumOffset: max(0, scrollView.contentSize.height - scrollView.bounds.height + insets.top + insets.bottom),
            isUserScrolling: isUserScrolling
        )
        if tabBarScroll.isCompact != wasCompact {
            updateTabLabels(animated: true)
        }
    }

    private func resetTabBarScroll() {
        guard tabBarVisibility.isVisible(for: selectedMainWebView) else { return }
        let wasCompact = tabBarScroll.isCompact
        tabBarScroll = TabBarScrollState()
        if wasCompact {
            updateTabLabels(animated: false)
        }
    }

    private func updateTabLabels(animated: Bool) {
        let update = {
            for (tab, controller) in zip(Tab.allCases, self.viewControllers ?? []) {
                controller.tabBarItem.title = self.tabBarScroll.isCompact ? nil : tab.title
            }
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(
                with: tabBar,
                duration: 0.2,
                options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState],
                animations: update
            )
        } else {
            update()
        }
    }

    private func updateProfileAvatar(_ avatar: TabBarReport.Avatar) {
        let appURL = AppEnvironment.baseURL
        let allowsURL = { (url: URL) in ProfileTabAvatar.allows(url, appURL: appURL) }
        let url: URL?
        switch avatar {
        case .unchanged: return
        case .clear: url = nil
        case .url(let reportedURL): url = allowsURL(reportedURL) ? reportedURL : nil
        }

        guard url != avatarURL else { return }
        avatarURL = url
        avatarRequestID = nil
        avatarPhoto = url.flatMap { avatarCache.object(forKey: $0 as NSURL) }
        applyProfileAvatar()
        guard let url, avatarPhoto == nil else { return }

        let requestID = UUID()
        avatarRequestID = requestID
        NativeImageDownload(url: url, configuration: .ephemeral, isAllowedURL: allowsURL,
                            maximumBytes: ProfileTabAvatar.maximumDownloadBytes) { [weak self] result in
            let photo = (try? result.get()).flatMap { ProfileTabAvatar.thumbnail(from: $0.data) }
            DispatchQueue.main.async {
                guard let self, self.avatarRequestID == requestID else { return }
                self.avatarRequestID = nil
                guard let photo else { return }
                self.avatarCache.setObject(photo, forKey: url as NSURL)
                self.avatarPhoto = photo
                self.applyProfileAvatar()
            }
        }.start()
    }

    private func applyProfileAvatar() {
        guard let avatarPhoto else {
            let fallback = Tab.profile.item
            profileTabItem.image = fallback.image
            profileTabItem.selectedImage = fallback.selectedImage
            return
        }
        let scale = traitCollection.displayScale
        let ringColor = UIColor.label.resolvedColor(with: traitCollection)
        profileTabItem.image = ProfileTabAvatar.icon(from: avatarPhoto, scale: scale)
        profileTabItem.selectedImage = ProfileTabAvatar.icon(from: avatarPhoto, scale: scale, ringColor: ringColor)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if avatarPhoto != nil,
           traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) ||
           traitCollection.displayScale != previousTraitCollection?.displayScale {
            applyProfileAvatar()
        }
    }

    private func applyTabBarVisibility(_ visible: Bool) {
        let hidden = !visible
        if #available(iOS 18.0, *) {
            if isTabBarHidden != hidden {
                if visible { resetTabBarScroll() }
                setTabBarHidden(hidden, animated: true)
            }
        } else {
            if visible && tabBar.isHidden { resetTabBarScroll() }
            tabBar.isHidden = hidden
            view.setNeedsLayout()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if #unavailable(iOS 18.0) {
            updateLegacyBottomInset()
        }
    }

    private func updateLegacyBottomInset() {
        let controller = tabBar.isHidden ? selectedViewController : nil
        if legacyInsetController !== controller {
            legacyInsetController?.additionalSafeAreaInsets.bottom = 0
            legacyInsetController = controller
        }

        guard let controller, let contentView = controller.viewIfLoaded, contentView.window != nil else { return }
        // Hiding the legacy bar can leave its space in the child's safe area.
        let insets = controller.additionalSafeAreaInsets
        let barInset = contentView.safeAreaInsets.bottom - insets.bottom - view.safeAreaInsets.bottom
        let bottom = -max(0, barInset)
        if insets.bottom != bottom {
            controller.additionalSafeAreaInsets.bottom = bottom
        }
    }
}

extension NurioTabBarController: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        // Wait for locale bootstrap before any tab makes its first visit.
        guard !startedTabs.isEmpty else { return false }

        // Check stack depth before UIKit handles a re-tap.
        shouldScrollToTop = viewController === selectedViewController &&
            activeNavigator.rootViewController.viewControllers.count == 1
        return true
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        start()
        observeSelectedScrollView()
        applyTabBarVisibility(tabBarVisibility.isVisible(for: selectedMainWebView))
        resetTabBarScroll()

        if shouldScrollToTop {
            let scrollView = activeNavigator.activeWebView.scrollView
            let top = CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top)
            scrollView.setContentOffset(top, animated: true)
        }
        shouldScrollToTop = false
    }
}

@MainActor
final class TabBarVisibilityMessageHandler: NSObject, WKScriptMessageHandler {
    static let messageName = "nurioTabBarVisibility"
    private static let shared = TabBarVisibilityMessageHandler()
    private let tabControllers = NSHashTable<NurioTabBarController>.weakObjects()

    static func install(in controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: messageName)
        controller.add(shared, name: messageName)
    }

    static func register(_ tabController: NurioTabBarController) {
        shared.tabControllers.add(tabController)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName,
              message.frameInfo.isMainFrame,
              let webView = message.webView,
              let report = TabBarReport(body: message.body) else { return }

        for tabController in tabControllers.allObjects {
            tabController.reportTabBar(report, from: webView)
        }
    }
}
