import FirebaseCore
import FirebaseCrashlytics
import FirebaseMessaging
import HotwireNative
import KakaoSDKCommon
import OSLog
import UIKit
import UserNotifications
import WebKit

private let kakaoLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.nurio.ios",
    category: "kakao"
)

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        configureFirebase(application)
        configureAppearance()
        configureHotwire()
        configureKakaoSDK()
        configureLiveActivities()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    private func configureAppearance() {
        UINavigationBar.appearance().scrollEdgeAppearance = .init()
        UINavigationBar.appearance().compactScrollEdgeAppearance = .init()
        if #unavailable(iOS 26.0) {
            UITabBar.appearance().scrollEdgeAppearance = .init()
        }
    }

    private func configureFirebase(_ application: UIApplication) {
        FirebaseApp.configure()
#if DEBUG
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(false)
#endif
        PaymentCrashTelemetry.configure(appSurface: "nurio")
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
    }

    /// "NurioApp/1.0.15 (5)" — lets the server show the running version on the
    /// my page and nudge members whose build is behind the App Store release.
    static var appBuildUserAgentToken: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0"
        let build = info["CFBundleVersion"] as? String ?? "0"
        return "NurioApp/\(version) (\(build))"
    }

    static func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        configuration.setURLSchemeHandler(NativeImageSchemeHandler(), forURLScheme: NativeImageURL.scheme)
        CameraCaptureRecoveryMessageHandler.install(in: configuration.userContentController)
        TabBarVisibilityMessageHandler.install(in: configuration.userContentController)
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.hideWebTabBarScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        // Without this the iPhone ignores `playsinline` and opens the QR scanner's camera feed in the fullscreen player.
        configuration.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
#if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
#endif
        return webView
    }

    private static let hideWebTabBarScript = """
        (() => {
            const style = document.createElement("style");
            style.textContent = `
                nav[data-member-navigation="mobile"] { display: none !important; }
                @media (max-width: 1023px) {
                    body:has(nav.nurio-mobile-tab-bar[data-member-navigation="mobile"]) {
                        padding-bottom: 0 !important;
                    }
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

            const reportVisibility = (event) => {
                const nav = document.querySelector('nav[data-member-navigation="mobile"]');
                const pageLoaded = event.type === 'turbo:load' || event.type === 'DOMContentLoaded' ||
                    (event.type === 'pageshow' && event.persisted);
                const report = { visible: nav !== null, pageLoaded };
                if (nav) {
                    report.chatUnreadCount = parseInt(nav.dataset.chatUnreadCount, 10) || 0;
                    report.profileBadgeCount = parseInt(nav.dataset.profileBadgeCount, 10) || 0;
                    report.tabs = Array.from(nav.querySelectorAll('a[data-navigation-key]'), (link) => ({
                        key: link.dataset.navigationKey,
                        path: link.getAttribute('href') || '',
                        title: link.querySelector('.nurio-mobile-tab-label')?.textContent.trim() || '',
                        icon: link.dataset.navigationIcon || link.dataset.navigationKey
                    }));
                    const avatarURL = nav.dataset.avatarUrl;
                    report.avatarURL = null;
                    if (avatarURL) {
                        try {
                            report.avatarURL = new URL(avatarURL, location.href).href;
                        } catch {
                            // A malformed photo URL uses the same fallback as a missing photo.
                        }
                    }
                }
                window.webkit?.messageHandlers?.\(TabBarVisibilityMessageHandler.messageName)?.postMessage(report);
            };
            document.addEventListener('turbo:load', reportVisibility);
            document.addEventListener('turbo:render', reportVisibility);
            window.addEventListener('pageshow', reportVisibility);
            document.addEventListener('DOMContentLoaded', reportVisibility, { once: true });
        })();
        """

    private func configureHotwire() {
        Hotwire.loadPathConfiguration(from: [
            .file(Bundle.main.url(forResource: AppEnvironment.pathConfigurationResourceName, withExtension: "json")!)
        ])

        Hotwire.config.applicationUserAgentPrefix = "Nurio iOS; NurioPaymentReturn/1; NurioImageCache/1; \(Self.appBuildUserAgentToken); NurioLocalePaths/1;"
        // The factory is used by both the main and modal Hotwire sessions.
        Hotwire.config.makeCustomWebView = Self.makeWebView(configuration:)
        Hotwire.config.backButtonDisplayMode = .minimal
        Hotwire.config.showDoneButtonOnModals = true

        Hotwire.registerBridgeComponents([
            SignInWithOAuthComponent.self,
            RegisterDeviceTokenComponent.self,
            BottomSheetComponent.self,
            VenueMapComponent.self,
            NotificationPermissionComponent.self,
            PaymentTelemetryComponent.self,
            KeyboardInsetsComponent.self,
            LiveActivityTokensComponent.self,
            EventGroupLiveActivityComponent.self,
        ])

        Hotwire.registerRouteDecisionHandlers([
            CustomerScopeRouteDecisionHandler(),
            StudyHostRouteDecisionHandler(),
            OAuthRouteDecisionHandler(),
            AppNavigationRouteDecisionHandler(),
            SafariViewControllerRouteDecisionHandler(),
            SystemNavigationRouteDecisionHandler(),
        ])

        // Cold-boot checkout re-entry when the modal web view is stuck on an
        // external payment gateway. Ours runs first; the rest are the framework
        // defaults, preserved because registering replaces the whole chain.
        Hotwire.registerWebViewPolicyDecisionHandlers([
            PaymentGatewayWebViewPolicyDecisionHandler(),
            CheckoutColdBootWebViewPolicyDecisionHandler(),
            ReloadWebViewPolicyDecisionHandler(),
            NewWindowWebViewPolicyDecisionHandler(),
            ExternalNavigationWebViewPolicyDecisionHandler(),
            LinkActivatedWebViewPolicyDecisionHandler(),
        ])

#if DEBUG
        Hotwire.config.debugLoggingEnabled = true
#endif
    }

    private func configureLiveActivities() {
        if #available(iOS 16.2, *) {
            EventGroupLiveActivityManager.shared.start()
        }
    }

    private func configureKakaoSDK() {
        guard let appKey = Bundle.main.object(forInfoDictionaryKey: "KAKAO_APP_KEY") as? String,
              !appKey.isEmpty else {
            kakaoLogger.error("Missing KAKAO_APP_KEY in Info.plist; skipping KakaoSDK initialization.")
            return
        }

        KakaoSDK.initSDK(appKey: appKey)
    }
}

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken, !fcmToken.isEmpty else { return }

        NativePushTokenStore.shared.update(token: fcmToken)
        NSLog("Nurio FCM registration token received")
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in
            // A chat push for the room already on screen would only repeat what
            // the live page just rendered, so it is dropped silently.
            let visibleURL = AppRouteCoordinator.shared.activeNavigator?.activeWebView.url
            if PushNotificationRoute.isShowing(
                notification.request.content.userInfo,
                visibleURL: visibleURL,
                baseURL: AppEnvironment.baseURL
            ) {
                completionHandler([])
            } else {
                completionHandler([ .banner, .sound, .badge ])
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            PushNotificationResponseRouter.shared.receive(response)
            completionHandler()
        }
    }
}

