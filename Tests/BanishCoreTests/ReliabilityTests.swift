import Testing
import Foundation
@testable import BanishCore

private let historyFolder = "Library/Application Support/Banish"

@Suite("Interrupted operations")
struct InterruptedOperationTests {
    private func setUp() async throws -> (ReliabilityFixture, InstalledApp, ScanResult) {
        let f = try ReliabilityFixture()
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        try f.write("Library/Logs/org.acme.a/y", "log")
        try f.write("Library/Preferences/org.acme.a.plist", "prefs")
        try f.write("Library/Application Support/org.acme.a/z", "support")
        let (app, scan) = try await f.scan("org.acme.a")
        return (f, app, scan)
    }

    private func rewriteHistory(
        _ f: ReliabilityFixture,
        _ change: (inout [HistoryEntry]) throws -> Void
    ) throws {
        let file = f.url(historyFolder + "/history.json")
        var entries = try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: file))
        try change(&entries)
        try JSONEncoder().encode(entries).write(to: file)
    }

    @Test("Pending and restoring items recover to moved, restored, failed or unresolved on next load")
    func mixedInterruptedStates() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        let logs = try #require(entry.items.first { $0.category == .logs })
        let prefs = try #require(entry.items.first { $0.category == .preferences })
        let support = try #require(entry.items.first { $0.category == .support })
        let fm = FileManager.default

        // Logs: the rename back to the original finished, the record was not saved.
        try fm.moveItem(at: try #require(logs.trashed), to: logs.original)
        // Preferences: the record was saved, but the item never moved.
        try fm.moveItem(at: try #require(prefs.trashed), to: prefs.original)
        // Support: the item vanished from the Trash (emptied or moved by hand).
        try fm.removeItem(at: try #require(support.trashed))

        try rewriteHistory(f) { entries in
            for index in entries[0].items.indices {
                switch entries[0].items[index].category {
                case .application:
                    entries[0].items[index].outcome = .pending
                    entries[0].items[index].trashed = nil
                case .cache:
                    entries[0].items[index].outcome = .restoring
                case .logs:
                    entries[0].items[index].outcome = .restoring
                case .preferences:
                    entries[0].items[index].outcome = .pending
                case .support:
                    entries[0].items[index].outcome = .pending
                default:
                    break
                }
            }
        }

        // A new coordinator reads the record from disk, like a relaunched app.
        let coordinator = f.coordinator()
        let repaired = try await coordinator.history()
        let items = try #require(repaired.first?.items)
        func repairedItem(_ category: BanishCore.Category) -> HistoryItem? {
            items.first { $0.category == category }
        }

        let appRecord = try #require(repairedItem(.application))
        let cacheRecord = try #require(repairedItem(.cache))
        let logsRepaired = try #require(repairedItem(.logs))
        let preferences = try #require(repairedItem(.preferences))
        let supportRepaired = try #require(repairedItem(.support))

        #expect(appRecord.outcome == .moved)
        #expect(appRecord.trashed != nil)
        #expect(cacheRecord.outcome == .moved)
        #expect(logsRepaired.outcome == .restored)
        #expect(logsRepaired.message.contains("Restored"))
        #expect(preferences.outcome == .failed)
        #expect(preferences.message.contains("It is where it was"))
        #expect(supportRepaired.outcome == .unresolved)
        #expect(supportRepaired.message.contains("Look in the Trash"))
        #expect(f.exists("Library/Logs/org.acme.a/y"))
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
        #expect(f.exists("Trash/A.app"))

        // Only what is still in the Trash can be put back, and that still works.
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Applications/A.app/Contents/Info.plist"))
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
    }

    @Test("A record written before any move happened repairs to failed for every item")
    func recordedButNothingMoved() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let fm = FileManager.default
        for item in entry.items {
            try fm.moveItem(at: try #require(item.trashed), to: item.original)
        }
        try rewriteHistory(f) { entries in
            for index in entries[0].items.indices {
                entries[0].items[index].outcome = .pending
                entries[0].items[index].trashed = nil
            }
        }

        let coordinator = f.coordinator()
        let repaired = try await coordinator.history()
        #expect(repaired.first?.items.allSatisfy { $0.outcome == .failed } == true)
        #expect(repaired.first?.items.allSatisfy { $0.message.contains("It is where it was") } == true)
        #expect(f.exists("Applications/A.app/Contents/Info.plist"))
        #expect(f.exists("Library/Caches/org.acme.a/x"))
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Applications/A.app/Contents/Info.plist"))
    }
}

@Suite("History persistence")
struct HistoryPersistenceTests {
    private func setUp() async throws -> (ReliabilityFixture, InstalledApp, ScanResult) {
        let f = try ReliabilityFixture()
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        let (app, scan) = try await f.scan("org.acme.a")
        return (f, app, scan)
    }

    @Test("History and its backup are private (0600/0700) and the backup holds the same entry")
    func permissionsAndBackup() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        let dir = f.url(historyFolder)
        let primary = dir.appendingPathComponent("history.json")
        let backup = dir.appendingPathComponent("history.backup.json")
        func mode(_ url: URL) throws -> Int {
            try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
        }
        #expect(try mode(dir) & 0o077 == 0)
        #expect(try mode(dir) == 0o700)
        #expect(try mode(primary) == 0o600)
        #expect(try mode(backup) == 0o600)
        let saved = try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: backup))
        #expect(saved.count == 1)
        #expect(saved.first?.id == entry.id)
    }

    @Test("With both history files damaged, loading throws and nothing moves or is overwritten")
    func bothCorrupt() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        _ = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let primary = f.url(historyFolder + "/history.json")
        let backup = f.url(historyFolder + "/history.backup.json")
        #expect(FileManager.default.fileExists(atPath: backup.path))
        try Data("{not json".utf8).write(to: primary)
        try Data("[still not json".utf8).write(to: backup)

        try f.app("Applications/B.app", id: "org.acme.b", name: "Beta")
        try f.write("Library/Caches/org.acme.b/x", "cache")
        let (beta, betaScan) = try await f.scan("org.acme.b")
        let coordinator = f.coordinator()

        await #expect(throws: (any Error).self) { _ = try await coordinator.history() }
        await #expect(throws: (any Error).self) {
            _ = try await coordinator.execute(
                app: beta, candidates: betaScan.candidates,
                selection: Set(betaScan.candidates.map(\.id)), isRunning: { false })
        }
        // Nothing moved and the damaged records were left as they were.
        #expect(f.exists("Applications/B.app"))
        #expect(f.exists("Library/Caches/org.acme.b/x"))
        #expect(try Data(contentsOf: primary) == Data("{not json".utf8))
        #expect(try Data(contentsOf: backup) == Data("[still not json".utf8))
    }
}

