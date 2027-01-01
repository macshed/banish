import Testing
import Foundation
@testable import BanishCore

private struct BatchFixture {
    let home: URL
    let policy: PathPolicy
    let launch = BatchLaunch()
    var trash: BatchTrash { BatchTrash(root: home) }

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-batch-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Caches", "Library/Logs", "Library/Preferences",
                       "Library/Application Support", "Library/Containers", "Library/Group Containers",
                       "Library/Saved Application State", "Library/HTTPStorages", "Library/WebKit",
                       "Library/LaunchAgents", "Trash"] {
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
        let file = try write(path + "/Contents/Info.plist", "placeholder")
        try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleIdentifier": id, "CFBundleName": name, "CFBundleExecutable": "bin"
            ], format: .xml, options: 0
        ).write(to: file)
        try write(path + "/Contents/MacOS/bin", "")
    }

    func scans(for apps: [InstalledApp]) async throws -> [String: ScanResult] {
        let scanner = FootprintScanner(policy: policy)
        var result: [String: ScanResult] = [:]
        for app in apps {
            result[app.url.path] = try await scanner.scan(app, inventory: apps)
        }
        return result
    }

    func coordinator(trash: any TrashOperating) -> OperationCoordinator {
        OperationCoordinator(policy: policy, trashService: trash, launchControl: launch)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private struct BatchTrash: TrashOperating {
    let root: URL
    var refuses: String? = nil

    func folder(for original: URL) throws -> URL { root.appendingPathComponent("Trash") }

    func trash(_ url: URL) throws -> URL {
        let source = FileSafety.linkedPath(of: url) ?? url
        guard source.path.hasPrefix(root.path + "/") else {
            Issue.record("Tried to trash a path outside the fixture: \(source.path)")
            throw BanishError.unsafe("outside fixture")
        }
        if source.lastPathComponent == refuses { throw BanishError.unavailable("Not permitted.") }
        var destination = try folder(for: source).appendingPathComponent(source.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = try folder(for: source).appendingPathComponent(UUID().uuidString + source.lastPathComponent)
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private final class BatchLaunch: LaunchControlling, @unchecked Sendable {
    func unload(label: String) {}
    func load(plist: URL) {}
}

private func fakeIdentity(_ inode: UInt64) -> FileIdentity {
    FileIdentity(device: 1, inode: inode, birthSeconds: 1, birthNanos: 0,
                 modifiedSeconds: 1, modifiedNanos: 0, directory: false)
}

@Suite("Batch removal")
struct BatchTests {

    private func fakeApp(path: String, id: String, name: String, inode: UInt64) -> InstalledApp {
        InstalledApp(
            name: name, bundleID: id, version: "1.0", url: URL(fileURLWithPath: path),
            bytes: nil, protected: false, identity: fakeIdentity(inode), helperIDs: [],
            names: [name], lastUsed: nil)
    }

    private func candidate(path: String, category: BanishCore.Category, app: InstalledApp, inode: UInt64) -> Candidate {
        Candidate(
            url: URL(fileURLWithPath: path), category: category, confidence: .high,
            eligibility: .standard, reason: "test", bytes: 10, identity: fakeIdentity(inode),
            rootIdentity: fakeIdentity(1), bundleID: app.bundleID, appURL: app.url)
    }

    @Test("A path claimed by two selected apps is moved once, by the first app")
    func sharedPathMovedOnce() {
        let alpha = fakeApp(path: "/Applications/Alpha.app", id: "org.example.alpha", name: "Alpha", inode: 10)
        let beta = fakeApp(path: "/Applications/Beta.app", id: "org.example.beta", name: "Beta", inode: 20)
        let alphaApp = candidate(path: "/Applications/Alpha.app", category: .application, app: alpha, inode: 10)
        let betaApp = candidate(path: "/Applications/Beta.app", category: .application, app: beta, inode: 20)

        // Both scans see the same shared support folder as certain for their own app.
        let sharedA = candidate(path: "/Users/x/Library/Application Support/Shared", category: .support, app: alpha, inode: 30)
        let sharedB = candidate(path: "/Users/x/Library/Application Support/Shared", category: .support, app: beta, inode: 30)
        let ownB = candidate(path: "/Users/x/Library/Caches/org.example.beta", category: .cache, app: beta, inode: 40)

        let scans: [String: ScanResult] = [
            alpha.url.path: ScanResult(candidates: [alphaApp, sharedA], warnings: [], notes: []),
            beta.url.path: ScanResult(candidates: [betaApp, sharedB, ownB], warnings: [], notes: [])
        ]

        let plan = BatchPlanner.make(apps: [alpha, beta], scans: scans)
        #expect(plan.count == 2)
        #expect(plan[0].app.url == alpha.url)
        #expect(plan[1].app.url == beta.url)
        #expect(plan[0].plan.map(\.url.lastPathComponent) == ["Alpha.app", "Shared"])
        #expect(plan[1].plan.map(\.url.lastPathComponent) == ["Beta.app", "org.example.beta"])
    }

    @Test("Blocked, manual and unpreselected items are never part of a batch plan")
    func onlyCertainItems() {
        let alpha = fakeApp(path: "/Applications/Alpha.app", id: "org.example.alpha", name: "Alpha", inode: 10)
        let appCandidate = candidate(path: "/Applications/Alpha.app", category: .application, app: alpha, inode: 10)
        let cache = candidate(path: "/Users/x/Library/Caches/org.example.alpha", category: .cache, app: alpha, inode: 11)
        let prefs = Candidate(
            url: URL(fileURLWithPath: "/Users/x/Library/Preferences/org.example.alpha.plist"),
            category: .preferences, confidence: .high, eligibility: .manual,
            reason: "manual", bytes: 10, identity: fakeIdentity(12), rootIdentity: fakeIdentity(1),
            bundleID: alpha.bundleID, appURL: alpha.url)
        let blocked = Candidate(
            url: URL(fileURLWithPath: "/Users/x/Library/Application Support/org.example.alpha"),
            category: .support, confidence: .high, eligibility: .blocked,
            reason: "shared", bytes: 10, identity: fakeIdentity(13), rootIdentity: fakeIdentity(1),
            bundleID: alpha.bundleID, appURL: alpha.url)
        let scans = [alpha.url.path: ScanResult(candidates: [appCandidate, cache, prefs, blocked], warnings: [], notes: [])]

        let plan = BatchPlanner.make(apps: [alpha], scans: scans)
        #expect(plan.count == 1)
        #expect(plan[0].plan.map(\.url.lastPathComponent) == ["Alpha.app", "org.example.alpha"])
    }

    @Test("Apps without a scan are skipped, and protected apps never enter a batch")
    func skipsUnscannedAndProtected() {
        let alpha = fakeApp(path: "/Applications/Alpha.app", id: "org.example.alpha", name: "Alpha", inode: 10)
        let missing = fakeApp(path: "/Applications/Missing.app", id: "org.example.missing", name: "Missing", inode: 20)
        let guarded = InstalledApp(
            name: "Safari", bundleID: "com.apple.Safari", version: "1.0",
            url: URL(fileURLWithPath: "/Applications/Safari.app"), bytes: nil, protected: true,
            identity: fakeIdentity(31), helperIDs: [], names: ["Safari"], lastUsed: nil)
        let appCandidate = candidate(path: "/Applications/Alpha.app", category: .application, app: alpha, inode: 10)
        let guardedCandidate = candidate(path: "/Applications/Safari.app", category: .application, app: guarded, inode: 31)
        let scans: [String: ScanResult] = [
            alpha.url.path: ScanResult(candidates: [appCandidate], warnings: [], notes: []),
            guarded.url.path: ScanResult(candidates: [guardedCandidate], warnings: [], notes: [])
        ]

        let plan = BatchPlanner.make(apps: [alpha, missing, guarded], scans: scans)
        #expect(plan.map(\.app.url) == [alpha.url])
    }

    @Test("Two apps are removed in one batch with separate history records and undo")
    func removeTwoAppsAndPutBack() async throws {
        let f = try BatchFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.example.alpha", name: "Alpha")
        try f.app("Applications/Beta.app", id: "org.example.beta", name: "Beta")
        try f.write("Library/Caches/org.example.alpha/cache")
        try f.write("Library/Logs/org.example.beta/log")
        try f.write("Library/Preferences/org.example.alpha.plist")
        try f.write("Library/Preferences/org.example.beta.plist")

        let apps = try AppDiscovery(policy: f.policy).load().apps
        let scans = try await f.scans(for: apps)
        let plan = BatchPlanner.make(apps: apps, scans: scans)
        #expect(plan.count == 2)
        #expect(plan.allSatisfy { $0.plan.first?.category == .application })

        let coordinator = f.coordinator(trash: f.trash)
        var entries: [HistoryEntry] = []
        for item in plan {
            let entry = try await coordinator.execute(
                app: item.app, candidates: item.plan, selection: Set(item.plan.map(\.id)),
                isRunning: { false })
            entries.append(entry)
        }

        #expect(!f.exists("Applications/Alpha.app"))
        #expect(!f.exists("Applications/Beta.app"))
        #expect(!f.exists("Library/Caches/org.example.alpha"))
        #expect(!f.exists("Library/Logs/org.example.beta"))
        // Manual items were not part of the batch plan.
        #expect(f.exists("Library/Preferences/org.example.alpha.plist"))
        #expect(f.exists("Library/Preferences/org.example.beta.plist"))
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.movedCount == 2 })

        let history = try await coordinator.history()
        #expect(history.count == 2)

        // Put back the most recent app only: the other stays in the Trash.
        let failures = try await coordinator.putBackAll(entryID: entries[1].id)
        #expect(failures.isEmpty)
        #expect(f.exists("Applications/Beta.app"))
        #expect(!f.exists("Applications/Alpha.app"))

        let remaining = try await coordinator.putBackAll(entryID: entries[0].id)
        #expect(remaining.isEmpty)
        #expect(f.exists("Applications/Alpha.app"))
        #expect(f.exists("Library/Caches/org.example.alpha/cache"))
    }

    @Test("Two copies of one app have their shared data kept in a batch")
    func duplicateCopiesKeepSharedData() async throws {
        let f = try BatchFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.example.alpha", name: "Alpha")
        try f.app("Applications/Alpha Copy.app", id: "org.example.alpha", name: "Alpha Copy")
        try f.write("Library/Caches/org.example.alpha/cache")
        try f.write("Library/Application Support/Alpha/data")

        let apps = try AppDiscovery(policy: f.policy).load().apps
        let scans = try await f.scans(for: apps)
        let plan = BatchPlanner.make(apps: apps, scans: scans)
        #expect(plan.count == 2)
        #expect(plan.allSatisfy { $0.plan.count == 1 && $0.plan.first?.category == .application })

        let coordinator = f.coordinator(trash: f.trash)
        for item in plan {
            _ = try await coordinator.execute(
                app: item.app, candidates: item.plan, selection: Set(item.plan.map(\.id)),
                isRunning: { false })
        }

        #expect(!f.exists("Applications/Alpha.app"))
        #expect(!f.exists("Applications/Alpha Copy.app"))
        #expect(f.exists("Library/Caches/org.example.alpha/cache"))
        #expect(f.exists("Library/Application Support/Alpha/data"))
    }

    @Test("If one app changes after the scan, the batch still removes the other")
    func changedAppFailsAlone() async throws {
        let f = try BatchFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.example.alpha", name: "Alpha")
        try f.app("Applications/Beta.app", id: "org.example.beta", name: "Beta")
        try f.write("Library/Caches/org.example.alpha/cache")
        try f.write("Library/Caches/org.example.beta/cache")

        let apps = try AppDiscovery(policy: f.policy).load().apps
        let scans = try await f.scans(for: apps)
        let plan = BatchPlanner.make(apps: apps, scans: scans)
        #expect(plan.count == 2)

        // Replace Beta's Info.plist so it no longer matches the scan.
        try f.app("Applications/Beta.app", id: "org.example.beta.changed", name: "Beta Changed")

        let coordinator = f.coordinator(trash: f.trash)
        var moved: [HistoryEntry] = []
        var failures = 0
        for item in plan {
            do {
                moved.append(try await coordinator.execute(
                    app: item.app, candidates: item.plan, selection: Set(item.plan.map(\.id)),
                    isRunning: { false }))
            } catch {
                failures += 1
            }
        }

        #expect(failures == 1)
        #expect(moved.count == 1)
        #expect(moved[0].appName == "Alpha")
        #expect(!f.exists("Applications/Alpha.app"))
        #expect(f.exists("Applications/Beta.app"))
        #expect(f.exists("Library/Caches/org.example.beta"))
    }
}
