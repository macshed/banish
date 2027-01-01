import Testing
import Foundation
@testable import BanishCore

/// A fake Mac inside a temp folder. Every path handed to the fake Trash or the
/// fake launchctl is checked to be inside it.
private struct Fixture {
    let home: URL
    let policy: PathPolicy
    var trash: FakeTrash { FakeTrash(root: home) }
    let launch: FakeLaunch

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/LaunchAgents", "Library/Containers",
                       "Library/Group Containers", "Library/Logs", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
        launch = FakeLaunch(root: home)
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

    func plist(_ path: String, _ values: [String: Any]) throws {
        let file = try write(path)
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: file)
    }

    func container(
        _ path: String,
        id: String,
        file: String = ".com.apple.containermanagerd.metadata.plist"
    ) throws {
        try plist(path + "/" + file, ["MCMMetadataIdentifier": id])
    }

    func app(_ path: String, id: String, name: String) throws {
        try plist(path + "/Contents/Info.plist", [
            "CFBundleIdentifier": id, "CFBundleName": name, "CFBundleExecutable": "bin"
        ])
        try write(path + "/Contents/MacOS/bin", "")
    }

    func inventory() throws -> [InstalledApp] { try AppDiscovery(policy: policy).load().apps }

    func scan(_ id: String, at path: String? = nil,
              groups: [String: Set<String>] = [:]) async throws -> (InstalledApp, ScanResult) {
        let all = try inventory()
        let app = try #require(all.first {
            $0.bundleID == id && (path == nil || $0.url.path == url(path!).path)
        })
        let scanner = FootprintScanner(policy: policy) { CodeInfo(appGroups: groups[$0.lastPathComponent] ?? []) }
        return (app, try await scanner.scan(app, inventory: all))
    }

    func coordinator(_ trash: (any TrashOperating)? = nil) -> OperationCoordinator {
        OperationCoordinator(policy: policy, trashService: trash ?? self.trash, launchControl: launch)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private struct FakeTrash: TrashOperating {
    let root: URL
    var refuses: String? = nil

    func folder(for original: URL) throws -> URL { root.appendingPathComponent("Trash") }

    func trash(_ url: URL) throws -> URL {
        // Banish passes a pinned inode path; find where that object is linked now.
        let source = FileSafety.linkedPath(of: url) ?? url
        guard source.path.hasPrefix(root.path + "/") else {
            Issue.record("Tried to trash a path outside the fixture: \(source.path)")
            throw BanishError.unsafe("outside fixture")
        }
        if source.lastPathComponent == refuses { throw BanishError.unavailable("Not permitted.") }
        var destination = try folder(for: source).appendingPathComponent(source.lastPathComponent)
        // Same collision behaviour as macOS: never overwrite.
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = try folder(for: source).appendingPathComponent(UUID().uuidString + source.lastPathComponent)
        }
        // Moves the object the URL names: the pinned inode when Banish passes one.
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private final class Once: @unchecked Sendable {
    private var done = false
    func claim() -> Bool {
        guard !done else { return false }
        done = true
        return true
    }
}

private final class FakeLaunch: LaunchControlling, @unchecked Sendable {
    let root: URL
    var unloaded: [String] = []
    var loaded: [String] = []
    init(root: URL) { self.root = root }
    func unload(label: String) { unloaded.append(label) }
    func load(plist: URL) {
        #expect(plist.path.hasPrefix(root.path + "/"))
        loaded.append(plist.lastPathComponent)
    }
}

@Suite("Matching")
struct MatchingTests {
    private func names(_ result: ScanResult) -> Set<String> {
        Set(result.candidates.map { $0.url.lastPathComponent })
    }

    @Test("Prefix-colliding and sibling apps keep their own files")
    func prefixCollisions() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Foo.app", id: "com.foo.app", name: "Foo")
        try f.app("Applications/Foo Beta.app", id: "com.foo.app.beta", name: "Foo Beta")
        try f.app("Applications/Store.app", id: "com.foo.appstore", name: "Store")
        for name in ["com.foo.app.plist", "com.foo.app.beta.plist", "com.foo.appstore.plist",
                     "com.foo.app.beta.helper.plist", "com.foo.app.helper.plist"] {
            try f.write("Library/Preferences/" + name)
        }
        try f.write("Library/Caches/com.foo.appstore/x")

        let (_, result) = try await f.scan("com.foo.app")
        #expect(names(result) == ["Foo.app", "com.foo.app.plist", "com.foo.app.helper.plist"])
    }

    @Test("A shared vendor folder is never matched; an exact app-name folder is manual")
    func vendorFolder() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Editor.app", id: "org.acme.editor", name: "Acme Editor")
        try f.app("Applications/Paint.app", id: "org.acme.paint", name: "Acme Paint")
        try f.write("Library/Application Support/Acme/shared")
        try f.write("Library/Application Support/Acme Editor/mine")
        try f.write("Library/Application Support/Acme Editor Extras/not-mine")

        let (_, result) = try await f.scan("org.acme.editor")
        #expect(names(result) == ["Editor.app", "Acme Editor"])
        #expect(result.candidates.last?.preselected == false)
    }

    @Test("Only certain items are preselected; helpers, updaters and containers are found")
    func preselection() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Ed.app", id: "org.acme.editor", name: "Editor")
        try f.app("Applications/Ed.app/Contents/XPCServices/H.xpc", id: "org.acme.editor.helper", name: "H")
        try f.write("Library/Caches/org.acme.editor/x")
        try f.write("Library/Caches/org.acme.editor.helper/x")
        try f.write("Library/Caches/org.acme.editor.ShipIt/x")
        try f.write("Library/Containers/org.acme.editor/x")
        try f.container("Library/Containers/org.acme.editor", id: "org.acme.editor")
        try f.write("Library/Preferences/org.acme.editor.plist")

        let (_, result) = try await f.scan("org.acme.editor")
        let ticked = Set(result.candidates.filter(\.preselected).map { $0.url.lastPathComponent })
        #expect(ticked == ["Ed.app", "org.acme.editor", "org.acme.editor.helper", "org.acme.editor.ShipIt"])
        let container = result.candidates.first { $0.category == .containers }
        #expect(container?.eligibility == .manual)
    }

    @Test("Group containers come from the signature and shared ones are blocked")
    func groups() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/B.app", id: "org.acme.b", name: "Bravo")
        try f.write("Library/Group Containers/TEAM.mine/x")
        try f.write("Library/Group Containers/TEAM.shared/x")
        try f.write("Library/Group Containers/TEAM.unrelated/x")
        try f.container("Library/Group Containers/TEAM.mine", id: "TEAM.mine")
        try f.container("Library/Group Containers/TEAM.shared", id: "TEAM.shared")

        let (_, result) = try await f.scan("org.acme.a", groups: [
            "A.app": ["TEAM.mine", "TEAM.shared"], "B.app": ["TEAM.shared"]
        ])
        let found = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.url.lastPathComponent, $0.eligibility) })
        // Signed group containers are protected data now: found, but never removable.
        #expect(found["TEAM.mine"] == .blocked)
        #expect(found["TEAM.shared"] == .blocked)
        #expect(found["TEAM.unrelated"] == nil)
    }

    @Test("Containers are offered only when their metadata confirms the owner")
    func containerMetadata() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Verified.app", id: "org.one.verified", name: "Verified")
        try f.app("Applications/Hidden.app", id: "org.two.hidden", name: "Hidden")
        try f.app("Applications/Foreign.app", id: "org.three.foreign", name: "Foreign")
        try f.write("Library/Containers/org.one.verified/x")
        try f.container("Library/Containers/org.one.verified", id: "org.one.verified")
        try f.write("Library/Containers/org.two.hidden/x")
        try f.write("Library/Containers/org.three.foreign/x")
        try f.container("Library/Containers/org.three.foreign", id: "org.someone.else",
                        file: "Container.plist")

        func container(_ id: String) async throws -> Candidate? {
            let (_, result) = try await f.scan(id)
            return result.candidates.first { $0.category == .containers }
        }

        let verified = try #require(try await container("org.one.verified"))
        #expect(verified.eligibility == .manual)
        #expect(verified.reason.contains("metadata"))

        let hidden = try #require(try await container("org.two.hidden"))
        #expect(hidden.eligibility == .blocked)
        #expect(hidden.reason.contains("verify"))

        let foreign = try #require(try await container("org.three.foreign"))
        #expect(foreign.eligibility == .blocked)
        #expect(foreign.reason.contains("org.someone.else"))
    }

    @Test("Group containers need container metadata to match the signature claim")
    func groupMetadata() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/G.app", id: "org.acme.g", name: "G")
        try f.write("Library/Group Containers/TEAM.mine/x")
        try f.container("Library/Group Containers/TEAM.mine", id: "TEAM.mine")
        try f.write("Library/Group Containers/TEAM.unreadable/x")
        try f.write("Library/Group Containers/TEAM.spoofed/x")
        try f.container("Library/Group Containers/TEAM.spoofed", id: "TEAM.other",
                        file: "Container.plist")

        let (_, result) = try await f.scan("org.acme.g", groups: [
            "G.app": ["TEAM.mine", "TEAM.unreadable", "TEAM.spoofed"]
        ])
        let found = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.url.lastPathComponent, $0) })
        // Metadata names the owner, but group containers are protected data now.
        #expect(found["TEAM.mine"]?.eligibility == .blocked)
        #expect(found["TEAM.mine"]?.reason == DataProtection.protectedDataReason)
        #expect(found["TEAM.unreadable"]?.eligibility == .blocked)
        #expect(found["TEAM.unreadable"]?.reason.contains("verify") == true)
        #expect(found["TEAM.spoofed"]?.eligibility == .blocked)
        #expect(found["TEAM.spoofed"]?.reason.contains("TEAM.other") == true)
    }

    @Test("A second copy of an app keeps the shared data; vendor subfolders are scanned")
    func duplicates() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Old/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x")

        let (_, result) = try await f.scan("org.acme.a", at: "Applications/Old/A.app")
        #expect(result.candidates.first?.eligibility == .standard)
        #expect(result.candidates.dropFirst().allSatisfy { $0.eligibility == .blocked })
        #expect(result.candidates.count == 2)
    }

    @Test("Symlinks are skipped, Apple apps are protected, system items are only noted")
    func linksAndProtection() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Pages.app", id: "com.apple.Pages", name: "Pages")
        try f.write("Applications/A.app/Contents/Library/SystemExtensions/n.systemextension/x")
        try f.write("Documents/keep")
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/org.acme.a"), withDestinationURL: f.url("Documents"))

        let (_, result) = try await f.scan("org.acme.a")
        #expect(result.candidates.count == 1)
        #expect(!result.warnings.isEmpty)
        #expect(result.notes.contains { $0.contains("system extension") })
        #expect(try f.inventory().first { $0.bundleID == "com.apple.Pages" }?.protected == true)
    }

    @Test("Leftovers: nothing preselected, installed and same-developer items stay")
    func leftovers() async throws {
        let f = try Fixture(); defer { f.remove() }
        for name in ["org.acme.installed", "org.acme.installed.helper", "org.acme.gone",
                     "net.other.tool", "io.known.elsewhere", "com.apple.thing", "PlainName"] {
            try f.write("Library/Caches/\(name)/x")
        }
        try f.write("Library/Containers/net.other.tool/x")

        let scanner = OrphanScanner(policy: f.policy) { $0 == "io.known.elsewhere" }
        let result = await scanner.scan(
            installedBundleIDs: ["org.acme.installed"], frozenBundleIDs: [:], inventoryComplete: true)
        let found = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.bundleID, $0.eligibility) })
        #expect(found == ["org.acme.gone": .blocked, "net.other.tool": .manual])
        #expect(result.candidates.allSatisfy { !$0.preselected })

        let partial = await scanner.scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: false)
        #expect(partial.candidates.allSatisfy { $0.eligibility == .blocked })
    }
}

