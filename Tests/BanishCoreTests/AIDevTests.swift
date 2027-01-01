import Testing
import Foundation
@testable import BanishCore

private struct AIDevFixture {
    let home: URL

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-aidev-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/Logs", "Library/Containers",
                       "Library/Developer", "Library/Google", "Documents", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        // A real user defaults key must never leak into the known-location scan.
        UserDefaults.standard.removeObject(forKey: AIModels.defaultsKey)
    }

    func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    @discardableResult
    func file(_ path: String, bytes: Int = 1_000) throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: file)
        return file
    }

    func app(_ path: String, id: String, name: String) throws {
        let plist = url(path + "/Contents/Info.plist")
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name], format: .xml, options: 0
        ).write(to: plist)
    }

    func installedApp(_ name: String, _ bundleID: String) throws -> InstalledApp {
        InstalledApp(
            name: name, bundleID: bundleID, version: "1.0",
            url: home.appendingPathComponent("Applications/\(name).app"),
            bytes: nil, protected: false, identity: try FileSafety.identity(home),
            helperIDs: [], names: [name], lastUsed: nil)
    }

    func remove() {
        UserDefaults.standard.removeObject(forKey: AIModels.defaultsKey)
        try? FileManager.default.removeItem(at: home)
    }
}

@Suite("AI model detection (read-only)")
struct AIModelsTests {
    @Test("Known locations are grouped by kind, measured, and attributed to installed apps")
    func knownLocations() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let apps = f.url("Applications")
        try f.app("Applications/Ollama.app", id: "com.electron.ollama", name: "Ollama")
        try f.app("Applications/LM Studio.app", id: "ai.elementlabs.lmstudio", name: "LM Studio")
        try f.file(".ollama/models/blobs/sha256-abc", bytes: 100_000)
        try f.file(".ollama/models/manifests/registry.ollama.ai/library/llama3/latest", bytes: 2_000)
        try f.file(".cache/huggingface/hub/models--mlx-community--Tiny/model.safetensors", bytes: 200_000)
        try f.file(".cache/huggingface/hub/models--mlx-community--Tiny/config.json", bytes: 500)
        try f.file(".cache/huggingface/hub/models--meta-llama--Llama/blob.bin", bytes: 300_000)
        try f.file(".lmstudio/models/lmstudio-community/Foo.gguf", bytes: 150_000)
        try f.file(".lmstudio/models/lmstudio-community/Foo.gguf.part", bytes: 10_000)
        try f.file("Library/Caches/mlx/models/weights.bin", bytes: 80_000)
        try f.file("jan/models/tiny/model.gguf", bytes: 50_000)
        try f.file("Library/Application Support/nomic.ai/GPT4All/gpt4all-model.bin", bytes: 60_000)
        try f.file("Library/Application Support/Jan/data/models/jan-x/weights.bin", bytes: 70_000)
        try f.file(".lmstudio/bin/runtime.bin", bytes: 20_000)

        // A symlink inside a model folder must not be followed or counted.
        let outside = f.url("outside-secret")
        try f.file("outside-secret/big.bin", bytes: 9_000_000)
        try FileManager.default.createSymbolicLink(
            at: f.url(".cache/huggingface/hub/models--meta-llama--Llama/link"), withDestinationURL: outside)

        let scan = try await AIModels.scan(home: f.home, applicationRoots: [apps])
        let byPath = Dictionary(uniqueKeysWithValues: scan.groups.map { ($0.path.path, $0) })

        let ollama = try #require(byPath[f.url(".ollama/models").path])
        #expect(ollama.kind == .ollama)
        #expect(ollama.name == "Ollama models")
        #expect(ollama.fileCount == 2)
        #expect(ollama.bytes >= 102_000)
        #expect(ollama.usedBy == ["Ollama"])

        let mlxCommunity = try #require(byPath[f.url(".cache/huggingface/hub/models--mlx-community--Tiny").path])
        #expect(mlxCommunity.kind == .mlx)
        #expect(mlxCommunity.usedBy == [AIModels.sharedUseLabel])
        #expect(mlxCommunity.isShared)

