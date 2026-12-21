import AVFoundation
import HotwireNative
import UIKit
import VisionKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
  func application(
    _ application: UIApplication, configurationForConnecting session: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    Hotwire.config.applicationUserAgentPrefix = "Nurio Partner iOS;"
    Hotwire.registerRouteDecisionHandlers([AppNavigationRouteDecisionHandler()])
    Hotwire.registerWebViewPolicyDecisionHandlers([
      PartnerPolicy(), ReloadWebViewPolicyDecisionHandler(),
      LinkActivatedWebViewPolicyDecisionHandler(),
    ])
    let config = UISceneConfiguration(name: nil, sessionRole: session.role)
    config.delegateClass = PartnerScene.self
    return config
  }
}

final class PartnerScene: UIResponder, UIWindowSceneDelegate, NavigatorDelegate,
  UINavigationControllerDelegate, DataScannerViewControllerDelegate
{
  var window: UIWindow?
  private lazy var navigator = Navigator(
    configuration: .init(name: "Nurio Partner", startLocation: PartnerRoute.start), delegate: self)

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let scene = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: scene)
    self.window = window
    let navigation = navigator.rootViewController
    navigation.delegate = self
    navigation.setNavigationBarHidden(true, animated: false)
    window.rootViewController = PartnerContainer(navigation: navigation) { [weak self] in
      Task { await self?.scan() }
    }
    window.makeKeyAndVisible()
    navigator.start()
  }

  func navigationController(
    _ navigationController: UINavigationController, willShow viewController: UIViewController,
    animated: Bool
  ) {
    navigationController.setNavigationBarHidden(true, animated: false)
  }

  func handle(proposal: VisitProposal, from navigator: Navigator) -> ProposalResult {
    guard PartnerRoute.accepts(proposal.url) else { return .reject }
    if PartnerRoute.isReport(proposal.url) {
      download(proposal.url)
      return .reject
    }
    return .accept
  }

  private var cameraError: String {
    String(
      localized:
        "Camera unavailable. Check camera access in Settings or use the phone camera and activate in your browser."
    )
  }

  private func scan() async {
    guard DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for: .video),
      DataScannerViewController.isAvailable
    else {
      alert(cameraError)
      return
    }
    let root = navigator.rootViewController
    guard root.presentedViewController == nil else { return }
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
    scanner.delegate = self
    scanner.navigationItem.title = String(localized: "Scan QR")
    scanner.navigationItem.leftBarButtonItem = .init(
      systemItem: .close,
      primaryAction: UIAction { [weak scanner] _ in
        scanner?.stopScanning()
        scanner?.dismiss(animated: true)
      })
    let modal = UINavigationController(rootViewController: scanner)
    modal.modalPresentationStyle = .fullScreen
    root.present(modal, animated: true) {
      do { try scanner.startScanning() } catch { self.cameraFailed(scanner) }
    }
  }

  func dataScanner(
    _ dataScanner: DataScannerViewController,
    becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
  ) {
    cameraFailed(dataScanner)
  }

  private func cameraFailed(_ scanner: DataScannerViewController) {
    scanner.stopScanning()
    scanner.dismiss(animated: true) { self.alert(self.cameraError) }
  }

  func dataScanner(
    _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
    allItems: [RecognizedItem]
  ) {
    guard dataScanner.isScanning, let item = addedItems.first, case .barcode(let barcode) = item
    else { return }
    dataScanner.stopScanning()
    dataScanner.dismiss(animated: true) {
      guard let url = barcode.payloadStringValue.flatMap(PartnerRoute.scan) else {
        self.alert(String(localized: "Use a partner invitation or member discount QR code."))
        return
      }
      self.navigator.route(url, options: .init(action: .replace))
    }
  }

  private func alert(_ message: String) {
    let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: String(localized: "Close"), style: .default))
    navigator.rootViewController.present(alert, animated: true)
  }

  func download(_ url: URL) {
    Task {
      do {
        let store = navigator.activeWebView.configuration.websiteDataStore.httpCookieStore
        let file = try await ReportDownload().fetch(url, cookies: await store.allCookies())
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
          try? FileManager.default.removeItem(at: file)
        }
        let root = navigator.rootViewController
        controller.popoverPresentationController?.sourceView = root.view
        root.present(controller, animated: true)
      } catch {
        alert(String(localized: "Could not download the report. Check your access and try again."))
      }
    }
  }
}