@Suite("Remove and put back")
struct RemovalTests {
    private func setUp() async throws -> (Fixture, InstalledApp, ScanResult) {
        let f = try Fixture()
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        try f.write("Library/Preferences/org.acme.a.plist", "prefs")
        try f.plist("Library/LaunchAgents/whatever.plist", [
            "Label": "whatever",
            "ProgramArguments": [f.url("Applications/A.app/Contents/MacOS/a").path]
        ])
        let (app, result) = try await f.scan("org.acme.a")
        return (f, app, result)
    }

    @Test("Everything goes and comes back after a relaunch, permissions intact")
    func roundTrip() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        try FileManager.default.setAttributes([.posixPermissions: 0o640],
            ofItemAtPath: f.url("Library/Preferences/org.acme.a.plist").path)
        let (_, rescanned) = try await f.scan("org.acme.a")
        #expect(rescanned.candidates.count == scan.candidates.count)
        // Something with the same name is already in the Trash.
        try f.write("Trash/org.acme.a/older")

        let entry = try await f.coordinator().execute(
            app: app, candidates: rescanned.candidates,
            selection: Set(rescanned.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(entry.items.first?.category == .application)
        #expect(!f.exists("Applications/A.app"))
        #expect(f.launch.unloaded == ["whatever"])

        // A new coordinator reads the record from disk, like a relaunched app.
        let failures = try await f.coordinator().putBackAll(entryID: entry.id)

        #expect(failures.isEmpty)
        #expect(f.exists("Applications/A.app/Contents/Info.plist"))
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.a/x"), encoding: .utf8) == "cache")
        let mode = try FileManager.default.attributesOfItem(
            atPath: f.url("Library/Preferences/org.acme.a.plist").path)[.posixPermissions] as? Int
        #expect(mode == 0o640)
        #expect(f.launch.loaded == ["whatever.plist"])
        #expect(f.exists("Trash/org.acme.a/older"))
    }

    @Test("If the app cannot be moved, its data stays")
    func appFailureLeavesData() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        var trash = f.trash
        trash.refuses = "A.app"

        let entry = try await f.coordinator(trash).execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.first?.outcome == .failed)
        #expect(entry.items.dropFirst().allSatisfy { $0.outcome == .deferred })
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
    }

    @Test("A running app moves nothing")
    func running() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        await #expect(throws: (any Error).self) {
            _ = try await f.coordinator().execute(
                app: app, candidates: scan.candidates,
                selection: Set(scan.candidates.map(\.id)), isRunning: { true })
        }
        #expect(f.exists("Applications/A.app"))
    }

    @Test("Emptied Trash and occupied destinations are reported, nothing overwritten")
    func putBackProblems() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        try f.write("Library/Preferences/org.acme.a.plist", "newer")
        try FileManager.default.removeItem(at: f.url("Trash/org.acme.a"))

        let failures = try await coordinator.putBackAll(entryID: entry.id)

        #expect(failures.count == 2)
        #expect(failures.contains { $0.contains("no longer in the Trash") })
        #expect(failures.contains { $0.contains("already at the original location") })
        #expect(try String(contentsOf: f.url("Library/Preferences/org.acme.a.plist"), encoding: .utf8) == "newer")
        #expect(f.exists("Applications/A.app"))
    }

    @Test("A crash between move and record is repaired even when Trash renamed the item")
    func recovery() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        try f.write("Trash/org.acme.a/older")
        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let cache = try #require(entry.items.first { $0.category == .cache })
        #expect(cache.trashed?.lastPathComponent != "org.acme.a")

        // Rewind the manifest to what was on disk before the first move.
        let file = f.url("Library/Application Support/Banish/history.json")
        var entries = try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: file))
        for index in entries[0].items.indices {
            entries[0].items[index].outcome = .pending
            entries[0].items[index].trashed = nil
        }
        try JSONEncoder().encode(entries).write(to: file)

        let coordinator = f.coordinator()
        let repaired = try await coordinator.history()
        #expect(repaired[0].items.allSatisfy { $0.outcome == .moved && $0.trashed != nil })
        #expect(repaired[0].items.first { $0.category == .cache }?.trashed?.path == cache.trashed?.path)
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(f.exists("Trash/org.acme.a/older"))
    }

    @Test("History written by 0.1 is still read and can be put back")
    func oldHistory() async throws {
        let f = try Fixture(); defer { f.remove() }
        let item = try f.write("Trash/blob", "old")
        let root = try FileSafety.identity(f.url("Library/Caches"))
        let identity = try FileSafety.identity(item)
        func json(_ value: FileIdentity) throws -> String {
            String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        }
        let history = """
        [{"appName":"Junk Cleanup","date":700000000,"id":"\(UUID())","items":[{"bytes":3,
        "bundleID":"blob","category":"Caches","id":"\(UUID())","identity":\(try json(identity)),
        "message":"Moved to Trash.","original":"\(f.url("Library/Caches/blob").absoluteString)",
        "outcome":"moved","rootIdentity":\(try json(root)),"source":"junk","trashed":"\(item.absoluteString)"}]}]
        """
        try f.write("Library/Application Support/Banish/history.json", history)

        let coordinator = f.coordinator()
        let entry = try #require(try await coordinator.history().first)
        try await coordinator.putBack(entryID: entry.id, itemID: entry.items[0].id)
        #expect(f.exists("Library/Caches/blob"))
    }

    private struct LegacyRecord {
        let source: String
        let category: BanishCore.Category
        let original: String
        let root: String
    }

    /// One item of a history entry written the way 0.1's Storage / Junk Cleanup did.
    private func legacyItem(
        _ record: LegacyRecord, in f: Fixture
    ) throws -> (json: String, itemID: UUID) {
        func encoded(_ value: FileIdentity) throws -> String {
            String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        }

        let original = f.url(record.original)
        let trash = f.url("Trash/" + original.lastPathComponent)
        try Data("legacy".utf8).write(to: trash)
        // The original's parent (a vendor log folder, ByHost, ...) still exists.
        try FileManager.default.createDirectory(
            at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: f.url(record.root), withIntermediateDirectories: true)
        let identity = try FileSafety.identity(trash)
        let rootIdentity = try FileSafety.identity(f.url(record.root))
        let itemID = UUID()
        let json = """
        {"bytes":6,"bundleID":"\(original.lastPathComponent)",
        "category":"\(record.category.rawValue)","id":"\(itemID)","identity":\(try encoded(identity)),
        "message":"Moved to Trash.","original":"\(original.absoluteString)",
        "outcome":"moved","rootIdentity":\(try encoded(rootIdentity)),"source":"\(record.source)",
        "trashed":"\(trash.absoluteString)"}
        """
        return (json, itemID)
    }

    /// Writes a history file with one legacy 0.1 entry per record.
    private func writeLegacyHistory(
        _ records: [LegacyRecord], in f: Fixture
    ) throws -> [(entryID: UUID, itemID: UUID, original: String)] {
        var indexed: [(entryID: UUID, itemID: UUID, original: String)] = []
        var entries: [String] = []

        for record in records {
            let item = try legacyItem(record, in: f)
            let entryID = UUID()
            indexed.append((entryID, item.itemID, record.original))
            entries.append("""
            {"appName":"\(record.source == "junk" ? "Junk Cleanup" : "Storage")","date":700000000,
            "id":"\(entryID)","items":[\(item.json)]}
            """)
        }

        try f.write("Library/Application Support/Banish/history.json",
                    "[" + entries.joined(separator: ",") + "]")
        return indexed
    }

    @Test("Put Back restores legacy 0.1 Storage and Junk records")
    func legacyStorageRecords() async throws {
        let f = try Fixture(); defer { f.remove() }
        let records = [
            LegacyRecord(source: "junk", category: .cache,
                         original: "Library/Caches/org.acme.oldcache", root: "Library/Caches"),
            LegacyRecord(source: "junk", category: .logs,
                         original: "Library/Logs/org.acme.oldlogs", root: "Library/Logs"),
            LegacyRecord(source: "storage", category: .logs,
                         original: "Library/Logs/Acme/org.acme.deeplogs", root: "Library/Logs"),
            LegacyRecord(source: "storage", category: .preferences,
                         original: "Library/Preferences/org.acme.prefs.plist",
                         root: "Library/Preferences"),
            LegacyRecord(source: "storage", category: .preferences,
                         original: "Library/Preferences/ByHost/org.acme.byhost.plist",
                         root: "Library/Preferences/ByHost"),
            LegacyRecord(source: "storage", category: .support,
                         original: "Library/Application Support/Acme Old",
                         root: "Library/Application Support"),
            LegacyRecord(source: "storage", category: .savedState,
                         original: "Library/Saved Application State/org.acme.saved.savedState",
                         root: "Library/Saved Application State"),
            LegacyRecord(source: "storage", category: .web,
                         original: "Library/HTTPStorages/org.acme.http", root: "Library/HTTPStorages"),
            LegacyRecord(source: "storage", category: .web,
                         original: "Library/WebKit/org.acme.webkit", root: "Library/WebKit")
        ]
        let indexed = try writeLegacyHistory(records, in: f)
        let coordinator = f.coordinator()

        #expect(try await coordinator.history().count == records.count)
        for item in indexed {
            try await coordinator.putBack(entryID: item.entryID, itemID: item.itemID)
            #expect(try String(contentsOf: f.url(item.original), encoding: .utf8) == "legacy")
        }
        #expect(try await coordinator.history().allSatisfy {
            $0.items.allSatisfy { $0.outcome == .restored }
        })
    }

    @Test("A legacy entry restores what it can and says clearly what it cannot")
    func legacyMixedEntry() async throws {
        let f = try Fixture(); defer { f.remove() }

        let cache = try legacyItem(LegacyRecord(
            source: "storage", category: .cache,
            original: "Library/Caches/org.acme.mixed.cache", root: "Library/Caches"), in: f)
        let prefs = try legacyItem(LegacyRecord(
            source: "storage", category: .preferences,
            original: "Library/Preferences/org.acme.mixed.plist", root: "Library/Preferences"), in: f)
        let missing = try legacyItem(LegacyRecord(
            source: "storage", category: .web,
            original: "Library/HTTPStorages/org.acme.mixed.missing", root: "Library/HTTPStorages"), in: f)
        let goneFolder = try legacyItem(LegacyRecord(
            source: "storage", category: .logs,
            original: "Library/Logs/Acme Gone/org.acme.mixed.log", root: "Library/Logs"), in: f)
        let web = try legacyItem(LegacyRecord(
            source: "junk", category: .web,
            original: "Library/WebKit/org.acme.mixed.web", root: "Library/WebKit"), in: f)

        // A newer file now sits where the preferences item came from, and one
        // Trash item and the vendor log folder have been removed by hand.
        try f.write("Library/Preferences/org.acme.mixed.plist", "newer")
        try FileManager.default.removeItem(
            at: f.url("Trash/org.acme.mixed.missing"))
        try FileManager.default.removeItem(at: f.url("Library/Logs/Acme Gone"))

        let entryID = UUID()
        let entry = """
        {"appName":"Storage","date":700000000,"id":"\(entryID)","items":[
        \(cache.json),\(prefs.json),\(missing.json),\(goneFolder.json),\(web.json)]}
        """
        try f.write("Library/Application Support/Banish/history.json", "[\(entry)]")

        let coordinator = f.coordinator()
        let failures = try await coordinator.putBackAll(entryID: entryID)

        // What still can be restored is back; nothing was overwritten or recreated.
        #expect(f.exists("Library/Caches/org.acme.mixed.cache"))
        #expect(f.exists("Library/WebKit/org.acme.mixed.web"))
        #expect(try String(contentsOf: f.url("Library/Preferences/org.acme.mixed.plist"),
                          encoding: .utf8) == "newer")
        #expect(!f.exists("Library/HTTPStorages/org.acme.mixed.missing"))
        #expect(!f.exists("Library/Logs/Acme Gone/org.acme.mixed.log"))

        // Every item that could not come back is reported with a clear reason.
        #expect(failures.count == 3)
        #expect(failures.contains { $0.contains("already at the original location") })
        #expect(failures.contains { $0.contains("no longer in the Trash") })
        #expect(failures.contains { $0.contains("original folder no longer exists") })

        let history = try await coordinator.history()
        let items = try #require(history.first?.items)
        #expect(items.first { $0.id == cache.itemID }?.outcome == .restored)
        #expect(items.first { $0.id == web.itemID }?.outcome == .restored)
        #expect(items.first { $0.id == prefs.itemID }?.outcome == .moved)
        #expect(items.first { $0.id == missing.itemID }?.outcome == .unresolved)
        #expect(items.first { $0.id == goneFolder.itemID }?.outcome == .moved)
    }

    @Test("Removing leftovers records them and can be undone")
    func leftoversRoundTrip() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        let scan = await OrphanScanner(policy: f.policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let coordinator = f.coordinator()

        let entry = try await coordinator.executeCleanup(
            title: "Leftovers", candidates: scan.candidates, selection: Set(scan.candidates.map(\.id)))
        #expect(!f.exists("Library/Caches/net.other.tool"))
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Caches/net.other.tool/x"))
    }

    @Test("Leftovers stay when an app claims them after review",
          arguments: ["net.other.tool", "net.other", "net.other.sibling"])
    func staleLeftovers(installedID: String) async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        let scan = await OrphanScanner(policy: f.policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let candidate = try #require(scan.candidates.first)
        try f.app("Applications/New.app", id: installedID, name: "New")
        let coordinator = f.coordinator()

        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeCleanup(
                title: "Leftovers", candidates: scan.candidates, selection: [candidate.id])
        }
        #expect(f.exists("Library/Caches/net.other.tool/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("Leftovers stay when Launch Services finds an app outside Applications")
    func registeredApp() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        let scan = await OrphanScanner(policy: f.policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let candidate = try #require(scan.candidates.first)
        let coordinator = OperationCoordinator(policy: f.policy, trashService: f.trash, launchControl: f.launch) {
            $0 == "net.other.tool"
        }

        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeCleanup(
                title: "Leftovers", candidates: scan.candidates, selection: [candidate.id])
        }
        #expect(f.exists("Library/Caches/net.other.tool/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("A replaced Applications root blocks leftover removal")
    func inaccessibleInventory() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        let scan = await OrphanScanner(policy: f.policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let candidate = try #require(scan.candidates.first)
        try FileManager.default.moveItem(at: f.url("Applications"), to: f.url("Moved"))
        try FileManager.default.createSymbolicLink(at: f.url("Applications"), withDestinationURL: f.url("Moved"))
        let coordinator = f.coordinator()

        #expect(try !AppDiscovery(policy: f.policy).load().warnings.isEmpty)
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeCleanup(
                title: "Leftovers", candidates: scan.candidates, selection: [candidate.id])
        }
        #expect(f.exists("Library/Caches/net.other.tool/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("Items changed since the scan are left alone")
    func changed() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        try FileManager.default.removeItem(at: f.url("Library/Preferences/org.acme.a.plist"))
        try f.write("Library/Preferences/org.acme.a.plist", "replaced")

        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.first { $0.category == .preferences }?.outcome == .failed)
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
    }

    @Test("A pinned object is moved by inode, not by its path")
    func pinnedByInode() throws {
        let f = try Fixture(); defer { f.remove() }
        let url = try f.write("Library/Caches/pinned/real", "real")
        let pinned = try FileSafety.pin(url)
        #expect(pinned.isStill(at: url))
        #expect((try FileSafety.identity(url)) == pinned.identity)

        let aside = f.url("Shadow/real")
        try FileManager.default.createDirectory(
            at: aside.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: aside)
        try f.write("Library/Caches/pinned/real", "decoy")
        #expect(!pinned.isStill(at: url))

        let target = f.url("Library/Caches/target")
        let result = pinned.inodePath.withCString { source in
            target.withUnsafeFileSystemRepresentation { target -> Int32 in
                guard let target else { return -1 }
                return renamex_np(source, target, UInt32(RENAME_EXCL))
            }
        }
        #expect(result == 0)
        #expect(try String(contentsOf: target, encoding: .utf8) == "real")
        #expect(try String(contentsOf: url, encoding: .utf8) == "decoy")
        #expect(!f.exists("Shadow/real"))
    }

    @Test("A swap between check and move cannot trash the wrong object")
    func trashSwapRace() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let original = f.url("Library/Caches/org.acme.a")
        let shadow = f.url("Shadow/org.acme.a")
        try FileManager.default.createDirectory(
            at: shadow.deletingLastPathComponent(), withIntermediateDirectories: true)
        let decoy = Data("decoy".utf8)
        let once = Once()

        let coordinator = f.coordinator()
        await coordinator.setBeforeSystemMove { path in
            guard path == original.path, once.claim() else { return }
            // The scanned item leaves the path; a decoy takes its place.
            try? FileManager.default.moveItem(at: original, to: shadow)
            try? FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
            try? decoy.write(to: original.appendingPathComponent("decoy"))
        }

        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        let trashed = try #require(entry.items.first { $0.category == .cache }?.trashed)
        // The real cache went to the Trash; the decoy is still where it was put.
        #expect(f.exists("Trash/org.acme.a/x"))
        #expect(!f.exists("Trash/org.acme.a/decoy"))
        #expect(f.exists("Library/Caches/org.acme.a/decoy"))
        #expect(!f.exists("Library/Caches/org.acme.a/x"))
        #expect(trashed.lastPathComponent == "org.acme.a")
    }

    @Test("A swap in the Trash between check and Put Back cannot restore the wrong object")
    func putBackSwapRace() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let item = try #require(entry.items.first { $0.category == .cache })
        let trashed = try #require(item.trashed)
        let hidden = trashed.deletingLastPathComponent()
            .appendingPathComponent("hidden-" + trashed.lastPathComponent)
        let decoy = Data("decoy".utf8)
        let once = Once()

        await coordinator.setBeforeSystemMove { path in
            guard path == trashed.path, once.claim() else { return }
            // The real Trash item is moved aside; a decoy takes its recorded path.
            try? FileManager.default.moveItem(at: trashed, to: hidden)
            try? FileManager.default.createDirectory(at: trashed, withIntermediateDirectories: true)
            try? decoy.write(to: trashed.appendingPathComponent("decoy"))
        }

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)

        // The pinned object came back; the decoy stayed in the Trash.
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(!f.exists("Library/Caches/org.acme.a/decoy"))
        #expect(f.exists("Trash/org.acme.a/decoy"))
        #expect(!f.exists("Trash/hidden-org.acme.a"))
    }

    @Test("Put Back refuses a Trash item swapped in before the check")
    func putBackRefusesSwappedItem() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let item = try #require(entry.items.first { $0.category == .cache })
        let trashed = try #require(item.trashed)
        let hidden = trashed.deletingLastPathComponent()
            .appendingPathComponent("hidden-" + trashed.lastPathComponent)

        try FileManager.default.moveItem(at: trashed, to: hidden)
        try f.write("Trash/org.acme.a/decoy", "decoy")

        await #expect(throws: BanishError.self) {
            try await coordinator.putBack(entryID: entry.id, itemID: item.id)
        }
        #expect(!f.exists("Library/Caches/org.acme.a"))
        #expect(f.exists("Trash/hidden-org.acme.a/x"))
        #expect(f.exists("Trash/org.acme.a/decoy"))
    }

    @Test("Put Back in the inode path still never overwrites an occupied destination")
    func putBackPinnedNoOverwrite() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        try f.write("Library/Caches/org.acme.a/newer", "newer")

        await #expect(throws: BanishError.self) {
            try await coordinator.putBack(
                entryID: entry.id,
                itemID: try #require(entry.items.first { $0.category == .cache }?.id))
        }
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.a/newer"), encoding: .utf8) == "newer")
        #expect(f.exists("Trash/org.acme.a/x"))
    }
}

