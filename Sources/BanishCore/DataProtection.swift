import Foundation
import Darwin

/// Data classes Banish never removes, whatever scanner or rule found them:
/// licenses, browser profiles, game saves, VM images, Docker volumes, local
/// databases and AI models. Kept separate from `PathPolicy` so the two never
/// weaken each other; `FootprintScanner` calls this for every Library candidate.
public enum DataProtection {
    /// Paths relative to the user's home folder.
    public static let relativePrefixes: [String] = [
        "Documents", "Desktop", "Downloads", "Pictures", "Music", "Movies",
        "Library/Mobile Documents",
        "Library/Developer",
        ".ollama", ".lmstudio", "jan", ".cache", ".orbstack",
        "Library/CloudStorage",
        "Library/Application Support/Steam/steamapps",
        "Library/Application Support/Unity",
        "Library/Application Support/Parallels",
        "Library/Group Containers",
        "Library/Containers/com.docker.docker"
    ]

    /// Absolute prefixes for `home`, in the same order as `relativePrefixes`.
    public static func neverRemovable(relativeToHome home: URL) -> [String] {
        let base = home.path.hasSuffix("/") ? String(home.path.dropLast()) : home.path
        return relativePrefixes.map { base + "/" + $0 }
    }

    /// True when `url` is inside a protected prefix, is one of them, or contains
    /// one (for example the Steam folder that holds `steamapps`).
    public static func isProtectedPath(_ url: URL, home: URL) -> Bool {
        guard FileSafety.isCanonicalPath(url) else { return false }
        let path = url.path
        return neverRemovable(relativeToHome: home).contains {
            path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/")
        }
    }

    static let markerNames: Set<String> = [".git", ".env", "id_rsa"]
    static let markerExtensions: Set<String> = ["p12", "mobileprovision", "key"]

    public static func isMarkerName(_ name: String) -> Bool {
        markerNames.contains(name) ||
            markerExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// True when `url` itself or something inside it (bounded walk, symlinks
    /// and other volumes never followed) looks like private keys, signing
    /// material, repository metadata or environment secrets.
    public static func containsProtectedContent(_ url: URL) -> Bool {
        guard let root = try? FileSafety.identity(url), root.directory else {
            return isMarkerName(url.lastPathComponent)
        }
        if isMarkerName(url.lastPathComponent) { return true }

        let manager = FileManager.default
        var stack: [(URL, Int)] = [(url, 0)]
        var inspected = 0
        while let (folder, depth) = stack.popLast() {
            guard depth < 5, inspected < 3000 else { continue }
            let entries = (try? manager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
                options: [])) ?? []
            for entry in entries {
                inspected += 1
                if inspected > 3000 { return false }
                let values = try? entry.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                if values?.isSymbolicLink == true { continue }
                let name = entry.lastPathComponent
                if isMarkerName(name) { return true }
                if values?.isDirectory == true, depth + 1 < 5, name != ".Trash" {
                    stack.append((entry, depth + 1))
                }
            }
        }
        return false
    }

    public static let protectedDataReason =
        "Protected data: licenses, profiles, models, VMs or game saves stay."
}
