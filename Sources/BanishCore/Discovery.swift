import Foundation
import CoreServices
import Darwin

public enum SizeCalculator {
    private static let bulkBufferSize = 32 * 1024

    private struct WalkState {
        let rootDevice: dev_t
        var total: Int64 = 0
        var counted = 0
        var scanned = 0
        var incomplete = false
        var hardLinks = Set<UInt64>()
        var visitedDirectories = Set<UInt64>()
    }

    /// Allocated bytes on disk. Never follows symlinks or crosses volumes.
    /// A partial estimate is returned; it throws only when nothing could be read.
    /// Uses getattrlistbulk so most files are measured without a per-file stat.
    public static func measure(_ url: URL) throws -> Int64 {
        try Task.checkCancellation()
        let identity = try FileSafety.identity(url)

        var rootInfo = stat()
        let statResult = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.lstat(path, &rootInfo)
        }
        guard statResult == 0 else {
            throw BanishError.unavailable("Size is unavailable.")
        }

        guard identity.directory else {
            return Int64(rootInfo.st_blocks) * 512
        }

        var state = WalkState(rootDevice: rootInfo.st_dev)
        state.visitedDirectories.insert(UInt64(rootInfo.st_ino))
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bulkBufferSize, alignment: 8)
        defer { buffer.deallocate() }

        var pending = [url.path]
        while let directory = pending.popLast() {
            try Task.checkCancellation()
            var children: [String] = []
            if !(try walk(directory, state: &state, buffer: buffer, into: &children)) {
                state.incomplete = true
            }
            pending.append(contentsOf: children)
        }

        guard state.counted > 0 || !state.incomplete else {
            throw BanishError.unavailable("Some content could not be measured.")
        }

        return state.total
    }

    /// Lists one directory with getattrlistbulk, adds regular file sizes and
    /// returns the subdirectories to visit. False means something was unreadable.
    private static func walk(
        _ directory: String,
        state: inout WalkState,
        buffer: UnsafeMutableRawPointer,
        into children: inout [String]
    ) throws -> Bool {
        var attrs = attrlist()
        attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attrs.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
            | attrgroup_t(ATTR_CMN_NAME)
            | attrgroup_t(ATTR_CMN_OBJTYPE)
        attrs.fileattr = attrgroup_t(ATTR_FILE_ALLOCSIZE)
            | attrgroup_t(ATTR_FILE_LINKCOUNT)

        let fd = directory.withCString { path in
            open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        }
        guard fd >= 0 else { return false }
        defer { close(fd) }

        let fileType = UInt32(VREG.rawValue)
        let directoryType = UInt32(VDIR.rawValue)
        let linkCountBit = UInt32(ATTR_FILE_LINKCOUNT)
        let allocSizeBit = UInt32(ATTR_FILE_ALLOCSIZE)
        let nameReference = 24

        while true {
            let count = getattrlistbulk(fd, &attrs, buffer, bulkBufferSize, 0)
            if count < 0 {
                if errno == EINTR { continue }
                return false
            }
            if count == 0 { break }

            var offset = 0
            for _ in 0..<Int(count) {
                state.scanned += 1
                if state.scanned % 256 == 0 { try Task.checkCancellation() }

                guard offset + 36 <= bulkBufferSize else { return false }
                let entry = buffer + offset
                let length = Int(entry.loadUnaligned(fromByteOffset: 0, as: UInt32.self))
                guard length >= 36, offset + length <= bulkBufferSize else { return false }

                let returnedFile = entry.loadUnaligned(fromByteOffset: 16, as: UInt32.self)
                let nameOffset = Int(entry.loadUnaligned(fromByteOffset: nameReference, as: Int32.self))
                let nameLength = Int(entry.loadUnaligned(fromByteOffset: nameReference + 4, as: UInt32.self))
                let objectType = entry.loadUnaligned(fromByteOffset: nameReference + 8, as: UInt32.self)
                let nameStart = nameReference + nameOffset
                guard nameOffset >= 0, nameLength >= 1,
                      nameStart >= 0, nameStart + nameLength <= length else { return false }
                let namePointer = (entry + nameStart).assumingMemoryBound(to: CChar.self)
                guard namePointer[nameLength - 1] == 0 else { return false }

                var attributes = nameReference + 8 + 4

                switch objectType {
                case fileType:
                    var allocation: Int64 = -1
                    var links: UInt32 = 1
                    if returnedFile & linkCountBit != 0 {
                        guard attributes + 4 <= length else { return false }
                        links = entry.loadUnaligned(fromByteOffset: attributes, as: UInt32.self)
                        attributes += 4
                        if attributes % 8 != 0 { attributes += 4 }
                    }
                    if returnedFile & allocSizeBit != 0, attributes + 8 <= length {
                        allocation = entry.loadUnaligned(fromByteOffset: attributes, as: Int64.self)
                    }
                    if links > 1 || allocation < 0 {
                        var info = stat()
                        guard fstatat(fd, namePointer, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                            state.incomplete = true
                            offset += length
                            continue
                        }
                        if links > 1, !state.hardLinks.insert(UInt64(info.st_ino)).inserted {
                            offset += length
                            continue
                        }
                        if allocation < 0 {
                            allocation = Int64(info.st_blocks) * 512
                        }
                    }
                    state.total += max(0, allocation)
                    state.counted += 1

                case directoryType:
                    let name = String(cString: namePointer)
                    if name != ".", name != ".." {
                        var info = stat()
                        guard fstatat(fd, namePointer, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                            state.incomplete = true
                            offset += length
                            continue
                        }
                        if info.st_dev == state.rootDevice,
                           state.visitedDirectories.insert(UInt64(info.st_ino)).inserted {
                            children.append(directory == "/" ? "/" + name : directory + "/" + name)
                        }
                    }

                default:
                    break
                }

                offset += length
            }
        }
        return true
    }

    /// Sizes many items concurrently, reporting each as it finishes. Cancellable.
    public static func measureEach(
        _ urls: [URL],
        limit: Int = 6,
        onResult: (Int, Int64?) async -> Void
    ) async {
        await withTaskGroup(of: (Int, Int64?).self) { group in
            var next = 0
            func add() {
                guard next < urls.count, !Task.isCancelled else { return }
                let index = next
                next += 1
                group.addTask { (index, try? measure(urls[index])) }
            }
            for _ in 0..<max(1, limit) { add() }
            for await (index, size) in group {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                await onResult(index, size)
                add()
            }
            group.cancelAll()
        }
    }

    public static func measureAll(_ urls: [URL]) async -> [Int64?] {
        var results = [Int64?](repeating: nil, count: urls.count)
        await measureEach(urls) { results[$0] = $1 }
        return results
    }
}