@Suite("App facts and history backup")
struct FactsAndBackupTests {
    private func thin(_ cpuType: UInt32) -> Data {
        var data = Data([0xCF, 0xFA, 0xED, 0xFE]) // MH_MAGIC_64, little-endian
        var le = cpuType.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        return data
    }

    @Test("Mach-O headers are labelled Apple silicon, Intel or Universal")
    func machOArchitectures() {
        #expect(MachO.architectures(of: thin(0x0100000c)) == "Apple silicon")
        #expect(MachO.architectures(of: thin(0x01000007)) == "Intel")
        #expect(MachO.architectures(of: Data("not a binary".utf8)) == nil)
        #expect(MachO.architectures(of: Data()) == nil)

        var fat = Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x02])
        func entry(_ cpu: UInt32) {
            var be = cpu.bigEndian
            withUnsafeBytes(of: &be) { fat.append(contentsOf: $0) }
            fat.append(contentsOf: [UInt8](repeating: 0, count: 16))
        }
        entry(0x01000007)
        entry(0x0100000c)
        #expect(MachO.architectures(of: fat) == "Universal")
    }

    @Test("Discovery reads architecture, minimum macOS and signature facts")
    func discoveryFacts() throws {
        let f = try Fixture(); defer { f.remove() }
        try f.plist("Applications/Facts.app/Contents/Info.plist", [
            "CFBundleIdentifier": "org.acme.facts", "CFBundleName": "Facts",
            "CFBundleExecutable": "facts", "LSMinimumSystemVersion": "13.5"
        ])
        try f.write("Applications/Facts.app/Contents/MacOS/facts", "") // replaced below
        try thin(0x0100000c).write(to: f.url("Applications/Facts.app/Contents/MacOS/facts"))

        let app = try #require(try f.inventory().first { $0.bundleID == "org.acme.facts" })
        #expect(app.architectures == "Apple silicon")
        #expect(app.minimumOS == "13.5")
        #expect(app.sandboxed == false)
    }

    @Test("History keeps a backup and recovers from a damaged file")
    func historyBackupRecovery() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        let (app, scan) = try await f.scan("org.acme.a")

        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        let primary = f.url("Library/Application Support/Banish/history.json")
        let backup = f.url("Library/Application Support/Banish/history.backup.json")
        #expect(FileManager.default.fileExists(atPath: primary.path))
        #expect(FileManager.default.fileExists(atPath: backup.path))
        let mode = try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        // Damage the primary file as a bad write or disk problem would.
        try Data("{not json".utf8).write(to: primary)

        let coordinator = f.coordinator()
        let recovered = try await coordinator.history()
        #expect(recovered.count == 1)
        #expect(recovered[0].id == entry.id)
        // The primary file was rewritten as valid JSON.
        let rewritten = try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: primary))
        #expect(rewritten.count == 1)
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Applications/A.app"))
    }

    @Test("A damaged history with no backup fails loudly instead of starting empty")
    func damagedWithoutBackup() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Library/Application Support/Banish/history.json", "{not json")

        await #expect(throws: (any Error).self) {
            _ = try await f.coordinator().history()
        }
    }
}

