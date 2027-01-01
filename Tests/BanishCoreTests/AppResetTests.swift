import Testing
import Foundation
@testable import BanishCore

/// A fake Mac inside a temp folder, with a fake Trash that never leaves it.
private struct ResetFixture {
    let home: URL
    let policy: PathPolicy
    let launch: ResetFakeLaunch

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-reset-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/LaunchAgents", "Library/Containers",
                       "Library/Group Containers", "Library/Logs", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
        launch = ResetFakeLaunch(root: home)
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

    func app(_ path: String, id: String, name: String) throws {
        try plist(path + "/Contents/Info.plist", ["CFBundleIdentifier": id, "CFBundleName": name])
    }

    func scan(_ app: InstalledApp) async throws -> ScanResult {
        let all = try AppDiscovery(policy: policy).load().apps
        let scanner = FootprintScanner(policy: policy) { _ in CodeInfo() }
        return try await scanner.scan(app, inventory: all)
    }

    func installed() throws -> [InstalledApp] { try AppDiscovery(policy: policy).load().apps }

    func coordinator() -> OperationCoordinator {
        OperationCoordinator(policy: policy, trashService: ResetFakeTrash(root: home), launchControl: launch)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private struct ResetFakeTrash: TrashOperating {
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

private final class ResetFakeLaunch: LaunchControlling, @unchecked Sendable {
    let root: URL
    init(root: URL) { self.root = root }
    func unload(label: String) {}
    func load(plist: URL) { #expect(plist.path.hasPrefix(root.path + "/")) }
}

@Suite("Leftover categories: cookies, scripts, crash reports")
struct NewCategoryMatcherTests {
    @Test("Cookies in ~/Library/Cookies match the app's exact identifier only")
    func cookies() {
        let match = Matcher.classify(
            filename: "org.acme.a.binarycookies", bundleID: "org.acme.a",
            appName: "Alpha", category: .web)
        #expect(match?.confidence == .high)
        #expect(match?.eligibility == .manual)
        #expect(Matcher.classify(
            filename: "org.acme.b.binarycookies", bundleID: "org.acme.a",
            appName: "Alpha", category: .web) == nil)
        #expect(Matcher.classify(
            filename: "com.apple.Safari.binarycookies", bundleID: "org.acme.a",
            appName: "Alpha", category: .web) == nil)
    }

