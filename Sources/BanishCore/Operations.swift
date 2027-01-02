import Foundation
import Darwin

public protocol TrashOperating: Sendable {
    func trash(_ url: URL) throws -> URL
    /// The Trash that items from `original` go to.
    func folder(for original: URL) throws -> URL
}

public struct SystemTrash: TrashOperating {
    public init() {}

    public func trash(_ url: URL) throws -> URL {
        var result: NSURL?

        try FileManager.default.trashItem(at: url, resultingItemURL: &result)

        guard let result else {
            throw BanishError.unavailable("macOS did not return a Trash location.")
        }

        return result as URL
    }

    public func folder(for original: URL) throws -> URL {
        try FileManager.default.url(
            for: .trashDirectory,
            in: .userDomainMask,
            appropriateFor: original.deletingLastPathComponent(),
            create: false
        )
    }
}

public protocol LaunchControlling: Sendable {
    func unload(label: String)
    func load(plist: URL)
}

/// `launchctl` in the user's own session. Best effort; never `disable`.
public struct SystemLaunchControl: LaunchControlling {
    public init() {}

    public func unload(label: String) {
        run(["bootout", "gui/\(getuid())/\(label)"])
    }

    public func load(plist: URL) {
        run(["bootstrap", "gui/\(getuid())", plist.path])
    }

    private func run(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if (try? process.run()) != nil { process.waitUntilExit() }
    }
}

