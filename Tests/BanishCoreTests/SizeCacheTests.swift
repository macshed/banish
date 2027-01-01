import Testing
import Foundation
@testable import BanishCore

@Suite("Size cache")
struct SizeCacheTests {
    private func makeHome() -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        let home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-size-test-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func identity(_ inode: UInt64, modified: Int64 = 100) -> FileIdentity {
        FileIdentity(device: 1, inode: inode, birthSeconds: 1, birthNanos: 0,
                     modifiedSeconds: modified, modifiedNanos: 0, directory: true)
    }

    @Test("A size is remembered for the same app identity and ignored after it changes")
    func identityValidation() {
        let url = URL(fileURLWithPath: "/Applications/Foo.app")
        var cache = SizeCache.load(from: URL(fileURLWithPath: "/nonexistent/size-cache.json"))
        #expect(cache.isEmpty)

        cache = SizeCache.updated(cache, url: url, identity: identity(1), bytes: 1234)
        #expect(SizeCache.size(for: url, identity: identity(1), in: cache) == 1234)
        #expect(SizeCache.size(for: url, identity: identity(1, modified: 200), in: cache) == nil)
        #expect(SizeCache.size(for: url, identity: identity(2), in: cache) == nil)
        #expect(SizeCache.size(for: URL(fileURLWithPath: "/Applications/Bar.app"),
                              identity: identity(1), in: cache) == nil)
    }

    @Test("Cache round-trips through disk and a damaged file is ignored")
    func roundTrip() throws {
        let home = makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("Application Support/Banish/size-cache.json")
        var cache: [String: CachedSize] = [:]
        cache = SizeCache.updated(cache, url: URL(fileURLWithPath: "/Applications/A.app"),
                                  identity: identity(1), bytes: 10)
        cache = SizeCache.updated(cache, url: URL(fileURLWithPath: "/Applications/B.app"),
                                  identity: identity(2), bytes: 20)
        SizeCache.save(cache, to: file)
        #expect(SizeCache.load(from: file) == cache)

        try Data("{not json".utf8).write(to: file)
        #expect(SizeCache.load(from: file).isEmpty)
    }

    @Test("The cache is bounded")
    func bounded() {
        var cache: [String: CachedSize] = [:]
        for index in 0..<(SizeCache.limit + 5) {
            cache = SizeCache.updated(
                cache,
                url: URL(fileURLWithPath: String(format: "/Applications/App%04d.app", index)),
                identity: identity(UInt64(index)), bytes: Int64(index))
        }
        #expect(cache.count == SizeCache.limit)
        // The lowest-sorting paths were dropped, not the newest entries.
        #expect(cache["/Applications/App0000.app"] == nil)
        #expect(cache[String(format: "/Applications/App%04d.app", SizeCache.limit + 4)] != nil)
    }
}
