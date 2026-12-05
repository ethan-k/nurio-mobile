import HotwireNative
import UIKit
import WebKit

/// Hosts the single Hotwire navigator under a native floating tab bar. The bar mirrors
/// the page's own bottom navigation, which the injected script hides, and a tap clicks
/// the matching web link so Turbo keeps its usual tab behavior.
final class StudyRootViewController: UIViewController {
    private let navigator: Navigator
    private let bottomBar = StudyBottomBar()
    private var report: StudyTabBarReport?
    private var tabBarScroll = TabBarScrollState()
    private weak var observedScrollView: UIScrollView?
    private var scrollObservation: NSKeyValueObservation?

    private var mainNavigationController: UINavigationController {
        navigator.rootViewController
    }

    private var mainWebView: WKWebView {
        navigator.session.webView
    }

    init(navigator: Navigator) {
        self.navigator = navigator
        super.init(nibName: nil, bundle: nil)
        StudyTabBarMessageHandler.register(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("StudyRootViewController must be created programmatically.")
    }

    override var childForStatusBarStyle: UIViewController? { mainNavigationController }
    override var childForStatusBarHidden: UIViewController? { mainNavigationController }
    override var childForHomeIndicatorAutoHidden: UIViewController? { mainNavigationController }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(mainNavigationController)
        mainNavigationController.view.frame = view.bounds
        mainNavigationController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(mainNavigationController.view)
        mainNavigationController.didMove(toParent: self)

        bottomBar.frame = view.bounds
        bottomBar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bottomBar.delegate = self
        view.addSubview(bottomBar)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        view.bringSubviewToFront(bottomBar)
        updateContentBottomInset()
    }

    func mainNavigationWillShow() {
        observeScrollView()
        resetTabBarScroll()
    }

    fileprivate func receive(_ report: StudyTabBarReport, from webView: WKWebView) {
        // Modal sessions have their own web view; only the main stack drives the bar.
        guard webView === mainWebView else { return }

        self.report = report
        let animated = viewIfLoaded?.window != nil
        if report.visible {
            bottomBar.setItems(report.items, selectedIndex: report.activeIndex, animated: animated)
        }
        if report.visible != bottomBar.isVisible {
            if report.visible { resetTabBarScroll() }
            bottomBar.setVisible(report.visible, animated: animated)
        }
        updateContentBottomInset()
        if report.pageLoaded {
            observeScrollView()
            resetTabBarScroll()
        }
    }

    private func updateContentBottomInset() {
        guard isViewLoaded else { return }
        let deviceInset = view.safeAreaInsets.bottom
        let footprint = bottomBar.isVisible ? BottomBarMetrics.expandedFootprint(bottomSafeAreaInset: deviceInset) : 0
        let bottom = max(0, footprint - deviceInset)
        var insets = mainNavigationController.additionalSafeAreaInsets
        if insets.bottom != bottom {
            insets.bottom = bottom
            mainNavigationController.additionalSafeAreaInsets = insets
        }
    }

    private func observeScrollView() {
        let scrollView = mainWebView.scrollView
        guard scrollView !== observedScrollView else { return }

        observedScrollView = scrollView
        // Hotwire owns the scroll view delegate and its refresh behavior.
        scrollObservation = scrollView.observe(\.contentOffset) { [weak self] scrollView, _ in
            MainActor.assumeIsolated { self?.updateTabBarScroll(from: scrollView) }
        }
    }

    private func updateTabBarScroll(from scrollView: UIScrollView) {
        guard scrollView.window != nil, bottomBar.isVisible,
              navigator.activeWebView.scrollView === scrollView else { return }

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
        bottomBar.setCompact(false, animated: false)
    }
}

extension StudyRootViewController: StudyBottomBarDelegate {
    func bottomBar(_ bar: StudyBottomBar, didTap index: Int) {
        guard let report, report.items.indices.contains(index) else { return }

        if index == report.activeIndex, mainNavigationController.viewControllers.count == 1 {
            let scrollView = navigator.activeWebView.scrollView
            let top = CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top)
            scrollView.setContentOffset(top, animated: true)
            return
        }

        bar.setItems(report.items, selectedIndex: index, animated: true)
        mainWebView.callAsyncJavaScript(
            """
            const link = document.querySelector(`#study-bottom-navigation a[data-nav-key="${CSS.escape(key)}"]`);
            if (link) link.click();
            return link !== null;
            """,
            arguments: ["key": report.items[index].key],
            in: nil,
            in: .page
        ) { [weak self] result in
            // The page changed under the bar; put the selection back to what the page says.
            if case .success(let found) = result, found as? Bool == true { return }
            guard let self, let current = self.report, current.visible else { return }
            self.bottomBar.setItems(current.items, selectedIndex: current.activeIndex, animated: true)
        }
    }
}

@MainActor
final class StudyTabBarMessageHandler: NSObject, WKScriptMessageHandler {
    static let messageName = "nurioStudyTabBar"
    private static let shared = StudyTabBarMessageHandler()
    private let controllers = NSHashTable<StudyRootViewController>.weakObjects()

    static func install(in controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: messageName)
        controller.add(shared, name: messageName)
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    static func register(_ controller: StudyRootViewController) {
        shared.controllers.add(controller)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName,
              message.frameInfo.isMainFrame,
              let webView = message.webView,
              let report = StudyTabBarReport(body: message.body) else { return }

        for controller in controllers.allObjects {
            controller.receive(report, from: webView)
        }
    }

    /// Hides the web bottom nav and reports its tabs. Wide (lg) layouts have no bottom nav.
    static let script = """
        (() => {
            const style = document.createElement("style");
            style.textContent = `
                #study-bottom-navigation { display: none !important; }
                @media (max-width: 1023px) {
                    body:has(#study-bottom-navigation) { padding-bottom: 0 !important; }
                }
            `;
            if (document.documentElement) {
                document.documentElement.append(style);
            } else {
                const observer = new MutationObserver(() => {
                    if (!document.documentElement) return;
                    observer.disconnect();
                    document.documentElement.append(style);
                });
                observer.observe(document, { childList: true });
            }

            const wide = window.matchMedia("(min-width: 1024px)");
            const report = (event) => {
                const nav = document.getElementById("study-bottom-navigation");
                const type = event?.type;
                const pageLoaded = type === "turbo:load" || type === "DOMContentLoaded" ||
                    (type === "pageshow" && event.persisted);
                const items = nav && !wide.matches ? Array.from(nav.querySelectorAll("a[data-nav-key]")).map((link) => ({
                    key: link.dataset.navKey,
                    label: (link.querySelector("span.text-center")?.textContent || link.getAttribute("aria-label") || "").trim(),
                    active: link.getAttribute("aria-current") === "page",
                    unseen: link.querySelector("[data-testid='study-activity-unseen-dot']") !== null
                })) : [];
                window.webkit?.messageHandlers?.\(messageName)?.postMessage({ visible: items.length > 0, pageLoaded, items });
            };
            document.addEventListener("turbo:load", report);
            document.addEventListener("turbo:render", report);
            document.addEventListener("turbo:before-stream-render", () => setTimeout(report, 50));
            window.addEventListener("pageshow", report);
            document.addEventListener("DOMContentLoaded", report, { once: true });
            wide.addEventListener?.("change", report);
        })();
        """
}
