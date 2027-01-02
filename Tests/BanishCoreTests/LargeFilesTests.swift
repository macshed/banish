import Testing
import Foundation
@testable import BanishCore

@Suite("Large files scan (read-only)")
struct LargeFilesTests {
    private struct Fixture {
        let home: URL
        let policy: PathPolicy

        init() throws {
            var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
            realpath(FileManager.default.temporaryDirectory.path, &buffer)
            home = URL(fileURLWithPath: String(cString: buffer))
                .appendingPathComponent("banish-largefiles-test-" + UUID().uuidString)
            for folder in ["Applications", "Library/Caches", "Library/Logs/DiagnosticReports",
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
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 0x41, count: bytes).write(to: file)
            return file
        }

        func remove() { try? FileManager.default.removeItem(at: home) }
    }

    @Test("Lists only files at or above the threshold in approved Library roots, largest first")
    func thresholdAndSort() async throws {
        let f = try Fixture()
        defer { f.remove() }

        try f.file("Library/Caches/org.example.big/a.bin", bytes: 4_000)
        try f.file("Library/Caches/org.example.small/b.bin", bytes: 1_000)
        try f.file("Library/Logs/DiagnosticReports/crash.ips", bytes: 3_000)
        try f.file("Library/Logs/old.log", bytes: 2_500)
        try f.file("Library/Application Support/Gone/d.dat", bytes: 800)
        try f.file("Documents/huge.bin", bytes: 9_000)
        try f.file("Library/Keychains/login.keychain", bytes: 9_000)
        try f.file("Library/Caches/.hidden", bytes: 9_000)
        try f.file("Library/Caches/id_rsa", bytes: 9_000)
        try f.file("Applications/Sample.app/Contents/MacOS/huge", bytes: 9_000)
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/link.bin"),
            withDestinationURL: f.url("Documents/huge.bin"))

        let found = await LargeFiles(policy: f.policy).scan(threshold: 2_000)

        #expect(found.map(\.url.lastPathComponent) == ["a.bin", "crash.ips", "old.log"])
        #expect(found.map(\.category) == [.cache, .diagnostics, .logs])
        #expect(found.allSatisfy { $0.bytes >= 2_000 })
        #expect(found.first?.modified != nil)
        #expect(found.allSatisfy { !$0.url.path.contains("/Documents") })
    }

    @Test("Threshold boundary is included, limit caps the list, invalid input is empty")
    func boundaryAndLimit() async throws {
        let f = try Fixture()
        defer { f.remove() }

        try f.file("Library/Caches/a.bin", bytes: 2_000)
        try f.file("Library/Caches/b.bin", bytes: 3_000)
        try f.file("Library/Caches/c.bin", bytes: 1_999)

        let scanner = LargeFiles(policy: f.policy)
        let boundary = await scanner.scan(threshold: 2_000)
        #expect(boundary.map(\.url.lastPathComponent) == ["b.bin", "a.bin"])
        let lower = await scanner.scan(threshold: 1_999)
        #expect(lower.count == 3)
        let capped = await scanner.scan(threshold: 1, limit: 1)
        #expect(capped.map(\.url.lastPathComponent) == ["b.bin"])
        let invalid = await scanner.scan(threshold: 0)
        #expect(invalid.isEmpty)
    }
}
