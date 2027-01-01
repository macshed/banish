import Testing
import Foundation
import Darwin
@testable import BanishCore

@Suite("Size measurement with getattrlistbulk")
struct SizeMeasurementTests {
    private func makeHome() -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        let home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-size-test-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func lstatInfo(_ url: URL) -> stat? {
        var info = stat()
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.lstat(path, &info)
        }
        return result == 0 ? info : nil
    }

    /// The same measurement done independently with lstat, for comparison.
    private func expectedBytes(_ root: URL) -> Int64 {
        var total: Int64 = 0
        var seen = Set<UInt64>()

        func walk(_ url: URL) {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [])) ?? []
            for item in items {
                guard let info = lstatInfo(item) else { continue }
                let type = info.st_mode & S_IFMT
                if type == S_IFDIR {
                    walk(item)
                } else if type == S_IFREG {
                    if info.st_nlink > 1, !seen.insert(UInt64(info.st_ino)).inserted { continue }
                    total += Int64(info.st_blocks) * 512
                }
            }
        }

        if let rootInfo = lstatInfo(root), (rootInfo.st_mode & S_IFMT) == S_IFREG {
            return Int64(rootInfo.st_blocks) * 512
        }
        walk(root)
        return total
    }

    @Test("Nested folders, empty files, hard links and symlinks match lstat blocks")
    func nestedTree() throws {
        let home = makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let tree = home.appendingPathComponent("tree")
        let nested = tree.appendingPathComponent("a folder/with deep/子")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data(count: 10_000).write(to: tree.appendingPathComponent("a file"))
        try Data(count: 1_234).write(to: tree.appendingPathComponent("a folder/b"))
        try Data().write(to: tree.appendingPathComponent("a folder/with deep/empty"))
        try Data(count: 77_777).write(to: nested.appendingPathComponent("c.dat"))
        try FileManager.default.linkItem(
            at: tree.appendingPathComponent("a file"),
            to: tree.appendingPathComponent("a folder/hard link"))
        try FileManager.default.createSymbolicLink(
            at: tree.appendingPathComponent("link"), withDestinationURL: tree)
        try FileManager.default.createSymbolicLink(
            at: tree.appendingPathComponent("a folder/file link"),
            withDestinationURL: tree.appendingPathComponent("a file"))

        let measured = try SizeCalculator.measure(tree)
        #expect(measured == expectedBytes(tree))
        #expect(measured >= 10_000 + 1_234 + 77_777)
    }

    @Test("An empty folder and a single file are measured correctly")
    func singleItems() throws {
        let home = makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let empty = home.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        #expect(try SizeCalculator.measure(empty) == 0)

        let file = home.appendingPathComponent("file")
        try Data(count: 20_000).write(to: file)
        let info = try #require(lstatInfo(file))
        #expect(try SizeCalculator.measure(file) == Int64(info.st_blocks) * 512)
    }

    @Test("A symlink to a large folder is never followed")
    func symlinkNotFollowed() throws {
        let home = makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let outside = home.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data(count: 500_000).write(to: outside.appendingPathComponent("big"))

        let tree = home.appendingPathComponent("tree")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try Data(count: 4_000).write(to: tree.appendingPathComponent("own"))
        try FileManager.default.createSymbolicLink(
            at: tree.appendingPathComponent("escape"), withDestinationURL: outside)

        let measured = try SizeCalculator.measure(tree)
        #expect(measured == expectedBytes(tree))
        #expect(measured == Int64((try #require(lstatInfo(tree.appendingPathComponent("own")))).st_blocks) * 512)
    }

    @Test("An unreadable folder throws only when nothing could be measured")
    func unreadableFolders() throws {
        guard getuid() != 0 else { return }
        let home = makeHome(); defer {
            for path in ["locked", "tree/locked"] {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o755],
                    ofItemAtPath: home.appendingPathComponent(path).path)
            }
            try? FileManager.default.removeItem(at: home)
        }
        let locked = home.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)

        #expect(throws: BanishError.self) {
            try SizeCalculator.measure(locked)
        }

        // A readable file next to an unreadable subfolder yields the readable part.
        let tree = home.appendingPathComponent("tree")
        let inner = tree.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: inner.path)
        let file = tree.appendingPathComponent("readable")
        try Data(count: 8_000).write(to: file)

        let expected = Int64((try #require(lstatInfo(file))).st_blocks) * 512
        #expect(try SizeCalculator.measure(tree) == expected)
    }
}
