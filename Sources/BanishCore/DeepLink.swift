import Foundation

/// A request to review something in Banish, from a URL, the Services menu or
/// "Open With". Reviewing only selects and scans; nothing moves without the user.
public enum ReviewRequest: Equatable, Sendable {
    case path(String)
    case bundleID(String)
}

public enum DeepLink {
    public static let scheme = "banish"

    /// Parses `banish://review?path=/Applications/Foo.app` (path percent-encoded, or a
    /// plain file path) and `banish://review?bundle=com.example.foo`. Anything else is nil.
    public static func parse(_ url: URL) -> ReviewRequest? {
        guard url.scheme?.lowercased() == scheme,
              url.host?.lowercased() == "review",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return nil }

        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let path = value("path"), path.hasPrefix("/"),
           path.lowercased().hasSuffix(".app"), !path.contains("/../") {
            return .path(path)
        }
        if let bundle = value("bundle"), PathPolicy().permittedBundleID(bundle) {
            return .bundleID(bundle)
        }
        return nil
    }

    /// A `banish://review?path=...` URL for an app, used by Services and menus.
    public static func reviewURL(for app: URL) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "review"
        components.queryItems = [URLQueryItem(name: "path", value: app.path)]
        return components.url
    }
}
