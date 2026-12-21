import Foundation

enum HostRoute {
  static let start = URL(string: "https://nurio.kr/hosts/events")!

  static func accepts(_ url: URL) -> Bool {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme == "https", parts.host == "nurio.kr", parts.user == nil, parts.password == nil,
      parts.port == nil || parts.port == 443
    else { return false }
    return parts.percentEncodedPath.wholeMatch(
      of:
        #/\/(?:en\/|ko\/)?(?:hosts\/(?:dashboard|events(?:\/[A-Za-z0-9_-]+)*)|events\/(?:new|[0-9]+(?:\/[A-Za-z0-9_-]+)*)|auth\/(?:login|logout)|login|signup|logout)\/?/#
    ) != nil
  }
}

extension HostRoute {
  static func isScanner(_ url: URL) -> Bool {
    accepts(url)
      && url.path.wholeMatch(of: #/\/(?:en\/|ko\/)?events\/[0-9]+\/attendance\/scanner\/?/#) != nil
  }
}
