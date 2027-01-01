import Foundation

public struct CachedSize: Codable, Equatable, Sendable {
    public let identity: FileIdentity
    public let bytes: Int64

    public init(identity: FileIdentity, bytes: Int64) {
        self.identity = identity
        self.bytes = bytes
    }
}

/// Remembers measured app sizes between launches so the list can show them
/// immediately. A cached size is only trusted while the app's identity matches.
public enum SizeCache {
    public static let limit = 400

    public static func load(from url: URL) -> [String: CachedSize] {
        guard let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode([String: CachedSize].self, from: data) else {
            return [:]
        }
        return cache
    }

    public static func size(
        for url: URL, identity: FileIdentity, in cache: [String: CachedSize]
    ) -> Int64? {
        guard let entry = cache[url.path], entry.identity == identity else { return nil }
        return entry.bytes
    }

    public static func updated(
        _ cache: [String: CachedSize], url: URL, identity: FileIdentity, bytes: Int64
    ) -> [String: CachedSize] {
        var cache = cache
        cache[url.path] = CachedSize(identity: identity, bytes: bytes)
        if cache.count > limit {
            let drop = cache.count - limit
            for key in Array(cache.keys.sorted().prefix(drop)) {
                cache.removeValue(forKey: key)
            }
        }
        return cache
    }

    public static func save(_ cache: [String: CachedSize], to url: URL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
