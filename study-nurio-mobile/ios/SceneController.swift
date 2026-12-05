import AVFoundation
import HotwireNative
import GoogleSignIn
import KakaoSDKAuth
import UIKit
import WebKit

enum AiPracticeNativePolicy {
    private static let sessionPathPattern = #"^/practice/[0-9]+/?$"#
    private static let placementSpeakingPathPattern = #"^/placement/[0-9]+/speaking/?$"#

    enum SystemMicrophonePermission: CaseIterable {
        case authorized
        case notDetermined
        case denied
        case restricted
    }

    struct MicrophoneCaptureDisposition: Equatable {
        let grantsCapture: Bool
        let showsSettingsRecovery: Bool
    }

    static func isSessionURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }

        return LocalePath.stripLocalePrefix(components.percentEncodedPath).range(
            of: sessionPathPattern,
            options: .regularExpression
        ) != nil
    }

    static func isTrustedSessionURL(_ url: URL, baseURL: URL) -> Bool {
        isSessionURL(url) && hasTrustedHTTPSOrigin(url, baseURL: baseURL)
    }

    private static func isMicrophonePageURL(_ url: URL) -> Bool {
        guard let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath else {
            return false
        }

        let normalized = LocalePath.stripLocalePrefix(path)
        return [sessionPathPattern, placementSpeakingPathPattern].contains { pattern in
            normalized.range(of: pattern, options: .regularExpression) != nil
        }
    }

    static func isTrustedMicrophoneOrigin(
        protocol originProtocol: String,
        host: String,
        port: Int,
        baseURL: URL
    ) -> Bool {
        guard let requestedOrigin = Origin(
            scheme: originProtocol,
            host: host,
            port: port == 0 ? nil : port
        ), let trustedOrigin = Origin(url: baseURL) else {
            return false
        }

        return requestedOrigin == trustedOrigin && requestedOrigin.isSecureForMicrophone
    }

    static func shouldGrantMicrophoneCapture(
        type: WKMediaCaptureType,
        originProtocol: String,
        originHost: String,
        originPort: Int,
        isMainFrame: Bool,
        frameURL: URL?,
        webViewURL: URL?,
        baseURL: URL
    ) -> Bool {
        guard type == .microphone,
              isMainFrame,
              isTrustedMicrophoneOrigin(
                  protocol: originProtocol,
                  host: originHost,
                  port: originPort,
                  baseURL: baseURL
              ),
              let webViewURL,
              isMicrophonePageURL(webViewURL),
              hasTrustedHTTPSOrigin(webViewURL, baseURL: baseURL) else {
            return false
        }

        return frameURL.map { hasTrustedHTTPSOrigin($0, baseURL: baseURL) } ?? true
    }

    static func microphoneCaptureDisposition(
        trustedRequest: Bool,
        systemPermission: SystemMicrophonePermission
    ) -> MicrophoneCaptureDisposition {
        guard trustedRequest else {
            return MicrophoneCaptureDisposition(
                grantsCapture: false,
                showsSettingsRecovery: false
            )
        }

        switch systemPermission {
        case .authorized, .notDetermined:
            return MicrophoneCaptureDisposition(
                grantsCapture: true,
                showsSettingsRecovery: false
            )
        case .denied:
            return MicrophoneCaptureDisposition(
                grantsCapture: false,
                showsSettingsRecovery: true
            )
        case .restricted:
            return MicrophoneCaptureDisposition(
                grantsCapture: false,
                showsSettingsRecovery: false
            )
        }
    }

    private static func hasTrustedHTTPSOrigin(_ url: URL, baseURL: URL) -> Bool {
        guard let requestedOrigin = Origin(url: url),
              let trustedOrigin = Origin(url: baseURL) else {
            return false
        }

        return requestedOrigin == trustedOrigin && requestedOrigin.isSecureForMicrophone
    }

    private struct Origin: Equatable {
        let scheme: String
        let host: String
        let port: Int?

        var isSecureForMicrophone: Bool {
            scheme == "https" || isLocalDevelopmentHTTP
        }

        private var isLocalDevelopmentHTTP: Bool {
#if DEBUG
            scheme == "http" && (host == "lvh.me" || host.hasSuffix(".lvh.me"))
#else
            false
#endif
        }

        init?(url: URL) {
            guard url.user == nil, url.password == nil, let scheme = url.scheme, let host = url.host else {
                return nil
            }
            self.init(scheme: scheme, host: host, port: url.port)
        }

        init?(scheme: String, host: String, port: Int?) {
            let normalizedScheme = scheme.lowercased()
            let normalizedHost = host.lowercased()
            guard !normalizedScheme.isEmpty, !normalizedHost.isEmpty else { return nil }

            self.scheme = normalizedScheme
            self.host = normalizedHost
            self.port = Self.isDefaultPort(port, scheme: normalizedScheme) ? nil : port
        }

        private static func isDefaultPort(_ port: Int?, scheme: String) -> Bool {
            (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        }
    }
}

