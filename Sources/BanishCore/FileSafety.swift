import Foundation
import Darwin

public enum FileSafety {
    /// Absolute, no `.`/`..` components and no empty components. Unlike
    /// `standardizedFileURL`, this never rewrites `/private/var` to `/var`
    /// (which would hide the `/var` symlink from `verifyAncestors`).
    public static func isCanonicalPath(_ url: URL) -> Bool {
        guard url.isFileURL, url.path.hasPrefix("/") else { return false }

        let components = url.pathComponents
        return !components.contains(".") &&
            !components.contains("..") &&
            !url.path.contains("//")
    }

    public static func identity(_ url: URL) throws -> FileIdentity {
        guard url.isFileURL else {
            throw BanishError.unsafe("Not a local filesystem URL.")
        }

        var info = stat()

        let result = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.lstat(path, &info)
        }

        guard result == 0 else {
            throw POSIXError(
                POSIXErrorCode(rawValue: errno) ?? .EIO
            )
        }

        return try makeIdentity(info)
    }

    static func makeIdentity(_ info: stat) throws -> FileIdentity {
        let type = info.st_mode & mode_t(S_IFMT)

        guard type == mode_t(S_IFREG) ||
              type == mode_t(S_IFDIR) else {
            throw BanishError.unsafe(
                "Symbolic links and special files are not eligible."
            )
        }

        guard type == mode_t(S_IFDIR) || info.st_nlink == 1 else {
            throw BanishError.unsafe(
                "Hard-linked files require separate review."
            )
        }

        return FileIdentity(
            device: UInt64(UInt32(bitPattern: info.st_dev)),
            inode: UInt64(info.st_ino),
            birthSeconds: Int64(info.st_birthtimespec.tv_sec),
            birthNanos: Int64(info.st_birthtimespec.tv_nsec),
            modifiedSeconds: Int64(info.st_mtimespec.tv_sec),
            modifiedNanos: Int64(info.st_mtimespec.tv_nsec),
            directory: type == mode_t(S_IFDIR)
        )
    }

    /// Opens `url` without reading it (so unreadable files can still be removed),
    /// pins the object behind an open descriptor and returns it with an
    /// inode-addressed path. The descriptor keeps the object alive and describes
    /// the one thing Banish is allowed to move; the path may be swapped freely.
    public static func pin(_ url: URL) throws -> Pinned {
        guard isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }

        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
        }

        guard fd >= 0 else {
            let code = errno
            if code == ELOOP {
                throw BanishError.unsafe("Symbolic links and special files are not eligible.")
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }

        var info = stat()
        guard fstat(fd, &info) == 0 else {
            let code = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }

        let identity: FileIdentity
        do {
            identity = try makeIdentity(info)
        } catch {
            close(fd)
            throw error
        }

        // volfs names the inode itself, so a move through it cannot be redirected
        // by swapping the directory entry.
        let inodePath = "/.vol/\(identity.device)/\(identity.inode)"
        var check = stat()
        guard inodePath.withCString({ Darwin.lstat($0, &check) }) == 0,
              check.st_dev == info.st_dev,
              check.st_ino == info.st_ino else {
            close(fd)
            throw BanishError.unavailable(
                "This volume can't address items by inode, so this item was left alone."
            )
        }

        return Pinned(fd: fd, identity: identity, inodePath: inodePath)
    }

    /// Where the object at `url` (a pinned `/.vol` path or an ordinary path) is linked now.
    public static func linkedPath(of url: URL) -> URL? {
        guard url.isFileURL else { return nil }

        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
        }

        guard fd >= 0 else { return nil }
        defer { close(fd) }

        guard let path = path(of: fd) else { return nil }
        return URL(fileURLWithPath: path)
    }

    static func path(of fd: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        guard fcntl(fd, F_GETPATH, &buffer) != -1 else { return nil }
        return String(cString: buffer)
    }

    public static func verifyAncestors(
        of url: URL
    ) throws {
        guard isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }

        var current = url.deletingLastPathComponent()

        while current.path != "/" {
            let info = try identity(current)

            guard info.directory else {
                throw BanishError.unsafe(
                    "A parent directory is no longer safe."
                )
            }

            let next = current.deletingLastPathComponent()

            guard next.path != current.path else {
                throw BanishError.unsafe("Invalid parent path.")
            }

            current = next
        }
    }

    public static func verifyVacant(_ url: URL) throws {
        var info = stat()

        let result = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.lstat(path, &info)
        }

        if result == 0 {
            throw BanishError.occupied
        }

        guard errno == ENOENT else {
            throw BanishError.unsafe(
                "Unable to verify that the destination is vacant."
            )
        }
    }
}