@Suite("Cache cleanup of kept apps")
struct CacheCleanupTests {
    private func setUp() async throws -> (Fixture, InstalledApp, [InstalledApp]) {
        let f = try Fixture()
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Beta.app", id: "org.acme.b", name: "Beta")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        try f.write("Library/Logs/org.acme.a/x", "log")
        try f.write("Library/Caches/org.acme.a.ShipIt/x", "update")
        // None of these exact-ID-only rules may offer:
        try f.write("Library/Caches/org.acme.a.helper/x", "helper without a helper bundle")
        try f.write("Library/Caches/Alpha/x", "name match")
        try f.write("Library/Caches/org.acme.a.beta/x", "not a helper of this app")
        try f.write("Library/Caches/org.acme.b/x", "other app")
        try f.write("Library/Preferences/org.acme.a.plist", "prefs")
        try f.write("Library/Application Support/org.acme.a/x", "data")
        let all = try f.inventory()
        let app = try #require(all.first { $0.url.path == f.url("Applications/Alpha.app").path })
        return (f, app, all)
    }

    @Test("Only exact-ID caches and logs are offered, nothing preselected")
    func exactOnly() async throws {
        let (f, app, all) = try await setUp(); defer { f.remove() }
        let result = try await CacheCleanupScanner(policy: f.policy).scan(app, inventory: all)
        let picked = Set(result.candidates.map { "\($0.category.rawValue)/\($0.url.lastPathComponent)" })
        #expect(picked == ["Caches/org.acme.a", "Logs/org.acme.a", "Caches/org.acme.a.ShipIt"])
        #expect(result.candidates.allSatisfy {
            $0.eligibility == .manual && !$0.preselected && $0.source == .cacheCleanup &&
            $0.confidence == .high && $0.bytes != nil && $0.bundleID == "org.acme.a"
        })
        #expect(result.warnings.isEmpty)
    }

    @Test("Clearing caches and logs keeps the app, records history and can be put back")
    func roundTrip() async throws {
        let (f, app, all) = try await setUp(); defer { f.remove() }
        let scan = try await CacheCleanupScanner(policy: f.policy).scan(app, inventory: all)
        let coordinator = f.coordinator()
        let entry = try await coordinator.executeCacheCleanup(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(entry.appName.contains("Caches and logs"))
        #expect(f.exists("Applications/Alpha.app"))
        #expect(!f.exists("Library/Caches/org.acme.a"))
        #expect(!f.exists("Library/Logs/org.acme.a"))
        #expect(!f.exists("Library/Caches/org.acme.a.ShipIt"))
        // Nothing else was touched.
        #expect(f.exists("Library/Caches/org.acme.a.helper/x"))
        #expect(f.exists("Library/Caches/Alpha/x"))
        #expect(f.exists("Library/Caches/org.acme.b/x"))
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(f.exists("Library/Application Support/org.acme.a/x"))

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(f.exists("Library/Logs/org.acme.a/x"))
        #expect(f.exists("Applications/Alpha.app"))
    }

    @Test("A running app blocks cache cleanup")
    func runningBlocks() async throws {
        let (f, app, all) = try await setUp(); defer { f.remove() }
        let scan = try await CacheCleanupScanner(policy: f.policy).scan(app, inventory: all)
        let coordinator = f.coordinator()
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeCacheCleanup(
                app: app, candidates: scan.candidates,
                selection: Set(scan.candidates.map(\.id)), isRunning: { true })
        }
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("Selections outside this app's exact caches and logs are rejected")
    func invalidSelection() async throws {
        let (f, app, all) = try await setUp(); defer { f.remove() }
        let scan = try await CacheCleanupScanner(policy: f.policy).scan(app, inventory: all)
        let cache = try #require(scan.candidates.first)
        let foreign = Candidate(
            url: f.url("Library/Preferences/org.acme.a.plist"), category: .preferences,
            confidence: .high, eligibility: .manual, reason: "test", bytes: 4,
            identity: try FileSafety.identity(f.url("Library/Preferences/org.acme.a.plist")),
            rootIdentity: try FileSafety.identity(f.url("Library/Preferences")),
            bundleID: app.bundleID, appURL: app.url, source: .cacheCleanup)
        let wrongSource = Candidate(
            url: cache.url, category: cache.category, confidence: cache.confidence,
            eligibility: cache.eligibility, reason: cache.reason, bytes: cache.bytes,
            identity: cache.identity, rootIdentity: cache.rootIdentity,
            bundleID: cache.bundleID, appURL: cache.appURL, source: .orphan)
        let coordinator = f.coordinator()

        for candidate in [foreign, wrongSource] {
            await #expect(throws: BanishError.self) {
                _ = try await coordinator.executeCacheCleanup(
                    app: app, candidates: [candidate], selection: [candidate.id],
                    isRunning: { false })
            }
        }
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("A second copy of the app keeps the shared caches and logs")
    func duplicateCopyBlocks() async throws {
        let (f, _, _) = try await setUp(); defer { f.remove() }
        try f.app("Applications/Old/Alpha.app", id: "org.acme.a", name: "Alpha")
        let all = try f.inventory()
        let app = try #require(all.first { $0.url.path == f.url("Applications/Alpha.app").path })
        let result = try await CacheCleanupScanner(policy: f.policy).scan(app, inventory: all)
        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { $0.eligibility == .blocked })
    }

    @Test("An app that changed since the inventory is refused")
    func changedAppRefused() async throws {
        let (f, app, all) = try await setUp(); defer { f.remove() }
        try f.write("Applications/Alpha.app/Contents/Info.plist", "not a plist")
        await #expect(throws: (any Error).self) {
            _ = try await CacheCleanupScanner(policy: f.policy).scan(app, inventory: all)
        }
    }
}

