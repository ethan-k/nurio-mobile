import HotwireNative
import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
  func application(
    _ application: UIApplication, configurationForConnecting session: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    Hotwire.config.applicationUserAgentPrefix = "Nurio Host iOS;"
    let config = UISceneConfiguration(name: nil, sessionRole: session.role)
    config.delegateClass = HostScene.self
    return config
  }
}

final class HostScene: UIResponder, UIWindowSceneDelegate, NavigatorDelegate {
  var window: UIWindow?
  private lazy var navigator = Navigator(
    configuration: .init(name: "Nurio Host", startLocation: HostRoute.start), delegate: self)

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let scene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: scene)
    self.window = window
    window.rootViewController = navigator.rootViewController
    window.makeKeyAndVisible()
    navigator.webkitUIDelegate = ScannerDelegate(forwardingTo: navigator.webkitUIDelegate)
    navigator.start()
  }

  func handle(proposal: VisitProposal, from navigator: Navigator) -> ProposalResult {
    if HostRoute.accepts(proposal.url) { return .accept }
    if proposal.url.scheme == "https" { UIApplication.shared.open(proposal.url) }
    return .reject
  }
}

@MainActor
private final class ScannerDelegate: NSObject, WKUIDelegate {
  private let original: WKUIDelegate?

  init(forwardingTo original: WKUIDelegate?) {
    self.original = original
  }

  override func responds(to selector: Selector!) -> Bool {
    super.responds(to: selector) || original?.responds(to: selector) == true
  }

  override func forwardingTarget(for selector: Selector!) -> Any? {
    original
  }

  func webView(
    _ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
    initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType
  ) async -> WKPermissionDecision {
    guard frame.isMainFrame, type == .camera, origin.protocol == "https", origin.host == "nurio.kr",
      origin.port == 0 || origin.port == 443, let page = webView.url, HostRoute.isScanner(page)
    else { return .deny }
    return .prompt
  }
}
