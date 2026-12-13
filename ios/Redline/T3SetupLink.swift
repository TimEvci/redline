import Foundation

enum T3SetupLink {
    static let environments = URL(string: "t3code://settings/environments")!

    static func manualEndpoint(_ text: String) -> URL? {
        guard text.utf8.count <= 4096, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme != nil, url.host() != nil,
              url.path == "/mcp", url.query == nil, url.fragment == nil,
              url.user == nil, url.password == nil,
              case .success(let origin) = T3Pairing.origin(url.absoluteString) else { return nil }
        return origin.appending(path: "mcp")
    }

    static func target(_ text: String) -> T3PairingTarget? {
        guard text.utf8.count <= 4096,
              let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.path == "/pair" || parts.path == "/" || parts.path.isEmpty,
              parts.query == nil, let fragment = parts.percentEncodedFragment,
              fragment.hasPrefix("token="), !fragment.contains("&"),
              let url = parts.url, case .success(let target) = T3Pairing.parse(link: url.absoluteString)
        else { return nil }
        return target
    }
}