/// One filesystem object held by an open descriptor. Banish validates and moves
/// this object, never whatever happens to sit at its path later.
public final class Pinned: @unchecked Sendable {
    public let identity: FileIdentity
    /// `/.vol/<device>/<inode>`: moving this moves the pinned object itself.
    public let inodePath: String
    private let fd: Int32

    init(fd: Int32, identity: FileIdentity, inodePath: String) {
        self.fd = fd
        self.identity = identity
        self.inodePath = inodePath
    }

    deinit { close(fd) }

    public var inodeURL: URL { URL(fileURLWithPath: inodePath) }

    /// The path the pinned object is linked at right now.
    public var currentPath: String? { FileSafety.path(of: fd) }

    /// True while the pinned object is still exactly what is linked at `url`.
    public func isStill(at url: URL) -> Bool {
        guard currentPath == url.path,
              let current = try? FileSafety.identity(url) else { return false }
        return current == identity
    }
}

public struct PathPolicy: Sendable {
    public let home: URL
    public let applicationRoots: [URL]
    /// Listed for completeness, always protected.
    public let systemApplicationRoots: [URL]
    /// The machine-wide Library and installer receipts: read only, never moved.
    public let systemLibrary: URL
    public let receipts: URL
    /// Canonical paths the user protected from removal (`ProtectedItems`).
    public var protectedPaths: [String]

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationRoots: [URL]? = nil,
        systemApplicationRoots: [URL]? = nil,
        systemLibrary: URL? = nil,
        receipts: URL? = nil,
        protectedPaths: [String] = []
    ) {
        // Injecting a home (tests, previews) must never fall back to real system folders.
        let isReal = applicationRoots == nil
        let none = home.appendingPathComponent("no-system")
        self.home = home
        self.applicationRoots = applicationRoots ?? [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications")
        ]
        self.systemApplicationRoots = systemApplicationRoots ??
            (isReal ? [URL(fileURLWithPath: "/System/Applications")] : [])
        self.systemLibrary = systemLibrary ??
            (isReal ? URL(fileURLWithPath: "/Library") : none)
        self.receipts = receipts ??
            (isReal ? URL(fileURLWithPath: "/var/db/receipts") : none)
        self.protectedPaths = protectedPaths
    }

    /// True when moving `url` would touch a protected item: the item itself,
    /// something inside a protected folder, or a folder containing a protected item.
    public func coversProtectedItem(_ url: URL) -> Bool {
        ProtectedItems.overlaps(url, with: protectedPaths)
    }

    /// Folders Banish never moves from, whatever the roots say: the user's own
    /// folders, iCloud Drive and the Trash, plus developer and AI tool data
    /// (model weights, simulators, extensions, VM and game stores).
    /// Group Containers is not listed here: it stays gated by signature checks.
    public func isNeverRemovablePath(_ url: URL) -> Bool {
        guard FileSafety.isCanonicalPath(url) else { return false }
        let path = url.path
        let folders = ["Documents", "Desktop", "Downloads", "Pictures", "Music", "Movies",
                       "Library/Mobile Documents",
                       "Library/Developer", "Library/CloudStorage",
                       "Library/Application Support/Steam",
                       ".vscode", ".cache", ".ollama", ".lmstudio", "jan", ".orbstack"]
        for folder in folders {
            let root = home.appendingPathComponent(folder).path
            if path == root || path.hasPrefix(root + "/") { return true }
        }
        return url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    private static let protectedFileExtensions = [
        ".p12", ".mobileprovision", ".pem", ".key", ".pfx", ".cer"
    ]

    /// Markers that make a folder or file worth keeping out of every removal:
    /// source control, environment files, signing material and private keys.
    public static func isProtectedFileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower == ".git" || lower == ".env" || lower.hasPrefix(".env.") { return true }
        if lower.hasPrefix("id_rsa") || lower.hasPrefix("id_ed25519") ||
            lower.hasPrefix("id_ecdsa") || lower.hasPrefix("id_dsa") { return true }
        return protectedFileExtensions.contains { lower.hasSuffix($0) }
    }

    static let protectedContentEntryLimit = 200

    /// Lightweight check for source repos, env files, signing identities and
    /// private keys. Directories are checked by their direct children only (at
    /// most 200 entries, no deep walk, symlinks not followed); a file is checked
    /// by its own name.
    public func containsProtectedContent(_ url: URL) -> Bool {
        containsProtectedContent(url, limit: Self.protectedContentEntryLimit)
    }

    func containsProtectedContent(_ url: URL, limit: Int) -> Bool {
        guard FileSafety.isCanonicalPath(url) else { return false }
        guard let identity = try? FileSafety.identity(url) else { return false }
        if !identity.directory {
            return Self.isProtectedFileName(url.lastPathComponent)
        }

        let dir = url.withUnsafeFileSystemRepresentation { path -> UnsafeMutablePointer<DIR>? in
            guard let path else { return nil }
            return opendir(path)
        }
        guard let dir else { return false }
        defer { closedir(dir) }

        var checked = 0
        while checked < limit, let entry = readdir(dir) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(
                    to: CChar.self, capacity: MemoryLayout.size(ofValue: entry.pointee.d_name)
                ) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            checked += 1
            if Self.isProtectedFileName(name) { return true }
        }
        return false
    }

    public var library: URL {
        home.appendingPathComponent("Library")
    }

    public var roots: [(Category, URL)] {
        let folders: [(Category, String)] = [
            (.cache, "Caches"),
            (.preferences, "Preferences"),
            (.preferences, "Preferences/ByHost"),
            (.logs, "Logs"),
            (.support, "Application Support"),
            (.containers, "Containers"),
            (.groups, "Group Containers"),
            (.savedState, "Saved Application State"),
            (.web, "HTTPStorages"),
            (.web, "WebKit"),
            (.web, "Cookies"),
            (.launchAgents, "LaunchAgents"),
            (.scripts, "Application Scripts"),
            (.diagnostics, "Logs/DiagnosticReports"),
            (.diagnostics, "Logs/CrashReporter"),
            (.diagnostics, "Application Support/CrashReporter")
        ]
        return folders.map { ($0.0, library.appendingPathComponent($0.1)) }
    }

    /// The first two components of a reverse-DNS identifier.
    public static func vendor(of id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    public func permittedBundleID(_ id: String) -> Bool {
        let lower = id.lowercased()

        guard !lower.hasPrefix("com.apple."),
              lower != "com.apple",
              lower != "com.sollama123.banish",
              id.count <= 200 else {
            return false
        }

        return Self.isIdentifierShaped(id)
    }

    public static func isIdentifierShaped(_ name: String) -> Bool {
        name.count <= 200 &&
        name.range(
            of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$"#,
            options: .regularExpression
        ) != nil
    }

    public static func isProtectedName(_ name: String) -> Bool {
        let lower = name.lowercased()

        return name.hasPrefix(".") ||
            lower == "com.apple" ||
            lower.hasPrefix("com.apple.") ||
            lower.hasPrefix("group.com.apple.") ||
            lower.contains(".com.apple.") ||
            lower.hasPrefix("com.sollama123.banish") ||
            ["banish", "banish.app", "mobilesync", "crashreporter",
             "diagnosticreports", "byhost", "utilities"].contains(lower)
    }

    /// The only folders anything may be moved from, or put back into.
    public func authorizedRoot(for url: URL, category: Category) throws -> URL {
        guard FileSafety.isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }

        let parent = url.deletingLastPathComponent()
        let grandparent = parent.deletingLastPathComponent()

        guard !Self.isProtectedName(url.lastPathComponent) else {
            throw BanishError.unsafe("This item is protected.")
        }

        if category == .application {
            // Directly in an application folder, or one vendor folder below it.
            guard url.pathExtension.lowercased() == "app",
                  applicationRoots.contains(where: { $0.path == parent.path }) ||
                  (parent.pathExtension.lowercased() != "app" &&
                   applicationRoots.contains(where: { $0.path == grandparent.path })) else {
                throw BanishError.unsafe(
                    "Applications must be inside an Applications folder."
                )
            }
            return parent
        }

        for (kind, root) in roots where kind == category {
            // Logs may also sit one vendor folder deep (records from 0.1).
            if root.path == parent.path ||
                (category == .logs && root.path == grandparent.path) {
                return root
            }
        }

        throw BanishError.unsafe("Outside the approved Library folders.")
    }

    /// The deepest approved Library root that contains `url` as a strict
    /// descendant. Used only by the read-only Large Files cleanup, which moves
    /// individual regular files nested inside those roots.
    public func storageRoot(for url: URL, category: Category) throws -> URL {
        guard category != .application, FileSafety.isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }
        guard let root = roots
            .filter({ $0.0 == category && url.path.hasPrefix($0.1.path + "/") })
            .map(\.1)
            .max(by: { $0.path.count < $1.path.count }) else {
            throw BanishError.unsafe("Outside the approved Library folders.")
        }
        return root
    }

    /// Root used when restoring a history item. Large-file cleanups restore
    /// files nested below an approved root; everything else keeps the strict
    /// top-level rule.
    public func historyRoot(for url: URL, category: Category, source: ScanSource?) throws -> URL {
        if source == .storage { return try storageRoot(for: url, category: category) }
        return try authorizedRoot(for: url, category: category)
    }

    /// Validates a Large Files item: a regular file strictly inside an approved
    /// Library root, unchanged since the scan, not protected and not a protected
    /// nested name. Returns the pinned object so the move uses the inode itself.
    public func validateStorageFile(_ candidate: Candidate) throws -> Pinned {
        guard candidate.source == .storage, candidate.eligibility == .manual,
              candidate.bundleID.isEmpty else {
            throw BanishError.unsafe("The large-file selection is invalid.")
        }
        let url = candidate.url
        let root = try storageRoot(for: url, category: candidate.category)
        guard candidate.appURL.path == root.path else {
            throw BanishError.unsafe("Outside the approved Library folders.")
        }
        guard !Self.isProtectedName(url.lastPathComponent),
              !Self.isProtectedFileName(url.lastPathComponent) else {
            throw BanishError.unsafe("This item is protected.")
        }
        guard !coversProtectedItem(url) else {
            throw BanishError.unsafe("You protected this item from removal.")
        }
        guard !isNeverRemovablePath(url) else {
            throw BanishError.unsafe("Banish never removes items from your Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive or the Trash.")
        }
        try FileSafety.verifyAncestors(of: url)
        let currentRoot = try FileSafety.identity(root)
        guard currentRoot.directory, currentRoot.samePersisted(as: candidate.rootIdentity) else {
            throw BanishError.unsafe("The Library folder has changed.")
        }
        let pinned = try FileSafety.pin(url)
        guard !pinned.identity.directory,
              pinned.identity == candidate.identity,
              pinned.identity.device == currentRoot.device,
              pinned.isStill(at: url) else {
            throw BanishError.changed
        }
        return pinned
    }

    /// Checks the candidate and returns the object pinned by an open descriptor.
    /// The move must use the returned object, not the path, so a swap between the
    /// check and the move cannot redirect it.
    public func validate(_ candidate: Candidate) throws -> Pinned {
        guard candidate.eligibility != .blocked else {
            throw BanishError.unsafe("This candidate is blocked.")
        }

        if coversProtectedItem(candidate.url) {
            throw BanishError.unsafe("You protected this item from removal.")
        }

        guard !isNeverRemovablePath(candidate.url) else {
            throw BanishError.unsafe("Banish never removes items from your Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive or the Trash.")
        }

        if candidate.source == .uninstaller, !permittedBundleID(candidate.bundleID) {
            throw BanishError.unsafe("Protected or unsupported application identity.")
        }

        let root = try authorizedRoot(for: candidate.url, category: candidate.category)

        // Pin before validating: everything below describes the open object.
        let pinned = try FileSafety.pin(candidate.url)

        try FileSafety.verifyAncestors(of: candidate.url)

        let currentRoot = try FileSafety.identity(root)

        guard currentRoot.sameObject(as: candidate.rootIdentity),
              pinned.identity == candidate.identity,
              pinned.identity.device == currentRoot.device,
              pinned.isStill(at: candidate.url) else {
            throw BanishError.changed
        }

        if candidate.category == .application {
            guard pinned.identity.directory,
                  (try? AppDiscovery.metadata(at: candidate.url))?.id == candidate.bundleID,
                  pinned.isStill(at: candidate.url) else {
                throw BanishError.changed
            }
        }

        return pinned
    }
}
