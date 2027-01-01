import Testing
import Foundation
@testable import BanishCore

/// A fake Mac inside a temp folder, shared by the reliability and edge-case suites.
/// Every path handed to the fake Trash is checked to be inside it; the real Trash,
/// the real home and real Applications are never touched.
struct ReliabilityFixture {
    let home: URL
    let policy: PathPolicy
    var trash: FakeTrashService { FakeTrashService(root: home) }
    let launch: RecordingLaunch

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-reliability-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/LaunchAgents", "Library/Containers",
                       "Library/Group Containers", "Library/Logs", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
        launch = RecordingLaunch(root: home)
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

    func container(
        _ path: String,
        id: String,
        file: String = ".com.apple.containermanagerd.metadata.plist"
    ) throws {
        try plist(path + "/" + file, ["MCMMetadataIdentifier": id])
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

struct FakeTrashService: TrashOperating {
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

final class RecordingLaunch: LaunchControlling, @unchecked Sendable {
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