    @Test("Application Scripts folders match the exact bundle identifier only")
    func scripts() {
        let match = Matcher.classify(
            filename: "org.acme.a", bundleID: "org.acme.a", appName: "Alpha", category: .scripts)
        #expect(match?.confidence == .high)
        #expect(match?.eligibility == .manual)
        #expect(Matcher.classify(
            filename: "org.acme.a.helper", bundleID: "org.acme.a",
            appName: "Alpha", category: .scripts) == nil)
        #expect(Matcher.classify(
            filename: "org.acme.b", bundleID: "org.acme.a",
            appName: "Alpha", category: .scripts) == nil)
        #expect(Matcher.classify(
            filename: "Alpha", bundleID: "org.acme.a",
            appName: "Alpha", category: .scripts) == nil)
    }

    @Test("Diagnostic reports match by exact identifier or app-name prefix and a date")
    func diagnostics() {
        let id = "org.acme.a"
        for name in ["org.acme.a", "org.acme.a.plist", "org.acme.a-2024-01-15-120000.ips",
                     "org.acme.a_2024-01-15-120000_host.crash"] {
            let match = Matcher.classify(filename: name, bundleID: id, appName: "Alpha", category: .diagnostics)
            #expect(match?.confidence == .high, "\(name)")
            #expect(match?.eligibility == .standard, "\(name)")
        }
        // Name-based reports are a guess: manual only.
        let named = Matcher.classify(
            filename: "Alpha-2024-01-15-120000.ips", bundleID: id, appName: "Alpha", category: .diagnostics)
        #expect(named?.confidence == .likely)
        #expect(named?.eligibility == .manual)
        // Another app, a prefix-colliding app, a shared name, no date, short name: never matched.
        for name in ["org.acme.b-2024-01-15-120000.ips", "org.acme.a.helper-2024-01-15-120000.ips",
                     "org.acme.alpha-2024-01-15-120000.ips", "Alpha-2024-01-15-120000.ips",
                     "Alpha-latest.ips", "Alpha"] {
            #expect(Matcher.classify(
                filename: name, bundleID: id, appName: "Alpha", category: .diagnostics,
                otherNames: name.hasPrefix("Alpha") ? ["Alpha"] : []) == nil, "\(name)")
        }
        #expect(Matcher.classify(
            filename: "Foo-2024-01-15-120000.ips", bundleID: id, appName: "Foo", category: .diagnostics) == nil)
        #expect(Matcher.classify(
            filename: "com.apple.Safari-2024-01-15-120000.ips", bundleID: id,
            appName: "Alpha", category: .diagnostics) == nil)
        #expect(Matcher.classify(
            filename: "CrashReporter", bundleID: id, appName: "Alpha", category: .diagnostics) == nil)
        #expect(Matcher.classify(
            filename: "DiagnosticReports", bundleID: id, appName: "Alpha", category: .diagnostics) == nil)
    }

    @Test("The footprint scan finds cookies, scripts and crash reports for the right app only")
    func footprint() async throws {
        let f = try ResetFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Beta.app", id: "org.acme.b", name: "Beta")
        try f.write("Library/Cookies/org.acme.a.binarycookies")
        try f.write("Library/Cookies/org.acme.b.binarycookies")
        try f.write("Library/Application Scripts/org.acme.a/run.scpt")
        try f.write("Library/Application Scripts/org.acme.b/run.scpt")
        try f.write("Library/Logs/DiagnosticReports/org.acme.a-2024-01-15-120000.ips")
        try f.write("Library/Logs/DiagnosticReports/Alpha-2024-01-15-120000.ips")
        try f.write("Library/Logs/DiagnosticReports/org.acme.b-2024-01-15-120000.ips")
        try f.write("Library/Application Support/CrashReporter/org.acme.a.plist")
        try f.write("Library/Application Support/CrashReporter/org.acme.b.plist")
        try f.write("Library/Caches/org.acme.a.ShipIt/x")

        let all = try f.installed()
        let alpha = try #require(all.first { $0.bundleID == "org.acme.a" })
        let result = try await f.scan(alpha)
        let picked = Dictionary(uniqueKeysWithValues: result.candidates.map {
            ("\($0.category.rawValue)/\($0.url.lastPathComponent)", $0)
        })
        #expect(Set(picked.keys) == [
            "Application/Alpha.app",
            "Web Storage/org.acme.a.binarycookies",
            "Application Scripts/org.acme.a",
            "Diagnostic Reports/org.acme.a-2024-01-15-120000.ips",
            "Diagnostic Reports/Alpha-2024-01-15-120000.ips",
            "Diagnostic Reports/org.acme.a.plist",
            "Caches/org.acme.a.ShipIt"
        ])
        #expect(picked["Web Storage/org.acme.a.binarycookies"]?.eligibility == .manual)
        #expect(picked["Application Scripts/org.acme.a"]?.eligibility == .manual)
        #expect(picked["Diagnostic Reports/org.acme.a-2024-01-15-120000.ips"]?.eligibility == .standard)
        #expect(picked["Diagnostic Reports/org.acme.a.plist"]?.eligibility == .standard)
        #expect(picked["Diagnostic Reports/Alpha-2024-01-15-120000.ips"]?.eligibility == .manual)
        #expect(picked["Caches/org.acme.a.ShipIt"]?.eligibility == .standard)
    }

    @Test("Orphan scan offers cookies, scripts and crash reports of missing apps only")
    func orphans() async throws {
        let f = try ResetFixture(); defer { f.remove() }
        try f.write("Library/Cookies/net.old.app.binarycookies")
        try f.write("Library/Application Scripts/net.old.app/run.scpt")
        try f.write("Library/Logs/DiagnosticReports/net.old.app-2024-01-15-120000.ips")
        try f.write("Library/Application Support/CrashReporter/net.old.app.plist")
        // Installed apps, Apple processes and name-based reports are not leftovers.
        try f.write("Library/Cookies/org.acme.a.binarycookies")
        try f.write("Library/Cookies/com.apple.Safari.binarycookies")
        try f.write("Library/Application Scripts/org.acme.a/run.scpt")
        try f.write("Library/Logs/DiagnosticReports/Alpha-2024-01-15-120000.ips")
        try f.write("Library/Logs/DiagnosticReports/com.apple.Safari-2024-01-15-120000.ips")
        try f.write("Library/Application Support/CrashReporter/com.apple.foo.plist")

        let result = await OrphanScanner(policy: f.policy).scan(
            installedBundleIDs: ["org.acme.a"], frozenBundleIDs: [:], inventoryComplete: true)
        let picked = Dictionary(uniqueKeysWithValues: result.candidates.map {
            ("\($0.category.rawValue)/\($0.url.lastPathComponent)", $0)
        })
        #expect(Set(picked.keys) == [
            "Web Storage/net.old.app.binarycookies",
            "Application Scripts/net.old.app",
            "Diagnostic Reports/net.old.app-2024-01-15-120000.ips",
            "Diagnostic Reports/net.old.app.plist"
        ])
        #expect(result.candidates.allSatisfy { $0.bundleID == "net.old.app" && $0.eligibility == .manual && !$0.preselected })
        #expect(result.warnings.isEmpty)
    }
}

