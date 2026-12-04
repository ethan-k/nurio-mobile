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

        var item: UITabBarItem {
            let symbol: String
            switch self {
            case .home: symbol = "house"
            case .events: symbol = "safari"
            case .chat: symbol = "bubble.left.and.bubble.right"
            case .clubs: symbol = "person.3"
            case .profile: symbol = "person.crop.circle"
            }

            return UITabBarItem(
                title: NSLocalizedString("tab_\(rawValue)", comment: "Customer tab title"),
                image: UIImage(systemName: symbol),
                selectedImage: UIImage(systemName: "\(symbol).fill")
            )
        }
    }

    private let makeNavigator: (Tab) -> Navigator
    private var navigators: [Int: Navigator] = [:]
    private var startedTabs: Set<Int> = []
    private var shouldScrollToTop = false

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
            placeholder.tabBarItem = tab.item
            placeholder.setNavigationBarHidden(true, animated: false)
            return placeholder
        }
        selectedIndex = 0
        delegate = self
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior = .onScrollDown
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("NurioTabBarController must be created programmatically.")
    }

    func start() {
        if startedTabs.insert(selectedIndex).inserted {
            activeNavigator.start()
        }
    }

    func route(_ url: URL, options: VisitOptions?, parameters: [String: Any]?) {
        activeNavigator.route(url, options: options, parameters: parameters)
    }

    func route(_ proposal: VisitProposal) {
        activeNavigator.route(proposal)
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

        if shouldScrollToTop {
            let scrollView = activeNavigator.activeWebView.scrollView
            let top = CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top)
            scrollView.setContentOffset(top, animated: true)
        }
        shouldScrollToTop = false
    }
}
