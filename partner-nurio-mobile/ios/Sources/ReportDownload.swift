import Foundation
import HotwireNative
import WebKit

struct PartnerPolicy: WebViewPolicyDecisionHandler {
  let name = "partner-origin-and-report"

  func matches(navigationAction: WKNavigationAction, configuration: Navigator.Configuration) -> Bool
  {
    guard let url = navigationAction.request.url else { return true }
    return !PartnerRoute.accepts(url) || PartnerRoute.isReport(url)
      || navigationAction.targetFrame == nil
  }

  func handle(
    navigationAction: WKNavigationAction, configuration: Navigator.Configuration,
    navigator: Navigator
  ) -> WebViewPolicyManager.Decision {
    if let url = navigationAction.request.url, PartnerRoute.isReport(url),
      navigationAction.sourceFrame.isMainFrame,
      navigationAction.navigationType == .linkActivated,
      let scene = navigator.delegate as? PartnerScene
    {
      Task { @MainActor in scene.download(url) }
    }
    return .cancel
  }
}

final class ReportDownload: NSObject, URLSessionTaskDelegate {
  func fetch(_ url: URL, cookies: [HTTPCookie]) async throws -> URL {
    guard PartnerRoute.isReport(url) else { throw URLError(.badURL) }
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage?.setCookies(
      cookies.filter { $0.domain == "partner.nurio.kr" }, for: url, mainDocumentURL: url)
    let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(from: url)
    guard let response = response as? HTTPURLResponse, response.statusCode == 200,
      response.mimeType == "text/csv"
    else { throw URLError(.badServerResponse) }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("Nurio-\(UUID()).csv")
    try data.write(to: file, options: [.atomic, .completeFileProtection])
    return file
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}