final class MicrophoneSettingsRecoveryState {
    private(set) var isPresenting = false

    func beginPresentation() -> Bool {
        guard !isPresenting else { return false }
        isPresenting = true
        return true
    }

    func finishPresentation() {
        isPresenting = false
    }
}

final class StudyWKUIController: WKUIController {
    private let trustedBaseURL: URL
    private let microphonePermission: () -> AiPracticeNativePolicy.SystemMicrophonePermission
    private let showMicrophoneSettingsRecovery: () -> Void

    init(
        delegate: WKUIControllerDelegate,
        trustedBaseURL: URL,
        microphonePermission: @escaping () -> AiPracticeNativePolicy.SystemMicrophonePermission,
        showMicrophoneSettingsRecovery: @escaping () -> Void
    ) {
        self.trustedBaseURL = trustedBaseURL
        self.microphonePermission = microphonePermission
        self.showMicrophoneSettingsRecovery = showMicrophoneSettingsRecovery
        super.init(delegate: delegate)
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        let trustedRequest = AiPracticeNativePolicy.shouldGrantMicrophoneCapture(
            type: type,
            originProtocol: origin.`protocol`,
            originHost: origin.host,
            originPort: origin.port,
            isMainFrame: frame.isMainFrame,
            frameURL: frame.request.url,
            webViewURL: webView.url,
            baseURL: trustedBaseURL
        )
        let systemPermission = trustedRequest ? microphonePermission() : .restricted
        let disposition = AiPracticeNativePolicy.microphoneCaptureDisposition(
            trustedRequest: trustedRequest,
            systemPermission: systemPermission
        )

        decisionHandler(disposition.grantsCapture ? .grant : .deny)
        if disposition.showsSettingsRecovery {
            showMicrophoneSettingsRecovery()
        }
    }
}

final class SceneController: UIResponder {
    var window: UIWindow?

    static let appResumedScript = "window.dispatchEvent(new Event(\"nurio:app-resumed\"))"

    private var didEnterBackground = false

    private lazy var navigator: Navigator = {
        let navigator = Navigator(
            configuration: .init(
                name: "NurioStudy",
                startLocation: AppEnvironment.startURL
            ),
            delegate: self
        )
        navigator.webkitUIDelegate = StudyWKUIController(
            delegate: navigator,
            trustedBaseURL: AppEnvironment.baseURL,
            microphonePermission: Self.currentMicrophonePermission,
            showMicrophoneSettingsRecovery: { [weak self] in
                self?.presentMicrophoneSettingsRecovery()
            }
        )
        return navigator
    }()

    private lazy var rootViewController = StudyRootViewController(navigator: navigator)

    private var hasStarted = false
    private let microphoneSettingsRecoveryState = MicrophoneSettingsRecoveryState()

