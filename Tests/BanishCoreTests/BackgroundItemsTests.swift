import Testing
import Foundation
@testable import BanishCore

private func fakeBackgroundIdentity(_ inode: UInt64) -> FileIdentity {
    FileIdentity(device: 1, inode: inode, birthSeconds: 1, birthNanos: 0,
                 modifiedSeconds: 1, modifiedNanos: 0, directory: true)
}

private final class BackgroundFixture {
    let base: URL
    let home: URL
    let library: URL
    let apps: URL
    let policy: PathPolicy
    let fm = FileManager.default

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(fm.temporaryDirectory.path, &buffer)
        base = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-background-test-" + UUID().uuidString)
        home = base.appendingPathComponent("home")
        library = base.appendingPathComponent("Library")
        apps = home.appendingPathComponent("Applications")
        for folder in [
            home.appendingPathComponent("Library/LaunchAgents"),
            library.appendingPathComponent("LaunchAgents"),
            library.appendingPathComponent("LaunchDaemons"),
            library.appendingPathComponent("PrivilegedHelperTools"),
            apps
        ] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        policy = PathPolicy(
            home: home, applicationRoots: [apps], systemApplicationRoots: [],
            systemLibrary: library)
    }

    @discardableResult
    func app(_ name: String, id: String, helpers: Set<String> = [], protected: Bool = false) throws -> InstalledApp {
        let url = apps.appendingPathComponent("\(name).app")
        try fm.createDirectory(at: url.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        return InstalledApp(
            name: name, bundleID: id, version: "1.0", url: url, bytes: nil, protected: protected,
            identity: fakeBackgroundIdentity(1), helperIDs: helpers, names: [name], lastUsed: nil)
    }

    func writePlist(_ url: URL, _ dictionary: [String: Any]) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        try data.write(to: url)
    }

    func touch(_ url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
    }

    func remove() { try? fm.removeItem(at: base) }
}

@Suite("Background items (read-only)")
struct BackgroundItemsTests {

    @Test("Launch agent that runs a program inside an app belongs to that app")
    func launchAgentOwnedByApp() throws {
        let f = try BackgroundFixture()
        defer { f.remove() }
        let alpha = try f.app("Alpha", id: "org.example.alpha")
        let agent = f.home.appendingPathComponent("Library/LaunchAgents/org.example.alpha.agent.plist")
        try f.writePlist(agent, [
            "Label": "org.example.alpha.agent",
            "Program": alpha.url.appendingPathComponent("Contents/MacOS/helper").path
        ])
        // AssociatedBundleIdentifiers also attributes an agent with no in-app program.
        try f.writePlist(f.home.appendingPathComponent("Library/LaunchAgents/org.example.alpha.updater.plist"), [
            "Label": "org.example.alpha.updater",
            "ProgramArguments": ["/usr/bin/true"],
            "AssociatedBundleIdentifiers": ["org.example.alpha"]
        ])

        let result = BackgroundItems(
            policy: f.policy, apps: [alpha],
            runningLookup: { ["org.example.alpha.agent": true] }
        ).scan()

        #expect(result.runningStatesKnown)
        #expect(result.items.count == 2)
        let first = try #require(result.items.first { $0.label == "org.example.alpha.agent" })
        #expect(first.kind == .launchAgent)
        #expect(first.scope == .user)
        #expect(!first.requiresAdmin)
        #expect(first.ownerAppName == "Alpha")
        #expect(first.ownerBundleID == "org.example.alpha")
        #expect(first.running == true)
        #expect(first.adminNote == nil)
        #expect(first.path == agent.path)
        #expect(first.purpose == "Runs in the background when you log in.")

        let updater = try #require(result.items.first { $0.label == "org.example.alpha.updater" })
        #expect(updater.ownerAppName == "Alpha")
        #expect(updater.ownerBundleID == "org.example.alpha")
        #expect(updater.running == false)
    }

    @Test("Launch daemons and system launch agents require an administrator and have no live state")
    func systemDaemonRequiresAdmin() throws {
        let f = try BackgroundFixture()
        defer { f.remove() }
        let daemonURL = f.library.appendingPathComponent("LaunchDaemons/org.example.daemon.plist")
        try f.writePlist(daemonURL, [
            "Label": "org.example.daemon",
            "ProgramArguments": ["/Library/Application Support/Example/daemon"]
        ])
        try f.writePlist(f.library.appendingPathComponent("LaunchAgents/org.example.system.plist"), [
            "Label": "org.example.system",
            "Program": "/usr/bin/true"
        ])

        let result = BackgroundItems(
            policy: f.policy,
            runningLookup: { ["org.example.daemon": true, "org.example.system": true] }
        ).scan()

        let daemon = try #require(result.items.first { $0.label == "org.example.daemon" })
        #expect(daemon.kind == .launchDaemon)
        #expect(daemon.scope == .system)
        #expect(daemon.requiresAdmin)
        #expect(daemon.running == nil)
        #expect(daemon.adminNote?.contains("Banish leaves it in place") == true)

        let agent = try #require(result.items.first { $0.label == "org.example.system" })
        #expect(agent.kind == .launchAgent)
        #expect(agent.scope == .system)
        #expect(agent.requiresAdmin)
        #expect(agent.running == nil)
    }

