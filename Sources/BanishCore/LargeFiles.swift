import Foundation

/// A regular file inside the approved Library folders that is at least as large
/// as a threshold. Read-only: the Large Files view lists it and can show it in
/// Finder; Banish never moves or removes anything from this scan.
public struct LargeFile: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let bytes: Int64
    public let modified: Date?
    public let category: Category

    public init(url: URL, bytes: Int64, modified: Date?, category: Category) {
        self.url = url
        self.bytes = bytes
        self.modified = modified
        self.category = category
    }
}

/// Walks only `PathPolicy.roots`, skips symlinks, hidden entries and protected
/// names, and returns files at or above `threshold`, largest first.
public struct LargeFiles: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public func scan(threshold: Int64, limit: Int = 200) async -> [LargeFile] {
        guard threshold > 0, limit > 0 else { return [] }
        let policy = self.policy
        let work = Task.detached(priority: .userInitiated) {
            Self.scanSnapshot(policy: policy, threshold: threshold, limit: limit)
        }
        return await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
    }

    private static func scanSnapshot(policy: PathPolicy, threshold: Int64, limit: Int) -> [LargeFile] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey,
            .fileSizeKey, .contentModificationDateKey
        ]
        let keySet = Set(keys)
        var found: [String: LargeFile] = [:]

        // Narrower roots first, so Diagnostic Reports files get their own
        // category instead of the enclosing Logs root's.
        for (category, root) in policy.roots.sorted(by: { $0.1.path.count > $1.1.path.count }) {
            if Task.isCancelled { return [] }
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
            ) else { continue }

            while let url = enumerator.nextObject() as? URL {
                if Task.isCancelled { return [] }
                let name = url.lastPathComponent
                let values = try? url.resourceValues(forKeys: keySet)
                if values?.isSymbolicLink == true { continue }

                if values?.isDirectory == true {
                    if PathPolicy.isProtectedName(name) || PathPolicy.isProtectedFileName(name) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                guard values?.isRegularFile == true else { continue }
                if PathPolicy.isProtectedFileName(name) || PathPolicy.isProtectedName(name) { continue }
                let bytes = Int64(values?.fileSize ?? 0)
                guard bytes >= threshold, found[url.path] == nil else { continue }
                found[url.path] = LargeFile(
                    url: url, bytes: bytes,
                    modified: values?.contentModificationDate, category: category)
            }
        }

        return found.values.sorted { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            return left.url.path < right.url.path
        }.prefix(limit).map { $0 }
    }
}
