import Foundation

enum PartnerRoute {
  static let start = URL(string: "https://partner.nurio.kr/")!

  static func accepts(_ url: URL) -> Bool {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
    return parts.scheme == "https" && parts.percentEncodedHost == "partner.nurio.kr"
      && parts.user == nil && parts.password == nil && (parts.port == nil || parts.port == 443)
  }

  static func scan(_ value: String) -> URL? {
    guard value.utf8.count <= 4096, let url = URL(string: value, encodingInvalidCharacters: false),
      accepts(url),
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      ["/activate", "/scan"].contains(parts.percentEncodedPath), parts.fragment == nil,
      let query = parts.queryItems, let token = query.first(where: { $0.name == "token" })?.value,
      token.wholeMatch(of: #/[a-zA-Z0-9_+\/=.-]+/#) != nil,
      query.count == 1
        || (query.count == 2
          && query.contains(where: { $0.name == "lang" && ($0.value == "ko" || $0.value == "en") }))
    else { return nil }
    return url
  }
  static func isReport(_ url: URL) -> Bool {
    accepts(url)
      && URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath
        == "/report.csv"
  }
}
