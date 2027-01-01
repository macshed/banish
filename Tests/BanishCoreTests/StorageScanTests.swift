import Testing
import Foundation
@testable import BanishCore

private struct StorageFixture {
    let home: URL
    let policy: PathPolicy

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-storage-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Caches", "Library/Logs",
                       "Library/Application Support", "Library/Preferences",
                       "Documents", "Library/Keychains"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
    }

    func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    @discardableResult
    func file(_ path: String, bytes: Int) throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: file)
        return file
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

@Suite("Storage scan (read-only)")
struct StorageScanTests {
    @Test("Groups by top-level folder, measures, sorts by size and skips outside roots")
    func groupsAndSorts() async throws {
        let f = try StorageFixture()
        defer { f.remove() }

        try f.file("Library/Caches/org.example.big/a.bin", bytes: 400_000)
        try f.file("Library/Caches/org.example.big/b.bin", bytes: 300_000)
        try f.file("Library/Caches/org.example.small/c.bin", bytes: 5_000)
        try f.file("Library/Logs/org.example.log/log.txt", bytes: 10_000)
        try f.file("Library/Application Support/Example/data.bin", bytes: 50_000)
        try f.file("Library/Preferences/org.example.plist", bytes: 500)
        try f.file("Documents/private.txt", bytes: 900_000)
        try f.file("Library/Keychains/login.keychain", bytes: 900_000)

        // A symlink inside an approved root must not be counted.
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/org.example.link"),
            withDestinationURL: f.url("Documents"))
        // A hidden entry is skipped like the other scanners.
        try f.file("Library/Caches/.hidden", bytes: 1_000)

        let groups = try await StorageScan(policy: f.policy).scan()

        #expect(groups.map(\.name) == [
            "org.example.big", "Example", "org.example.log", "org.example.small",
            "org.example.plist"
        ])
        #expect(groups.map(\.category) == [
            .cache, .support, .logs, .cache, .preferences
        ])
        #expect(groups.allSatisfy { $0.bytes > 0 })
        #expect(groups[0].bytes >= 700_000)
        #expect(groups[0].itemCount == 2)
        #expect(groups[4].itemCount == 1)
        #expect(groups.allSatisfy { $0.bytes < 900_000 })
        #expect(!groups.contains { $0.name == "org.example.link" || $0.name == ".hidden" })
        #expect(!groups.contains { $0.url.path.contains("/Documents") || $0.url.path.contains("/Keychains") })
    }

    @Test("Application roots are listed as Application groups")
    func applications() async throws {
        let f = try StorageFixture()
        defer { f.remove() }

        try f.file("Applications/Demo.app/Contents/MacOS/demo", bytes: 20_000)

        let groups = try await StorageScan(policy: f.policy).scan()
        #expect(groups.count == 1)
        #expect(groups.first?.category == .application)
        #expect(groups.first?.name == "Demo.app")
        #expect(groups.first?.itemCount == 1)
    }

    @Test("Missing roots are skipped and an empty Library returns no groups")
    func missingRootsAndEmpty() async throws {
        let f = try StorageFixture()
        defer { f.remove() }

        // WebKit, HTTPStorages, Containers and the rest do not exist in the fixture.
        let empty = try await StorageScan(policy: f.policy).scan()
        #expect(empty.isEmpty)

        let missing = PathPolicy(
            home: f.url("nowhere"),
            applicationRoots: [f.url("nowhere/Applications")]
        )
        let none = try await StorageScan(policy: missing).scan()
        #expect(none.isEmpty)
    }

    @Test("Cancellation stops the scan")
    func cancellation() async throws {
        let f = try StorageFixture()
        defer { f.remove() }

        try f.file("Library/Caches/org.example.a/file", bytes: 10_000)
        let policy = f.policy

        // A pre-cancelled task must not return results.
        let task = Task {
            try await StorageScan(policy: policy).scan()
        }
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
