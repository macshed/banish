import Testing
import Foundation
@testable import BanishCore

private func testIdentity(_ inode: UInt64) -> FileIdentity {
    FileIdentity(device: 1, inode: inode, birthSeconds: 1, birthNanos: 0,
                 modifiedSeconds: 1, modifiedNanos: 0, directory: true)
}

private func testApp(
    _ name: String,
    id: String,
    version: String = "1.0",
    path: String? = nil,
    bytes: Int64? = nil,
    protected: Bool = false,
    helpers: Set<String> = [],
    lastUsed: Date? = nil,
    architectures: String? = nil,
    signature: String? = "Signed",
    teamID: String? = nil,
    developer: String? = nil,
    installDate: Date? = nil,
    source: AppSource = .direct,
    broken: Bool = false,
    inode: UInt64 = 1
) -> InstalledApp {
    InstalledApp(
        name: name, bundleID: id, version: version,
        url: URL(fileURLWithPath: path ?? "/Applications/\(name).app"),
        bytes: bytes, protected: protected, identity: testIdentity(inode), helperIDs: helpers,
        names: [name], lastUsed: lastUsed, architectures: architectures, minimumOS: nil,
        signature: signature, sandboxed: false, teamID: teamID, developer: developer,
        installDate: installDate, isAppStore: source == .appStore, source: source, broken: broken)
}

private let now = Date(timeIntervalSince1970: 2_000_000_000)
private func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

@Suite("App inventory insights")
struct AppInventoryTests {