@Suite("App reset")
struct AppResetTests {
    private func setUp() async throws -> (ResetFixture, InstalledApp, [InstalledApp], ScanResult) {
        let f = try ResetFixture()
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        try f.write("Library/Caches/org.acme.a.ShipIt/x", "update")
        try f.write("Library/Logs/org.acme.a/x", "log")
        try f.write("Library/Saved Application State/org.acme.a.savedState/x", "state")
        try f.write("Library/HTTPStorages/org.acme.a/x", "web")
        try f.write("Library/Cookies/org.acme.a.binarycookies", "cookie")
        try f.write("Library/Preferences/org.acme.a.plist", "prefs")
        try f.write("Library/Application Support/org.acme.a/x", "support")
        try f.write("Library/LaunchAgents/org.acme.a.plist", "agent")
        let all = try f.installed()
        let app = try #require(all.first { $0.bundleID == "org.acme.a" })
        let scan = try await f.scan(app)
        return (f, app, all, scan)
    }

    private let defaultNames: Set<String> = [
        "Caches/org.acme.a", "Caches/org.acme.a.ShipIt", "Logs/org.acme.a",
        "Saved Application State/org.acme.a.savedState", "Web Storage/org.acme.a",
        "Web Storage/org.acme.a.binarycookies"
    ]

    @Test("Default reset covers caches, logs, saved state and web only")
    func defaultPlan() async throws {
        let (f, _, _, scan) = try await setUp(); defer { f.remove() }
        let plan = AppResetPlanner.make(candidates: scan.candidates, categories: AppResetPlanner.defaultCategories)
        let names = Set(plan.map { "\($0.category.rawValue)/\($0.url.lastPathComponent)" })
        #expect(names == defaultNames)
    }