@Suite("Concurrent operations")
struct ConcurrencyTests {
    private actor RaceGate {
        private var startWaiters: [CheckedContinuation<Void, Never>] = []
        private var releaseWaiter: CheckedContinuation<Void, Never>?
        private var started = false
        private var open = false

        func enter() async {
            started = true
            for waiter in startWaiters { waiter.resume() }
            startWaiters = []
            if open { return }
            await withCheckedContinuation { releaseWaiter = $0 }
        }

        func waitUntilEntered() async {
            if started { return }
            await withCheckedContinuation { startWaiters.append($0) }
        }

        func release() {
            open = true
            releaseWaiter?.resume()
            releaseWaiter = nil
        }
    }

    private func setUp() async throws -> (ReliabilityFixture, InstalledApp, ScanResult) {
        let f = try ReliabilityFixture()
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        let (app, scan) = try await f.scan("org.acme.a")
        return (f, app, scan)
    }

    @Test("Two concurrent removals: exactly one runs, the other is refused as already in progress")
    func racingExecute() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let gate = RaceGate()
        let coordinator = f.coordinator()
        let selection = Set(scan.candidates.map(\.id))

        let first = Task {
            try await coordinator.execute(
                app: app, candidates: scan.candidates, selection: selection,
                isRunning: {
                    await gate.enter()
                    return false
                })
        }
        await gate.waitUntilEntered()

        let second = Task {
            try await coordinator.execute(
                app: app, candidates: scan.candidates, selection: selection,
                isRunning: { false })
        }
        do {
            _ = try await second.value
            Issue.record("The second concurrent removal should have been refused.")
        } catch let error as BanishError {
            #expect(error.localizedDescription == "Another operation is in progress.")
        }
        // Nothing has moved while the first operation is still in progress.
        #expect(f.exists("Applications/A.app"))

