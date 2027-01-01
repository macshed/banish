import Testing
import Foundation
import Darwin
@testable import BanishCore

private func inode(_ url: URL) -> UInt64? {
    var info = stat()
    let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
        guard let path else { return -1 }
        return Darwin.lstat(path, &info)
    }
    return result == 0 ? UInt64(info.st_ino) : nil
}

private func allocatedBytes(_ url: URL) -> Int64? {
    var info = stat()
    let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
        guard let path else { return -1 }
        return Darwin.lstat(path, &info)
    }
    return result == 0 ? Int64(info.st_blocks) * 512 : nil
}

private func setPermissions(_ value: Int, _ url: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: value], ofItemAtPath: url.path)
}

@Suite("Unicode filenames")
struct UnicodeFilenameTests {
    @Test("Accented, emoji and CJK app and data names are discovered, matched, trashed and put back")
    func accentedEmojiCJK() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        let appPath = "Applications/Café ☕️.app"
        try f.app(appPath, id: "org.acme.cafe", name: "Café ☕️")
        try f.write("Library/Caches/org.acme.cafe/数据-🚀.log", "cache")
        try f.write("Library/Application Support/Café ☕️/notes.txt", "notes")
        try f.write("Library/Logs/org.acme.cafe/日志.txt", "log")

        let apps = try f.inventory()
        let app = try #require(apps.first { $0.bundleID == "org.acme.cafe" })
        #expect(app.url.lastPathComponent == "Café ☕️.app")
        #expect(app.name == "Café ☕️")

        let (_, scan) = try await f.scan("org.acme.cafe")
        let byCategory = Dictionary(uniqueKeysWithValues: scan.candidates.map { ($0.category, $0) })
        #expect(byCategory[.application]?.url.lastPathComponent == "Café ☕️.app")
        #expect(byCategory[.cache]?.url.lastPathComponent == "org.acme.cafe")
        #expect(byCategory[.cache]?.preselected == true)
        #expect(byCategory[.cache]?.bytes != nil)
        #expect(byCategory[.support]?.url.lastPathComponent == "Café ☕️")
        #expect(byCategory[.support]?.eligibility == .manual)
        #expect(byCategory[.support]?.preselected == false)
        #expect(byCategory[.logs]?.url.lastPathComponent == "org.acme.cafe")

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(!f.exists(appPath))
        #expect(f.exists("Trash/Café ☕️.app"))
        #expect(f.exists("Trash/org.acme.cafe/数据-🚀.log"))

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists(appPath + "/Contents/Info.plist"))
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.cafe/数据-🚀.log"), encoding: .utf8) == "cache")
        #expect(try String(contentsOf: f.url("Library/Application Support/Café ☕️/notes.txt"), encoding: .utf8) == "notes")
        #expect(f.exists("Library/Logs/org.acme.cafe/日志.txt"))
    }

    @Test("NFD app name still matches an NFC data folder by name, and exact identifiers ignore normalization")
    func normalization() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        let nfd = "Re\u{301}sume\u{301}.app"
        try f.app("Applications/" + nfd, id: "org.acme.resume", name: "Re\u{301}sume\u{301}")
        try f.write("Library/Caches/org.acme.resume/x", "cache")
        // Precomposed (NFC) folder name, decomposed (NFD) bundle name: Swift string equality is canonical.
        try f.write("Library/Application Support/Résumé/notes.txt", "notes")

        let apps = try f.inventory()
        let app = try #require(apps.first { $0.bundleID == "org.acme.resume" })
        #expect(app.name == "Résumé")
        #expect(app.url.lastPathComponent == nfd)

        let (_, scan) = try await f.scan("org.acme.resume")
        let byCategory = Dictionary(uniqueKeysWithValues: scan.candidates.map { ($0.category, $0) })
        #expect(byCategory[.cache]?.preselected == true)
        #expect(byCategory[.support]?.eligibility == .manual)
        #expect(byCategory[.support]?.preselected == false)
        #expect(byCategory[.support]?.url.lastPathComponent == "Résumé")

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Application Support/Résumé/notes.txt"))
        #expect(f.exists("Applications/" + nfd + "/Contents/Info.plist"))
    }

    @Test("A pure-CJK app matches a four-character CJK data folder by name only, never preselected")
    func cjkNameMatch() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/应用.app", id: "org.acme.cjk", name: "我的应用")
        try f.write("Library/Caches/org.acme.cjk/x", "cache")
        try f.write("Library/Application Support/我的应用/data", "mine")
        try f.write("Library/Application Support/我的应用的数据/other", "not mine")

        let (_, scan) = try await f.scan("org.acme.cjk")
        let names = Set(scan.candidates.map(\.url.lastPathComponent))
        #expect(names == ["应用.app", "org.acme.cjk", "我的应用"])
        let support = try #require(scan.candidates.first { $0.category == .support })
        #expect(support.eligibility == .manual)
        #expect(!support.preselected)
    }
}