public struct AppDiscovery: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public struct Metadata: Sendable {
        public let id: String
        public let name: String
        public let version: String
        public let names: Set<String>
        public let executable: String?
        public let minimumOS: String?
        public let teamID: String?
        public let developer: String?
        public let installDate: Date?
        public let isAppStore: Bool
        public let source: AppSource
    }

    /// App Store installs carry a `_MASReceipt` file (not a folder).
    public static func hasMASReceipt(at url: URL) -> Bool {
        let receipt = url.appendingPathComponent("Contents/_MASReceipt")
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: receipt.path, isDirectory: &isDirectory) &&
            !isDirectory.boolValue
    }

    /// Birth time of the bundle; falls back to URL creation date.
    public static func installDate(of url: URL, identity: FileIdentity? = nil) -> Date? {
        if let seconds = identity?.birthSeconds, seconds > 0 {
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        }
        return (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
    }

    public static func source(at url: URL, isAppStore: Bool) -> AppSource {
        AppSource.classify(
            path: url.path,
            resolvedPath: url.resolvingSymlinksInPath().path,
            isAppStore: isAppStore
        )
    }

    public static func metadata(at url: URL) throws -> Metadata {
        let plist = url.appendingPathComponent("Contents/Info.plist")

        try FileSafety.verifyAncestors(of: plist)

        guard try !FileSafety.identity(plist).directory else {
            throw BanishError.unsafe("Invalid application metadata.")
        }

        let data = try Data(contentsOf: plist)

        guard data.count <= 4_000_000,
              let dictionary = try PropertyListSerialization
                .propertyList(from: data, options: [], format: nil) as? [String: Any],
              let id = dictionary["CFBundleIdentifier"] as? String else {
            throw BanishError.unsafe("Missing bundle identifier.")
        }

        let file = url.deletingPathExtension().lastPathComponent
        let display = dictionary["CFBundleDisplayName"] as? String
        let short = dictionary["CFBundleName"] as? String
        let code = CodeInfo.read(url)
        let isAppStore = hasMASReceipt(at: url)

        return Metadata(
            id: id,
            name: display ?? short ?? file,
            version: dictionary["CFBundleShortVersionString"] as? String ??
                dictionary["CFBundleVersion"] as? String ?? "Unknown",
            names: Set([display, short, file].compactMap { $0 }.filter { !$0.isEmpty }),
            executable: dictionary["CFBundleExecutable"] as? String,
            minimumOS: dictionary["LSMinimumSystemVersion"] as? String,
            teamID: code.teamID,
            developer: code.signerName,
            installDate: installDate(of: url),
            isAppStore: isAppStore,
            source: source(at: url, isAppStore: isAppStore)
        )
    }

    /// Identifiers of code shipped inside the bundle (login items, XPC services,
    /// helpers, extensions) that belong to the same vendor.
    private func helperIDs(inside app: URL, parentID: String) -> Set<String> {
        let folders = [
            "Contents/Library/LoginItems", "Contents/XPCServices",
            "Contents/Helpers", "Contents/PlugIns"
        ]
        let vendor = PathPolicy.vendor(of: parentID)
        var ids = Set<String>()

        for folder in folders {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: app.appendingPathComponent(folder),
                includingPropertiesForKeys: nil
            )) ?? []

            for url in urls.prefix(100) {
                guard ["app", "xpc", "appex"].contains(url.pathExtension.lowercased()),
                      let id = try? Self.metadata(at: url).id,
                      PathPolicy.vendor(of: id) == vendor,
                      id != parentID,
                      policy.permittedBundleID(id) else { continue }
                ids.insert(id)
            }
        }

        return ids
    }

    private func app(at url: URL, system: Bool) throws -> InstalledApp? {
        let identity = try FileSafety.identity(url)
        guard identity.directory else { return nil }

        let meta = try Self.metadata(at: url)
        let isBanish = url.lastPathComponent.lowercased() == "banish.app" ||
            url.standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path

        let executable = url.appendingPathComponent("Contents/MacOS")
            .appendingPathComponent(meta.executable ?? url.deletingPathExtension().lastPathComponent)
        // A declared executable that is missing means a damaged bundle. A plist
        // without CFBundleExecutable (wrapped or cross-platform apps) is left alone.
        let hasExecutable = (try? FileSafety.identity(executable))?.directory == false
        if meta.executable != nil, !hasExecutable {
            return brokenApp(at: url, identity: identity, system: system)
        }
        let architectures = hasExecutable ? MachO.architectures(at: executable) : nil
        let code = CodeInfo.read(url)

        return InstalledApp(
            name: meta.name,
            bundleID: meta.id,
            version: meta.version,
            url: url,
            bytes: nil,
            protected: system || isBanish || !policy.permittedBundleID(meta.id),
            identity: identity,
            helperIDs: helperIDs(inside: url, parentID: meta.id),
            names: meta.names,
            lastUsed: MDItemCreate(nil, url.path as CFString).flatMap {
                MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date
            },
            architectures: architectures,
            minimumOS: meta.minimumOS,
            signature: code.signature,
            sandboxed: code.sandboxed,
            teamID: meta.teamID,
            developer: meta.developer,
            installDate: Self.installDate(of: url, identity: identity),
            isAppStore: meta.isAppStore,
            source: meta.source
        )
    }

    /// A `.app` whose plist is missing/damaged or whose executable is missing.
    /// Always protected: shown so the user sees it, never offered for removal.
    private func brokenApp(at url: URL, identity: FileIdentity, system: Bool) -> InstalledApp {
        let name = url.deletingPathExtension().lastPathComponent
        let slug = name.lowercased().map { character -> String in
            character.isLetter || character.isNumber ? String(character) : "-"
        }.joined()
        let code = CodeInfo.read(url)
        let isAppStore = Self.hasMASReceipt(at: url)
        return InstalledApp(
            name: name,
            bundleID: "unknown." + (slug.isEmpty ? "app" : slug),
            version: "Unknown",
            url: url,
            bytes: nil,
            protected: true,
            identity: identity,
            helperIDs: [],
            names: [name, url.lastPathComponent],
            lastUsed: nil,
            architectures: nil,
            minimumOS: nil,
            signature: code.signature,
            sandboxed: code.sandboxed,
            teamID: code.teamID,
            developer: code.signerName,
            installDate: Self.installDate(of: url, identity: identity),
            isAppStore: isAppStore,
            source: Self.source(at: url, isAppStore: isAppStore),
            broken: true
        )
    }

    /// Lists apps without measuring them, so the list appears at once.
    /// Looks in each root and one folder below it (vendor folders, Utilities).
    public func load() throws -> InventoryResult {
        var apps: [InstalledApp] = []
        var warnings = Set<String>()

        func visit(_ folder: URL, system: Bool, depth: Int) throws {
            let contents = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            )

            for url in contents {
                try Task.checkCancellation()

                let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                // Symlinked stubs (Safari) are managed by the system.
                if values?.isSymbolicLink == true { continue }

                do {
                    if url.pathExtension.lowercased() == "app" {
                        do {
                            if let found = try app(at: url, system: system) {
                                apps.append(found)
                                if found.broken {
                                    warnings.insert("\(url.lastPathComponent) is damaged or incomplete and can’t be removed.")
                                }
                            }
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            // iPhone and iPad apps keep their plist elsewhere; Launch Services knows them.
                            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Wrapper").path) {
                                continue
                            }
                            if let identity = try? FileSafety.identity(url), identity.directory {
                                apps.append(brokenApp(at: url, identity: identity, system: system))
                                warnings.insert("\(url.lastPathComponent) is damaged or incomplete and can’t be removed.")
                            } else {
                                warnings.insert("\(url.lastPathComponent) could not be inspected.")
                            }
                        }
                    } else if depth == 0, values?.isDirectory == true {
                        try visit(url, system: system, depth: 1)
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if FileManager.default.fileExists(atPath: url.appendingPathComponent("Wrapper").path) {
                        continue
                    }
                    warnings.insert("\(url.lastPathComponent) could not be inspected.")
                }
            }
        }

        let roots = policy.applicationRoots.map { ($0, false) } +
            policy.systemApplicationRoots.map { ($0, true) }

        for (root, system) in roots {
            do {
                try FileSafety.verifyAncestors(of: root)
                guard try FileSafety.identity(root).directory else {
                    warnings.insert("Could not inspect \(root.lastPathComponent).")
                    continue
                }
                try visit(root, system: system, depth: 0)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                continue
            } catch {
                warnings.insert("Could not inspect \(root.lastPathComponent).")
            }
        }

        apps.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        return InventoryResult(apps: apps, warnings: warnings.sorted())
    }
}