    @Test("Source classification prefers App Store receipts, then Caskroom paths")
    func sourceClassification() {
        #expect(AppSource.classify(
            path: "/Applications/X.app", resolvedPath: "/opt/homebrew/Caskroom/x/1.0/X.app", isAppStore: false
        ) == .homebrew)
        #expect(AppSource.classify(path: "/opt/homebrew/Caskroom/x/1.0/X.app", isAppStore: false) == .homebrew)
        #expect(AppSource.classify(path: "/usr/local/Caskroom/x/1.0/X.app", isAppStore: false) == .homebrew)
        #expect(AppSource.classify(path: "/opt/homebrew/Caskroom/x/1.0/X.app", isAppStore: true) == .appStore)
        #expect(AppSource.classify(path: "/Applications/X.app", resolvedPath: "/Applications/X.app", isAppStore: false) == .direct)
        #expect(AppSource.classify(path: "/Applications/X.app", isAppStore: true) == .appStore)
    }

    @Test("Active filter count covers toggles and a size threshold")
    func activeFilterCount() {
        var filters = AppFilters()
        #expect(filters.activeCount == 0)
        filters.running = true
        filters.unsigned = true
        filters.minBytes = 100_000_000
        #expect(filters.activeCount == 3)
    }

    @Test("Duplicates match bundle IDs case-insensitively across versions")
    func duplicates() {
        let a = testApp("Alpha", id: "org.example.alpha", version: "1.0", inode: 1)
        let b = testApp("Alpha", id: "ORG.EXAMPLE.ALPHA", version: "2.0", path: "/Applications/Old/Alpha.app", inode: 2)
        let c = testApp("Beta", id: "org.example.beta", inode: 3)
        let broken = testApp("Broken", id: "unknown.broken", broken: true, inode: 4)
        let apps = [a, b, c, broken]

        #expect(AppInventory.duplicateIDs(in: apps) == ["org.example.alpha"])
        let versions = AppInventory.multipleVersions(in: apps)
        #expect(versions == ["org.example.alpha": ["1.0", "2.0"]])

        var filters = AppFilters()
        filters.duplicates = true
        let shown = AppInventory.filtered(apps, query: "", filters: filters, context: AppInventoryContext(now: now))
        #expect(shown.map(\.url.path) == [a.url.path, b.url.path])
    }

    @Test("Same-version duplicates still count as duplicates, multiple versions do not")
    func sameVersionDuplicates() {
        let a = testApp("Alpha", id: "org.example.alpha", version: "1.0", inode: 1)
        let b = testApp("Alpha", id: "org.example.alpha", version: "1.0", path: "/Applications/Old/Alpha.app", inode: 2)
        #expect(AppInventory.duplicateIDs(in: [a, b]) == ["org.example.alpha"])
        #expect(AppInventory.multipleVersions(in: [a, b]).isEmpty)
    }

    @Test("Running matches the bundle ID or any helper ID")
    func running() {
        let app = testApp("Alpha", id: "org.example.alpha", helpers: ["org.example.alpha.helper"])
        #expect(AppInventory.isRunning(app, running: ["org.example.alpha"]))
        #expect(AppInventory.isRunning(app, running: ["org.example.alpha.helper"]))
        #expect(!AppInventory.isRunning(app, running: ["org.example.other"]))
        #expect(!AppInventory.isRunning(app, running: []))

        var filters = AppFilters()
        filters.running = true
        let other = testApp("Beta", id: "org.example.beta")
        let shown = AppInventory.filtered(
            [app, other], query: "", filters: filters,
            context: AppInventoryContext(runningBundleIDs: ["org.example.alpha"], now: now))
        #expect(shown.map(\.bundleID) == ["org.example.alpha"])
    }

    @Test("Intel-only and unsigned filters read architecture and signature facts")
    func intelAndUnsigned() {
        let intel = testApp("Old", id: "org.example.old", architectures: "Intel")
        let universal = testApp("New", id: "org.example.new", architectures: "Universal")
        let unsigned = testApp("Raw", id: "org.example.raw", architectures: "Intel", signature: nil)

        var filters = AppFilters()
        filters.intelOnly = true
        var shown = AppInventory.filtered([intel, universal, unsigned], query: "", filters: filters, context: AppInventoryContext(now: now))
        #expect(Set(shown.map(\.bundleID)) == ["org.example.old", "org.example.raw"])

        filters.intelOnly = false
        filters.unsigned = true
        shown = AppInventory.filtered([intel, universal, unsigned], query: "", filters: filters, context: AppInventoryContext(now: now))
        #expect(shown.map(\.bundleID) == ["org.example.raw"])
    }

    @Test("Recently installed means an install date within 30 days")
    func recentlyInstalled() {
        let fresh = testApp("Fresh", id: "org.example.fresh", installDate: daysAgo(10))
        let edge = testApp("Edge", id: "org.example.edge", installDate: daysAgo(30))
        let stale = testApp("Stale", id: "org.example.stale", installDate: daysAgo(31))
        let unknown = testApp("Unknown", id: "org.example.unknown")

        var filters = AppFilters()
        filters.recentlyInstalled = true
        let shown = AppInventory.filtered([fresh, edge, stale, unknown], query: "", filters: filters, context: AppInventoryContext(now: now))
        #expect(Set(shown.map(\.bundleID)) == ["org.example.fresh", "org.example.edge"])
    }

    @Test("Unused means never opened or opened more than 90 days ago, never system apps")
    func unused() {
        let never = testApp("Never", id: "org.example.never")
        let old = testApp("Old", id: "org.example.old", lastUsed: daysAgo(91))
        let recent = testApp("Recent", id: "org.example.recent", lastUsed: daysAgo(89))
        let system = testApp("System", id: "org.example.system", protected: true)
        let broken = testApp("Broken", id: "unknown.broken", protected: true, broken: true)

        #expect(AppInventory.isUnused(never, now: now))
        #expect(AppInventory.isUnused(old, now: now))
        #expect(!AppInventory.isUnused(recent, now: now))
        #expect(!AppInventory.isUnused(system, now: now))

        var filters = AppFilters()
        filters.unused = true
        let shown = AppInventory.filtered([never, old, recent, system, broken], query: "", filters: filters, context: AppInventoryContext(now: now))
        #expect(Set(shown.map(\.bundleID)) == ["org.example.never", "org.example.old"])
    }

    @Test("Larger-than filters on measured bytes and skips unmeasured apps")
    func largerThan() {
        let big = testApp("Big", id: "org.example.big", bytes: 150_000_000)
        let small = testApp("Small", id: "org.example.small", bytes: 20_000_000)
        let unmeasured = testApp("Unknown", id: "org.example.unknown")

        var filters = AppFilters()
        filters.minBytes = 100_000_000
        let shown = AppInventory.filtered([big, small, unmeasured], query: "", filters: filters, context: AppInventoryContext(now: now))
        #expect(shown.map(\.bundleID) == ["org.example.big"])
    }

    @Test("Source filters pick Homebrew and App Store apps")
    func sourceFilters() {
        let brew = testApp("Brew", id: "org.example.brew", source: .homebrew)
        let store = testApp("Store", id: "org.example.store", source: .appStore)
        let direct = testApp("Direct", id: "org.example.direct")

        var filters = AppFilters()
        filters.homebrew = true
        #expect(AppInventory.filtered([brew, store, direct], query: "", filters: filters, context: AppInventoryContext(now: now)).map(\.bundleID) == ["org.example.brew"])

        filters.homebrew = false
        filters.appStore = true
        #expect(AppInventory.filtered([brew, store, direct], query: "", filters: filters, context: AppInventoryContext(now: now)).map(\.bundleID) == ["org.example.store"])
    }

    @Test("Fuzzy search matches names, bundle IDs, paths and developers")
    func fuzzySearch() {
        let code = testApp(
            "Visual Studio Code", id: "com.microsoft.VSCode",
            path: "/Applications/Visual Studio Code.app",
            developer: "Microsoft Corporation")
        let other = testApp("Notes", id: "com.apple.Notes", path: "/System/Applications/Notes.app")

        #expect(AppInventory.matches(code, query: "vsc"))
        #expect(AppInventory.matches(code, query: "visual studio"))
        #expect(AppInventory.matches(code, query: "  VSCODE "))
        #expect(AppInventory.matches(code, query: "microsoft"))
        #expect(AppInventory.matches(code, query: "com.microsoft"))
        #expect(AppInventory.matches(code, query: "/Applications/Visual"))
        #expect(AppInventory.matches(code, query: ""))
        #expect(!AppInventory.matches(other, query: "vsc"))
        #expect(!AppInventory.matches(other, query: "code"))
    }

    @Test("Search and filters combine, and protected apps stay hidden unless broken")
    func combinedAndVisible() {
        let a = testApp("Visual One", id: "org.example.one", bytes: 50_000_000, source: .homebrew)
        let b = testApp("Visual Two", id: "org.example.two", bytes: 5_000_000, source: .homebrew)
        let c = testApp("Other", id: "org.example.three", bytes: 500_000_000, source: .homebrew)
        let system = testApp("Visual System", id: "com.apple.visual", bytes: 900_000_000, protected: true, source: .homebrew)
        let broken = testApp(
            "Visual Broken", id: "unknown.visual-broken", bytes: 20_000_000,
            protected: true, source: .homebrew, broken: true, inode: 9)

        var filters = AppFilters()
        filters.homebrew = true
        filters.minBytes = 10_000_000
        let shown = AppInventory.visible(
            [a, b, c, system, broken], query: "visual", filters: filters,
            context: AppInventoryContext(now: now), sort: .size)
        #expect(shown.map(\.name) == ["Visual One", "Visual Broken"])
    }

    @Test("Sorting covers size, last use, name, install date and developer")
    func sorting() {
        let a = testApp("Alpha", id: "org.example.a", bytes: 10, lastUsed: daysAgo(5), developer: "Zeta Studio", installDate: daysAgo(100), inode: 1)
        let b = testApp("Beta", id: "org.example.b", bytes: 30, lastUsed: daysAgo(50), developer: "Acme Inc", installDate: daysAgo(1), inode: 2)
        let c = testApp("Gamma", id: "org.example.c", bytes: nil, lastUsed: nil, developer: nil, installDate: nil, inode: 3)
        let apps = [a, b, c]

        #expect(AppInventory.sorted(apps, by: .size).map(\.name) == ["Beta", "Alpha", "Gamma"])
        #expect(AppInventory.sorted(apps, by: .lastUsed).map(\.name) == ["Gamma", "Beta", "Alpha"])
        #expect(AppInventory.sorted(apps, by: .name).map(\.name) == ["Alpha", "Beta", "Gamma"])
        #expect(AppInventory.sorted(apps, by: .installDate).map(\.name) == ["Beta", "Alpha", "Gamma"])
        #expect(AppInventory.sorted(apps, by: .developer).map(\.name) == ["Beta", "Alpha", "Gamma"])
    }

    @Test("Sort ties fall back to name")
    func sortTies() {
        let b = testApp("Beta", id: "org.example.b", bytes: 10, inode: 2)
        let a = testApp("Alpha", id: "org.example.a", bytes: 10, inode: 1)
        #expect(AppInventory.sorted([b, a], by: .size).map(\.name) == ["Alpha", "Beta"])
        #expect(AppInventory.sorted([b, a], by: .installDate).map(\.name) == ["Alpha", "Beta"])
    }

    @Test("Grouping by developer keeps the current sort inside sections and puts unknown last")
    func grouping() {
        let sorted = [
            testApp("Beta", id: "org.example.b", developer: "Acme Inc", inode: 2),
            testApp("Gamma", id: "org.example.c", developer: nil, inode: 3),
            testApp("Alpha", id: "org.example.a", developer: "Acme Inc", inode: 1),
            testApp("Delta", id: "org.example.d", developer: "Zeta Studio", inode: 4)
        ]
        let sections = AppInventory.sections(sorted)
        #expect(sections.map(\.title) == ["Acme Inc", "Zeta Studio", "Unknown developer"])
        #expect(sections[0].apps.map(\.name) == ["Beta", "Alpha"])
        #expect(sections[2].apps.map(\.name) == ["Gamma"])
    }

    @Test("Filters round-trip through JSON")
    func filtersCodable() throws {
        var filters = AppFilters()
        filters.running = true
        filters.duplicates = true
        filters.minBytes = 500_000_000
        let data = try JSONEncoder().encode(filters)
        #expect(try JSONDecoder().decode(AppFilters.self, from: data) == filters)
    }
}