    @Test("Privileged helper is matched to its app by bundle ID prefix")
    func privilegedHelperOwner() throws {
        let f = try BackgroundFixture()
        defer { f.remove() }
        let alpha = try f.app("Alpha", id: "org.example.alpha")
        let beta = try f.app("Beta", id: "org.example.beta")
        let helper = f.library.appendingPathComponent("PrivilegedHelperTools/org.example.alpha.PrivilegedHelperTool")
        try f.touch(helper)

        let result = BackgroundItems(
            policy: f.policy, apps: [alpha, beta], runningLookup: { nil }
        ).scan()

        #expect(!result.runningStatesKnown)
        let item = try #require(result.items.first { $0.path == helper.path })
        #expect(item.kind == .privilegedHelper)
        #expect(item.scope == .system)
        #expect(item.requiresAdmin)
        #expect(item.ownerAppName == "Alpha")
        #expect(item.ownerBundleID == "org.example.alpha")
        #expect(item.running == nil)
        #expect(item.purpose.contains("administrator rights"))
    }

    @Test("App-bundled login items, XPC services and helpers are discovered")
    func appBundledHelpers() throws {
        let f = try BackgroundFixture()
        defer { f.remove() }
        let alpha = try f.app("Alpha", id: "org.example.alpha")
        let login = alpha.url.appendingPathComponent("Contents/Library/LoginItems/AlphaLogin.app")
        try f.writePlist(login.appendingPathComponent("Contents/Info.plist"), [
            "CFBundleIdentifier": "org.example.alpha.login",
            "CFBundleName": "Alpha Login"
        ])
        let xpc = alpha.url.appendingPathComponent("Contents/XPCServices/AlphaXPC.xpc")
        try f.writePlist(xpc.appendingPathComponent("Contents/Info.plist"), [
            "CFBundleIdentifier": "org.example.alpha.xpc",
            "CFBundleName": "AlphaXPC"
        ])
        let helper = alpha.url.appendingPathComponent("Contents/Helpers/alpha-helper")
        try f.touch(helper)

        let result = BackgroundItems(policy: f.policy, apps: [alpha], runningLookup: { nil }).scan()
        #expect(result.items.count == 3)

        let loginItem = try #require(result.items.first { $0.path == login.path })
        #expect(loginItem.kind == .loginItem)
        #expect(loginItem.label == "org.example.alpha.login")
        #expect(loginItem.ownerAppName == "Alpha")
        #expect(loginItem.ownerBundleID == "org.example.alpha")
        #expect(loginItem.scope == .user)
        #expect(!loginItem.requiresAdmin)
        #expect(loginItem.running == nil)

        let service = try #require(result.items.first { $0.path == xpc.path })
        #expect(service.kind == .xpc)
        #expect(service.label == "org.example.alpha.xpc")
        #expect(service.ownerBundleID == "org.example.alpha")

        let bundled = try #require(result.items.first { $0.path == helper.path })
        #expect(bundled.label == "alpha-helper")
        #expect(bundled.ownerAppName == "Alpha")
        #expect(!bundled.requiresAdmin)
    }

    @Test("Missing, linked or unreadable plists are skipped and junk helper folders are ignored")
    func missingPlistSkipped() throws {
        let f = try BackgroundFixture()
        defer { f.remove() }
        let alpha = try f.app("Alpha", id: "org.example.alpha")

        let agents = f.home.appendingPathComponent("Library/LaunchAgents")
        // A broken symlink looks like a plist entry but has no file behind it.
        try f.fm.createSymbolicLink(
            at: agents.appendingPathComponent("org.example.ghost.plist"),
            withDestinationURL: f.base.appendingPathComponent("nowhere.plist"))
        try f.fm.createDirectory(
            at: agents.appendingPathComponent("org.example.folder.plist"), withIntermediateDirectories: true)
        try Data("not a plist".utf8).write(to: agents.appendingPathComponent("org.example.broken.plist"))
        try f.writePlist(agents.appendingPathComponent("org.example.good.plist"), [
            "Label": "org.example.good",
            "ProgramArguments": ["/usr/bin/true"]
        ])
        // Protected apps contribute no bundled helpers.
        let guarded = try f.app("Guarded", id: "com.apple.guarded", protected: true)
        try f.touch(guarded.url.appendingPathComponent("Contents/Helpers/guarded-helper"))
        // Non-app junk in PrivilegedHelperTools is harmless.
        try Data("junk".utf8).write(to: f.library.appendingPathComponent("PrivilegedHelperTools/junk"))

        let result = BackgroundItems(
            policy: f.policy, apps: [alpha, guarded], runningLookup: { ["org.example.good": false] }
        ).scan()

        #expect(result.items.map(\.label) == ["org.example.good", "junk"])
        #expect(result.items.first?.running == false)
        #expect(result.items.contains { $0.label == "org.example.ghost" } == false)
        #expect(result.items.contains { $0.label == "org.example.folder" } == false)
        #expect(result.items.contains { $0.label == "guarded-helper" } == false)
        #expect(result.warnings.contains { $0.contains("org.example.broken.plist") })
    }

    @Test("launchctl list output is parsed for running labels")
    func parsesLaunchctlList() {
        let text = """
        123\t0\tcom.example.running
        -\t78\tcom.example.idle

        garbage line without tabs
        456\t0\t
        789\t0\tcom.example.also.running
        """
        let labels = BackgroundItems.parseLaunchctlList(text)
        #expect(labels == [
            "com.example.running": true,
            "com.example.idle": false,
            "com.example.also.running": true
        ])
    }

    @Test("Empty Mac lists nothing and reports no warnings")
    func emptyEnvironment() throws {
        let f = try BackgroundFixture()
        defer { f.remove() }

        let result = BackgroundItems(policy: f.policy, runningLookup: { [:] }).scan()
        #expect(result.items.isEmpty)
        #expect(result.warnings.isEmpty)
        #expect(result.runningStatesKnown)
    }
}
