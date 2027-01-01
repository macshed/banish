import Foundation

/// One app Spotlight knows about, as metadata only (path + bundle ID).
public struct SpotlightApp: Equatable, Sendable {
    public let path: String
    public let bundleID: String

    public init(path: String, bundleID: String) {
        self.path = path
        self.bundleID = bundleID
    }
}

public enum SpotlightInventory {
    /// Bundle IDs of apps that live outside Banish's application folders and the
    /// Trash. They are installed somewhere else, so their data must never be
    /// offered as leftovers.
    public static func externalBundleIDs(
        _ items: [SpotlightApp],
        policy: PathPolicy
    ) -> Set<String> {
        var ids = Set<String>()

        for item in items {
            guard policy.permittedBundleID(item.bundleID),
                  FileSafety.isCanonicalPath(URL(fileURLWithPath: item.path)),
                  item.path.hasSuffix(".app") || item.path.lowercased().hasSuffix(".app") else {
                continue
            }

            let url = URL(fileURLWithPath: item.path)
            guard url.pathExtension.lowercased() == "app",
                  !isInTrash(url, home: policy.home),
                  !isInsideRoots(url, policy: policy) else { continue }

            ids.insert(item.bundleID.lowercased())
        }

        return ids
    }

    static func isInTrash(_ url: URL, home: URL) -> Bool {
        url.pathComponents.contains(".Trash") ||
            url.pathComponents.contains(".Trashes") ||
            url.path == home.appendingPathComponent(".Trash").path
    }

    static func isInsideRoots(_ url: URL, policy: PathPolicy) -> Bool {
        let roots = policy.applicationRoots + policy.systemApplicationRoots
        return roots.contains { root in
            let parent = url.deletingLastPathComponent().path
            let grandparent = url.deletingLastPathComponent().deletingLastPathComponent().path
            return parent == root.path || grandparent == root.path
        }
    }
}