        let llama = try #require(byPath[f.url(".cache/huggingface/hub/models--meta-llama--Llama").path])
        #expect(llama.kind == .huggingFace)
        #expect(llama.fileCount == 1)
        #expect(llama.bytes < 1_000_000, "the symlink target outside the folder must not be counted")

        let lmStudio = try #require(byPath[f.url(".lmstudio/models/lmstudio-community").path])
        #expect(lmStudio.kind == .lmStudio)
        #expect(lmStudio.incomplete)
        #expect(lmStudio.incompleteCount == 1)
        #expect(lmStudio.containsGGUF)
        #expect(lmStudio.usedBy == ["LM Studio"])
        #expect(!lmStudio.isShared)

        let bin = try #require(byPath[f.url(".lmstudio/bin").path])
        #expect(bin.kind == .other)

        let mlxCache = try #require(byPath[f.url("Library/Caches/mlx/models").path])
        #expect(mlxCache.kind == .mlx)

        let gpt = try #require(byPath[f.url("Library/Application Support/nomic.ai/GPT4All").path])
        #expect(gpt.kind == .gpt4all)
        #expect(gpt.usedBy.isEmpty, "GPT4All is not installed")

        #expect(byPath[f.url("jan/models").path]?.kind == .jan)
        #expect(byPath[f.url("Library/Application Support/Jan/data/models/jan-x").path]?.kind == .jan)
        #expect(byPath[outside.path] == nil)

        #expect(scan.groups.map(\.bytes) == scan.groups.map(\.bytes).sorted(by: >))
        #expect(scan.totalBytes >= 900_000)
    }

    @Test("Incomplete downloads and duplicate files across custom folders are reported")
    func customDirectoriesIncompleteAndDuplicates() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let first = f.url("custom/a")
        let second = f.url("custom/b")
        try f.file("custom/a/model.gguf", bytes: 12_000)
        try f.file("custom/a/model.gguf.download", bytes: 3_000)
        try f.file("custom/a/tiny.gguf.tmp", bytes: 100)
        try f.file("custom/b/model.gguf", bytes: 12_000)
        try f.file("custom/b/other.gguf", bytes: 5_000)
        try f.file("custom/b/incomplete-thing.bin", bytes: 200)
        try f.file("custom/b/-partial", bytes: 100)

        let scan = try await AIModels.scan(
            modelDirectories: [f.url("custom")], home: f.home, applicationRoots: [])
        #expect(scan.groups.map(\.kind) == [.gguf, .gguf])
        let a = try #require(scan.groups.first { $0.path.path == first.path })
        #expect(a.incomplete)
        #expect(a.incompleteCount == 2)
        #expect(a.containsGGUF)
        #expect(a.fileCount == 3)
        let b = try #require(scan.groups.first { $0.path.path == second.path })
        #expect(b.incompleteCount == 2)

        let duplicate = try #require(scan.duplicates.first { $0.name == "model.gguf" })
        #expect(duplicate.bytes == 12_000)
        #expect(Set(duplicate.groupPaths.map(\.path)) == [first.path, second.path])
        #expect(scan.duplicates.count == 1)
    }

    @Test("A loose .gguf file in a model directory is its own group")
    func looseGGUF() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        try f.file("custom/loose.gguf", bytes: 8_000)
        try f.file("custom/notes.txt", bytes: 50)
        let scan = try await AIModels.scan(modelDirectories: [f.url("custom")], home: f.home, applicationRoots: [])
        #expect(scan.groups.map(\.name) == ["loose.gguf"])
        #expect(scan.groups.first?.kind == .gguf)
    }

    @Test("Symlinked model roots and unreadable folders are skipped gracefully")
    func symlinkedRootAndUnreadable() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let real = f.url("elsewhere/real-models")
        try f.file("elsewhere/real-models/big.bin", bytes: 50_000)
        try FileManager.default.createDirectory(at: f.url("custom"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: f.url("custom/link"), withDestinationURL: real)
        try f.file("custom/ok/a.bin", bytes: 4_000)
        let locked = f.url("custom/locked")
        try f.file("custom/locked/secret.bin", bytes: 7_000)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let scan = try await AIModels.scan(modelDirectories: [f.url("custom")], home: f.home, applicationRoots: [])
        #expect(scan.groups.map(\.name) == ["ok"])
        #expect(scan.groups.first?.bytes ?? 0 >= 4_000)

        // A root that is itself a symlink is not followed.
        let linkedRoot = f.url("custom-link")
        try FileManager.default.createSymbolicLink(at: linkedRoot, withDestinationURL: real)
        let second = try await AIModels.scan(modelDirectories: [linkedRoot], home: f.home, applicationRoots: [])
        #expect(second.groups.isEmpty)
    }

    @Test("User model folders come from banish.modelDirectories defaults")
    func configuredDirectories() throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let suite = "banish.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["relative/path", "/", f.home.path, "/Volumes/Models/AI"], forKey: AIModels.defaultsKey)
        let urls = AIModels.configuredLocations(home: f.home, defaults: defaults)
        #expect(urls.map(\.path) == ["/Volumes/Models/AI"])
    }

    @Test("OrphanScanner never lists model storage outside the approved roots")
    func orphanScannerIgnoresModelDirs() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        try f.file(".ollama/models/blobs/sha256-abc", bytes: 30_000)
        try f.file(".lmstudio/models/org/model.gguf", bytes: 10_000)
        try f.file(".cache/huggingface/hub/models--x--y/weights.bin", bytes: 10_000)
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        let result = await OrphanScanner(policy: policy).scan(
            installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        #expect(result.candidates.isEmpty)
        for group in try await AIModels.scan(home: f.home, applicationRoots: [f.url("Applications")]).groups {
            #expect(policy.isNeverRemovablePath(group.path), "\(group.path.path)")
            let candidate = Candidate(
                url: group.path, category: .cache, confidence: .high, eligibility: .standard,
                reason: "test", bytes: 1, identity: try FileSafety.identity(group.path),
                rootIdentity: try FileSafety.identity(group.path.deletingLastPathComponent()),
                bundleID: "org.example.ai", appURL: group.path, source: .orphan)
            #expect(throws: BanishError.self) { _ = try policy.validate(candidate) }
        }
    }
}

