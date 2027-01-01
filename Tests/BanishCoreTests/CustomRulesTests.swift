import Testing
import Foundation
@testable import BanishCore

private struct RuleFixture {
    let home: URL
    let policy: PathPolicy

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-rules-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/Logs", "Library/Containers",
                       "Library/Group Containers", "Library/Saved Application State",
                       "Library/HTTPStorages", "Library/WebKit", "Library/LaunchAgents",
                       "Library/Application Support/Banish", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
    }

    func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    @discardableResult
    func write(_ path: String, _ text: String = "data") throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }

    func app(_ path: String, id: String, name: String) throws {
        try write(path + "/Contents/Info.plist")
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name], format: .xml, options: 0
        ).write(to: url(path + "/Contents/Info.plist"))
    }

    func inventory() throws -> [InstalledApp] { try AppDiscovery(policy: policy).load().apps }

    func scan(
        _ id: String, rules: CustomRules?, protected: ProtectedItems = ProtectedItems()
    ) async throws -> ScanResult {
        let all = try inventory()
        let app = try #require(all.first { $0.bundleID == id })
        return try await FootprintScanner(policy: policy, protectedItems: protected, customRules: rules)
            .scan(app, inventory: all)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

@Suite("Custom rules store and validation")
struct CustomRulesStoreTests {
    @Test("Round trip through rules.json: valid, 0600, load, toggle, delete")
    func persistence() throws {
        let f = try RuleFixture(); defer { f.remove() }
        var store = CustomRules.load(policy: f.policy)
        #expect(store.rules.isEmpty)
        #expect(store.warning == nil)

        let rule = CustomRule(
            bundleID: "org.acme.a", name: "  Cache extras  ",
            paths: ["Library/Caches/org.acme.a.extra/", "Library/Logs/org.acme.a"])
        try store.add(rule, policy: f.policy)
        #expect(store.rules.count == 1)
        #expect(store.rules[0].name == "Cache extras")
        #expect(store.rules[0].paths == ["Library/Caches/org.acme.a.extra", "Library/Logs/org.acme.a"])
        #expect(store.rules[0].enabled)
        try store.save(policy: f.policy)

        let file = CustomRules.url(for: f.policy)
        #expect(file.path == f.url("Library/Application Support/Banish/rules.json").path)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        let loaded = CustomRules.load(policy: f.policy)
        #expect(loaded == store)
        #expect(loaded.warning == nil)

        let id = store.rules[0].id
        let didDisable = store.setEnabled(false, id: id)
        #expect(didDisable)
        #expect(!store.rules[0].enabled)
        #expect(store.enabledRules(for: "org.acme.a").isEmpty)
        let reEnabled = store.setEnabled(true, id: id)
        #expect(reEnabled)
        let again = store.setEnabled(true, id: id)
        #expect(again)
        #expect(store.enabledRules(for: "ORG.ACME.A").count == 1)
        #expect(store.enabledRules(for: "org.acme.other").isEmpty)

        // Same id replaces in place; a second rule appends.
        try store.add(CustomRule(id: id, bundleID: "org.acme.a", name: "Renamed", paths: ["Library/Caches/org.acme.a.extra"]), policy: f.policy)
        #expect(store.rules.count == 1)
        #expect(store.rules[0].name == "Renamed")
        let second = CustomRule(bundleID: "org.acme.b", name: "Beta", paths: ["Library/Caches/org.acme.b.extra"])
        try store.add(second, policy: f.policy)
        #expect(store.rules.count == 2)

        let removed = store.remove(id: id)
        #expect(removed)
        let removedAgain = store.remove(id: id)
        #expect(!removedAgain)
        #expect(store.rules.map(\.name) == ["Beta"])
        try store.save(policy: f.policy)
        #expect(CustomRules.load(policy: f.policy).rules.map(\.name) == ["Beta"])

        // A damaged file is treated as empty with a warning, never a crash.
        try f.write("Library/Application Support/Banish/rules.json", "{not json")
        let damaged = CustomRules.load(policy: f.policy)
        #expect(damaged.rules.isEmpty)
        #expect(damaged.warning != nil)
    }

    @Test("Every approved Library folder is accepted with its category")
    func approvedFolders() throws {
        let f = try RuleFixture(); defer { f.remove() }
        let valid: [(String, BanishCore.Category)] = [
            ("Library/Caches/org.acme.a.extra", .cache),
            ("Library/Logs/org.acme.a", .logs),
            ("Library/Preferences/org.acme.a.plist", .preferences),
            ("Library/Preferences/ByHost/org.acme.a.1234.plist", .preferences),
            ("Library/Application Support/org.acme.a", .support),
            ("Library/Containers/org.acme.a", .containers),
            ("Library/Saved Application State/org.acme.a.savedState", .savedState),
            ("Library/HTTPStorages/org.acme.a", .web),
            ("Library/WebKit/org.acme.a", .web),
            ("Library/LaunchAgents/org.acme.a.plist", .launchAgents)
        ]
        for (path, category) in valid {
            let resolved = try CustomRules.resolvePath(path, policy: f.policy)
            #expect(resolved.category == category, "\(path)")
            #expect(resolved.url.path == f.url(path).path, "\(path)")
            #expect(try CustomRules.validatePath(path, policy: f.policy).path == f.url(path).path)
        }
        for folder in CustomRules.approvedFolders {
            #expect(!folder.folder.isEmpty)
        }
    }

    @Test("Escape, injection, glob and non-approved paths are rejected")
    func rejectsBadPaths() throws {
        let f = try RuleFixture(); defer { f.remove() }
        let bad = [
            "", " ", "/etc/passwd", "/Library/Caches/x", "~/Library/Caches/x", "~/.ssh",
            "Library/Caches/../etc/passwd", "../Library/Caches/x", "Library/../etc/x",
            "Library/Caches/./x", "Library/Caches//x", "Library/Caches", "Library/Caches/",
            "Library/Caches/*", "Library/Caches/a?b", "Library/Caches/[ab]", "Library/Caches/{a}",
            "Library/Caches/a\\b", "Documents/x", "Desktop/x", "Library/Group Containers/group.x/y",
            "Library/Application Support/Steam/steamapps", "Library/Developer/Xcode/DerivedData",
            ".ollama/models", "Library/Mobile Documents/x", "Library/CloudStorage/x",
            "Library/Caches/org.acme.a\0evil", "Applications/Evil.app"
        ]
        for path in bad {
            #expect(throws: (any Error).self, "\(path)") {
                _ = try CustomRules.validatePath(path, policy: f.policy)
            }
        }
        // Deeper than one level inside most roots is not an authorized root layout.
        #expect(throws: (any Error).self) {
            _ = try CustomRules.validatePath("Library/Caches/org.acme.a/nested", policy: f.policy)
        }
    }

    @Test("Symlinks in any component are rejected")
    func rejectsSymlinks() throws {
        let f = try RuleFixture(); defer { f.remove() }
        try f.write("elsewhere/private/data")
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/link"), withDestinationURL: f.url("elsewhere"))
        #expect(throws: (any Error).self) {
            _ = try CustomRules.validatePath("Library/Caches/link", policy: f.policy)
        }
        #expect(throws: (any Error).self) {
            _ = try CustomRules.validatePath("Library/Caches/link/private", policy: f.policy)
        }
        // A rule pointing straight at a real folder still validates.
        try f.write("Library/Caches/org.acme.a.extra/x")
        _ = try CustomRules.validatePath("Library/Caches/org.acme.a.extra", policy: f.policy)

        // Replace a whole approved root with a symlink: everything under it is refused.
        let g = try RuleFixture(); defer { g.remove() }
        try g.write("elsewhere/Caches/data")
        try FileManager.default.removeItem(at: g.url("Library/Logs"))
        try FileManager.default.createSymbolicLink(
            at: g.url("Library/Logs"), withDestinationURL: g.url("elsewhere/Caches"))
        #expect(throws: (any Error).self) {
            _ = try CustomRules.validatePath("Library/Logs/org.acme.a", policy: g.policy)
        }
    }

    @Test("Bundle IDs, names, path counts and rule caps are enforced")
    func limits() throws {
        let f = try RuleFixture(); defer { f.remove() }
        var store = CustomRules()
        let good = "Library/Caches/org.acme.a.extra"

        for id in ["", "not an id", "nodots", "com.apple.Safari", "com.apple", "com.sollama123.banish", "org.acme.a/../b"] {
            #expect(throws: (any Error).self, "\(id)") {
                try store.add(CustomRule(bundleID: id, name: "X", paths: [good]), policy: f.policy)
            }
        }
        #expect(throws: (any Error).self) {
            try store.add(CustomRule(bundleID: "org.acme.a", name: "   ", paths: [good]), policy: f.policy)
        }
        #expect(throws: (any Error).self) {
            try store.add(CustomRule(bundleID: "org.acme.a", name: String(repeating: "x", count: 81), paths: [good]), policy: f.policy)
        }
        #expect(throws: (any Error).self) {
            try store.add(CustomRule(bundleID: "org.acme.a", name: "Empty", paths: []), policy: f.policy)
        }
        let tooMany = (0...100).map { "Library/Caches/org.acme.a.extra\($0)" }
        #expect(throws: (any Error).self) {
            try store.add(CustomRule(bundleID: "org.acme.a", name: "Too many", paths: tooMany), policy: f.policy)
        }
        #expect(store.rules.isEmpty)

        // Rule cap: 500 allowed, the 501st is refused.
        let full = (0..<CustomRules.maxRules).map {
            CustomRule(bundleID: "org.acme.a", name: "Rule \($0)", paths: ["Library/Caches/org.acme.a.extra\($0)"])
        }
        try store.merge(full, policy: f.policy)
        #expect(store.rules.count == 500)
        #expect(throws: (any Error).self) {
            try store.add(CustomRule(bundleID: "org.acme.a", name: "One more", paths: [good]), policy: f.policy)
        }
        #expect(throws: (any Error).self) {
            try store.merge([CustomRule(bundleID: "org.acme.a", name: "Overflow", paths: [good])], policy: f.policy)
        }
        // Replacing an existing id at the cap is allowed.
        try store.add(CustomRule(id: store.rules[0].id, bundleID: "org.acme.a", name: "Replaced", paths: [good]), policy: f.policy)
        #expect(store.rules[0].name == "Replaced")
    }

    @Test("Import/export round trip and validated rejection of bad files")
    func importExport() throws {
        let f = try RuleFixture(); defer { f.remove() }
        var store = CustomRules()
        let first = CustomRule(bundleID: "org.acme.a", name: "Alpha rule", paths: ["Library/Caches/org.acme.a.extra", "Library/Logs/org.acme.a"])
        let second = CustomRule(bundleID: "org.acme.b", name: "Beta rule", paths: ["Library/Application Support/BetaCustom"], enabled: false, note: "my note")
        try store.add(first, policy: f.policy)
        try store.add(second, policy: f.policy)

        let data = try store.exportData()
        let decoded = try CustomRules.decodeImport(data, policy: f.policy)
        #expect(decoded == store.rules)

        var target = CustomRules()
        try target.merge(decoded, policy: f.policy)
        #expect(target == store)
        // Importing again by id replaces rather than duplicates.
        try target.merge(decoded, policy: f.policy)
        #expect(target.rules.count == 2)

        // Garbage and wrong shapes are rejected.
        #expect(throws: (any Error).self) { _ = try CustomRules.decodeImport(Data("not json".utf8), policy: f.policy) }
        #expect(throws: (any Error).self) { _ = try CustomRules.decodeImport(Data("{}".utf8), policy: f.policy) }
        #expect(try CustomRules.decodeImport(Data("[]".utf8), policy: f.policy).isEmpty)

        // Invalid bundle IDs and invalid/injected paths are rejected on import.
        func encoded(_ rule: CustomRule) throws -> Data {
            try JSONEncoder().encode([rule])
        }
        #expect(throws: (any Error).self) {
            _ = try CustomRules.decodeImport(try encoded(CustomRule(bundleID: "not a bundle id", name: "X", paths: ["Library/Caches/a"])), policy: f.policy)
        }
        #expect(throws: (any Error).self) {
            _ = try CustomRules.decodeImport(try encoded(CustomRule(bundleID: "com.apple.Safari", name: "X", paths: ["Library/Caches/a"])), policy: f.policy)
        }
        for path in ["/etc/passwd", "~/Library/Caches/x", "Library/Caches/../../etc/x", "Library/Caches/*", "Documents/x"] {
            #expect(throws: (any Error).self, "\(path)") {
                _ = try CustomRules.decodeImport(try encoded(CustomRule(bundleID: "org.acme.a", name: "X", paths: [path])), policy: f.policy)
            }
        }
        // Too many rules in one file.
        let many = (0...CustomRules.maxRules).map {
            CustomRule(bundleID: "org.acme.a", name: "R\($0)", paths: ["Library/Caches/org.acme.a.extra\($0)"])
        }
        #expect(throws: (any Error).self) {
            _ = try CustomRules.decodeImport(try JSONEncoder().encode(many), policy: f.policy)
        }
        // Oversized file.
        #expect(throws: (any Error).self) {
            _ = try CustomRules.decodeImport(Data(count: CustomRules.maxFileBytes + 1), policy: f.policy)
        }
        // The store is unchanged after failed imports.
        #expect(target == store)
    }
}