@Suite("App inventory discovery")
struct AppDiscoveryEnrichmentTests {
    private struct Fixture {
        let home: URL
        let policy: PathPolicy

        init() throws {
            var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
            realpath(FileManager.default.temporaryDirectory.path, &buffer)
            home = URL(fileURLWithPath: String(cString: buffer))
                .appendingPathComponent("banish-inventory-" + UUID().uuidString)
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent("Applications"), withIntermediateDirectories: true)
            policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
        }

        func write(_ path: String, _ data: Data = Data("x".utf8)) throws {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }

        func plist(_ path: String, _ values: [String: Any]) throws {
            try write(path, try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0))
        }

        func remove() { try? FileManager.default.removeItem(at: home) }
    }

    @Test("Receipt apps are App Store installs with an install date")
    func appStoreInstall() throws {
        let f = try Fixture(); defer { f.remove() }
        try f.plist("Applications/Store.app/Contents/Info.plist", [
            "CFBundleIdentifier": "org.example.store", "CFBundleName": "Store",
            "CFBundleShortVersionString": "2.1", "CFBundleExecutable": "store"
        ])
        try f.write("Applications/Store.app/Contents/MacOS/store", Data("not a binary".utf8))
        try f.write("Applications/Store.app/Contents/_MASReceipt", Data("receipt".utf8))
        let before = Date()
        let result = try AppDiscovery(policy: f.policy).load()
        let app = try #require(result.apps.first { $0.bundleID == "org.example.store" })

        #expect(!app.broken)
        #expect(app.isAppStore)
        #expect(app.source == .appStore)
        #expect(!app.protected)
        let installed = try #require(app.installDate)
        #expect(installed >= before.addingTimeInterval(-5) && installed <= Date().addingTimeInterval(5))
        #expect(result.warnings.isEmpty)
    }

    @Test("A receipt folder is not an App Store receipt; plain apps are direct installs")
    func directInstall() throws {
        let f = try Fixture(); defer { f.remove() }
        try f.plist("Applications/Direct.app/Contents/Info.plist", [
            "CFBundleIdentifier": "org.example.direct", "CFBundleName": "Direct", "CFBundleExecutable": "direct"
        ])
        try f.write("Applications/Direct.app/Contents/MacOS/direct", Data("not a binary".utf8))
        try FileManager.default.createDirectory(
            at: f.home.appendingPathComponent("Applications/Direct.app/Contents/_MASReceipt"),
            withIntermediateDirectories: true, attributes: nil)
        let result = try AppDiscovery(policy: f.policy).load()
        let app = try #require(result.apps.first { $0.bundleID == "org.example.direct" })

        #expect(!app.isAppStore)
        #expect(app.source == .direct)
        #expect(!app.broken)
        #expect(app.developer == nil)
        #expect(app.teamID == nil)
        #expect(app.signature == nil)
    }

    @Test("A damaged bundle is listed as broken and protected, with a warning")
    func damagedBundle() throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Applications/Damaged.app/Contents/Info.plist", Data("not a plist".utf8))
        try FileManager.default.createDirectory(
            at: f.home.appendingPathComponent("Applications/Empty.app/Contents"), withIntermediateDirectories: true)
        let result = try AppDiscovery(policy: f.policy).load()

        let damaged = try #require(result.apps.first { $0.name == "Damaged" })
        #expect(damaged.broken)
        #expect(damaged.protected)
        #expect(damaged.bundleID == "unknown.damaged")
        #expect(damaged.version == "Unknown")
        #expect(damaged.url.lastPathComponent == "Damaged.app")

        let empty = try #require(result.apps.first { $0.name == "Empty" })
        #expect(empty.broken)
        #expect(empty.protected)

        #expect(result.warnings.contains { $0.contains("Damaged.app") })
        #expect(result.warnings.contains { $0.contains("Empty.app") })
    }

    @Test("A valid plist without its executable is broken")
    func missingExecutable() throws {
        let f = try Fixture(); defer { f.remove() }
        try f.plist("Applications/NoBinary.app/Contents/Info.plist", [
            "CFBundleIdentifier": "org.example.nobinary", "CFBundleName": "NoBinary", "CFBundleExecutable": "missing"
        ])
        let result = try AppDiscovery(policy: f.policy).load()
        let app = try #require(result.apps.first { $0.name == "NoBinary" })
        #expect(app.broken)
        #expect(app.protected)
        #expect(app.bundleID == "unknown.nobinary")
        #expect(result.warnings.contains { $0.contains("NoBinary.app") })
    }
}