        await gate.release()
        let entry = try await first.value
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(!f.exists("Applications/A.app"))
        #expect(f.exists("Trash/A.app"))
    }

    @Test("A cancelled footprint scan throws CancellationError and leaves everything in place")
    func cancelledScan() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let scanner = FootprintScanner(policy: f.policy)
        let task = Task {
            // Wait until the test has cancelled this task, then call scan already cancelled.
            while !Task.isCancelled { await Task.yield() }
            return try await scanner.scan(app, inventory: [app])
        }
        task.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(scan.candidates.count == 2)
        #expect(f.exists("Applications/A.app"))
        #expect(f.exists("Library/Caches/org.acme.a/x"))
    }

    @Test("Concurrent size measurements cancelled by their parent report no sizes")
    func concurrentSizeCancellation() async throws {
        let (f, _, _) = try await setUp(); defer { f.remove() }
        let urls = (0..<20).map { _ in f.url("Library/Caches/org.acme.a") }
        let task = Task {
            // Already cancelled when measureAll starts: every result must be nil.
            while !Task.isCancelled { await Task.yield() }
            return await SizeCalculator.measureAll(urls)
        }
        task.cancel()
        let sizes = await task.value
        #expect(sizes.count == urls.count)
        #expect(sizes.allSatisfy { $0 == nil })
    }
}

@Suite("Renamed apps, duplicate copies and shared containers")
struct RenamedAppTests {
    @Test("A renamed app keeps exact-ID data, matches only its new name folder, and leaves the old name alone")
    func renamedApp() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/NewName.app", id: "org.acme.renamed", name: "NewName")
        try f.write("Library/Caches/org.acme.renamed/cache", "cache")
        try f.write("Library/Preferences/org.acme.renamed.plist", "prefs")
        try f.write("Library/Containers/org.acme.renamed/data", "container")
        try f.container("Library/Containers/org.acme.renamed", id: "org.acme.renamed")
        try f.write("Library/Application Support/OldName/data", "old")
        try f.write("Library/Application Support/NewName/data", "new")

        let (app, scan) = try await f.scan("org.acme.renamed")
        let byCategory = Dictionary(uniqueKeysWithValues: scan.candidates.map { ($0.category, $0) })

        // The old display name is not guessed: it is left for Leftovers, never offered here.
        #expect(scan.candidates.allSatisfy { !$0.url.path.contains("OldName") })
        #expect(byCategory[.application]?.eligibility == .standard)
        #expect(byCategory[.cache]?.preselected == true)
        #expect(byCategory[.preferences]?.eligibility == .manual)
        #expect(byCategory[.containers]?.eligibility == .manual)
        #expect(byCategory[.support]?.eligibility == .manual)
        #expect(byCategory[.support]?.preselected == false)
        #expect(byCategory[.support]?.confidence == .likely)
        #expect(Set(scan.candidates.filter(\.preselected).map(\.category)) == [.application, .cache])

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(!f.exists("Library/Caches/org.acme.renamed"))
        #expect(f.exists("Library/Application Support/OldName/data"))
        #expect(f.exists("Library/Application Support/NewName/data"))
        #expect(f.exists("Library/Preferences/org.acme.renamed.plist"))
        #expect(f.exists("Library/Containers/org.acme.renamed/data"))

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Applications/NewName.app/Contents/Info.plist"))
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.renamed/cache"), encoding: .utf8) == "cache")
    }

    @Test("With a second renamed copy installed, shared containers and name folders stay blocked")
    func duplicateCopiesKeepSharedData() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/NewName.app", id: "org.acme.dup", name: "NewName")
        try f.app("Applications/OldName.app", id: "org.acme.dup", name: "OldName")
        try f.write("Library/Caches/org.acme.dup/cache", "cache")
        try f.write("Library/Containers/org.acme.dup/data", "container")
        try f.container("Library/Containers/org.acme.dup", id: "org.acme.dup")
        try f.write("Library/Application Support/NewName/data", "new")
        try f.write("Library/Application Support/OldName/data", "old")

        let (app, scan) = try await f.scan("org.acme.dup", at: "Applications/NewName.app")
        #expect(scan.candidates.first { $0.category == .application }?.eligibility == .standard)
        let shared = scan.candidates.filter { $0.category != .application }
        #expect(shared.count == 3)
        #expect(shared.allSatisfy { $0.eligibility == .blocked })
        #expect(shared.allSatisfy { $0.preselected == false })
        #expect(shared.allSatisfy { $0.reason.contains("Another copy") })

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.map(\.outcome) == [.moved])
        #expect(f.exists("Library/Caches/org.acme.dup/cache"))
        #expect(f.exists("Library/Containers/org.acme.dup/data"))
        #expect(f.exists("Library/Application Support/NewName/data"))
        #expect(f.exists("Library/Application Support/OldName/data"))
        #expect(f.exists("Applications/OldName.app/Contents/Info.plist"))
        #expect(!f.exists("Applications/NewName.app"))
    }
}
