import Foundation

/// One top-level entry inside an approved Library or application root.
/// Read-only information for the Storage overview: nothing is ever moved from it.
public struct StorageGroup: Identifiable, Hashable, Sendable {
    public var id: String { "\(category.rawValue)|\(url.path)" }

    public let category: Category
    public let url: URL
    public let name: String
    public let bytes: Int64
    /// Entries directly inside a folder (hidden ones ignored); 1 for a file.
    public let itemCount: Int

    public init(category: Category, url: URL, name: String, bytes: Int64, itemCount: Int) {
        self.category = category
        self.url = url
        self.name = name
        self.bytes = bytes
        self.itemCount = itemCount
    }
}

/// Measures the approved Library and application roots, grouped by top-level entry.
/// Uses `PathPolicy.roots` and `PathPolicy.applicationRoots` only; never reads or
/// lists anything outside them, and never writes or moves anything.
public struct StorageScan: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    private struct Entry {
        let category: Category
        let url: URL
        let name: String
        let itemCount: Int
    }

    /// Sorted biggest first, then by name.
    public func scan() async throws -> [StorageGroup] {
        try Task.checkCancellation()

        var entries: [Entry] = []

        for (category, root) in policy.roots {
            try Task.checkCancellation()
            entries += try scanRoot(root, category: category, directoriesOnly: false)
        }

        for root in policy.applicationRoots {
            try Task.checkCancellation()
            entries += try scanRoot(root, category: .application, directoriesOnly: true)
        }

        try Task.checkCancellation()
        let sizes = await SizeCalculator.measureAll(entries.map(\.url))
        try Task.checkCancellation()

        let groups = zip(entries, sizes).compactMap { entry, size -> StorageGroup? in
            guard let size else { return nil }
            return StorageGroup(
                category: entry.category,
                url: entry.url,
                name: entry.name,
                bytes: size,
                itemCount: entry.itemCount
            )
        }

        return groups.sorted { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            let byName = left.name.localizedCaseInsensitiveCompare(right.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return left.category.rawValue < right.category.rawValue
        }
    }

    private func scanRoot(_ root: URL, category: Category, directoriesOnly: Bool) throws -> [Entry] {
        let rootIdentity: FileIdentity
        let urls: [URL]
        do {
            try FileSafety.verifyAncestors(of: root)
            rootIdentity = try FileSafety.identity(root)
            guard rootIdentity.directory else { return [] }
            urls = try FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )
        } catch let error as POSIXError where error.code == .ENOENT {
            return []
        } catch {
            return []
        }

        var entries: [Entry] = []
        for url in urls {
            try Task.checkCancellation()
            // Symlinks, special files and cross-volume items are skipped, like the scanners.
            guard let identity = try? FileSafety.identity(url),
                  identity.device == rootIdentity.device else { continue }
            if directoriesOnly, !identity.directory { continue }

            let count: Int
            if identity.directory {
                let children = (try? FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
                )) ?? []
                count = children.count
            } else {
                count = 1
            }
            entries.append(Entry(
                category: category,
                url: url,
                name: url.lastPathComponent,
                itemCount: count
            ))
        }
        return entries
    }
}