@Suite("Overlapping apps")
struct OverlapTests {
    @Test("Two copies of one app removed one after another leave no shared file behind")
    func sequentialDuplicates() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.alpha", name: "Alpha")
        try f.app("Applications/Old/Alpha Copy.app", id: "org.acme.alpha", name: "Alpha")
        try f.write("Library/Caches/org.acme.alpha/x", "cache")
        try f.write("Library/Application Support/Alpha/data", "data")

        let coordinator = f.coordinator()

        // First copy: only the app is certain, shared data stays because a copy remains.
        let (first, firstScan) = try await f.scan("org.acme.alpha", at: "Applications/Alpha.app")
        let firstPreselected = Set(firstScan.candidates.filter(\.preselected).map(\.id))
        #expect(firstPreselected == [first.url.path])
        let firstEntry = try await coordinator.execute(
            app: first, candidates: firstScan.candidates, selection: firstPreselected, isRunning: { false })
        #expect(firstEntry.items.allSatisfy { $0.outcome == .moved })
        #expect(f.exists("Library/Caches/org.acme.alpha/x"))
        #expect(f.exists("Library/Application Support/Alpha/data"))

        // Second copy alone: its cache is now certain and offered once.
        let (second, secondScan) = try await f.scan("org.acme.alpha")
        #expect(second.url.path == f.url("Applications/Old/Alpha Copy.app").path)
        let cache = try #require(secondScan.candidates.first { $0.category == .cache })
        #expect(cache.preselected)
        let secondEntry = try await coordinator.execute(
            app: second, candidates: secondScan.candidates,
            selection: Set(secondScan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(secondEntry.items.allSatisfy { $0.outcome == .moved })
        #expect(!f.exists("Applications/Old/Alpha Copy.app"))
        #expect(!f.exists("Library/Caches/org.acme.alpha"))
        // The name-matched support folder was never preselected, so it stays.
        #expect(f.exists("Library/Application Support/Alpha/data"))

        // No path was recorded twice across the two entries.
        let moved = (firstEntry.items + secondEntry.items).filter { $0.outcome == .moved }
        #expect(Set(moved.map(\.original.path)).count == moved.count)

        for entry in [secondEntry, firstEntry] {
            #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        }
        #expect(f.exists("Applications/Alpha.app/Contents/Info.plist"))
        #expect(f.exists("Applications/Old/Alpha Copy.app/Contents/Info.plist"))
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.alpha/x"), encoding: .utf8) == "cache")
        #expect(try String(contentsOf: f.url("Library/Application Support/Alpha/data"), encoding: .utf8) == "data")
    }

    @Test("Duplicate copies in a batch leave shared data to Leftovers and all of it comes back")
    func batchThenLeftovers() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.alpha", name: "Alpha")
        try f.app("Applications/Old/Alpha Copy.app", id: "org.acme.alpha", name: "Alpha Copy")
        try f.write("Library/Caches/org.acme.alpha/x", "cache")
        try f.write("Library/Logs/org.acme.alpha/y", "log")

        let apps = try f.inventory()
        let scanner = FootprintScanner(policy: f.policy)
        var scans: [String: ScanResult] = [:]
        for app in apps { scans[app.url.path] = try await scanner.scan(app, inventory: apps) }
        let plan = BatchPlanner.make(apps: apps, scans: scans)
        #expect(plan.count == 2)
        #expect(plan.allSatisfy { $0.plan.count == 1 && $0.plan.first?.category == .application })
        #expect(Set(plan.flatMap { $0.plan.map(\.id) }).count == 2)

        let coordinator = f.coordinator()
        var entries: [HistoryEntry] = []
        for item in plan {
            entries.append(try await coordinator.execute(
                app: item.app, candidates: item.plan,
                selection: Set(item.plan.map(\.id)), isRunning: { false }))
        }
        #expect(f.exists("Library/Caches/org.acme.alpha/x"))
        #expect(f.exists("Library/Logs/org.acme.alpha/y"))

        // Leftovers offers the shared data once, attributed to a removed app.
        var frozen: [String: String] = [:]
        for entry in entries {
            for item in entry.items where item.category == .application && item.outcome == .moved {
                frozen[item.bundleID] = frozen[item.bundleID] ?? entry.appName
            }
        }
        let leftovers = await OrphanScanner(policy: f.policy).scan(
            installedBundleIDs: [], frozenBundleIDs: frozen, inventoryComplete: true)
        #expect(Set(leftovers.candidates.map(\.url.path)) == [
            f.url("Library/Caches/org.acme.alpha").path,
            f.url("Library/Logs/org.acme.alpha").path
        ])
        #expect(leftovers.candidates.allSatisfy { $0.eligibility == .manual && !$0.preselected })