    private static func currentMicrophonePermission() -> AiPracticeNativePolicy.SystemMicrophonePermission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .restricted
        }
    }

    private func presentMicrophoneSettingsRecovery() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.microphoneSettingsRecoveryState.beginPresentation() else {
                return
            }

            let presenter = self.navigator.activeNavigationController
            guard presenter.viewIfLoaded?.window != nil,
                  presenter.presentedViewController == nil else {
                self.microphoneSettingsRecoveryState.finishPresentation()
                return
            }

            let alert = UIAlertController(
                title: NSLocalizedString("microphone_permission_settings_title", comment: ""),
                message: NSLocalizedString("microphone_permission_settings_message", comment: ""),
                preferredStyle: .alert
            )
            alert.addAction(
                UIAlertAction(
                    title: NSLocalizedString("microphone_permission_settings_cancel", comment: ""),
                    style: .cancel
                ) { [weak self] _ in
                    self?.microphoneSettingsRecoveryState.finishPresentation()
                }
            )
            alert.addAction(
                UIAlertAction(
                    title: NSLocalizedString("microphone_permission_settings_open", comment: ""),
                    style: .default
                ) { [weak self] _ in
                    self?.microphoneSettingsRecoveryState.finishPresentation()
                    guard let settingsURL = URL(string: UIApplication.openSettingsURLString),
                          UIApplication.shared.canOpenURL(settingsURL) else {
                        return
                    }
                    UIApplication.shared.open(settingsURL)
                }
            )
            presenter.present(alert, animated: true)
        }
    }

    private func presentError(_ message: String) {
        let alert = UIAlertController(title: "Visit failed", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        navigator.activeNavigationController.present(alert, animated: true)
    }

    private func startIfNeeded(with url: URL? = nil) {
        AppRouteCoordinator.shared.installNavigationHandler(navigator)

        if let anchorWindow = window {
            OAuthSessionCoordinator.shared.presentationAnchorProvider = { [weak anchorWindow] in
                anchorWindow
            }
        }

        guard !hasStarted else {
            if let url {
                AppRouteCoordinator.shared.handleIncoming(url)
            }
            return
        }

        hasStarted = true

        if let url {
            AppRouteCoordinator.shared.handleIncoming(url)
        } else {
            navigator.start()
        }
    }

    private func hideNavigationBarOnMainStack() {
        guard let rootNav = navigator.rootViewController as? UINavigationController else { return }
        rootNav.setNavigationBarHidden(true, animated: false)
        rootNav.delegate = self
    }

    private func updateIdleTimer(for url: URL?) {
        UIApplication.shared.isIdleTimerDisabled = url.map(AiPracticeNativePolicy.isSessionURL) ?? false
    }
}

extension SceneController: UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = rootViewController
        window.makeKeyAndVisible()
        self.window = window

        hideNavigationBarOnMainStack()

        if let launchURL = connectionOptions.urlContexts.first?.url {
            if GIDSignIn.sharedInstance.handle(launchURL) {
                startIfNeeded()
                return
            }

            if KakaoSDKConfiguration.isKakaoTalkLoginURL(launchURL) {
                _ = AuthController.handleOpenUrl(url: launchURL)
                startIfNeeded()
                return
            }
        }

        startIfNeeded(with: connectionOptions.urlContexts.first?.url)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }

        if GIDSignIn.sharedInstance.handle(url) {
            return
        }

        if KakaoSDKConfiguration.isKakaoTalkLoginURL(url) {
            _ = AuthController.handleOpenUrl(url: url)
            return
        }

        startIfNeeded(with: url)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        let visitable = navigator.activeNavigationController.topViewController as? any Visitable
        updateIdleTimer(for: visitable?.currentVisitableURL)

        // The launch foreground transition is not a return; only one that follows
        // a real trip to the background is. Some WKWebView states never fire
        // `visibilitychange` on return, so chat listens for this event instead.
        guard didEnterBackground else { return }
        didEnterBackground = false
        navigator.activeWebView.evaluateJavaScript(Self.appResumedScript, completionHandler: nil)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        updateIdleTimer(for: nil)
        didEnterBackground = true
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        updateIdleTimer(for: nil)
    }
}

extension SceneController: NavigatorDelegate {
    func handle(proposal: VisitProposal, from navigator: Navigator) -> ProposalResult {
        .accept
    }

    func visitableDidFailRequest(_ visitable: any Visitable, error: any Error, retryHandler: RetryBlock?) {
        if let turboError = error as? TurboError, case let .http(statusCode) = turboError, statusCode == 401 {
            navigator.route(AppEnvironment.signInURL)
            return
        }

        PaymentCrashTelemetry.reportNativeRequestFailure()

        if let errorPresenter = visitable as? ErrorPresenter {
            errorPresenter.presentError(error) {
                retryHandler?()
            }
            return
        }

        presentError(error.localizedDescription)
    }
}

extension SceneController: UINavigationControllerDelegate {
    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        navigationController.setNavigationBarHidden(true, animated: animated)
        if navigationController === navigator.rootViewController {
            rootViewController.mainNavigationWillShow()
        }
        let visitable = viewController as? any Visitable
        updateIdleTimer(for: visitable?.currentVisitableURL)
    }
}
