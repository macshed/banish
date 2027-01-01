import Testing
import Foundation
@testable import BanishCore

private struct ProtectFixture {
    let home: URL
    let policy: PathPolicy

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-protect-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/Logs", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
    }

    func url(_ path: String) -> URL { home.appendingPathComponent(path) }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path) }

    @discardableResult
    func write(_ path: String, _ text: String = "data") throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }

    func app(_ path: String, id: String, name: String) throws {
        try write(path + "/Contents/Info.plist")
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name], format: .xml, options: 0
        ).write(to: url(path + "/Contents/Info.plist"))
    }

    func inventory() throws -> [InstalledApp] { try AppDiscovery(policy: policy).load().apps }

    func scan(_ id: String) async throws -> (InstalledApp, ScanResult) {
        let all = try inventory()
        let app = try #require(all.first { $0.bundleID == id })
        return (app, try await FootprintScanner(policy: policy).scan(app, inventory: all))
    }

    func candidate(_ url: URL, category: BanishCore.Category, source: ScanSource = .uninstaller) throws -> Candidate {
        Candidate(
            url: url, category: category, confidence: .high, eligibility: .standard,
            reason: "test", bytes: 1,
            identity: try FileSafety.identity(url),
            rootIdentity: try FileSafety.identity(url.deletingLastPathComponent()),
            bundleID: "org.acme.a", appURL: url, source: source)
    }

    func saveProtected(_ urls: [URL]) throws {
        var items = ProtectedItems.load(policy: policy)
        for url in urls { items.add(url) }
        try items.save(policy: policy)
    }

    func coordinator(policy: PathPolicy? = nil) -> OperationCoordinator {
        OperationCoordinator(policy: policy ?? self.policy, trashService: ProtectTrash(root: home), launchControl: NoLaunch())
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private struct ProtectTrash: TrashOperating {
    let root: URL

    func folder(for original: URL) throws -> URL { root.appendingPathComponent("Trash") }

    func trash(_ url: URL) throws -> URL {
        let source = FileSafety.linkedPath(of: url) ?? url
        guard source.path.hasPrefix(root.path + "/") else {
            Issue.record("Tried to trash a path outside the fixture: \(source.path)")
            throw BanishError.unsafe("outside fixture")
        }
        var destination = try folder(for: source).appendingPathComponent(source.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = try folder(for: source).appendingPathComponent(UUID().uuidString + source.lastPathComponent)
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private struct NoLaunch: LaunchControlling {
    func unload(label: String) {}
    func load(plist: URL) {}
}

private actor Gate {
    private var entered = false
    private var released = false
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        entered = true
        for waiter in enteredWaiters { waiter.resume() }
        enteredWaiters.removeAll()
        guard !released else { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    func waitUntilEntered() async {
        guard !entered else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    func release() {
        released = true
        for waiter in releaseWaiters { waiter.resume() }
        releaseWaiters.removeAll()
    }
}

private func expectUnsafe(_ message: String, _ body: () throws -> Void) {
    do {
        try body()
        Issue.record("Expected refusal: \(message)")
    } catch {
        #expect(error.localizedDescription == message)
    }
}

@Suite("Protected items store")
struct ProtectedItemsTests {
    @Test("Save and load round trip, sorted, 0600, atomic folder")
    func persistence() throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let a = f.url("Library/Caches/org.acme.a")
        let b = f.url("Library/Preferences/org.acme.a.plist")

        var store = ProtectedItems.load(policy: f.policy)
        #expect(store.paths.isEmpty)
        #expect(store.warning == nil)

        let addedB = store.add(b)
        let addedA = store.add(a)
        let addedAgain = store.add(a)
        #expect(addedB)
        #expect(addedA)
        #expect(!addedAgain)
        #expect(store.paths == [a.path, b.path].sorted())
        try store.save(policy: f.policy)

        let file = ProtectedItems.url(for: f.policy)
        #expect(file.path == f.url("Library/Application Support/Banish/protected.json").path)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        let loaded = ProtectedItems.load(policy: f.policy)
        #expect(loaded == store)
        #expect(loaded.warning == nil)
        #expect(loaded.isProtected(a))
        #expect(loaded.isProtected(a.appendingPathComponent("nested/deep")))

        var changed = loaded
        let removedA = changed.remove(a)
        let removedAgain = changed.remove(a)
        #expect(removedA)
        #expect(!removedAgain)
        #expect(changed.paths == [b.path])
        try changed.save(policy: f.policy)
        #expect(ProtectedItems.load(policy: f.policy).paths == [b.path])
    }

    @Test("Folder rules use a / boundary: descendants blocked, shared prefix not")
    func folderBoundaries() throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let folder = f.url("Library/Caches/org.acme")
        let store = ProtectedItems(paths: [folder.path])

        #expect(store.isProtected(folder))
        #expect(store.isProtected(folder.appendingPathComponent("x")))
        #expect(store.covers(folder.appendingPathComponent("x/y")))
        // Shared prefix without a slash is a sibling, not a descendant.
        #expect(!store.isProtected(f.url("Library/Caches/org.acme.a")))
        #expect(!store.covers(f.url("Library/Caches/org.acme.a")))
        #expect(!store.isProtected(f.url("Library/Caches/org.acme2")))
        // A folder that contains a protected item is covered too.
        let inner = f.url("Library/Application Support/org.acme.a/keep")
        let nested = ProtectedItems(paths: [inner.path])
        #expect(!nested.isProtected(f.url("Library/Application Support/org.acme.a")))
        #expect(nested.covers(f.url("Library/Application Support/org.acme.a")))
        // Non-canonical paths never match.
        #expect(!store.isProtected(URL(fileURLWithPath: folder.path + "/../org.acme.a")))
        // Root, relative and dot paths are dropped.
        #expect(ProtectedItems(paths: ["/", "relative/path", "/tmp/./x", ""]).paths.isEmpty)
    }

    @Test("A damaged file is ignored: empty list with a warning")
    func corruptFile() throws {
        let f = try ProtectFixture(); defer { f.remove() }
        try f.write("Library/Application Support/Banish/protected.json", "{not json")
        let store = ProtectedItems.load(policy: f.policy)
        #expect(store.paths.isEmpty)
        #expect(store.warning != nil)

        try f.write("Library/Application Support/Banish/protected.json", "[1, 2, 3]")
        let wrongShape = ProtectedItems.load(policy: f.policy)
        #expect(wrongShape.paths.isEmpty)
        #expect(wrongShape.warning != nil)
    }
}

@Suite("User protections in policy and scanners")
struct UserProtectionScanTests {
    @Test("Never-removable folders and the Trash are refused by the policy helper")
    func neverRemovable() throws {
        let f = try ProtectFixture(); defer { f.remove() }
        for path in ["Documents/a", "Desktop/b", "Downloads/c", "Pictures/d", "Music/e", "Movies/f",
                     "Library/Mobile Documents/com~apple~CloudDocs/x", ".Trash/thing"] {
            #expect(f.policy.isNeverRemovablePath(f.url(path)), "\(path)")
        }
        #expect(f.policy.isNeverRemovablePath(URL(fileURLWithPath: "/Volumes/Other/.Trashes/501/thing")))
        #expect(!f.policy.isNeverRemovablePath(f.url("Library/Caches/org.acme.a")))
        #expect(!f.policy.isNeverRemovablePath(f.url("Library/Application Support/org.acme.a")))
        #expect(!f.policy.isNeverRemovablePath(f.url("Documents2/a")))
        #expect(!f.policy.isNeverRemovablePath(URL(fileURLWithPath: "/Applications/Alpha.app")))

        let docs = try f.write("Documents/thing")
        let message = "Banish never removes items from your Documents, Desktop, Downloads, Pictures, Music, Movies, iCloud Drive or the Trash."
        expectUnsafe(message) {
            _ = try f.policy.validate(try f.candidate(docs, category: .support))
        }
        let trashed = try f.write(".Trash/thing")
        expectUnsafe(message) {
            _ = try f.policy.validate(try f.candidate(trashed, category: .logs))
        }
    }

    @Test("validate refuses protected files, folders inside, and folders containing them")
    func validateRefusesProtected() throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let cache = try f.write("Library/Caches/org.acme.a/x")
        let folder = f.url("Library/Caches/org.acme.a")
        // Baseline: an unprotected candidate validates.
        _ = try f.policy.validate(try f.candidate(folder, category: .cache))

        var exact = f.policy
        exact.protectedPaths = [folder.path + "/x"]
        expectUnsafe("You protected this item from removal.") {
            _ = try exact.validate(try f.candidate(cache, category: .cache))
        }

        var parent = f.policy
        parent.protectedPaths = [folder.path]
        expectUnsafe("You protected this item from removal.") {
            _ = try parent.validate(try f.candidate(cache, category: .cache))
        }

        // The folder candidate contains a protected item, so it stays too.
        let support = try f.write("Library/Application Support/org.acme.a/db/keep")
        let supportFolder = f.url("Library/Application Support/org.acme.a")
        var contains = f.policy
        contains.protectedPaths = [support.path]
        expectUnsafe("You protected this item from removal.") {
            _ = try contains.validate(try f.candidate(supportFolder, category: .support))
        }
        // A sibling with a shared prefix still validates.
        try f.write("Library/Caches/org.acme.ab/x")
        _ = try contains.validate(try f.candidate(f.url("Library/Caches/org.acme.ab"), category: .cache))
    }

    @Test("App scan blocks protected items and keeps siblings prefixed differently")
    func appScanBlocks() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x")
        try f.write("Library/Preferences/org.acme.a.plist")
        try f.write("Library/Application Support/org.acme.a/db/keep")
        let all = try f.inventory()
        let app = try #require(all.first { $0.bundleID == "org.acme.a" })
        func scan(_ store: ProtectedItems) async throws -> ScanResult {
            try await FootprintScanner(policy: f.policy, protectedItems: store).scan(app, inventory: all)
        }
        func candidate(_ result: ScanResult, _ path: String) throws -> Candidate {
            try #require(result.candidates.first { $0.url.path == f.url(path).path })
        }

        let cache = try await scan(ProtectedItems(paths: [f.url("Library/Caches/org.acme.a").path]))
        let appItem = try candidate(cache, "Applications/Alpha.app")
        #expect(appItem.eligibility == .standard)
        let cacheItem = try candidate(cache, "Library/Caches/org.acme.a")
        #expect(cacheItem.eligibility == .blocked)
        #expect(cacheItem.reason == "You protected this item.")
        #expect(!cacheItem.preselected)

        // Protecting the parent folder "org.acme" must not block "org.acme.a" (no / boundary).
        let sibling = try await scan(ProtectedItems(paths: [f.url("Library/Caches/org.acme").path]))
        #expect(try candidate(sibling, "Library/Caches/org.acme.a").eligibility == .standard)

        // Protecting a folder inside a candidate blocks the candidate folder.
        let contained = try await scan(ProtectedItems(paths: [f.url("Library/Application Support/org.acme.a/db/keep").path]))
        let support = try candidate(contained, "Library/Application Support/org.acme.a")
        #expect(support.eligibility == .blocked)
        #expect(support.reason == "It contains an item you protected.")

        // Protecting the app itself blocks the app candidate.
        let appProtected = try await scan(ProtectedItems(paths: [f.url("Applications/Alpha.app").path]))
        #expect(try candidate(appProtected, "Applications/Alpha.app").eligibility == .blocked)

        // Policy-provided paths work the same way as the injected store.
        var policy = f.policy
        policy.protectedPaths = [f.url("Library/Preferences/org.acme.a.plist").path]
        let byPolicy = try await FootprintScanner(policy: policy).scan(app, inventory: all)
        let prefs = try candidate(byPolicy, "Library/Preferences/org.acme.a.plist")
        #expect(prefs.eligibility == .blocked)
        #expect(prefs.reason == "You protected this item.")
    }

    @Test("Leftovers and cache cleanup mark protected items blocked and never preselect them")
    func otherScannersBlock() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        try f.write("Library/Caches/net.other.tool2/x")
        var policy = f.policy
        policy.protectedPaths = [f.url("Library/Caches/net.other.tool").path]
        let leftovers = await OrphanScanner(policy: policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let found = Dictionary(uniqueKeysWithValues: leftovers.candidates.map { ($0.bundleID, $0) })
        #expect(found["net.other.tool"]?.eligibility == .blocked)
        #expect(found["net.other.tool"]?.reason == "You protected this item.")
        #expect(found["net.other.tool"]?.preselected == false)
        #expect(found["net.other.tool2"]?.eligibility == .manual)

        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x")
        let all = try f.inventory()
        let app = try #require(all.first { $0.bundleID == "org.acme.a" })
        var cachePolicy = f.policy
        cachePolicy.protectedPaths = [f.url("Library/Caches/org.acme.a").path]
        let cleanup = try await CacheCleanupScanner(policy: cachePolicy).scan(app, inventory: all)
        let cache = try #require(cleanup.candidates.first { $0.category == .cache })
        #expect(cache.eligibility == .blocked)
        #expect(cache.reason == "You protected this item.")
    }
}

@Suite("User protections during removal")
struct UserProtectionOperationTests {
    private func setUp(_ f: ProtectFixture) async throws -> (InstalledApp, ScanResult) {
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        try f.write("Library/Preferences/org.acme.a.plist", "prefs")
        return try await f.scan("org.acme.a")
    }

    @Test("A protected cache fails validate, stays on disk, and the app still moves")
    func executeRefusesProtected() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let (app, scan) = try await setUp(f)
        let cache = try #require(scan.candidates.first { $0.category == .cache })
        try f.saveProtected([cache.url])

        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        let item = try #require(entry.items.first { $0.category == .cache })
        #expect(item.outcome == .failed)
        #expect(item.message == "You protected this item from removal.")
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(!f.exists("Applications/Alpha.app"))
        #expect(entry.items.first { $0.category == .application }?.outcome == .moved)
    }

    @Test("Policy-provided protections are honoured by the coordinator too")
    func executeRefusesPolicyProtected() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let (app, scan) = try await setUp(f)
        let cache = try #require(scan.candidates.first { $0.category == .cache })
        var policy = f.policy
        policy.protectedPaths = [cache.url.path]

        let entry = try await f.coordinator(policy: policy).execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.first { $0.category == .cache }?.outcome == .failed)
        #expect(f.exists("Library/Caches/org.acme.a/x"))
    }

    @Test("Protecting an item after the scan but mid-operation still blocks it")
    func protectsMidOperation() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let (app, scan) = try await setUp(f)
        let prefsURL = f.url("Library/Preferences/org.acme.a.plist")
        let appPath = app.url.path
        let policy = f.policy
        let coordinator = f.coordinator()

        await coordinator.setBeforeSystemMove { path in
            // While the app moves, the user protects the preferences file.
            guard path == appPath else { return }
            var items = ProtectedItems.load(policy: policy)
            items.add(prefsURL)
            try? items.save(policy: policy)
        }

        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        let prefs = try #require(entry.items.first { $0.category == .preferences })
        #expect(prefs.outcome == .failed)
        #expect(prefs.message == "You protected this item from removal.")
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(entry.items.first { $0.category == .cache }?.outcome == .moved)
    }

    @Test("Leftover removal refuses a protected path and moves nothing")
    func leftoversRefuseProtected() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        let scan = await OrphanScanner(policy: f.policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let candidate = try #require(scan.candidates.first)
        try f.saveProtected([candidate.url])

        let entry = try await f.coordinator().executeCleanup(
            title: "Leftovers", candidates: scan.candidates, selection: [candidate.id])

        #expect(entry.items.first?.outcome == .failed)
        #expect(entry.items.first?.message == "You protected this item from removal.")
        #expect(f.exists("Library/Caches/net.other.tool/x"))
    }

    @Test("Put Back refuses a path protected after the removal and leaves it in the Trash")
    func putBackRefusesProtected() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let (app, scan) = try await setUp(f)
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let cache = try #require(entry.items.first { $0.category == .cache })
        try f.saveProtected([cache.original])

        let failures = try await coordinator.putBackAll(entryID: entry.id)

        #expect(failures.count == 1)
        #expect(failures.first?.contains("You protected this item from removal.") == true)
        #expect(f.exists("Applications/Alpha.app"))
        #expect(!f.exists("Library/Caches/org.acme.a"))
        #expect(f.exists("Trash/org.acme.a/x"))
        let history = try await coordinator.history()
        #expect(history.first?.items.first { $0.category == .cache }?.outcome == .moved)
    }

    @Test("A second concurrent execute is refused while the first is in progress")
    func concurrentExecuteRefused() async throws {
        let f = try ProtectFixture(); defer { f.remove() }
        let (app, scan) = try await setUp(f)
        let coordinator = f.coordinator()
        let gate = Gate()
        let selection = Set(scan.candidates.map(\.id))

        let first = Task {
            try await coordinator.execute(
                app: app, candidates: scan.candidates, selection: selection,
                isRunning: {
                    await gate.wait()
                    return false
                })
        }
        await gate.waitUntilEntered()

        do {
            _ = try await coordinator.execute(
                app: app, candidates: scan.candidates, selection: selection, isRunning: { false })
            Issue.record("Expected the second execute to be refused")
        } catch {
            #expect(error.localizedDescription == "Another operation is in progress.")
        }
        // Nothing moved while the first operation is still held at its check.
        #expect(f.exists("Applications/Alpha.app"))

        await gate.release()
        let entry = try await first.value
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(!f.exists("Applications/Alpha.app"))
        #expect(f.exists("Trash/org.acme.a/x"))
    }
}