@Suite("Long paths and spaces")
struct PathLengthTests {
    @Test("A deeply nested cache near PATH_MAX is measured, trashed and put back")
    func deeplyNested() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/Deep.app", id: "org.acme.deep", name: "Deep")
        let cache = f.url("Library/Caches/org.acme.deep")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)

        var deep = cache
        var depth = 0
        while deep.path.utf8.count < 900 {
            deep = deep.appendingPathComponent(String(format: "level-%03d-abcdef", depth))
            try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: false)
            depth += 1
        }
        let payload = deep.appendingPathComponent("payload.dat")
        // Stay under PATH_MAX (1024) including the file name.
        try #require(payload.path.utf8.count < 1024)
        try #require(depth >= 30)
        try Data(count: 64_000).write(to: payload)

        let (app, scan) = try await f.scan("org.acme.deep")
        let cacheCandidate = try #require(scan.candidates.first { $0.category == .cache })
        #expect((cacheCandidate.bytes ?? 0) >= 64_000)

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(!f.exists("Library/Caches/org.acme.deep"))
        #expect(f.exists("Trash/org.acme.deep"))
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(try Data(contentsOf: payload).count == 64_000)
    }

    @Test("An app and data folder with spaces round-trip intact")
    func spacesInPaths() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        let appPath = "Applications/My Long App Name.app"
        try f.app(appPath, id: "org.acme.spaces", name: "My Long App Name")
        try f.write("Library/Caches/org.acme.spaces/a b/c d.txt", "cache")
        try f.write("Library/Application Support/My Long App Name/with spaces.txt", "support")

        let (app, scan) = try await f.scan("org.acme.spaces")
        let support = try #require(scan.candidates.first { $0.category == .support })
        #expect(support.eligibility == .manual)
        #expect(!support.preselected)

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(f.exists("Trash/My Long App Name.app"))
        #expect(f.exists("Library/Application Support/My Long App Name/with spaces.txt"))

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.spaces/a b/c d.txt"), encoding: .utf8) == "cache")
        #expect(f.exists(appPath + "/Contents/Info.plist"))
    }
}

@Suite("Hard links")
struct HardLinkTests {
    @Test("A hard-linked pair inside one measured tree counts its bytes once")
    func hardLinksCountedOnce() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        let root = f.url("Library/Caches/org.acme.hard")
        let a = root.appendingPathComponent("a/original.dat")
        let b = root.appendingPathComponent("b/link.dat")
        try f.write("Library/Caches/org.acme.hard/a/original.dat", String(repeating: "x", count: 80_000))
        try FileManager.default.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: a, to: b)
        #expect(inode(a) == inode(b))

        // Measuring the hard-linked file on its own is refused; inside a tree it counts once.
        let one = try #require(allocatedBytes(a))
        #expect(throws: BanishError.self) { _ = try SizeCalculator.measure(a) }
        let measured = try SizeCalculator.measure(root)
        #expect(measured == one)
        #expect(measured < one * 2)
    }

    @Test("Trashing a folder containing one hard link keeps the other link and restores the original inode")
    func hardLinkInsideTrashedFolder() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        let keep = try f.write("Documents/keep.dat", String(repeating: "k", count: 10_000))
        let cache = f.url("Library/Caches/org.acme.hard")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let shared = cache.appendingPathComponent("shared.dat")
        try FileManager.default.linkItem(at: keep, to: shared)
        let originalInode = try #require(inode(shared))
        try f.app("Applications/Hard.app", id: "org.acme.hard", name: "Hard")

        let (app, scan) = try await f.scan("org.acme.hard")
        let candidate = try #require(scan.candidates.first { $0.category == .cache })
        #expect((candidate.bytes ?? 0) >= 10_000)

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        // The link outside the app's data is untouched by moving the folder.
        #expect(try String(contentsOf: keep, encoding: .utf8) == String(repeating: "k", count: 10_000))
        #expect(inode(keep) == originalInode)

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(try String(contentsOf: shared, encoding: .utf8) == String(repeating: "k", count: 10_000))
        #expect(inode(shared) == originalInode)
        #expect(inode(keep) == originalInode)
    }

    @Test("A top-level hard-linked cache file is not offered or moved; both links stay")
    func topLevelHardLinkRefused() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        let keep = try f.write("Documents/keep.dat", "keep")
        let cacheFile = f.url("Library/Caches/org.acme.hard")
        try FileManager.default.linkItem(at: keep, to: cacheFile)
        try f.app("Applications/Hard.app", id: "org.acme.hard", name: "Hard")

        let (app, scan) = try await f.scan("org.acme.hard")
        #expect(scan.candidates.map(\.url.lastPathComponent) == ["Hard.app"])
        #expect(scan.warnings.contains { $0.contains("Caches") })

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.map(\.outcome) == [.moved])
        #expect(f.exists("Library/Caches/org.acme.hard"))
        #expect(try String(contentsOf: keep, encoding: .utf8) == "keep")
        #expect(try String(contentsOf: cacheFile, encoding: .utf8) == "keep")
    }
}