    @Test("The app bundle, launch agents, blocked items and licences/accounts are never planned")
    func exclusions() async throws {
        let (f, _, _, scan) = try await setUp(); defer { f.remove() }
        // Opting into every allowed category still never includes the app or an agent.
        let everything = AppResetPlanner.make(candidates: scan.candidates, categories: AppResetPlanner.allowedCategories)
        #expect(everything.allSatisfy { $0.category != .application && $0.category != .launchAgents })
        let full = Set(everything.map { "\($0.category.rawValue)/\($0.url.lastPathComponent)" })
        #expect(full == defaultNames.union(["Preferences/org.acme.a.plist", "Application Support/org.acme.a"]))
        #expect(AppResetPlanner.make(
            candidates: scan.candidates, categories: [.application, .launchAgents]).isEmpty)

        // A blocked candidate is never planned even in a default category.
        let cache = try #require(scan.candidates.first { $0.category == .cache })
        let blocked = Candidate(
            url: cache.url, category: cache.category, confidence: cache.confidence,
            eligibility: .blocked, reason: "test", bytes: cache.bytes, identity: cache.identity,
            rootIdentity: cache.rootIdentity, bundleID: cache.bundleID, appURL: cache.appURL,
            source: cache.source)
        #expect(!AppResetPlanner.available(candidates: [blocked]).contains { $0.id == blocked.id })

        // App names containing licence/account words are excluded from every category.
        try f.app("Applications/Account Book.app", id: "org.acme.book", name: "Account Book")
        try f.write("Library/Caches/Account Book/x", "cache")
        try f.write("Library/Application Support/Account Book/x", "data")
        let all = try f.installed()
        let book = try #require(all.first { $0.bundleID == "org.acme.book" })
        let bookScan = try await f.scan(book)
        #expect(bookScan.candidates.contains { $0.url.lastPathComponent == "Account Book" })
        #expect(AppResetPlanner.make(
            candidates: bookScan.candidates, categories: AppResetPlanner.allowedCategories).isEmpty)

        #expect(AppResetPlanner.looksLikeLicenseOrAccount(URL(fileURLWithPath: "/x/License.dat")))
        #expect(AppResetPlanner.looksLikeLicenseOrAccount(URL(fileURLWithPath: "/x/LICENCE.txt")))
        #expect(AppResetPlanner.looksLikeLicenseOrAccount(URL(fileURLWithPath: "/x/MyAccount")))
        #expect(!AppResetPlanner.looksLikeLicenseOrAccount(URL(fileURLWithPath: "/x/org.acme.a")))
    }

    @Test("Reset moves only the chosen items, keeps the app, and records a Reset history entry")
    func roundTrip() async throws {
        let (f, app, _, scan) = try await setUp(); defer { f.remove() }
        let plan = AppResetPlanner.make(candidates: scan.candidates, categories: AppResetPlanner.defaultCategories)
        let coordinator = f.coordinator()
        let entry = try await coordinator.executeReset(
            app: app, candidates: scan.candidates, selection: Set(plan.map(\.id)), isRunning: { false })

        #expect(entry.appName == "Reset Alpha")
        #expect(entry.kind == .reset)
        #expect(entry.items.count == plan.count)
        #expect(entry.items.allSatisfy { $0.outcome == .moved && $0.source == .reset })
        #expect(entry.items.allSatisfy { $0.category != .application && $0.category != .launchAgents })
        #expect(f.exists("Applications/Alpha.app/Contents/Info.plist"))
        #expect(!f.exists("Library/Caches/org.acme.a"))
        #expect(!f.exists("Library/Caches/org.acme.a.ShipIt"))
        #expect(!f.exists("Library/Logs/org.acme.a"))
        #expect(!f.exists("Library/Saved Application State/org.acme.a.savedState"))
        #expect(!f.exists("Library/HTTPStorages/org.acme.a"))
        #expect(!f.exists("Library/Cookies/org.acme.a.binarycookies"))
        // Never touched by the default reset.
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(f.exists("Library/Application Support/org.acme.a/x"))
        #expect(f.exists("Library/LaunchAgents/org.acme.a.plist"))

        // History keeps the reset entry, marked as a reset.
        let history = try await coordinator.history()
        #expect(history.count == 1)
        #expect(history.first?.kind == .reset)
        #expect(history.first?.movedCount == plan.count)

        // Put Back restores everything the reset moved, and the app was never moved.
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(f.exists("Library/Caches/org.acme.a.ShipIt/x"))
        #expect(f.exists("Library/Logs/org.acme.a/x"))
        #expect(f.exists("Library/Saved Application State/org.acme.a.savedState/x"))
        #expect(f.exists("Library/HTTPStorages/org.acme.a/x"))
        #expect(f.exists("Library/Cookies/org.acme.a.binarycookies"))
        #expect(f.exists("Applications/Alpha.app/Contents/Info.plist"))
    }

    @Test("Opting into preferences and Application Support works when ticked")
    func optIn() async throws {
        let (f, app, _, scan) = try await setUp(); defer { f.remove() }
        let plan = AppResetPlanner.make(candidates: scan.candidates, categories: AppResetPlanner.allowedCategories)
        let entry = try await f.coordinator().executeReset(
            app: app, candidates: scan.candidates, selection: Set(plan.map(\.id)), isRunning: { false })
        #expect(Set(entry.items.map(\.category)).isSuperset(of: [.preferences, .support]))
        #expect(f.exists("Applications/Alpha.app/Contents/Info.plist"))
        #expect(!f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(!f.exists("Library/Application Support/org.acme.a"))
        #expect(f.exists("Library/LaunchAgents/org.acme.a.plist"))
    }

    @Test("Reset refuses while the app is running and moves nothing")
    func runningRefusal() async throws {
        let (f, app, _, scan) = try await setUp(); defer { f.remove() }
        let plan = AppResetPlanner.make(candidates: scan.candidates, categories: AppResetPlanner.defaultCategories)
        let coordinator = f.coordinator()
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeReset(
                app: app, candidates: scan.candidates, selection: Set(plan.map(\.id)), isRunning: { true })
        }
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("Reset rejects the app bundle, foreign and licence candidates and wrong sources")
    func invalidSelection() async throws {
        let (f, app, _, scan) = try await setUp(); defer { f.remove() }
        let coordinator = f.coordinator()
        let appCandidate = try #require(scan.candidates.first { $0.category == .application })
        let cache = try #require(scan.candidates.first { $0.category == .cache })
        let blocked = Candidate(
            url: cache.url, category: cache.category, confidence: cache.confidence,
            eligibility: .blocked, reason: "test", bytes: cache.bytes, identity: cache.identity,
            rootIdentity: cache.rootIdentity, bundleID: cache.bundleID, appURL: cache.appURL,
            source: cache.source)
        let orphanSource = Candidate(
            url: cache.url, category: cache.category, confidence: cache.confidence,
            eligibility: cache.eligibility, reason: cache.reason, bytes: cache.bytes,
            identity: cache.identity, rootIdentity: cache.rootIdentity,
            bundleID: cache.bundleID, appURL: cache.appURL, source: .orphan)

        // The app bundle itself can never be selected.
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeReset(
                app: app, candidates: scan.candidates, selection: [appCandidate.id], isRunning: { false })
        }
        for invalid in [blocked, orphanSource] {
            await #expect(throws: BanishError.self) {
                _ = try await coordinator.executeReset(
                    app: app, candidates: [invalid], selection: [invalid.id],
                    isRunning: { false })
            }
        }
        // A candidate from another app.
        try f.app("Applications/Beta.app", id: "org.acme.b", name: "Beta")
        try f.write("Library/Caches/org.acme.b/x", "cache")
        let beta = try #require(try f.installed().first { $0.bundleID == "org.acme.b" })
        let betaScan = try await f.scan(beta)
        let betaCache = try #require(betaScan.candidates.first { $0.category == .cache })
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeReset(
                app: app, candidates: [betaCache], selection: [betaCache.id],
                isRunning: { false })
        }
        // A licence/account-looking candidate.
        let license = try f.write("Library/Caches/org.acme.a.license/x", "lic")
        let licenseCandidate = Candidate(
            url: license.deletingLastPathComponent(), category: .cache, confidence: .high,
            eligibility: .manual, reason: "test", bytes: 1,
            identity: try FileSafety.identity(license.deletingLastPathComponent()),
            rootIdentity: try FileSafety.identity(f.url("Library/Caches")),
            bundleID: app.bundleID, appURL: app.url, source: .uninstaller)
        await #expect(throws: BanishError.self) {
            _ = try await coordinator.executeReset(
                app: app, candidates: [licenseCandidate],
                selection: [licenseCandidate.id], isRunning: { false })
        }
        #expect(f.exists("Library/Caches/org.acme.a.license/x"))
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(try await coordinator.history().isEmpty)
    }

    @Test("History written before kinds existed still decodes, with kind nil")
    func legacyHistoryDecodes() async throws {
        let f = try ResetFixture(); defer { f.remove() }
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
        let entry = try #require(try await f.coordinator().history().first)
        #expect(entry.kind == nil)
        #expect(entry.appName == "Junk Cleanup")
        #expect(entry.items.first?.source == .junk)
    }

    @Test("A reset history entry round-trips through JSON with its kind and source")
    func resetHistoryCodable() throws {
        let identity = FileIdentity(
            device: 1, inode: 2, birthSeconds: 3, birthNanos: 4,
            modifiedSeconds: 5, modifiedNanos: 6, directory: true)
        let entry = HistoryEntry(
            id: UUID(), appName: "Reset Alpha", date: Date(timeIntervalSince1970: 100),
            items: [HistoryItem(candidate: Candidate(
                url: URL(fileURLWithPath: "/Users/x/Library/Caches/org.acme.a"),
                category: .cache, confidence: .high, eligibility: .standard, reason: "test",
                bytes: 10, identity: identity, rootIdentity: identity,
                bundleID: "org.acme.a", appURL: URL(fileURLWithPath: "/Applications/Alpha.app"),
                source: .reset))],
            kind: .reset)
        let data = try JSONEncoder().encode([entry])
        let decoded = try JSONDecoder().decode([HistoryEntry].self, from: data)
        #expect(decoded.first?.kind == .reset)
        #expect(decoded.first?.items.first?.source == .reset)
    }
}