@Suite("Developer data detection (read-only)")
struct DeveloperDataTests {
    @Test("Profiles report sizes, never offer removal, and skip Documents")
    func profiles() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        try f.file("Library/Developer/Xcode/DerivedData/App-abc/Build/out.o", bytes: 40_000)
        try f.file("Library/Developer/Xcode/Archives/2026/App.xcarchive/Info.plist", bytes: 2_000)
        try f.file("Library/Developer/CoreSimulator/Devices/UDID/data.img", bytes: 90_000)
        try f.file("Library/Application Support/Code/User/settings.json", bytes: 1_000)
        try f.file(".vscode/extensions/ms-python/out.js", bytes: 5_000)
        try f.file(".orbstack/data.img", bytes: 70_000)
        try f.file("Library/Containers/com.docker.docker/Data/data.img", bytes: 60_000)
        try f.file("Library/Application Support/JetBrains/IntelliJIdea2026.1/options/x.xml", bytes: 3_000)
        try f.file("Library/Caches/JetBrains/IntelliJIdea2026.1/index.bin", bytes: 8_000)
        try f.file("Library/Logs/JetBrains/idea.log", bytes: 1_500)
        try f.file("Library/Application Support/Google/AndroidStudio2026.1/settings.xml", bytes: 4_000)
        try f.file("Library/Application Support/Steam/steamapps/common/Game/game.bin", bytes: 20_000)
        try f.file("Documents/Parallels/MyVM.pvm/disk.hdd", bytes: 900_000)
        try f.file("Library/CloudStorage/Dropbox/work/file.txt", bytes: 900_000)
        try f.file("Library/Application Support/discord/Cache/data.bin", bytes: 11_000)

