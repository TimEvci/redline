import Foundation

enum SharedConfig {
    static let appGroup = "group.dev.tevci.redline"
    static let serverURLKey = "serverURL"

    static func endpoint(base: String, path: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty, let url = URL(string: trimmed + path), url.host() != nil else { return nil }
        return url
    }

    static func publishServerURL(_ value: String) {
        UserDefaults(suiteName: appGroup)?.set(value, forKey: serverURLKey)
    }

    static var sharedServerURL: String? {
        UserDefaults(suiteName: appGroup)?.string(forKey: serverURLKey)
    }
}