@Suite("Custom rules in the app scan")
struct CustomRulesScanTests {
    @Test("An enabled rule adds unticked manual candidates with the rule's name")
    func addsManualCandidates() async throws {
        let f = try RuleFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a.extra/cache.bin")
        try f.write("Library/Application Support/CustomAlpha/db.sqlite")

        let rule = CustomRule(
            bundleID: "org.acme.a", name: "Cache extras",
            paths: ["Library/Caches/org.acme.a.extra", "Library/Application Support/CustomAlpha"])
        let rules = CustomRules(rules: [rule])
        let result = try await f.scan("org.acme.a", rules: rules)

        let cache = try #require(result.candidates.first { $0.url.path == f.url("Library/Caches/org.acme.a.extra").path })
        #expect(cache.eligibility == .manual)
        #expect(cache.confidence == .likely)
        #expect(!cache.preselected)
        #expect(cache.reason == "Your custom rule “Cache extras”.")
        #expect(cache.category == .cache)
        let support = try #require(result.candidates.first { $0.url.path == f.url("Library/Application Support/CustomAlpha").path })
        #expect(support.eligibility == .manual)
        #expect(support.confidence == .likely)
        #expect(support.category == .support)
        #expect(support.reason == "Your custom rule “Cache extras”.")
        // Nothing from a rule is ever ticked by default.
        #expect(result.candidates.filter(\.preselected).map(\.url.lastPathComponent) == ["Alpha.app"])

        // With no rules injected, rules.json on disk is used.
        var store = CustomRules()
        try store.add(rule, policy: f.policy)
        try store.save(policy: f.policy)
        let fromDisk = try await f.scan("org.acme.a", rules: nil)
        #expect(fromDisk.candidates.contains { $0.url.path == f.url("Library/Caches/org.acme.a.extra").path && $0.eligibility == .manual })

        // A saved but disabled rule is absent from the scan.
        store.setEnabled(false, id: rule.id)
        try store.save(policy: f.policy)
        let disabled = try await f.scan("org.acme.a", rules: nil)
        #expect(!disabled.candidates.contains { $0.url.path == f.url("Library/Caches/org.acme.a.extra").path })
    }