@Suite("Symlinks")
struct SymlinkEdgeTests {
    @Test("Symlinked app stubs in Applications are not offered")
    func symlinkedAppsSkipped() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/Real.app", id: "org.acme.real", name: "Real")
        try f.app("Elsewhere/Outside.app", id: "org.acme.outside", name: "Outside")
        try FileManager.default.createSymbolicLink(
            at: f.url("Applications/Outside Alias.app"), withDestinationURL: f.url("Elsewhere/Outside.app"))
        try FileManager.default.createSymbolicLink(
            at: f.url("Applications/Real Alias.app"), withDestinationURL: f.url("Applications/Real.app"))

        let inventory = try AppDiscovery(policy: f.policy).load()
        #expect(inventory.apps.map(\.bundleID) == ["org.acme.real"])
        #expect(inventory.apps.map(\.url.lastPathComponent) == ["Real.app"])
    }

    @Test("A symlinked cache folder is never followed or trashed; its target stays")
    func symlinkedCacheNotTrashed() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Documents/precious/keep.txt", "keep")
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/org.acme.a"), withDestinationURL: f.url("Documents/precious"))

        let (app, scan) = try await f.scan("org.acme.a")
        #expect(scan.candidates.map(\.url.lastPathComponent) == ["A.app"])
        #expect(scan.warnings.contains { $0.contains("Caches") })

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        #expect(entry.items.map(\.outcome) == [.moved])
        #expect(try String(contentsOf: f.url("Documents/precious/keep.txt"), encoding: .utf8) == "keep")
        #expect(FileManager.default.fileExists(atPath: f.url("Library/Caches/org.acme.a").path))
    }

    @Test("A symlink inside a data folder is not followed when measuring and its target survives removal")
    func symlinkInsideDataFolderNotFollowed() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/own.dat", String(repeating: "o", count: 8_000))
        try f.write("Documents/big/blob.dat", String(repeating: "b", count: 500_000))
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/org.acme.a/escape"), withDestinationURL: f.url("Documents/big"))

        let (app, scan) = try await f.scan("org.acme.a")
        let cache = try #require(scan.candidates.first { $0.category == .cache })
        let bytes = try #require(cache.bytes)
        #expect(bytes >= 8_000)
        #expect(bytes < 200_000)

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(try Data(contentsOf: f.url("Documents/big/blob.dat")).count == 500_000)
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(try Data(contentsOf: f.url("Documents/big/blob.dat")).count == 500_000)
        #expect(f.exists("Library/Caches/org.acme.a/own.dat"))
    }
}

@Suite("Inaccessible files and folders")
struct PermissionTests {
    @Test("A chmod-000 cache folder is sized from what is readable and an unreadable data folder does not crash")
    func unreadableFolders() async throws {
        guard getuid() != 0 else { return } // root ignores permissions; nothing to test
        let f = try ReliabilityFixture(); defer { f.remove() }
        let partial = f.url("Library/Caches/org.acme.locked")
        let unreadable = f.url("Library/Logs/org.acme.locked")
        defer {
            try? setPermissions(0o755, partial.appendingPathComponent("locked"))
            try? setPermissions(0o755, unreadable)
        }

        try f.app("Applications/Locked.app", id: "org.acme.locked", name: "Locked")
        try f.write("Library/Caches/org.acme.locked/readable.dat", String(repeating: "r", count: 40_000))
        try f.write("Library/Caches/org.acme.locked/locked/secret.dat", String(repeating: "s", count: 50_000))
        try f.write("Library/Logs/org.acme.locked/secret.log", String(repeating: "l", count: 40_000))
        try setPermissions(0o000, partial.appendingPathComponent("locked"))
        try setPermissions(0o000, unreadable)

        let (app, scan) = try await f.scan("org.acme.locked")
        let cache = try #require(scan.candidates.first { $0.category == .cache })
        let partialBytes = try #require(cache.bytes)
        #expect(partialBytes >= 40_000)
        #expect(partialBytes < 90_000)
        let logs = try #require(scan.candidates.first { $0.category == .logs })
        #expect(logs.bytes == nil)

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        let outcomes = Dictionary(uniqueKeysWithValues: entry.items.map { ($0.category, $0.outcome) })
        #expect(outcomes[.application] == .moved)
        #expect(outcomes[.cache] == .moved)
        // An unreadable top-level folder cannot be pinned: it is reported, not crashed on.
        #expect(outcomes[.logs] == .failed)
        #expect(FileManager.default.fileExists(atPath: unreadable.path))

        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Caches/org.acme.locked/readable.dat"))
        #expect(f.exists("Applications/Locked.app/Contents/Info.plist"))
        // Once readable again, the untouched log folder is still there with its content.
        try setPermissions(0o755, unreadable)
        #expect(f.exists("Library/Logs/org.acme.locked/secret.log"))
    }
}

