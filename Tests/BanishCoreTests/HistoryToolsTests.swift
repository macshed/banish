import Testing
import Foundation
import Darwin
@testable import BanishCore

/// Minimal fake Mac for history-tool tests.
private struct HistoryFixture {
    let home: URL
    let policy: PathPolicy
    let launch = HistoryFakeLaunch()

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-history-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/Logs", "Library/LaunchAgents",
                       "Trash", "Elsewhere"] {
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
        _ = try write(path + "/Contents/Info.plist", "")
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name],
            format: .xml, options: 0
        ).write(to: url(path + "/Contents/Info.plist"))
    }

    var trash: HistoryFakeTrash { HistoryFakeTrash(root: home) }

    func coordinator() -> OperationCoordinator {
        OperationCoordinator(policy: policy, trashService: trash, launchControl: launch)
    }

    func scan(_ id: String) async throws -> (InstalledApp, ScanResult) {
        let all = try AppDiscovery(policy: policy).load().apps
        let app = try #require(all.first { $0.bundleID == id })
        let scan = try await FootprintScanner(policy: policy).scan(app, inventory: all)
        return (app, scan)
    }

    /// An app with preferences, a cache and a launcher, removed and recorded.
    func removedApp() async throws -> (entry: HistoryEntry, coordinator: OperationCoordinator) {
        try app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try write("Library/Caches/org.acme.a/x", "cache")
        try write("Library/Preferences/org.acme.a.plist", "prefs")
        try PropertyListSerialization.data(
            fromPropertyList: [
                "Label": "org.acme.a",
                "ProgramArguments": [url("Applications/A.app/Contents/MacOS/a").path]
            ], format: .xml, options: 0
        ).write(to: try write("Library/LaunchAgents/org.acme.a.plist"))
        let (app, scan) = try await scan("org.acme.a")
        let coordinator = self.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        return (entry, coordinator)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private struct HistoryFakeTrash: TrashOperating {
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
            destination = try folder(for: source)
                .appendingPathComponent(UUID().uuidString + source.lastPathComponent)
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private final class HistoryFakeLaunch: LaunchControlling, @unchecked Sendable {
    var loaded: [String] = []
    func unload(label: String) {}
    func load(plist: URL) { loaded.append(plist.lastPathComponent) }
}

private func sampleEntry(
    appName: String,
    date: Date,
    items: [(path: String, category: BanishCore.Category, bytes: Int64?, outcome: ItemOutcome, message: String, trashed: String?)] = []
) throws -> HistoryEntry {
    let root = URL(fileURLWithPath: "/tmp")
    let candidates: [Candidate] = try items.map { item in
        let url = URL(fileURLWithPath: item.path)
        return Candidate(
            url: url, category: item.category, confidence: .high, eligibility: .manual,
            reason: "test", bytes: item.bytes,
            identity: try FileSafety.identity(URL(fileURLWithPath: "/usr/bin/true")),
            rootIdentity: try FileSafety.identity(URL(fileURLWithPath: "/usr/bin")),
            bundleID: "org.acme.a", appURL: url)
    }
    var historyItems = candidates.map { HistoryItem(candidate: $0) }
    for index in historyItems.indices {
        historyItems[index].outcome = items[index].outcome
        historyItems[index].message = items[index].message
        historyItems[index].trashed = items[index].trashed.map { URL(fileURLWithPath: $0) }
    }
    _ = root
    return HistoryEntry(id: UUID(), appName: appName, date: date, items: historyItems)
}

@Suite("History export")
struct HistoryExportTests {
    @Test("CSV escapes commas, quotes and newlines and includes every column")
    func csvEscaping() throws {
        let entry = try sampleEntry(
            appName: "Acme, \"Pro\"\nSuite",
            date: Date(timeIntervalSince1970: 1_700_000_000),
            items: [
                ("/Users/me/Library/Caches/org.acme.a", .cache, 1234, .moved,
                 "Moved \"safely\"", "/Users/me/.Trash/org.acme.a"),
                ("/Users/me/Library/Logs/org.acme.a", .logs, nil, .failed,
                 "Line one\nLine two", nil)
            ])

        let csv = HistoryExport.csv([entry])
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false)

        #expect(csv.hasPrefix("date,app,item path,category,bytes,outcome,message,trashed path\n"))
        #expect(csv.hasSuffix("\n"))
        #expect(csv.contains("\"Acme, \"\"Pro\"\"\nSuite\""))
        #expect(csv.contains("\"Moved \"\"safely\"\"\""))
        #expect(csv.contains("\"Line one\nLine two\""))
        #expect(csv.contains(",Caches,1234,moved,"))
        #expect(csv.contains(",Logs,,failed,"))
        #expect(csv.contains(",/Users/me/.Trash/org.acme.a"))
        #expect(lines.contains { $0.hasPrefix("2023-11-14T22:13:20Z,") || $0.hasPrefix("2023-11-14T22:13:20") })
    }

    @Test("CSV leaves plain fields unquoted and escapes each field independently")
    func csvPlain() throws {
        let entry = try sampleEntry(
            appName: "Alpha",
            date: Date(timeIntervalSince1970: 0),
            items: [("/tmp/a,b\"c", .application, 10, .restored, "Restored to /tmp/x", "/tmp/Trash/a")])
        let csv = HistoryExport.csv([entry])
        #expect(csv.contains("\"/tmp/a,b\"\"c\""))
        #expect(csv.contains(",Alpha,"))
        #expect(csv.contains(",Application,10,restored,Restored to /tmp/x,/tmp/Trash/a\n"))
    }

    @Test("JSON is valid, readable and round-trips quotes, newlines and slashes")
    func jsonRoundTrip() throws {
        let entries = [
            try sampleEntry(
                appName: "Acme \"Quoted\"\nLine",
                date: Date(timeIntervalSince1970: 1_700_000_000),
                items: [("/Users/me/Library/Caches/org.acme.a", .cache, 99, .moved,
                         "Moved, \"yes\"", "/Users/me/.Trash/org.acme.a")]),
            try sampleEntry(appName: "Empty", date: Date(timeIntervalSince1970: 1_600_000_000))
        ]

        let json = try HistoryExport.json(entries)

        #expect(json.hasPrefix("[\n"))
        // Slashes stay readable in the export, not escaped as \/.
        #expect(json.contains("/Users/me/Library/Caches/org.acme.a"))
        #expect(!json.contains("\\/"))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([HistoryEntry].self, from: Data(json.utf8))
        #expect(decoded.count == 2)
        #expect(decoded[0].appName == "Acme \"Quoted\"\nLine")
        #expect(decoded[0].items[0].message == "Moved, \"yes\"")
        #expect(decoded[0].items[0].trashed?.path == "/Users/me/.Trash/org.acme.a")
        #expect(decoded[1].items.isEmpty)
    }
}

@Suite("History filter")
struct HistoryFilterTests {
    private func entries() throws -> [HistoryEntry] {
        let now = Date(timeIntervalSince1970: 1_760_000_000) // 2025-10-09
        return [
            try sampleEntry(appName: "Alpha", date: now.addingTimeInterval(-86_400),
                            items: [("/Users/me/Library/Caches/org.acme.alpha/x", .cache, 10, .moved, "Moved", "/T/x")]),
            try sampleEntry(appName: "Beta", date: now.addingTimeInterval(-20 * 86_400),
                            items: [("/Users/me/Library/Preferences/org.acme.beta.plist", .preferences, 20, .moved, "Moved", "/T/y")]),
            try sampleEntry(appName: "Gamma", date: now.addingTimeInterval(-200 * 86_400),
                            items: [("/Users/me/Library/Logs/org.acme.gamma/log", .logs, 30, .failed, "Failed", nil)])
        ]
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private var now: Date { Date(timeIntervalSince1970: 1_760_000_000) }

    @Test("Search matches app names and item paths, case-insensitively")
    func search() throws {
        let all = try entries()
        let time = now
        let cal = calendar

        let byApp = HistoryFilter(search: "  alp ").apply(to: all, now: time, calendar: cal)
        #expect(byApp.map(\.appName) == ["Alpha"])

        let byPath = HistoryFilter(search: "GAMMA/LOG").apply(to: all, now: time, calendar: cal)
        #expect(byPath.map(\.appName) == ["Gamma"])

        #expect(HistoryFilter(search: "").apply(to: all, now: time, calendar: cal).count == 3)
        #expect(HistoryFilter(search: "nothing").apply(to: all, now: time, calendar: cal).isEmpty)
    }

    @Test("Filter by app name")
    func appFilter() throws {
        let all = try entries()
        let time = now
        let cal = calendar
        #expect(HistoryFilter.appNames(in: all) == ["Alpha", "Beta", "Gamma"])
        let only = HistoryFilter(appName: "Beta").apply(to: all, now: time, calendar: cal)
        #expect(only.map(\.appName) == ["Beta"])
        #expect(HistoryFilter(appName: "Missing").apply(to: all, now: time, calendar: cal).isEmpty)
    }

    @Test("Filter by date range")
    func dateRanges() throws {
        let all = try entries()
        let time = now
        let cal = calendar

        #expect(HistoryFilter(range: .all).apply(to: all, now: time, calendar: cal).count == 3)
        #expect(HistoryFilter(range: .last7Days).apply(to: all, now: time, calendar: cal).map(\.appName) == ["Alpha"])
        #expect(HistoryFilter(range: .last30Days).apply(to: all, now: time, calendar: cal).map(\.appName) == ["Alpha", "Beta"])
        // Gamma is in 2025 too (200 days before October 2025); a 2024 entry is excluded from "This year".
        let old = try sampleEntry(appName: "Old", date: Date(timeIntervalSince1970: 1_700_000_000))
        let thisYear = HistoryFilter(range: .thisYear).apply(to: all + [old], now: time, calendar: cal)
        #expect(thisYear.map(\.appName) == ["Alpha", "Beta", "Gamma"])
    }

    @Test("Filters combine")
    func combined() throws {
        let all = try entries()
        let time = now
        let cal = calendar
        let result = HistoryFilter(search: "org.acme", appName: "Alpha", range: .last30Days)
            .apply(to: all, now: time, calendar: cal)
        #expect(result.map(\.appName) == ["Alpha"])
        #expect(HistoryFilter(search: "org.acme", appName: "Beta", range: .last7Days)
            .apply(to: all, now: time, calendar: cal).isEmpty)
    }
}

@Suite("History tools on disk")
struct HistoryToolsDiskTests {
    private var historyFile: (HistoryFixture) -> URL {
        { $0.url("Library/Application Support/Banish/history.json") }
    }

    @Test("Clearing history forgets records, keeps Trash files and keeps a backup")
    func clearHistoryKeepsTrash() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let trashed = try #require(entry.items.first?.trashed)
        #expect(FileManager.default.fileExists(atPath: trashed.path))

        try await coordinator.clearHistory(keepingTrash: true)

        #expect(try await coordinator.history().isEmpty)
        let raw = try Data(contentsOf: historyFile(f))
        #expect(try JSONDecoder().decode([HistoryEntry].self, from: raw).isEmpty)
        // Every trashed file is still where it was.
        for item in entry.items {
            let path = try #require(item.trashed)
            #expect(FileManager.default.fileExists(atPath: path.path))
        }
        // A fresh coordinator reads the cleared history and the backup still has the entry.
        #expect(try await f.coordinator().history().isEmpty)
        let backup = try Data(contentsOf: f.url("Library/Application Support/Banish/history.backup.json"))
        #expect(try JSONDecoder().decode([HistoryEntry].self, from: backup).count == 1)

        await #expect(throws: BanishError.self) {
            try await coordinator.clearHistory(keepingTrash: false)
        }
    }

    @Test("Restore To an alternative folder moves the item there and records the path")
    func restoreToAlternative() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let cache = try #require(entry.items.first { $0.category == .cache })
        let destination = f.url("Elsewhere")

        try await coordinator.restoreToAlternative(entryID: entry.id, itemID: cache.id, to: destination)

        #expect(!f.exists("Library/Caches/org.acme.a"))
        #expect(!f.exists("Trash/org.acme.a"))
        #expect(try String(contentsOf: destination.appendingPathComponent("org.acme.a/x"), encoding: .utf8) == "cache")

        let saved = try #require(try await f.coordinator().history().first?.items.first { $0.id == cache.id })
        #expect(saved.outcome == .restored)
        #expect(saved.message == "Restored to \(destination.appendingPathComponent("org.acme.a").path)")
        // Other items of the entry are untouched and still restorable.
        let prefs = try #require(entry.items.first { $0.category == .preferences })
        #expect(f.exists("Trash/org.acme.a.plist"))
        try await coordinator.putBack(entryID: entry.id, itemID: prefs.id)
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        // Restoring the same item again is refused: it is no longer in the Trash.
        await #expect(throws: BanishError.self) {
            try await coordinator.restoreToAlternative(entryID: entry.id, itemID: cache.id, to: destination)
        }
    }

    @Test("Restore To never overwrites an existing item")
    func restoreToNeverOverwrites() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let cache = try #require(entry.items.first { $0.category == .cache })
        try f.write("Elsewhere/org.acme.a", "existing")

        await #expect(throws: BanishError.self) {
            try await coordinator.restoreToAlternative(entryID: entry.id, itemID: cache.id, to: f.url("Elsewhere"))
        }

        #expect(try String(contentsOf: f.url("Elsewhere/org.acme.a"), encoding: .utf8) == "existing")
        #expect(f.exists("Trash/org.acme.a/x"))
        let saved = try #require(try await coordinator.history().first?.items.first { $0.id == cache.id })
        #expect(saved.outcome == .moved)
    }

    @Test("Restore To refuses a missing, non-folder, inside-Trash or inside-item destination")
    func restoreToRefusesUnsafeDestinations() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let appItem = try #require(entry.items.first { $0.category == .application })
        let cache = try #require(entry.items.first { $0.category == .cache })

        let missing = f.url("Elsewhere/Does Not Exist")
        let file = try f.write("Elsewhere/not-a-folder")
        let insideTrash = f.url("Trash/sub")
        try FileManager.default.createDirectory(at: insideTrash, withIntermediateDirectories: true)
        let insideItem = f.url("Trash/A.app/Contents")

        for destination in [missing, file, f.url("Trash"), insideTrash, insideItem] {
            await #expect(throws: BanishError.self) {
                try await coordinator.restoreToAlternative(entryID: entry.id, itemID: appItem.id, to: destination)
            }
        }

        // Nothing moved, nothing marked restored.
        #expect(f.exists("Trash/A.app/Contents/Info.plist"))
        #expect(f.exists("Trash/org.acme.a.plist"))
        let saved = try #require(try await coordinator.history().first?.items.first { $0.id == appItem.id })
        #expect(saved.outcome == .moved)
        _ = cache
    }

    @Test("Restore To refuses an item the user protected")
    func restoreToRefusesProtected() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, _) = try await f.removedApp()
        let cache = try #require(entry.items.first { $0.category == .cache })
        let protectedPolicy = PathPolicy(
            home: f.home,
            applicationRoots: [f.url("Applications")],
            protectedPaths: [cache.original.path])
        let coordinator = OperationCoordinator(
            policy: protectedPolicy, trashService: f.trash, launchControl: f.launch)

        await #expect(throws: BanishError.self) {
            try await coordinator.restoreToAlternative(entryID: entry.id, itemID: cache.id, to: f.url("Elsewhere"))
        }
        #expect(!f.exists("Elsewhere/org.acme.a"))
        #expect(f.exists("Trash/org.acme.a/x"))
    }

    @Test("Restore To uses the pinned inode: a swapped Trash path restores the real item")
    func restoreToPinnedSwap() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let cache = try #require(entry.items.first { $0.category == .cache })
        let trashed = try #require(cache.trashed)
        let hidden = trashed.deletingLastPathComponent()
            .appendingPathComponent("hidden-" + trashed.lastPathComponent)
        try FileManager.default.moveItem(at: trashed, to: hidden)
        try f.write("Trash/org.acme.a/decoy", "decoy")

        await #expect(throws: BanishError.self) {
            try await coordinator.restoreToAlternative(entryID: entry.id, itemID: cache.id, to: f.url("Elsewhere"))
        }
        #expect(!f.exists("Elsewhere/org.acme.a"))
        #expect(f.exists("Trash/hidden-org.acme.a/x"))

        // The decoy never reaches the destination either.
        #expect(f.exists("Trash/org.acme.a/decoy"))
    }

    @Test("Restoring only the application leaves its data in the Trash")
    func subsetAppOnly() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let appIDs = Set(entry.items.filter { $0.category == .application }.map(\.id))

        let failures = try await coordinator.restore(entryID: entry.id, subsetOfItemIDs: appIDs)

        #expect(failures.isEmpty)
        #expect(f.exists("Applications/A.app/Contents/Info.plist"))
        #expect(!f.exists("Library/Caches/org.acme.a/x"))
        #expect(!f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(f.exists("Trash/org.acme.a/x"))
        // The launcher was not in the subset either, so it was not loaded.
        #expect(f.launch.loaded.isEmpty)

        let saved = try #require(try await f.coordinator().history().first)
        #expect(saved.items.first { $0.category == .application }?.outcome == .restored)
        #expect(saved.items.first { $0.category == .cache }?.outcome == .moved)
        #expect(saved.items.first { $0.category == .preferences }?.outcome == .moved)
        #expect(saved.movedCount == entry.items.count - 1)
    }

    @Test("Restoring preferences only leaves the application and data in the Trash")
    func subsetPreferencesOnly() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let prefsIDs = Set(entry.items.filter { $0.category == .preferences }.map(\.id))
        #expect(prefsIDs.count == 1)

        let failures = try await coordinator.restore(entryID: entry.id, subsetOfItemIDs: prefsIDs)

        #expect(failures.isEmpty)
        #expect(try String(contentsOf: f.url("Library/Preferences/org.acme.a.plist"), encoding: .utf8) == "prefs")
        #expect(!f.exists("Applications/A.app"))
        #expect(!f.exists("Library/Caches/org.acme.a/x"))
        #expect(f.exists("Trash/A.app/Contents/Info.plist"))
        #expect(f.exists("Trash/org.acme.a/x"))
    }

    @Test("Restoring data without the application leaves the app in the Trash")
    func subsetDataOnly() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let dataIDs = Set(entry.items.filter { $0.category != .application }.map(\.id))

        let failures = try await coordinator.restore(entryID: entry.id, subsetOfItemIDs: dataIDs)

        #expect(failures.isEmpty)
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(f.exists("Library/LaunchAgents/org.acme.a.plist"))
        #expect(!f.exists("Applications/A.app"))
        #expect(f.exists("Trash/A.app/Contents/Info.plist"))
        let saved = try #require(try await f.coordinator().history().first)
        #expect(saved.items.first { $0.category == .application }?.outcome == .moved)
        #expect(saved.movedCount == 1)
        #expect(f.launch.loaded.contains("org.acme.a.plist"))
    }

    @Test("Subset restore reports failures and ignores items not in the subset")
    func subsetFailures() async throws {
        let f = try HistoryFixture(); defer { f.remove() }
        let (entry, coordinator) = try await f.removedApp()
        let appItem = try #require(entry.items.first { $0.category == .application })
        let cache = try #require(entry.items.first { $0.category == .cache })
        try f.write("Applications/A.app", "newer")

        let failures = try await coordinator.restore(entryID: entry.id, subsetOfItemIDs: [appItem.id, cache.id])

        #expect(failures.count == 1)
        #expect(failures[0].contains("A.app"))
        #expect(try String(contentsOf: f.url("Applications/A.app"), encoding: .utf8) == "newer")
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        // Unselected items were not touched.
        #expect(f.exists("Trash/org.acme.a.plist"))
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.restore(entryID: UUID(), subsetOfItemIDs: [appItem.id])
        }
    }
}