public actor OperationCoordinator {
    private let policy: PathPolicy
    private let trashService: any TrashOperating
    private let launchControl: any LaunchControlling
    private let historyURL: URL
    private let isKnownApp: @Sendable (String) -> Bool

    private var entries: [HistoryEntry] = []
    private var loaded = false
    private var busy = false
    /// Test seam: runs after an item is pinned and checked, just before the move,
    /// with the path the pinned object is linked at.
    var beforeSystemMove: (@Sendable (String) -> Void)?

    func setBeforeSystemMove(_ hook: (@Sendable (String) -> Void)?) {
        beforeSystemMove = hook
    }

    public init(
        policy: PathPolicy = PathPolicy(),
        trashService: any TrashOperating = SystemTrash(),
        launchControl: any LaunchControlling = SystemLaunchControl(),
        historyURL: URL? = nil,
        isKnownApp: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.policy = policy
        self.trashService = trashService
        self.launchControl = launchControl
        self.historyURL = historyURL ??
            policy.library.appendingPathComponent("Application Support/Banish/history.json")
        self.isKnownApp = isKnownApp
    }

    private func loadIfNeeded() throws {
        guard !loaded else { return }

        var data: Data?
        do {
            try FileSafety.verifyAncestors(of: historyURL)
            _ = try FileSafety.identity(historyURL)
            data = try Data(contentsOf: historyURL)
        } catch let error as POSIXError where error.code == .ENOENT {
            data = nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            data = nil
        }

        if let data {
            do {
                entries = try JSONDecoder().decode([HistoryEntry].self, from: data)
            } catch {
                // The history file is damaged: fall back to the last readable copy.
                // If that is missing too, the error propagates and nothing moves.
                entries = try JSONDecoder().decode(
                    [HistoryEntry].self, from: Data(contentsOf: backupURL)
                )
                try save()
            }
        } else {
            entries = []
        }

        var changed = false

        for entry in entries.indices {
            for index in entries[entry].items.indices {
                let item = entries[entry].items[index]
                guard item.outcome == .pending || item.outcome == .restoring else { continue }
                recover(&entries[entry].items[index])
                changed = true
            }
        }

        if changed { try save() }

        loaded = true
    }

    /// Banish quit in the middle of a move: look at the disk to see where the item is.
    private func recover(_ item: inout HistoryItem) {
        let identity = item.identity
        if (try? FileSafety.verifyAncestors(of: item.original)) != nil,
           (try? FileSafety.identity(item.original))?.samePersisted(as: identity) == true {
            item.outcome = item.outcome == .restoring ? .restored : .failed
            item.message = item.outcome == .restored
                ? "Restored to the original location."
                : "Banish quit before moving this. It is where it was."
            return
        }

        if let destination = recoverTrashLocation(for: item) {
            item.trashed = destination
            item.outcome = .moved
            item.message = "Moved to Trash."
        } else {
            item.outcome = .unresolved
            item.message = "Banish quit during this move and cannot find the item. Look in the Trash."
        }
    }

    private func recoverTrashLocation(for item: HistoryItem) -> URL? {
        guard let root = try? policy.historyRoot(for: item.original, category: item.category, source: item.source),
              (try? FileSafety.verifyAncestors(of: item.original)) != nil,
              let originalRoot = try? FileSafety.identity(root),
              let folder = try? trashService.folder(for: item.original),
              (try? FileSafety.verifyAncestors(of: folder)) != nil,
              let trashRoot = try? FileSafety.identity(folder),
              trashRoot.directory,
              trashRoot.device == originalRoot.device else { return nil }

        func matches(_ url: URL) -> Bool {
            guard FileSafety.isCanonicalPath(url),
                  url.deletingLastPathComponent().path == folder.path,
                  let identity = try? FileSafety.identity(url) else { return false }
            return identity.device == trashRoot.device && identity.samePersisted(as: item.identity)
        }

        let expected = item.trashed ?? folder.appendingPathComponent(item.original.lastPathComponent)
        if matches(expected) { return expected }

        // macOS can rename the item on a collision before Banish saves the new name.
        let contents = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        return contents?.first(where: matches)
    }

    private func save() throws {
        let fm = FileManager.default
        let folder = historyURL.deletingLastPathComponent()

        try FileSafety.verifyAncestors(of: folder)

        do {
            let info = try FileSafety.identity(folder)

            guard info.directory else {
                throw BanishError.unsafe(
                    "History storage is not a directory."
                )
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            try fm.createDirectory(
                at: folder,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        }

        try FileSafety.verifyAncestors(of: historyURL)

        do {
            let info = try FileSafety.identity(historyURL)

            guard !info.directory else {
                throw BanishError.unsafe(
                    "History storage is not a regular file."
                )
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            // New history file.
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        let data = try encoder.encode(entries)

        // Keep the last readable copy so a damaged history file never loses Put Back records.
        let previous = (try? Data(contentsOf: historyURL)).flatMap {
            (try? JSONDecoder().decode([HistoryEntry].self, from: $0)) != nil ? $0 : nil
        }

        try data.write(to: historyURL, options: .atomic)

        try fm.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: historyURL.path
        )

        if let previous, !previous.isEmpty {
            try? previous.write(to: backupURL, options: .atomic)
            try? fm.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: backupURL.path
            )
        }
    }

    private var backupURL: URL {
        historyURL.deletingLastPathComponent().appendingPathComponent("history.backup.json")
    }

    public func history() throws -> [HistoryEntry] {
        try loadIfNeeded()
        return entries
    }

    private func begin() throws {
        guard !busy else {
            throw BanishError.unavailable("Another operation is in progress.")
        }
        try loadIfNeeded()
        busy = true
    }

    /// The manifest is on disk before anything moves.
    private func record(_ title: String, _ plan: [Candidate], kind: HistoryKind) throws {
        entries.insert(
            HistoryEntry(id: UUID(), appName: title, date: Date(), items: plan.map { HistoryItem(candidate: $0) }, kind: kind),
            at: 0
        )

        do {
            try save()
        } catch {
            entries.removeFirst()
            throw error
        }
    }

    public func execute(
        app: InstalledApp,
        candidates: [Candidate],
        selection: Set<String>,
        isRunning: @Sendable () async -> Bool
    ) async throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        guard !app.protected else {
            throw BanishError.unsafe("Protected application.")
        }

        let plan = RemovalPlanner.make(candidates: candidates, selection: selection)

        guard !plan.isEmpty,
              plan.allSatisfy({ $0.bundleID == app.bundleID && $0.appURL.path == app.url.path }) else {
            throw BanishError.unsafe("The removal selection is invalid.")
        }

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id == app.bundleID else {
            throw BanishError.changed
        }

        guard await !isRunning() else {
            throw BanishError.unavailable("\(app.name) is running. Quit it first. Nothing was moved.")
        }

        try record(app.name, plan, kind: .uninstall)

        var appStayed = false

        for index in plan.indices {
            let candidate = plan[index]

            if appStayed {
                entries[0].items[index].outcome = .deferred
                entries[0].items[index].message = "Left in place because the app was not moved."
            } else if await isRunning() {
                entries[0].items[index].outcome = .deferred
                entries[0].items[index].message = "Left in place: the app or a helper is running."
            } else {
                move(candidate, index: index)
            }

            if candidate.category == .application, entries[0].items[index].outcome != .moved {
                appStayed = true
            }

            // Do not begin another move if history cannot be saved.
            try save()
        }

        return entries[0]
    }

    /// Removes leftovers of apps that are already gone.
    public func executeCleanup(
        title: String,
        candidates: [Candidate],
        selection: Set<String>
    ) throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        let plan = RemovalPlanner.make(candidates: candidates, selection: selection)

        guard !plan.isEmpty,
              plan.count == selection.count,
              plan.allSatisfy({ $0.source == .orphan && $0.eligibility == .manual }) else {
            throw BanishError.unsafe("The removal selection is invalid.")
        }

        let inventory = try AppDiscovery(policy: policy).load()
        guard inventory.warnings.isEmpty else {
            throw BanishError.unavailable("Some apps could not be inspected. Scan for leftovers again.")
        }

        let installed = Set(inventory.apps.flatMap { [$0.bundleID] + $0.helperIDs }.map { $0.lowercased() })
        let vendors = Set(installed.map { PathPolicy.vendor(of: $0) })
        guard plan.allSatisfy({
            !OrphanScanner.isClaimed($0.bundleID, by: installed) &&
            !isKnownApp($0.bundleID) &&
            ($0.confidence != .review || !vendors.contains(PathPolicy.vendor(of: $0.bundleID)))
        }) else {
            throw BanishError.unavailable("An installed app may use one of these items. Scan for leftovers again.")
        }

        try record(title, plan, kind: .cleanup)

        for index in plan.indices {
            move(plan[index], index: index)
            try save()
        }

        return entries[0]
    }

    /// Moves ticked large files to the Trash. Each file must be a regular file
    /// nested inside an approved Library root, unchanged since the scan and not
    /// protected. Recorded in History with Put Back like any other cleanup.
    public func executeLargeFileCleanup(
        title: String,
        candidates: [Candidate],
        selection: Set<String>
    ) throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        let plan = RemovalPlanner.make(candidates: candidates, selection: selection)

        guard !plan.isEmpty,
              plan.count == selection.count,
              plan.allSatisfy({
                  $0.source == .storage && $0.eligibility == .manual &&
                  $0.category != .application && $0.bundleID.isEmpty
              }) else {
            throw BanishError.unsafe("The removal selection is invalid.")
        }

        try record(title, plan, kind: .cleanup)

        for index in plan.indices {
            move(plan[index], index: index)
            try save()
        }

        return entries[0]
    }

    /// Clears caches and logs of an app that stays installed. Exact identifiers
    /// only, nothing preselected, and nothing moves while the app is running.
    public func executeCacheCleanup(
        app: InstalledApp,
        candidates: [Candidate],
        selection: Set<String>,
        isRunning: @Sendable () async -> Bool
    ) async throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        guard !app.protected else {
            throw BanishError.unsafe("Protected application.")
        }

        let plan = RemovalPlanner.make(candidates: candidates, selection: selection)

        guard !plan.isEmpty,
              plan.allSatisfy({
                  $0.source == .cacheCleanup &&
                  $0.bundleID == app.bundleID &&
                  $0.appURL.path == app.url.path &&
                  ($0.category == .cache || $0.category == .logs)
              }) else {
            throw BanishError.unsafe("The selection is invalid.")
        }

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id == app.bundleID else {
            throw BanishError.changed
        }

        guard await !isRunning() else {
            throw BanishError.unavailable("\(app.name) is running. Quit it first. Nothing was moved.")
        }

        try record("Caches and logs — \(app.name)", plan, kind: .cleanup)

        for index in plan.indices {
            move(plan[index], index: index)
            try save()
        }

        return entries[0]
    }

    /// Resets an app that stays installed: moves the selected caches, logs, saved
    /// state and web data (or opted-in preferences/support) to the Trash. The app
    /// bundle itself is never in the plan, and nothing moves while it runs.
    public func executeReset(
        app: InstalledApp,
        candidates: [Candidate],
        selection: Set<String>,
        isRunning: @Sendable () async -> Bool
    ) async throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        guard !app.protected else {
            throw BanishError.unsafe("Protected application.")
        }

        let offered = candidates.filter {
            ($0.source == .uninstaller || $0.source == .reset) &&
            $0.bundleID == app.bundleID &&
            $0.appURL.path == app.url.path &&
            AppResetPlanner.allowedCategories.contains($0.category) &&
            $0.eligibility != .blocked &&
            !AppResetPlanner.looksLikeLicenseOrAccount($0.url)
        }
        let plan = RemovalPlanner.make(candidates: offered, selection: selection).map {
            Candidate(
                url: $0.url, category: $0.category, confidence: $0.confidence,
                eligibility: $0.eligibility, reason: $0.reason, bytes: $0.bytes,
                identity: $0.identity, rootIdentity: $0.rootIdentity,
                bundleID: $0.bundleID, appURL: $0.appURL, source: .reset)
        }

        guard !plan.isEmpty, plan.count == selection.count else {
            throw BanishError.unsafe("The reset selection is invalid.")
        }

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id == app.bundleID else {
            throw BanishError.changed
        }

        guard await !isRunning() else {
            throw BanishError.unavailable("\(app.name) is running. Quit it first. Nothing was moved.")
        }

        try record("Reset \(app.name)", plan, kind: .reset)

        for index in plan.indices {
            move(plan[index], index: index)
            try save()
        }

        return entries[0]
    }

    /// Re-reads the protected list from disk so an item protected after the scan
    /// (even mid-operation) is still refused. Policy-provided paths always count too.
    private func currentPolicy() -> PathPolicy {
        var current = policy
        let saved = ProtectedItems.load(policy: policy).paths
        current.protectedPaths = Array(Set(current.protectedPaths).union(saved)).sorted()
        return current
    }

    private func move(_ candidate: Candidate, index: Int) {
        func finish(_ outcome: ItemOutcome, _ message: String) {
            entries[0].items[index].outcome = outcome
            entries[0].items[index].message = message
        }

        let pinned: Pinned
        do {
            let policy = currentPolicy()
            pinned = candidate.source == .storage
                ? try policy.validateStorageFile(candidate)
                : try policy.validate(candidate)
        } catch {
            return finish(.failed, error.localizedDescription)
        }

        let label = candidate.category == .launchAgents ? agentLabel(candidate.url) : nil
        if let label { launchControl.unload(label: label) }

        beforeSystemMove?(pinned.currentPath ?? "")

        let destination: URL
        do {
            // The inode path names the pinned object, so a swap at the original
            // path between the check and this move cannot trash something else.
            destination = try trashService.trash(pinned.inodeURL)
        } catch {
            if label != nil { launchControl.load(plist: candidate.url) }
            return finish(
                pinned.isStill(at: candidate.url) ? .failed : .unresolved,
                "macOS refused to move this (\(error.localizedDescription)) If it needs an administrator or Full Disk Access, drag it to the Trash in Finder."
            )
        }

        entries[0].items[index].trashed = destination

        // Without Full Disk Access the Trash may be unreadable; macOS already confirmed the move.
        if let moved = try? FileSafety.identity(destination), !moved.sameObject(as: candidate.identity) {
            return finish(.unresolved, "The move could not be verified. Look in the Trash.")
        }

        finish(.moved, "Moved to Trash.")
    }

    private func agentLabel(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let label = plist["Label"] as? String,
              !label.isEmpty, label.count <= 200,
              !label.lowercased().hasPrefix("com.apple."),
              label.allSatisfy({ $0.isLetter || $0.isNumber || "._-".contains($0) }) else {
            return nil
        }
        return label
    }

    public func putBack(entryID: UUID, itemID: UUID) throws {
        try begin()
        defer { busy = false }

        guard let entry = entries.firstIndex(where: { $0.id == entryID }),
              let item = entries[entry].items.firstIndex(where: { $0.id == itemID }) else {
            throw BanishError.missing
        }

        try restore(entry, item)
    }

    /// Puts back everything from one removal that still can be. Returns what could not.
    public func putBackAll(entryID: UUID) throws -> [String] {
        try begin()
        defer { busy = false }

        guard let entry = entries.firstIndex(where: { $0.id == entryID }) else {
            throw BanishError.missing
        }

        var failures: [String] = []

        // The app comes first in the record, so its agents load after it is back.
        for item in entries[entry].items.indices where entries[entry].items[item].outcome == .moved {
            do {
                try restore(entry, item)
            } catch {
                failures.append("\(entries[entry].items[item].original.lastPathComponent): \(error.localizedDescription)")
            }
        }

        return failures
    }

    private func restore(_ entry: Int, _ item: Int) throws {
        let record = entries[entry].items[item]

        guard record.outcome == .moved, let trashed = record.trashed else {
            throw BanishError.missing
        }

        do {
            guard !currentPolicy().coversProtectedItem(record.original) else {
                throw BanishError.unsafe("You protected this item from removal.")
            }

            let root = try policy.historyRoot(for: record.original, category: record.category, source: record.source)

            do {
                try FileSafety.verifyAncestors(of: record.original)
            } catch let error as POSIXError where error.code == .ENOENT {
                // Legacy 0.1 records can outlive a vendor folder in Logs or Application Support.
                throw BanishError.unavailable(
                    "The original folder no longer exists. Create it, then try again. Nothing was moved."
                )
            }

            let currentRoot = try FileSafety.identity(root)

            // A vendor folder under Applications is re-checked by path only.
            guard record.category == .application || currentRoot.samePersisted(as: record.rootIdentity) else {
                throw BanishError.unsafe("The original parent folder has changed.")
            }

            guard trashed.deletingLastPathComponent().path ==
                    (try trashService.folder(for: record.original)).path else {
                throw BanishError.unsafe("The recorded item is not in the expected Trash.")
            }

            // Pin the item in the Trash before checking it: the rename below names
            // this object by inode, so a swap at the Trash path cannot put back
            // something else.
            let pinned: Pinned
            do {
                try FileSafety.verifyAncestors(of: trashed)
                pinned = try FileSafety.pin(trashed)
            } catch let error as POSIXError where error.code == .ENOENT {
                throw BanishError.emptied
            } catch let error as POSIXError where error.code == .EPERM || error.code == .EACCES {
                throw BanishError.unavailable(
                    "macOS will not let Banish read the Trash. Grant Full Disk Access, or use Put Back in Finder."
                )
            }

            guard pinned.identity.samePersisted(as: record.identity),
                  pinned.identity.device == currentRoot.device,
                  pinned.isStill(at: trashed) else {
                throw BanishError.missing
            }

            try FileSafety.verifyVacant(record.original)

            entries[entry].items[item].outcome = .restoring
            try save()

            beforeSystemMove?(pinned.currentPath ?? "")

            // Atomic, never overwrites; the inode path moves the pinned object, and
            // permissions and ownership travel with it.
            let result = pinned.inodePath.withCString { source in
                record.original.withUnsafeFileSystemRepresentation { target in
                    guard let target else { return Int32(-1) }
                    return renamex_np(source, target, UInt32(RENAME_EXCL))
                }
            }

            guard result == 0 else {
                if errno == EEXIST { throw BanishError.occupied }
                throw BanishError.unavailable("macOS could not restore this item: \(String(cString: strerror(errno))).")
            }

            entries[entry].items[item].outcome = .restored
            entries[entry].items[item].message = "Restored to the original location."
            try save()

            if record.category == .launchAgents { launchControl.load(plist: record.original) }
        } catch {
            if entries[entry].items[item].outcome != .restored {
                // Still restorable later: the item has not left the Trash.
                if case BanishError.emptied = error {
                    entries[entry].items[item].outcome = .unresolved
                } else {
                    entries[entry].items[item].outcome = .moved
                }
                entries[entry].items[item].message = error.localizedDescription
                try save()
            }
            throw error
        }
    }

    /// Restores one trashed item to `<destinationFolder>/<original name>` instead of
    /// its original location. Uses the same pinned inode move as Put Back, so it
    /// never overwrites and a swap at the Trash path cannot redirect it.
    public func restoreToAlternative(entryID: UUID, itemID: UUID, to destinationFolder: URL) throws {
        try begin()
        defer { busy = false }

        guard let entry = entries.firstIndex(where: { $0.id == entryID }),
              let item = entries[entry].items.firstIndex(where: { $0.id == itemID }) else {
            throw BanishError.missing
        }

        let record = entries[entry].items[item]
        guard record.outcome == .moved, let trashed = record.trashed else {
            throw BanishError.missing
        }

        do {
            guard !currentPolicy().coversProtectedItem(record.original) else {
                throw BanishError.unsafe("You protected this item from removal.")
            }

            guard FileSafety.isCanonicalPath(destinationFolder),
                  FileSafety.isCanonicalPath(trashed),
                  FileSafety.isCanonicalPath(record.original) else {
                throw BanishError.unsafe("Invalid filesystem path.")
            }

            let destinationInfo: FileIdentity
            do {
                destinationInfo = try FileSafety.identity(destinationFolder)
            } catch let error as POSIXError where error.code == .ENOENT {
                throw BanishError.unavailable("The destination folder no longer exists. Nothing was moved.")
            }
            guard destinationInfo.directory else {
                throw BanishError.unsafe("The destination is not a folder. Nothing was moved.")
            }
            try FileSafety.verifyAncestors(of: destinationFolder)

            guard trashed.deletingLastPathComponent().path ==
                    (try trashService.folder(for: record.original)).path else {
                throw BanishError.unsafe("The recorded item is not in the expected Trash.")
            }

            // Never restore into the Trash or into the trashed item's own subtree.
            let folderPath = destinationFolder.path
            let trashPath = trashed.deletingLastPathComponent().path
            if folderPath == trashPath || folderPath.hasPrefix(trashPath + "/") ||
                folderPath == trashed.path || folderPath.hasPrefix(trashed.path + "/") {
                throw BanishError.unsafe(
                    "Choose a destination outside the Trash and outside the item being restored. Nothing was moved."
                )
            }

            // Pin the item in the Trash before checking it: the rename below names
            // this object by inode, so a swap at the Trash path cannot move something else.
            let pinned: Pinned
            do {
                try FileSafety.verifyAncestors(of: trashed)
                pinned = try FileSafety.pin(trashed)
            } catch let error as POSIXError where error.code == .ENOENT {
                throw BanishError.emptied
            } catch let error as POSIXError where error.code == .EPERM || error.code == .EACCES {
                throw BanishError.unavailable(
                    "macOS will not let Banish read the Trash. Grant Full Disk Access, or use Put Back in Finder."
                )
            }

            guard pinned.identity.samePersisted(as: record.identity),
                  pinned.isStill(at: trashed) else {
                throw BanishError.missing
            }

            // renamex_np cannot move across volumes; say so instead of half-moving.
            guard pinned.identity.device == destinationInfo.device else {
                throw BanishError.unavailable(
                    "Banish can only restore to the same volume as the Trash. Choose a folder on this Mac's startup disk. Nothing was moved."
                )
            }

            let target = destinationFolder.appendingPathComponent(record.original.lastPathComponent)

            do {
                try FileSafety.verifyVacant(target)
            } catch BanishError.occupied {
                throw BanishError.destinationOccupied(target.lastPathComponent)
            }

            entries[entry].items[item].outcome = .restoring
            try save()

            beforeSystemMove?(pinned.currentPath ?? "")

            let result = pinned.inodePath.withCString { source in
                target.withUnsafeFileSystemRepresentation { target in
                    guard let target else { return Int32(-1) }
                    return renamex_np(source, target, UInt32(RENAME_EXCL))
                }
            }

            guard result == 0 else {
                if errno == EEXIST {
                    throw BanishError.destinationOccupied(target.lastPathComponent)
                }
                throw BanishError.unavailable("macOS could not restore this item: \(String(cString: strerror(errno))).")
            }

            entries[entry].items[item].outcome = .restored
            entries[entry].items[item].message = "Restored to \(target.path)"
            try save()
        } catch {
            if entries[entry].items[item].outcome != .restored {
                if case BanishError.emptied = error {
                    entries[entry].items[item].outcome = .unresolved
                } else {
                    entries[entry].items[item].outcome = .moved
                }
                entries[entry].items[item].message = error.localizedDescription
                try save()
            }
            throw error
        }
    }

    /// Puts back only the listed items of one removal (for example the app without
    /// its data). Returns what could not be restored, like `putBackAll`.
    public func restore(entryID: UUID, subsetOfItemIDs: Set<UUID>) throws -> [String] {
        try begin()
        defer { busy = false }

        guard let entry = entries.firstIndex(where: { $0.id == entryID }) else {
            throw BanishError.missing
        }

        var failures: [String] = []

        for item in entries[entry].items.indices
        where subsetOfItemIDs.contains(entries[entry].items[item].id) &&
              entries[entry].items[item].outcome == .moved {
            do {
                try restore(entry, item)
            } catch {
                failures.append("\(entries[entry].items[item].original.lastPathComponent): \(error.localizedDescription)")
            }
        }

        return failures
    }

    /// Forgets Banish's removal records. Files in the Trash are never touched.
    public func clearHistory(keepingTrash: Bool = true) throws {
        guard keepingTrash else {
            throw BanishError.unsafe("Banish never removes items from the Trash.")
        }
        try begin()
        defer { busy = false }

        entries = []
        try save()
    }
}