@Suite("Weird filenames")
struct WeirdFilenameTests {
    @Test("Control characters, quotes, dashes and spaces inside data folders round-trip")
    func weirdNamesInFolder() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/Weird.app", id: "org.acme.weird", name: "Weird")
        let names = ["new\nline", "tab\tfile", "-leading-dash", "quote'\"name", " leading space", "trailing space "]
        for name in names {
            try f.write("Library/Logs/org.acme.weird/" + name, "data:" + name)
        }
        try f.write("Library/Logs/org.acme.weird/\\backslash\\", "slash")

        let (app, scan) = try await f.scan("org.acme.weird")
        let logs = try #require(scan.candidates.first { $0.category == .logs })
        #expect((logs.bytes ?? 0) > 0)

        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        for name in names {
            #expect(try String(contentsOf: f.url("Library/Logs/org.acme.weird/" + name), encoding: .utf8) == "data:" + name)
        }
        #expect(f.exists("Library/Logs/org.acme.weird/\\backslash\\"))
    }

    @Test("Invalid UTF-8 byte names cannot be created on APFS; if the OS refuses, skip")
    func invalidUTF8Bytes() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/Bytes.app", id: "org.acme.bytes", name: "Bytes")
        // A exact-ID cache folder alongside a raw-byte name with no valid UTF-8 interpretation.
        try f.write("Library/Caches/org.acme.bytes/x", "cache")
        let rawName: [UInt8] = [0xFF, 0xFE, UInt8(ascii: "b"), UInt8(ascii: "a"), UInt8(ascii: "d")]
        let rawPath = Array(f.url("Library/Caches/").path.utf8) + [UInt8(ascii: "/")] + rawName + [0]
        let fd: Int32 = rawPath.withUnsafeBufferPointer { buffer in
            let path = UnsafeRawPointer(buffer.baseAddress!).assumingMemoryBound(to: CChar.self)
            return open(path, O_CREAT | O_WRONLY | O_EXCL, mode_t(0o644))
        }
        guard fd >= 0 else {
            // APFS rejects names that are not valid UTF-8 (EILSEQ on this OS); nothing to exercise.
            return
        }
        close(fd)

        let (app, scan) = try await f.scan("org.acme.bytes")
        #expect(scan.candidates.contains { $0.category == .cache && $0.preselected })
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.filter(\.preselected).map(\.id)), isRunning: { false })
        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Applications/Bytes.app/Contents/Info.plist"))
    }
}

@Suite("Banish protects itself")
struct SelfProtectionTests {
    @Test("Banish.app placed in a fixture Applications folder is protected and never scanned or moved")
    func banishAppProtected() async throws {
        let f = try ReliabilityFixture(); defer { f.remove() }
        try f.app("Applications/Banish.app", id: "org.example.banish", name: "Banish")
        try f.app("Applications/Vendor/BANISH.APP", id: "org.example.banish.two", name: "Banish Two")
        try f.write("Library/Caches/org.example.banish/x", "cache")

        let apps = try f.inventory()
        let direct = try #require(apps.first { $0.url.lastPathComponent == "Banish.app" })
        let vendor = try #require(apps.first { $0.bundleID == "org.example.banish.two" })
        #expect(direct.protected)
        #expect(vendor.protected)

        let scanner = FootprintScanner(policy: f.policy)
        await #expect(throws: BanishError.self) {
            _ = try await scanner.scan(direct, inventory: apps)
        }
        await #expect(throws: BanishError.self) {
            _ = try await f.coordinator().execute(
                app: direct, candidates: [], selection: [], isRunning: { false })
        }
        #expect(f.exists("Applications/Banish.app/Contents/Info.plist"))
        #expect(f.exists("Library/Caches/org.example.banish/x"))
    }
}