        let cleanup = try await coordinator.executeCleanup(
            title: "Leftovers", candidates: leftovers.candidates,
            selection: Set(leftovers.candidates.map(\.id)))
        #expect(!f.exists("Library/Caches/org.acme.alpha"))
        #expect(!f.exists("Library/Logs/org.acme.alpha"))

        // Every moved path is recorded by exactly one entry, batch or cleanup.
        let moved = (entries + [cleanup]).flatMap { entry in
            entry.items.filter { $0.outcome == .moved }.map(\.original.path)
        }
        #expect(Set(moved).count == moved.count)

        for entry in [cleanup] + entries {
            #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        }
        #expect(f.exists("Applications/Alpha.app/Contents/Info.plist"))
        #expect(f.exists("Applications/Old/Alpha Copy.app/Contents/Info.plist"))
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.alpha/x"), encoding: .utf8) == "cache")
        #expect(try String(contentsOf: f.url("Library/Logs/org.acme.alpha/y"), encoding: .utf8) == "log")
    }

    @Test("A helper ID that matches another installed app never claims its files")
    func helperIDSharedWithInstalledApp() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "A")
        try f.app("Applications/A.app/Contents/XPCServices/H.xpc", id: "org.acme.a.helper", name: "H")
        try f.app("Applications/Helper.app", id: "org.acme.a.helper", name: "Helper")
        try f.write("Library/Caches/org.acme.a/core", "a")
        try f.write("Library/Caches/org.acme.a.helper/shared", "h")

        let apps = try f.inventory()
        let a = try #require(apps.first {
            $0.bundleID == "org.acme.a" && $0.url.path == f.url("Applications/A.app").path
        })
        #expect(a.helperIDs.contains("org.acme.a.helper"))
        let helper = try #require(apps.first {
            $0.url.path == f.url("Applications/Helper.app").path
        })
        #expect(helper.bundleID == "org.acme.a.helper")

        let scanner = FootprintScanner(policy: f.policy)
        let aScan = try await scanner.scan(a, inventory: apps)
        let helperScan = try await scanner.scan(helper, inventory: apps)
        let aPaths = Set(aScan.candidates.map(\.url.path))
        let helperPaths = Set(helperScan.candidates.map(\.url.path))

        #expect(aPaths.contains(f.url("Library/Caches/org.acme.a").path))
        #expect(!aPaths.contains(f.url("Library/Caches/org.acme.a.helper").path))
        #expect(helperPaths.contains(f.url("Library/Caches/org.acme.a.helper").path))
        #expect(!helperPaths.contains(f.url("Library/Caches/org.acme.a").path))
        #expect(aPaths.isDisjoint(with: helperPaths))

        let plan = BatchPlanner.make(apps: [a, helper], scans: [
            a.url.path: aScan, helper.url.path: helperScan
        ])
        let planned = plan.flatMap { $0.plan.map(\.url.path) }
        #expect(Set(planned).count == planned.count)
        #expect(Set(planned) == [
            f.url("Applications/A.app").path,
            f.url("Applications/Helper.app").path,
            f.url("Library/Caches/org.acme.a").path,
            f.url("Library/Caches/org.acme.a.helper").path
        ])
    }
}