        let apps = [
            try f.installedApp("Xcode", "com.apple.dt.Xcode"),
            try f.installedApp("Visual Studio Code", "com.microsoft.VSCode"),
            try f.installedApp("OrbStack", "dev.orbstack.OrbStack"),
            try f.installedApp("Docker", "com.docker.docker"),
            try f.installedApp("IntelliJ IDEA", "com.jetbrains.intellij"),
            try f.installedApp("Android Studio", "com.google.android.studio"),
            try f.installedApp("Steam", "com.valve.steam"),
            try f.installedApp("Parallels Desktop", "com.parallels.desktop.console"),
            try f.installedApp("Discord", "com.hnc.Discord"),
        ]

        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        let groups = await DeveloperData.scan(policy: policy, installedApps: apps)
        let paths = Set(groups.map(\.path.path))

        #expect(groups.allSatisfy { !$0.removable })
        #expect(groups.allSatisfy { $0.bytes > 0 })
        #expect(groups.map(\.bytes) == groups.map(\.bytes).sorted(by: >))
        #expect(paths.contains(f.url("Library/Developer/Xcode/DerivedData").path))
        #expect(paths.contains(f.url("Library/Developer/Xcode/Archives").path))
        #expect(paths.contains(f.url("Library/Developer/CoreSimulator/Devices").path))
        #expect(paths.contains(f.url("Library/Application Support/Code").path))
        #expect(paths.contains(f.url(".vscode/extensions").path))
        #expect(paths.contains(f.url(".orbstack").path))
        #expect(paths.contains(f.url("Library/Containers/com.docker.docker/Data").path))
        #expect(paths.contains(f.url("Library/Application Support/JetBrains/IntelliJIdea2026.1").path))
        #expect(paths.contains(f.url("Library/Caches/JetBrains/IntelliJIdea2026.1").path))
        #expect(paths.contains(f.url("Library/Logs/JetBrains").path))
        #expect(paths.contains(f.url("Library/Application Support/Google/AndroidStudio2026.1").path))
        #expect(paths.contains(f.url("Library/Application Support/Steam").path))
        #expect(paths.contains(f.url("Library/Application Support/discord").path))

        // Documents and CloudStorage are never read or listed; Parallels has no profile.
        #expect(groups.allSatisfy { !$0.path.path.hasPrefix(f.url("Documents").path) })
        #expect(groups.allSatisfy { !$0.path.path.contains("Parallels") })
        #expect(groups.allSatisfy { !$0.path.path.contains("CloudStorage") })

        let derived = try #require(groups.first { $0.path.path == f.url("Library/Developer/Xcode/DerivedData").path })
        #expect(derived.kind == .derivedData)
        #expect(derived.ownerAppName == "Xcode")
        #expect(derived.ownerBundleID == "com.apple.dt.Xcode")

        let extensions = try #require(groups.first { $0.path.path == f.url(".vscode/extensions").path })
        #expect(extensions.kind == .extensions)
        #expect(extensions.ownerAppName == "Visual Studio Code")

        let simulator = try #require(groups.first { $0.path.path == f.url("Library/Developer/CoreSimulator/Devices").path })
        #expect(simulator.kind == .simulators)

        // Matched by name when the bundle ID is unknown.
        try f.file("Library/Application Support/Cursor/User/settings.json", bytes: 2_000)
        let byName = await DeveloperData.scan(
            policy: policy, installedApps: [try f.installedApp("Cursor", "com.example.renamed")])
        #expect(byName.contains { $0.path.path == f.url("Library/Application Support/Cursor").path })
    }

    @Test("Unknown apps and symlinked data folders yield nothing")
    func unknownAndSymlinked() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        let none = await DeveloperData.scan(policy: policy, installedApps: [try f.installedApp("Mystery", "org.example.mystery")])
        #expect(none.isEmpty)

        let real = f.url("elsewhere/code")
        try f.file("elsewhere/code/User/settings.json", bytes: 500)
        try FileManager.default.createDirectory(at: f.url("Library/Application Support"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Application Support/Code"), withDestinationURL: real)
        let linked = await DeveloperData.scan(policy: policy, installedApps: [try f.installedApp("Visual Studio Code", "com.microsoft.VSCode")])
        #expect(linked.isEmpty)
    }

    @Test("Developer and AI detection code exposes no remove or trash call")
    func noRemovalAPI() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for name in ["DeveloperData.swift", "AIModels.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent("Sources/BanishCore/\(name)"), encoding: .utf8).lowercased()
            for forbidden in ["trash(", "removeitem", "operationcoordinator", "filemanager.default.trash", "func remove", "func trash"] {
                #expect(!source.contains(forbidden), "\(name) contains \(forbidden)")
            }
        }
    }
}

