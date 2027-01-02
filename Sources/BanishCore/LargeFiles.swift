import Foundation

/// A regular file inside the approved Library folders that is at least as large
/// as a threshold. Read-only: the Large Files view lists it and can show it in
/// Finder; Banish never moves or removes anything from this scan.
public struct LargeFile: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let bytes: Int64
    public let modified: Date?
    public let category: Category
    /// Snapshot of the file and its approved root at scan time. Removal checks
    /// both, so a replaced file or moved root is refused instead of moved.
    public let identity: FileIdentity
    public let root: URL
    public let rootIdentity: FileIdentity

    public init(
        url: URL, bytes: Int64, modified: Date?, category: Category,
        identity: FileIdentity, root: URL, rootIdentity: FileIdentity
    ) {
        self.url = url
        self.bytes = bytes
        self.modified = modified
        self.category = category
        self.identity = identity
        self.root = root
        self.rootIdentity = rootIdentity
    }
}

extension LargeFiles {
    /// Turns ticked scan results into history-ready candidates. Nothing is
    /// preselected; the removal re-validates each file and root against these
    /// pinned identities.
    public func candidates(for files: [LargeFile], selection: Set<String>) -> [Candidate] {
        files.filter { selection.contains($0.url.path) }.map { file in
            Candidate(
                url: file.url, category: file.category, confidence: .high,
                eligibility: .manual,
                reason: "A large file inside an approved Library folder. Goes to the Trash; you can put it back.",
                bytes: file.bytes, identity: file.identity,
                rootIdentity: file.rootIdentity, bundleID: "",
                appURL: file.root, source: .storage)
        }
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
            guard let rootInfo = try? FileSafety.identity(root), rootInfo.directory else { continue }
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
                // Never offer what the removal policy would refuse to move.
                guard !policy.isNeverRemovablePath(url), !policy.coversProtectedItem(url) else { continue }
                guard let identity = try? FileSafety.identity(url),
                      !identity.directory, identity.device == rootInfo.device else { continue }
                found[url.path] = LargeFile(
                    url: url, bytes: bytes,
                    modified: values?.contentModificationDate, category: category,
                    identity: identity, root: root, rootIdentity: rootInfo)
            }
        }

        return found.values.sorted { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            return left.url.path < right.url.path
        }.prefix(limit).map { $0 }
    }
}