    @Test("Disabled rules and rules for another bundle ID are ignored")
    func disabledAndOtherApps() async throws {
        let f = try RuleFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Beta.app", id: "org.acme.b", name: "Beta")
        try f.write("Library/Caches/org.acme.a.extra/cache.bin")

        let disabled = CustomRule(bundleID: "org.acme.a", name: "Off", paths: ["Library/Caches/org.acme.a.extra"], enabled: false)
        let otherApp = CustomRule(bundleID: "org.acme.other", name: "Other", paths: ["Library/Caches/org.acme.a.extra"])
        let forBeta = CustomRule(bundleID: "org.acme.b", name: "Beta rule", paths: ["Library/Caches/org.acme.a.extra"])
        let rules = CustomRules(rules: [disabled, otherApp, forBeta])

        let alpha = try await f.scan("org.acme.a", rules: rules)
        #expect(!alpha.candidates.contains { $0.url.path == f.url("Library/Caches/org.acme.a.extra").path })
        #expect(!alpha.candidates.contains { $0.reason.contains("Your custom rule") })

        // The same path is offered only when scanning the bundle the rule names.
        let beta = try await f.scan("org.acme.b", rules: rules)
        let offered = try #require(beta.candidates.first { $0.url.path == f.url("Library/Caches/org.acme.a.extra").path })
        #expect(offered.eligibility == .manual)
        #expect(offered.reason == "Your custom rule “Beta rule”.")
    }