enum PushNotificationRoute {
    static let refreshQueryItemName = "_native_refresh"

    nonisolated static func destinationURL(
        from userInfo: [AnyHashable: Any],
        baseURL: URL
    ) -> URL? {
        for key in [ "path", "url" ] {
            guard let rawValue = userInfo[key] as? String else { continue }

            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }

            if value.hasPrefix("/") && !value.hasPrefix("//") {
                guard let url = URL(string: value, relativeTo: baseURL)?.absoluteURL else { continue }

                return NativeAppOpenURL.webURL(from: url, baseURL: baseURL)
            }

            if let url = URL(string: value),
               let normalizedURL = NativeAppOpenURL.webURL(from: url, baseURL: baseURL) {
                return normalizedURL
            }
        }

        return nil
    }

    /// True when the push points at the screen the visible web view already shows.
    /// Only the path is compared: the push and the page may differ in query
    /// parameters such as `lang` without being different screens.
    nonisolated static func isShowing(
        _ userInfo: [AnyHashable: Any],
        visibleURL: URL?,
        baseURL: URL
    ) -> Bool {
        guard
            let visibleURL,
            let visible = NativeAppOpenURL.webURL(from: visibleURL, baseURL: baseURL),
            let destination = destinationURL(from: userInfo, baseURL: baseURL)
        else { return false }

        return visible.host?.lowercased() == destination.host?.lowercased() &&
            normalizedPath(visible) == normalizedPath(destination)
    }

    nonisolated private static func normalizedPath(_ url: URL) -> String {
        let path = LocalePath.stripLocalePrefix(url.path)
        guard path.count > 1, path.hasSuffix("/") else { return path.isEmpty ? "/" : path }
        return String(path.dropLast())
    }

    nonisolated static func refreshingURL(_ url: URL, token: String) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        var existingItems = components.percentEncodedQuery?
            .split(separator: "&", omittingEmptySubsequences: true)
            .map(String.init) ?? []
        existingItems.removeAll { item in
            item.split(separator: "=", maxSplits: 1).first?.removingPercentEncoding == refreshQueryItemName
        }

        var refreshComponents = URLComponents()
        refreshComponents.queryItems = [ URLQueryItem(name: refreshQueryItemName, value: token) ]
        guard let refreshItem = refreshComponents.percentEncodedQuery else { return url }

        components.percentEncodedQuery = (existingItems + [ refreshItem ]).joined(separator: "&")

        return components.url ?? url
    }
}

@MainActor
final class PushNotificationResponseRouter {
    static let shared = PushNotificationResponseRouter()

    private var routeHandler: ((URL) -> Void)?
    private var queuedDestinations: [URL] = []
    private var consumedRequestIdentifiers = Set<String>()

    private init() {}

    func attach(routeHandler: @escaping (URL) -> Void) {
        self.routeHandler = routeHandler

        let destinations = queuedDestinations
        queuedDestinations.removeAll()
        destinations.forEach(routeHandler)
    }

    func detach() {
        routeHandler = nil
    }

    func receive(_ response: UNNotificationResponse) {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }

        let requestIdentifier = response.notification.request.identifier
        if !requestIdentifier.isEmpty {
            guard consumedRequestIdentifiers.insert(requestIdentifier).inserted else { return }
        }

        guard let destination = PushNotificationRoute.destinationURL(
            from: response.notification.request.content.userInfo,
            baseURL: AppEnvironment.baseURL
        ) else { return }
        let refreshToken = requestIdentifier.isEmpty ? UUID().uuidString : requestIdentifier
        // A unique query plus the bundled path rule bypasses back-stack snapshot restoration.
        let refreshingDestination = PushNotificationRoute.refreshingURL(destination, token: refreshToken)

        if let routeHandler {
            routeHandler(refreshingDestination)
        } else {
            queuedDestinations.append(refreshingDestination)
        }
    }
}
