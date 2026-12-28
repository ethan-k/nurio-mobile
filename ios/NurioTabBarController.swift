import HotwireNative
import UIKit
import WebKit

/// Shows one navigator per tab above the app's own bottom bar. Not a `UITabBarController`:
/// from the sixth tab on, that one moves controllers into its "More" screen.
final class NurioTabBarController: UIViewController, NavigationHandler {
    private enum Tab: String, CaseIterable {
        case home
        case meet
        case events
        case chat
        case clubs
        case profile

        var startURL: URL {
            switch self {
            case .home: return AppEnvironment.baseURL.appendingPathComponent("home")
            case .events: return AppEnvironment.eventsURL
            case .meet, .chat, .clubs, .profile: return AppEnvironment.baseURL.appendingPathComponent(rawValue)
            }
        }

        var title: String {
            NSLocalizedString("tab_\(rawValue)", comment: "Customer tab title")
        }

        var index: Int {
            Self.allCases.firstIndex(of: self)!
        }

        var item: NurioBottomBar.Item {
            let symbol: String
            switch self {
            case .home: symbol = "house"
            case .meet: symbol = "hand.wave"
            case .events: symbol = "safari"
            case .chat: symbol = "bubble.left.and.bubble.right"
            case .clubs: symbol = "person.3"
            case .profile: symbol = "person.crop.circle"
            }

            return NurioBottomBar.Item(title: title, symbol: symbol)
        }
    }

    private let makeNavigator: (Tab) -> Navigator
    private var navigators: [Int: Navigator] = [:]
    private var startedTabs: Set<Int> = []
    private var tabBarVisibility = TabBarVisibility<WKWebView>()
    private var tabBarScroll = TabBarScrollState()
    private weak var observedScrollView: UIScrollView?
    private var scrollObservation: NSKeyValueObservation?
    private let bottomBar = NurioBottomBar(items: Tab.allCases.map(\.item))
    private let avatarCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 24
        return cache
    }()
    private var avatarURL: URL?
    private var avatarRequestID: UUID?
    private var avatarPhoto: UIImage?

    private var selectedIndex = 0

    private var selectedViewController: UIViewController? {
        navigators[selectedIndex]?.rootViewController
    }

    private var selectedMainWebView: WKWebView? {
        navigators[selectedIndex]?.session.webView
    }

    var activeNavigator: Navigator {
        let index = selectedIndex
        if let navigator = navigators[index] {
            return navigator
        }

        let navigator = makeNavigator(Tab.allCases[index])
        navigators[index] = navigator
        addChild(navigator.rootViewController)
        navigator.rootViewController.didMove(toParent: self)
        showSelectedController()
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
        bottomBar.delegate = self
        TabBarVisibilityMessageHandler.register(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("NurioTabBarController must be created programmatically.")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        bottomBar.frame = view.bounds
        bottomBar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(bottomBar)
        showSelectedController()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateContentBottomInset()
    }

    override var childForStatusBarStyle: UIViewController? { selectedViewController }
    override var childForStatusBarHidden: UIViewController? { selectedViewController }
    override var childForHomeIndicatorAutoHidden: UIViewController? { selectedViewController }
    override var childForScreenEdgesDeferringSystemGestures: UIViewController? { selectedViewController }

    // Only the selected tab's view is on screen, so UIKit tells the others they disappeared.
    private func showSelectedController() {
        guard isViewLoaded, let content = selectedViewController?.view, content.superview !== view else { return }

        for child in children where child !== selectedViewController {
            child.viewIfLoaded?.removeFromSuperview()
        }
        content.frame = view.bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(content, belowSubview: bottomBar)
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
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
            if let badges = report.badges {
                bottomBar.setBadge(badges.chat, at: Tab.chat.index)
                bottomBar.setBadge(badges.profile, at: Tab.profile.index)
            }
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
            bottomBar.setCompact(tabBarScroll.isCompact, animated: true)
        }
    }

    private func resetTabBarScroll() {
        tabBarScroll = TabBarScrollState()
        bottomBar.setCompact(tabBarScroll.isCompact, animated: false)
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
            bottomBar.setProfileAvatar(nil, selectedImage: nil)
            return
        }
        let scale = traitCollection.displayScale
        let ringColor = UIColor.label.resolvedColor(with: traitCollection)
        bottomBar.setProfileAvatar(
            ProfileTabAvatar.icon(from: avatarPhoto, scale: scale, size: BottomBarMetrics.maximumAvatarSize),
            selectedImage: ProfileTabAvatar.icon(from: avatarPhoto, scale: scale, size: BottomBarMetrics.maximumAvatarSize,
                                                 ringColor: ringColor)
        )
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
        if visible != bottomBar.isVisible {
            if visible { resetTabBarScroll() }
            bottomBar.setVisible(visible, animated: viewIfLoaded?.window != nil)
        }
        updateContentBottomInset()
    }

    private func updateContentBottomInset() {
        guard let controller = selectedViewController,
              let content = controller.viewIfLoaded, content.window != nil else { return }

        let deviceInset = view.safeAreaInsets.bottom
        let footprint = bottomBar.isVisible ? BottomBarMetrics.expandedFootprint(bottomSafeAreaInset: deviceInset) : 0
        let bottomFromScreen = view.bounds.maxY - content.convert(content.bounds, to: view).maxY
        let desiredInset = max(0, max(deviceInset, footprint) - bottomFromScreen)

        var insets = controller.additionalSafeAreaInsets
        let inheritedInset = content.safeAreaInsets.bottom - insets.bottom
        let bottom = desiredInset - inheritedInset
        if insets.bottom != bottom {
            insets.bottom = bottom
            controller.additionalSafeAreaInsets = insets
        }
    }

    private func select(_ index: Int) {
        selectedIndex = index
        bottomBar.setSelectedIndex(index, animated: viewIfLoaded?.window != nil)
        showSelectedController()
        start()
        observeSelectedScrollView()
        resetTabBarScroll()
        applyTabBarVisibility(tabBarVisibility.isVisible(for: selectedMainWebView))
    }

    private func reselect() {
        let navigator = activeNavigator
        if navigator.rootViewController.viewControllers.count > 1 {
            navigator.rootViewController.popToRootViewController(animated: true)
        } else {
            let scrollView = navigator.activeWebView.scrollView
            let top = CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top)
            scrollView.setContentOffset(top, animated: true)
        }
        resetTabBarScroll()
    }
}

extension NurioTabBarController: NurioBottomBarDelegate {
    func bottomBar(_ bar: NurioBottomBar, didTap index: Int) {
        // Wait for locale bootstrap before any tab makes its first visit.
        guard !startedTabs.isEmpty, Tab.allCases.indices.contains(index) else { return }

        if index == selectedIndex {
            reselect()
        } else {
            select(index)
        }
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
