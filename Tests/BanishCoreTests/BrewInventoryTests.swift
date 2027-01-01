import Testing
import Foundation
@testable import BanishCore

private final class BrewFixture {
    let base: URL
    let root: URL
    let apps: URL
    let fm = FileManager.default

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(fm.temporaryDirectory.path, &buffer)
        base = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-brew-test-" + UUID().uuidString)
        root = base.appendingPathComponent("homebrew")
        apps = base.appendingPathComponent("Applications")
        try fm.createDirectory(at: root.appendingPathComponent("Caskroom"), withIntermediateDirectories: true)
        try fm.createDirectory(at: apps, withIntermediateDirectories: true)
    }

    func url(_ path: String) -> URL { base.appendingPathComponent(path) }

    @discardableResult
    func dir(_ path: String) throws -> URL {
        let url = base.appendingPathComponent(path)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func writeJSON(_ path: String, _ object: Any) throws {
        let url = base.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: url)
    }

    func remove() { try? fm.removeItem(at: base) }
}

private func uniqueSuffix() -> String {
    String(UUID().uuidString.prefix(8)).lowercased()
}

@Suite("Homebrew Caskroom inventory (read-only)")
struct BrewInventoryTests {

    @Test("Cask token, version, receipt and mapped app paths are read")
    func readsCask() throws {
        let f = try BrewFixture()
        defer { f.remove() }
        let suffix = uniqueSuffix()
        let token = "banishfixturewidget\(suffix)"
        let appName = "BanishFixtureWidget-\(suffix).app"

        try f.dir("homebrew/Caskroom/\(token)/1.2.3/\(appName)")
        try f.writeJSON(
            "homebrew/Caskroom/\(token)/1.2.3/.metadata/1.2.3/INSTALL_RECEIPT.json",
            [
                "installed_on_request": true,
                "download": 3,
                "source": ["tap": "homebrew/cask"],
                "artifacts": [["app": [appName]]]
            ])
        try f.dir("Applications/\(appName)")

        let inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])

        #expect(inventory.casks.count == 1)
        let cask = try #require(inventory.casks.first)
        #expect(cask.token == token)
        #expect(cask.version == "1.2.3")
        #expect(cask.appPaths.contains("/Applications/\(appName)"))
        #expect(cask.appPaths.contains(f.apps.appendingPathComponent(appName).path))
        #expect(cask.receiptInfo["installed_on_request"] == "true")
        #expect(cask.receiptInfo["download"] == "3")
        #expect(cask.receiptInfo["source"]?.contains("homebrew/cask") == true)
        #expect(cask.installedOnRequest)
        #expect(!cask.stale)
        #expect(cask.brokenLinks.isEmpty)
        #expect(inventory.staleCasks.isEmpty)

        // Direct path, name, and bundle ID all find the cask.
        let appPath = f.apps.appendingPathComponent(appName).path
        #expect(inventory.cask(forPath: appPath)?.token == token)
        #expect(inventory.cask(forPath: "/tmp/other/\(appName)")?.token == token)
        #expect(inventory.cask(forPath: "/tmp/other/Anything.app", name: "Unrelated", bundleID: "org.example.unrelated") == nil)

        let policy = PathPolicy(home: f.base, applicationRoots: [f.apps])
        let paths = BrewInventory.homebrewAppPaths(policy: policy, roots: [f.root])
        #expect(paths.contains(appPath))
    }

    @Test("A missing receipt is tolerated and the newest version is chosen")
    func missingReceiptTolerated() throws {
        let f = try BrewFixture()
        defer { f.remove() }
        let suffix = uniqueSuffix()
        let token = "banishfixturegone\(suffix)"
        let appName = "BanishFixtureGone-\(suffix).app"

        try f.dir("homebrew/Caskroom/\(token)/1.0/\(appName)")
        try f.dir("homebrew/Caskroom/\(token)/1.10/\(appName)")
        try f.dir("Applications/\(appName)")

        let inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        let cask = try #require(inventory.casks.first { $0.token == token })
        #expect(cask.version == "1.10")
        #expect(cask.receiptInfo.isEmpty)
        #expect(cask.appPaths.contains("/Applications/\(appName)"))
        #expect(!cask.stale)
    }

    @Test("Metadata-only cask is read from .metadata/<version>")
    func metadataOnlyCask() throws {
        let f = try BrewFixture()
        defer { f.remove() }
        let suffix = uniqueSuffix()
        let token = "banishfixturemeta\(suffix)"
        let appName = "BanishFixtureMeta-\(suffix).app"

        try f.writeJSON(
            "homebrew/Caskroom/\(token)/.metadata/3.0/INSTALL_RECEIPT.json",
            ["artifacts": [["app": [appName]]], "installed_on_request": false])
        try f.dir("Applications/\(appName)")

        let inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        let cask = try #require(inventory.casks.first { $0.token == token })
        #expect(cask.version == "3.0")
        #expect(cask.appPaths.contains("/Applications/\(appName)"))
        #expect(cask.receiptInfo["installed_on_request"] == "false")
        #expect(!cask.installedOnRequest)
        #expect(!cask.stale)
    }

    @Test("Stale cask: registration without an installed app")
    func staleCask() throws {
        let f = try BrewFixture()
        defer { f.remove() }
        let suffix = uniqueSuffix()
        let token = "banishfixturestale\(suffix)"
        let appName = "BanishFixtureStale-\(suffix).app"

        try f.dir("homebrew/Caskroom/\(token)/1.0/\(appName)")
        try f.writeJSON(
            "homebrew/Caskroom/\(token)/1.0/.metadata/1.0/INSTALL_RECEIPT.json",
            ["artifacts": [["app": [appName]]]])

        let inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        let cask = try #require(inventory.casks.first { $0.token == token })
        #expect(cask.stale)
        #expect(cask.appPaths == ["/Applications/\(appName)"])
        #expect(inventory.staleCasks.map(\.token) == [token])
        #expect(BrewInventory.homebrewAppPaths(
            policy: PathPolicy(home: f.base, applicationRoots: [f.apps]), roots: [f.root]).isEmpty)
    }

    @Test("Broken app symlink is flagged, then clears when its target appears")
    func brokenSymlink() throws {
        let f = try BrewFixture()
        defer { f.remove() }
        let suffix = uniqueSuffix()
        let token = "banishfixturelink\(suffix)"
        let appName = "BanishFixtureLink-\(suffix).app"

        try f.dir("homebrew/Caskroom/\(token)/2.0")
        try f.writeJSON(
            "homebrew/Caskroom/\(token)/2.0/.metadata/2.0/INSTALL_RECEIPT.json",
            ["artifacts": [["app": [appName]]]])
        let link = f.apps.appendingPathComponent(appName)
        let linkPath = link.path
        try f.fm.createSymbolicLink(
            at: link, withDestinationURL: f.url("homebrew/Caskroom/\(token)/2.0/\(appName)"))

        var inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        var cask = try #require(inventory.casks.first { $0.token == token })
        #expect(cask.brokenLinks == [linkPath])
        #expect(cask.appPaths.contains(linkPath))
        #expect(cask.stale)
        #expect(inventory.brokenLinks == [linkPath])

        // Once the staged app exists the link resolves.
        try f.dir("homebrew/Caskroom/\(token)/2.0/\(appName)")
        inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        cask = try #require(inventory.casks.first { $0.token == token })
        #expect(cask.brokenLinks.isEmpty)
        #expect(!cask.stale)
        #expect(cask.appPaths.contains(linkPath))
    }

    @Test("Missing roots, missing Caskroom and junk entries yield an empty inventory")
    func missingRoots() throws {
        let f = try BrewFixture()
        defer { f.remove() }

        #expect(BrewInventory.scan(roots: [], applicationRoots: [f.apps]).casks.isEmpty)
        #expect(BrewInventory.scan(roots: [f.url("no-such-root")], applicationRoots: [f.apps]).casks.isEmpty)

        let plainRoot = try f.dir("plain-root")
        let empty = BrewInventory.scan(roots: [plainRoot], applicationRoots: [f.apps])
        #expect(empty.casks.isEmpty)
        #expect(empty.roots.map(\.path) == [plainRoot.path])

        // A file where a cask folder is expected, and a cask folder with no version, are skipped.
        try Data("junk".utf8).write(to: f.url("homebrew/Caskroom/not-a-folder"))
        try f.dir("homebrew/Caskroom/empty-cask")
        let inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        #expect(inventory.casks.isEmpty)
    }

    @Test("homebrewAppPaths matches installed copies by cask name and ignores unrelated apps")
    func homebrewAppPaths() throws {
        let f = try BrewFixture()
        defer { f.remove() }
        let suffix = uniqueSuffix()
        let token = "banishfixtureapp\(suffix)"
        let appName = "BanishFixtureApp-\(suffix).app"

        try f.dir("homebrew/Caskroom/\(token)/4.1/\(appName)")
        try f.writeJSON(
            "homebrew/Caskroom/\(token)/4.1/.metadata/4.1/INSTALL_RECEIPT.json",
            ["artifacts": [["app": [appName]]]])
        let copy = try f.dir("Applications/\(appName)")
        try f.dir("Applications/Unrelated-\(suffix).app")

        let policy = PathPolicy(home: f.base, applicationRoots: [f.apps])
        let paths = BrewInventory.homebrewAppPaths(policy: policy, roots: [f.root])
        #expect(paths == [copy.path])

        let inventory = BrewInventory.scan(roots: [f.root], applicationRoots: [f.apps])
        #expect(inventory.cask(forPath: copy.path, name: "Unrelated-\(suffix)", bundleID: "org.example.unrelated")?.token == token)
        #expect(inventory.cask(forPath: f.apps.appendingPathComponent("Unrelated-\(suffix).app").path,
                               name: "Unrelated-\(suffix)", bundleID: "org.example.unrelated") == nil)
    }
}