    @Test("Existing candidates, protections and protected data always win")
    func neverOverridesBlocks() async throws {
        let f = try RuleFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/cache.bin")
        try f.write("Library/Caches/org.acme.a.extra/key/server.key")
        try f.write("Library/Application Support/org.acme.a.ranch/id_rsa")
        try f.write("Library/Caches/org.acme.a.protected/cache.bin")

        let rules = CustomRules(rules: [
            CustomRule(bundleID: "org.acme.a", name: "Exact cache", paths: ["Library/Caches/org.acme.a"]),
            CustomRule(bundleID: "org.acme.a", name: "Keys", paths: ["Library/Caches/org.acme.a.extra"]),
            CustomRule(bundleID: "org.acme.a", name: "Protected", paths: ["Library/Caches/org.acme.a.protected"])
        ])
        let protected = ProtectedItems(paths: [f.url("Library/Caches/org.acme.a.protected").path])
        let result = try await f.scan("org.acme.a", rules: rules, protected: protected)

        // The exact cache keeps its standard match; the rule does not downgrade it.
        let exact = try #require(result.candidates.first { $0.url.path == f.url("Library/Caches/org.acme.a").path })
        #expect(exact.eligibility == .standard)
        #expect(exact.reason != "Your custom rule “Exact cache”.")

        // A rule folder holding a private key is blocked, not removable.
        let keys = try #require(result.candidates.first { $0.url.path == f.url("Library/Caches/org.acme.a.extra").path })
        #expect(keys.eligibility == .blocked)
        #expect(keys.reason == DataProtection.protectedDataReason)
        #expect(!keys.preselected)

        // A user-protected rule path stays blocked with the user's reason.
        let kept = try #require(result.candidates.first { $0.url.path == f.url("Library/Caches/org.acme.a.protected").path })
        #expect(kept.eligibility == .blocked)
        #expect(kept.reason == "You protected this item.")
    }

    @Test("A rule cannot claim another installed app's data")
    func cannotClaimOtherAppsData() async throws {
        let f = try RuleFixture(); defer { f.remove() }
        try f.app("Applications/Alpha.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Beta.app", id: "org.acme.b", name: "Beta")
        try f.write("Library/Caches/org.acme.b/cache.bin")
        try f.write("Library/Application Support/Beta/cache.bin")

        let rules = CustomRules(rules: [
            CustomRule(
                bundleID: "org.acme.a", name: "Grab Beta",
                paths: ["Library/Caches/org.acme.b", "Library/Application Support/Beta"])
        ])
        let alpha = try await f.scan("org.acme.a", rules: rules)
        #expect(!alpha.candidates.contains { $0.url.path == f.url("Library/Caches/org.acme.b").path })
        #expect(!alpha.candidates.contains { $0.url.path == f.url("Library/Application Support/Beta").path })
        #expect(!alpha.candidates.contains { $0.reason.contains("Your custom rule") })
    }
}