@Suite("Never-removable additions and protected content")
struct ProtectedContentTests {
    @Test("Developer, tool and model folders are never removable and fail validation")
    func neverRemovable() throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        let paths = [
            "Library/Developer/Xcode/DerivedData/x",
            "Library/Developer/CoreSimulator/Devices/x",
            "Library/CloudStorage/Dropbox/x",
            "Library/Application Support/Steam/x",
            ".vscode/extensions/x",
            ".cache/huggingface/hub/x",
            ".ollama/models/x",
            ".lmstudio/models/x",
            "jan/models/x",
            ".orbstack/x",
        ]
        for path in paths {
            let file = try f.file(path, bytes: 100)
            #expect(policy.isNeverRemovablePath(file), "\(path)")
            let candidate = Candidate(
                url: file, category: .cache, confidence: .high, eligibility: .standard,
                reason: "test", bytes: 1, identity: try FileSafety.identity(file),
                rootIdentity: try FileSafety.identity(file.deletingLastPathComponent()),
                bundleID: "org.example.x", appURL: file)
            #expect(throws: BanishError.self) { _ = try policy.validate(candidate) }
        }
        // Ordinary Library data is unaffected.
        let normal = try f.file("Library/Caches/a.bin")
        #expect(!policy.isNeverRemovablePath(normal))
        #expect(try policy.authorizedRoot(for: normal, category: .cache).path == f.url("Library/Caches").path)
    }

    @Test("A symlinked parent leading to a never-removable folder is refused, not followed")
    func symlinkedParent() throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        let real = f.url("Library/Developer/Xcode/DerivedData/thing")
        try f.file("Library/Developer/Xcode/DerivedData/thing/file.o", bytes: 100)
        let link = f.url("Library/Caches/org.example.link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: f.url("Library/Developer/Xcode/DerivedData"))
        let sneaky = link.appendingPathComponent("thing")

        let candidate = Candidate(
            url: sneaky, category: .cache, confidence: .high, eligibility: .standard,
            reason: "test", bytes: 1, identity: try FileSafety.identity(sneaky),
            rootIdentity: try FileSafety.identity(f.url("Library/Caches")),
            bundleID: "org.example.link", appURL: sneaky)
        #expect(throws: BanishError.self) { _ = try policy.validate(candidate) }
        #expect(FileManager.default.fileExists(atPath: real.path))
    }

    @Test("Protected content is detected from direct children only, never through symlinks")
    func protectedContent() throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])

        for (index, marker) in [".git", ".env", ".env.local", "id_rsa", "id_rsa.pub", "dev.p12",
                                "profile.mobileprovision", "server.pem", "private.key"].enumerated() {
            let dir = f.url("case-\(index)")
            try f.file("case-\(index)/\(marker)", bytes: 10)
            #expect(policy.containsProtectedContent(dir), "\(marker)")
        }

        try f.file("plain/notes.txt", bytes: 10)
        try f.file("plain/data.json", bytes: 10)
        try f.file("plain/.gitignore", bytes: 10)
        #expect(!policy.containsProtectedContent(f.url("plain")))

        // Only direct children are checked.
        try f.file("deep/sub/.git/config", bytes: 10)
        #expect(!policy.containsProtectedContent(f.url("deep")))

        // A protected-named file on its own counts.
        try f.file("solo/.env", bytes: 10)
        #expect(policy.containsProtectedContent(f.url("solo/.env")))
        #expect(policy.containsProtectedContent(f.url("plain/notes.txt")) == false)

        // Symlinks are not followed.
        let target = f.url("target")
        try f.file("target/.git/config", bytes: 10)
        try FileManager.default.createSymbolicLink(at: f.url("linkdir"), withDestinationURL: target)
        #expect(!policy.containsProtectedContent(f.url("linkdir")))

        // Missing paths are handled gracefully.
        #expect(!policy.containsProtectedContent(f.url("does-not-exist")))
    }

    @Test("Only the first 200 direct entries are inspected")
    func entryLimit() throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        #expect(PathPolicy.protectedContentEntryLimit == 200)
        let dir = f.url("many")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for index in 0..<210 {
            _ = FileManager.default.createFile(atPath: dir.appendingPathComponent(String(format: "f%03d", index)).path, contents: Data())
        }
        _ = FileManager.default.createFile(atPath: dir.appendingPathComponent("zzz.key").path, contents: Data())
        // readdir order is not alphabetical, so check the limit itself deterministically.
        #expect(policy.containsProtectedContent(dir, limit: 1000))
        #expect(!policy.containsProtectedContent(dir, limit: 0))
    }

    @Test("FootprintScanner blocks a matched folder that holds a repo or key, and leaves normal ones alone")
    func footprintScannerBlocksProtectedFolders() async throws {
        let f = try AIDevFixture(); defer { f.remove() }
        let policy = PathPolicy(home: f.home, applicationRoots: [f.url("Applications")])
        try f.app("Applications/Repo.app", id: "org.acme.repo", name: "Repo")
        try f.file("Library/Application Support/org.acme.repo/.git/config", bytes: 100)
        try f.file("Library/Application Support/org.acme.repo/README.md", bytes: 100)
        try f.app("Applications/Keyed.app", id: "org.acme.keyed", name: "Keyed")
        try f.file("Library/Caches/org.acme.keyed/id_rsa", bytes: 100)
        try f.app("Applications/Plain.app", id: "org.acme.plain", name: "Plain")
        try f.file("Library/Application Support/org.acme.plain/settings.json", bytes: 100)
        try f.file("Library/Caches/org.acme.plain/cache.bin", bytes: 100)

        let all = try AppDiscovery(policy: policy).load().apps
        let scanner = FootprintScanner(policy: policy)

        let repo = try #require(all.first { $0.bundleID == "org.acme.repo" })
        let repoResult = try await scanner.scan(repo, inventory: all)
        let support = try #require(repoResult.candidates.first {
            $0.url.path == f.url("Library/Application Support/org.acme.repo").path
        })
        #expect(support.eligibility == .blocked)
        #expect(support.reason == "Contains protected files (.git, keys or credentials), so it stays.")
        #expect(!support.preselected)
        // The app bundle itself is untouched by the content check.
        let repoApp = try #require(repoResult.candidates.first { $0.category == .application })
        #expect(repoApp.eligibility == .standard)

        let keyed = try #require(all.first { $0.bundleID == "org.acme.keyed" })
        let keyedResult = try await scanner.scan(keyed, inventory: all)
        let cache = try #require(keyedResult.candidates.first {
            $0.url.path == f.url("Library/Caches/org.acme.keyed").path
        })
        #expect(cache.eligibility == .blocked)
        #expect(cache.reason.contains("protected files"))

        let plain = try #require(all.first { $0.bundleID == "org.acme.plain" })
        let plainResult = try await scanner.scan(plain, inventory: all)
        let plainCache = try #require(plainResult.candidates.first {
            $0.url.path == f.url("Library/Caches/org.acme.plain").path
        })
        let plainSupport = try #require(plainResult.candidates.first {
            $0.url.path == f.url("Library/Application Support/org.acme.plain").path
        })
        #expect(plainCache.eligibility == .standard)
        #expect(plainSupport.eligibility == .manual)
    }
}
