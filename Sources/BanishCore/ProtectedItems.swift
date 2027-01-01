import Foundation

/// User-managed paths Banish will never move. Stored as a sorted JSON list of
/// canonical absolute paths in `protected.json` next to the history file.
public struct ProtectedItems: Sendable, Equatable {
    public private(set) var paths: [String]
    /// Set when the file existed but could not be read or decoded, and was treated as empty.
    public let warning: String?

    public init(paths: [String] = [], warning: String? = nil) {
        self.paths = Self.canonical(paths)
        self.warning = warning
    }

    public static func url(for policy: PathPolicy) -> URL {
        policy.library.appendingPathComponent("Application Support/Banish/protected.json")
    }

    /// Canonical, de-duplicated and sorted. Relative, non-canonical and root paths are dropped.
    static func canonical(_ paths: [String]) -> [String] {
        Array(Set(paths.compactMap { path -> String? in
            guard path.hasPrefix("/") else { return nil }
            let url = URL(fileURLWithPath: path)
            guard url.path != "/", FileSafety.isCanonicalPath(url) else { return nil }
            return url.path
        })).sorted()
    }

    /// A missing file is empty; a damaged one is treated as empty with a warning
    /// so a bad file never blocks scanning, removal or Put Back.
    public static func load(policy: PathPolicy) -> ProtectedItems {
        let file = Self.url(for: policy)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return ProtectedItems()
        }
        do {
            try FileSafety.verifyAncestors(of: file)
            let data = try Data(contentsOf: file)
            return ProtectedItems(paths: try JSONDecoder().decode([String].self, from: data))
        } catch let error as POSIXError where error.code == .ENOENT {
            return ProtectedItems()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ProtectedItems()
        } catch {
            return ProtectedItems(warning: "The protected items file could not be read, so nothing is protected right now.")
        }
    }

    /// Same folder, ancestor and permission checks as the history file.
    public func save(policy: PathPolicy) throws {
        let fm = FileManager.default
        let file = Self.url(for: policy)
        let folder = file.deletingLastPathComponent()

        try FileSafety.verifyAncestors(of: folder)
        do {
            let info = try FileSafety.identity(folder)
            guard info.directory else {
                throw BanishError.unsafe("Protected items storage is not a directory.")
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            try fm.createDirectory(
                at: folder, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
        }

        try FileSafety.verifyAncestors(of: file)
        do {
            let info = try FileSafety.identity(file)
            guard !info.directory else {
                throw BanishError.unsafe("Protected items storage is not a regular file.")
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            // New file.
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(paths)
        try data.write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    @discardableResult
    public mutating func add(_ url: URL) -> Bool {
        let updated = Self.canonical(paths + [url.path])
        guard updated != paths else { return false }
        paths = updated
        return true
    }

    @discardableResult
    public mutating func remove(_ url: URL) -> Bool {
        guard paths.contains(url.path) else { return false }
        paths.removeAll { $0 == url.path }
        return true
    }

    /// True when `url` is a protected path or inside a protected folder.
    public func isProtected(_ url: URL) -> Bool {
        Self.matches(url, in: paths)
    }

    /// True when moving `url` would touch a protected item: the item itself,
    /// something inside it, or a folder that contains a protected item.
    public func covers(_ url: URL) -> Bool {
        Self.overlaps(url, with: paths)
    }

    static func matches(_ url: URL, in paths: [String]) -> Bool {
        guard FileSafety.isCanonicalPath(url) else { return false }
        let path = url.path
        return paths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    static func overlaps(_ url: URL, with paths: [String]) -> Bool {
        guard FileSafety.isCanonicalPath(url) else { return false }
        let path = url.path
        return paths.contains {
            $0 == path || $0.hasPrefix(path + "/") || path.hasPrefix($0 + "/")
        }
    }
}
