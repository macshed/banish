import Testing
import Foundation
@testable import BanishCore

private func app(
    _ name: String, _ id: String, bytes: Int64? = 0, lastUsed: Date? = nil,
    protected: Bool = false, path: String? = nil
) -> StorageAppInfo {
    StorageAppInfo(
        name: name, bundleID: id,
        url: URL(fileURLWithPath: path ?? "/Applications/\(name).app"),
        bytes: bytes, lastUsed: lastUsed, protected: protected)
}

private func group(
    _ category: BanishCore.Category, _ name: String, bytes: Int64, itemCount: Int = 1
) -> StorageGroup {
    let root: String
    switch category {
    case .application: root = "/Applications/"
    case .cache: root = "/Users/t/Library/Caches/"
    case .logs: root = "/Users/t/Library/Logs/"
    case .preferences: root = "/Users/t/Library/Preferences/"
    case .support: root = "/Users/t/Library/Application Support/"
    case .containers: root = "/Users/t/Library/Containers/"
    case .groups: root = "/Users/t/Library/Group Containers/"
    case .savedState: root = "/Users/t/Library/Saved Application State/"
    case .web: root = "/Users/t/Library/WebKit/"
    case .launchAgents: root = "/Users/t/Library/LaunchAgents/"
    case .scripts: root = "/Users/t/Library/Application Scripts/"
    case .diagnostics: root = "/Users/t/Library/Logs/DiagnosticReports/"
    }
    return StorageGroup(
        category: category, url: URL(fileURLWithPath: root + name),
        name: name, bytes: bytes, itemCount: itemCount)
}

private func fakeIdentity(_ inode: UInt64) -> FileIdentity {
    FileIdentity(device: 1, inode: inode, birthSeconds: 1, birthNanos: 0,
                 modifiedSeconds: 1, modifiedNanos: 0, directory: false)
}

private func orphanCandidate(path: String, bytes: Int64, bundleID: String = "org.gone.tool") -> Candidate {
    Candidate(
        url: URL(fileURLWithPath: path), category: .cache, confidence: .likely,
        eligibility: .standard, reason: "test", bytes: bytes,
        identity: fakeIdentity(1), rootIdentity: fakeIdentity(2),
        bundleID: bundleID, appURL: URL(fileURLWithPath: "/Applications/Gone.app"), source: .orphan)
}

private let day: TimeInterval = 86_400

@Suite("Storage insights")
struct StorageInsightsTests {

    @Test("Breakdown separates app bundles, rebuildable data and personal data")
    func breakdown() {
        let apps = [
            app("Alpha", "org.example.alpha", bytes: 1_000),
            app("Beta", "org.example.beta", bytes: 2_000),
            // No measured size: falls back to the scanned Application group.
            app("Gamma", "org.example.gamma", bytes: nil)
        ]
        let groups = [
            group(.application, "Gamma.app", bytes: 500),
            group(.cache, "org.example.alpha", bytes: 100),
            group(.logs, "org.example.alpha", bytes: 20),
            group(.savedState, "org.example.alpha.savedState", bytes: 5),
            group(.web, "org.example.beta", bytes: 30),
            group(.preferences, "org.example.alpha.plist", bytes: 1),
            group(.support, "Alpha", bytes: 200),
            group(.containers, "org.example.beta", bytes: 300),
            group(.groups, "group.org.example.shared", bytes: 40),
            group(.launchAgents, "org.example.alpha.plist", bytes: 2)
        ]
        let report = StorageInsights(installedApps: apps, dataGroups: groups).insights

        #expect(report.breakdown.applicationBytes == 3_500)
        #expect(report.breakdown.rebuildableBytes == 155)
        #expect(report.breakdown.personalBytes == 543)
        #expect(report.breakdown.associatedDataBytes == 698)
        #expect(report.breakdown.totalBytes == 4_198)
        #expect(report.breakdown.applicationCount == 3)

        #expect(StorageDataKind.of(.cache) == .rebuildable)
        #expect(StorageDataKind.of(.logs) == .rebuildable)
        #expect(StorageDataKind.of(.savedState) == .rebuildable)
        #expect(StorageDataKind.of(.web) == .rebuildable)
        #expect(StorageDataKind.of(.preferences) == .personal)
        #expect(StorageDataKind.of(.support) == .personal)
        #expect(StorageDataKind.of(.containers) == .personal)
        #expect(StorageDataKind.of(.groups) == .personal)
        #expect(StorageDataKind.of(.application) == nil)

        // Largest category first, counts included.
        #expect(report.byCategory.first?.category == .application)
        #expect(report.byCategory.first?.count == 1)
        #expect(report.byCategory.first { $0.category == .containers }?.bytes == 300)
    }

    @Test("Developer usage groups apps and attributed data by vendor")
    func developerGrouping() {
        let apps = [
            app("Alpha", "org.example.alpha", bytes: 1_000),
            app("Alpha Pro", "org.example.alpha-pro", bytes: 2_000),
            app("Solo", "com.other.solo", bytes: 500)
        ]
        let groups = [
            group(.cache, "org.example.alpha", bytes: 100),
            group(.preferences, "org.example.alpha.plist", bytes: 10),
            group(.support, "Alpha Pro", bytes: 200),
            group(.cache, "org.example.alpha.helper", bytes: 50),
            group(.groups, "group.org.example.shared", bytes: 999),
            group(.cache, "com.other.solo", bytes: 40)
        ]
        let report = StorageInsights(installedApps: apps, dataGroups: groups).insights

        let example = report.developers.first { $0.vendor == "org.example" }
        #expect(example?.appCount == 2)
        #expect(example?.appBytes == 3_000)
        #expect(example?.dataBytes == 360)
        #expect(example?.totalBytes == 3_360)

        let other = report.developers.first { $0.vendor == "com.other" }
        #expect(other?.appCount == 1)
        #expect(other?.appBytes == 500)
        #expect(other?.dataBytes == 40)

        // Group containers cannot be attributed safely and are reported separately.
        #expect(report.unattributedDataBytes == 999)
        // Sorted by total bytes descending.
        #expect(report.developers.map(\.vendor) == ["org.example", "com.other"])
    }

    @Test("Largest lists honour top N and deterministic tie-breaks")
    func largestLists() {
        let apps = [
            app("Small", "org.example.small", bytes: 10),
            app("Big", "org.example.big", bytes: 900),
            app("Tie", "org.example.tie", bytes: 900, path: "/Users/t/Applications/Tie.app")
        ]
        let groups = [
            group(.cache, "org.example.big", bytes: 400),
            group(.cache, "org.example.small", bytes: 300),
            group(.support, "Big", bytes: 500),
            group(.application, "Big.app", bytes: 900)
        ]
        let orphans = [
            orphanCandidate(path: "/Users/t/Library/Caches/org.gone.small", bytes: 5),
            orphanCandidate(path: "/Users/t/Library/Caches/org.gone.big", bytes: 50),
            orphanCandidate(path: "/Users/t/Library/Caches/org.gone.mid", bytes: 25),
            Candidate(url: URL(fileURLWithPath: "/Users/t/Library/Caches/org.gone.unknown"),
                      category: .cache, confidence: .review, eligibility: .manual, reason: "test",
                      bytes: nil, identity: fakeIdentity(3), rootIdentity: fakeIdentity(2),
                      bundleID: "org.gone.unknown", appURL: URL(fileURLWithPath: "/Applications/Gone.app"))
        ]
        let report = StorageInsights(
            installedApps: apps, dataGroups: groups, leftovers: orphans, topN: 2).insights

        #expect(report.largestApps.map(\.app.name) == ["Big", "Tie"])
        #expect(report.largestDataGroups.map(\.name) == ["Big", "org.example.big"])
        // Application groups are not data directories; candidates without bytes are ignored.
        #expect(report.largestOrphans.map(\.bytes) == [50, 25])
    }

    @Test("Unused buckets count days exactly and separate never-opened apps", arguments: [30, 90, 180, 365])
    func unusedBuckets(days: Int) {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let cutoff = now.addingTimeInterval(-Double(days) * day)
        let apps = [
            app("Exactly", "org.example.exactly", bytes: 100, lastUsed: cutoff),
            app("Older", "org.example.older", bytes: 300, lastUsed: cutoff.addingTimeInterval(-1)),
            app("Newer", "org.example.newer", bytes: 500, lastUsed: cutoff.addingTimeInterval(1)),
            app("Never", "org.example.never", bytes: 200, lastUsed: nil),
            app("Kept", "org.example.kept", bytes: 400, lastUsed: cutoff.addingTimeInterval(-100), protected: true)
        ]
        let report = StorageInsights(
            installedApps: apps, dataGroups: [], now: now, unusedThresholds: [days]).insights
        let bucket = report.unusedBuckets[0]

        #expect(bucket.days == days)
        // On the cutoff is not "older than"; protected apps never appear.
        #expect(bucket.stale.map(\.app.name) == ["Older"])
        #expect(bucket.neverOpened.map(\.app.name) == ["Never"])
        #expect(bucket.staleBytes == 300)
        #expect(bucket.neverOpenedBytes == 200)
        #expect(bucket.totalBytes == 500)
        #expect(bucket.count == 2)
    }

    @Test("Unused buckets are cumulative and sorted by threshold")
    func unusedBucketsCumulative() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let apps = [
            app("Recent", "org.example.recent", bytes: 1, lastUsed: now.addingTimeInterval(-10 * day)),
            app("MonthOld", "org.example.month", bytes: 2, lastUsed: now.addingTimeInterval(-40 * day)),
            app("YearOld", "org.example.year", bytes: 3, lastUsed: now.addingTimeInterval(-400 * day))
        ]
        let report = StorageInsights(
            installedApps: apps, dataGroups: [], now: now, unusedThresholds: [365, 30, 90, 180]).insights

        #expect(report.unusedBuckets.map(\.days) == [30, 90, 180, 365])
        #expect(report.unusedBuckets[0].count == 2)
        #expect(report.unusedBuckets[1].count == 1)
        #expect(report.unusedBuckets[2].count == 1)
        #expect(report.unusedBuckets[3].count == 1)
        #expect(report.unusedBuckets[3].stale.first?.app.name == "YearOld")
    }

    @Test("Duplicate bundle IDs sum every copy beyond the largest")
    func duplicates() {
        let apps = [
            app("Alpha", "org.example.alpha", bytes: 1_000, path: "/Applications/Alpha.app"),
            app("Alpha", "org.example.alpha", bytes: 600, path: "/Users/t/Applications/Alpha.app"),
            app("Alpha Beta", "ORG.EXAMPLE.ALPHA", bytes: 400, path: "/Applications/Alpha Copy.app"),
            app("Beta", "org.example.alpha-beta", bytes: 50, path: "/Applications/Beta.app"),
            app("Copy A", "org.example.dup", bytes: nil, path: "/Applications/Copy A.app"),
            app("Copy B", "org.example.dup", bytes: nil, path: "/Users/t/Applications/Copy B.app")
        ]
        let report = StorageInsights(installedApps: apps, dataGroups: []).insights

        #expect(report.duplicates.map(\.id) == ["org.example.alpha", "org.example.dup"])
        let alpha = report.duplicates[0]
        #expect(alpha.copies.first?.app.url.path == "/Applications/Alpha.app")
        #expect(alpha.redundantBytes == 1_000)
        // Two unmeasured copies: nothing provable is redundant.
        #expect(report.duplicates[1].redundantBytes == 0)
        #expect(report.duplicateBytes == 1_000)
    }

    @Test("Large data heuristic: threshold, owner share and top-decile fallback")
    func largeDataHeuristic() {
        let gb: Int64 = 1_000_000_000
        let apps = [
            app("Heavy", "org.example.heavy", bytes: 500_000_000),
            app("Balanced", "org.example.balanced", bytes: 10 * gb)
        ]
        let groups = [
            // 1.5 GB of a 2 GB footprint: flagged as share of app (75%).
            group(.cache, "org.example.heavy", bytes: 1_500_000_000),
            // 2 GB but only ~17% of a 12 GB footprint: large, not unusually so.
            group(.support, "org.example.balanced", bytes: 2 * gb),
            // Under 1 GB: never flagged, even though it dominates its app.
            group(.support, "org.example.small", bytes: 900_000_000),
            // Just under 50% share is not "> 50%": not flagged.
            group(.support, "org.example.half", bytes: gb),
            // Unowned groups: only the top decile is flagged.
            group(.cache, "com.orphan.one", bytes: 3 * gb),
            group(.cache, "com.orphan.two", bytes: 10_000),
            group(.cache, "com.orphan.three", bytes: 9_000),
            group(.cache, "com.orphan.four", bytes: 8_000)
        ]
        let report = StorageInsights(
            installedApps: apps + [
                app("Small", "org.example.small", bytes: 100_000_000),
                app("Half", "org.example.half", bytes: gb + 200)
            ],
            dataGroups: groups).insights

#expect(report.largeDataFlags.count == 2)

        let heavy = report.largeDataFlags.first { $0.group.name == "org.example.heavy" }
        #expect(heavy?.reason == .shareOfApp)
        #expect(heavy?.ownerName == "Heavy")
        #expect(heavy?.ownerBytes == 2_000_000_000)
        #expect(heavy?.share == 0.75)

        let orphan = report.largeDataFlags.first { $0.group.name == "com.orphan.one" }
        #expect(orphan?.reason == .topDecile)
        #expect(orphan?.ownerName == nil)

        let flagged = Set(report.largeDataFlags.map(\.group.name))
        #expect(!flagged.contains("org.example.balanced"))
        #expect(!flagged.contains("org.example.small"))
        #expect(!flagged.contains("org.example.half"))
        #expect(!flagged.contains("com.orphan.two"))
    }

    @Test("Large data heuristic honours custom threshold and share")
    func largeDataCustomThreshold() {
        let report = StorageInsights(
            installedApps: [app("Tiny", "org.example.tiny", bytes: 50)],
            dataGroups: [group(.cache, "org.example.tiny", bytes: 100)],
            largeDataThreshold: 100,
            largeDataShare: 0.5).insights
        #expect(report.largeDataFlags.map(\.group.name) == ["org.example.tiny"])
        #expect(report.largeDataFlags.first?.share == 100.0 / 150.0)

        // Exactly at the share boundary is not flagged.
        let boundary = StorageInsights(
            installedApps: [app("Even", "org.example.even", bytes: 100)],
            dataGroups: [group(.cache, "org.example.even", bytes: 100)],
            largeDataThreshold: 100,
            largeDataShare: 0.5).insights
        #expect(boundary.largeDataFlags.isEmpty)
    }

    @Test("Potential reclaimable counts only unprotected apps and their rebuildable data")
    func reclaimable() {
        let apps = [
            app("Alpha", "org.example.alpha", bytes: 1_000),
            app("Beta", "org.example.beta", bytes: 2_000),
            app("System", "com.apple.safari", bytes: 9_000, protected: true),
            app("NoSize", "org.example.nosize", bytes: nil)
        ]
        let groups = [
            group(.cache, "org.example.alpha", bytes: 300),
            group(.logs, "org.example.beta", bytes: 200),
            group(.web, "org.example.beta", bytes: 100),
            group(.savedState, "org.example.alpha.savedState", bytes: 50),
            // Protected app's cache is not offered as reclaimable.
            group(.cache, "com.apple.safari", bytes: 7_000),
            // Personal data is not counted as reclaimable.
            group(.support, "Alpha", bytes: 5_000),
            group(.preferences, "org.example.alpha.plist", bytes: 10),
            // Unknown owner is left out of the estimate.
            group(.cache, "com.unknown.thing", bytes: 4_000)
        ]
        let report = StorageInsights(installedApps: apps, dataGroups: groups).insights

        #expect(report.reclaimable.appCount == 3)
        #expect(report.reclaimable.appsBytes == 3_000)
        #expect(report.reclaimable.dataGroupCount == 4)
        #expect(report.reclaimable.rebuildableDataBytes == 650)
        #expect(report.reclaimable.totalBytes == 3_650)
    }

    @Test("Recovered storage sums history and aggregates by month in UTC")
    func recovery() {
        // 2026-01-31 23:30 UTC and 2026-02-01 00:30 UTC must land in different months.
        let jan = Date(timeIntervalSince1970: 1_769_902_200)
        let feb = Date(timeIntervalSince1970: 1_769_905_800)
        let candidate = Candidate(
            url: URL(fileURLWithPath: "/Applications/Old.app"), category: .application,
            confidence: .high, eligibility: .standard, reason: "test", bytes: 500,
            identity: fakeIdentity(1), rootIdentity: fakeIdentity(2),
            bundleID: "org.example.old", appURL: URL(fileURLWithPath: "/Applications/Old.app"))
        var moved = HistoryItem(candidate: candidate)
        moved.outcome = .moved
        var failed = HistoryItem(candidate: candidate)
        failed.outcome = .failed
        let entryJan = HistoryEntry(id: UUID(), appName: "Old", date: jan, items: [moved, failed])
        let entryFeb = HistoryEntry(id: UUID(), appName: "Older", date: feb, items: [moved])

        let report = StorageInsights(
            installedApps: [], dataGroups: [], history: [entryJan, entryFeb]).insights

        #expect(report.recovery.totalBytes == 1_000)
        #expect(report.recovery.movedItemCount == 2)
        #expect(report.recovery.entryCount == 2)
        #expect(report.recovery.byMonth.map(\.id) == [202602, 202601])
        #expect(report.recovery.byMonth[0].bytes == 500)
        #expect(report.recovery.byMonth[0].entryCount == 1)
        #expect(report.recovery.byMonth[1].bytes == 500)

        let empty = StorageInsights(installedApps: [], dataGroups: []).insights
        #expect(empty.recovery.totalBytes == 0)
        #expect(empty.recovery.byMonth.isEmpty)
    }

    @Test("CloudStorage detection is read-only and false when missing")
    func cloudStorage() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        let home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-cloud-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let url = StorageInsights.cloudStorageURL(home: home)
        #expect(!StorageInsights.hasCloudStorage(in: home))
        #expect(StorageInsights(installedApps: [], dataGroups: [], cloudStorageURL: url).insights.hasCloudStorageDirectory == false)

        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Library/CloudStorage"), withIntermediateDirectories: true)
        #expect(StorageInsights.hasCloudStorage(in: home))
        #expect(StorageInsights(installedApps: [], dataGroups: [], cloudStorageURL: url).insights.hasCloudStorageDirectory)
    }

    @Test("Empty inputs give an empty, safe report")
    func empty() {
        let report = StorageInsights(installedApps: [], dataGroups: []).insights
        #expect(report.breakdown.totalBytes == 0)
        #expect(report.developers.isEmpty)
        #expect(report.largestApps.isEmpty)
        #expect(report.largestDataGroups.isEmpty)
        #expect(report.largestOrphans.isEmpty)
        #expect(report.largeDataFlags.isEmpty)
        #expect(report.duplicates.isEmpty)
        #expect(report.duplicateBytes == 0)
        #expect(report.reclaimable.totalBytes == 0)
        #expect(report.unusedBuckets.count == 4)
        #expect(report.unusedBuckets.allSatisfy { $0.count == 0 })
        #expect(!report.hasCloudStorageDirectory)
    }
}

@Suite("Shared dependency insights (read-only)")
struct SharedDependenciesTests {

    private func installedApp(
        _ name: String, _ id: String, path: String, helpers: Set<String> = [], inode: UInt64 = 1
    ) -> InstalledApp {
        InstalledApp(
            name: name, bundleID: id, version: "1.0", url: URL(fileURLWithPath: path),
            bytes: nil, protected: false, identity: fakeIdentity(inode), helperIDs: helpers,
            names: [name], lastUsed: nil)
    }

    @Test("Vendor families group apps sharing the first two bundle ID components")
    func families() {
        let apps = [
            installedApp("Alpha", "org.example.alpha", path: "/Applications/Alpha.app", inode: 1),
            installedApp("Alpha Pro", "org.example.alpha-pro", path: "/Applications/Alpha Pro.app", inode: 2),
            installedApp("Beta", "org.example.beta", path: "/Applications/Beta.app", inode: 3),
            installedApp("Solo", "com.other.solo", path: "/Applications/Solo.app", inode: 4),
            installedApp("NoVendor", "nodots", path: "/Applications/NoVendor.app", inode: 5)
        ]
        let deps = SharedDependencies.from(apps: apps)

        #expect(deps.families.map(\.vendor) == ["org.example"])
        #expect(deps.families[0].apps.map(\.name) == ["Alpha", "Alpha Pro", "Beta"])
        #expect(deps.duplicates.isEmpty)
    }

    @Test("Cross-owned helpers match another app's bundle ID or vendor prefix")
    func crossOwnedHelpers() {
        let apps = [
            installedApp("Alpha", "org.example.alpha", path: "/Applications/Alpha.app",
                         helpers: ["org.example.alpha.helper", "com.other.beta", "org.example.other"], inode: 1),
            installedApp("Beta", "com.other.beta", path: "/Applications/Beta.app", inode: 2),
            installedApp("Other", "org.example.other.app", path: "/Applications/Other.app", inode: 3),
            installedApp("Different Vendor", "org.example.other", path: "/Applications/Different.app", inode: 4),
            installedApp("Unrelated", "net.third.thing", path: "/Applications/Unrelated.app", inode: 5)
        ]
        let deps = SharedDependencies.from(apps: apps)

        let ids = deps.crossOwnedHelpers.map(\.id)
        #expect(ids.contains("com.other.beta|/Applications/Alpha.app|/Applications/Beta.app"))
        // Helper ID literally equals the other app's vendor prefix.
        #expect(ids.contains("org.example.other|/Applications/Alpha.app|/Applications/Different.app"))
        // A helper only sharing a vendor with another app is not a cross-owned helper.
        #expect(!ids.contains { $0.hasPrefix("org.example.alpha.helper|") })
        #expect(!ids.contains { $0.contains("Unrelated.app") })
        #expect(deps.crossOwnedHelpers.allSatisfy { $0.ownerName == "Alpha" })

        // An app's helper equal to its own bundle ID is never reported against itself.
        let selfOnly = SharedDependencies.from(apps: [
            installedApp("Loop", "org.loop.app", path: "/Applications/Loop.app",
                         helpers: ["org.loop.app"], inode: 1)
        ])
        #expect(selfOnly.crossOwnedHelpers.isEmpty)
    }

    @Test("Duplicate bundle IDs list every installed copy")
    func duplicates() {
        let apps = [
            installedApp("Alpha", "org.example.alpha", path: "/Applications/Alpha.app", inode: 1),
            installedApp("Alpha", "org.example.alpha", path: "/Users/t/Applications/Alpha.app", inode: 2)
        ]
        let deps = SharedDependencies.from(apps: apps)
        #expect(deps.duplicates.map(\.id) == ["org.example.alpha"])
        #expect(deps.duplicates[0].paths == ["/Applications/Alpha.app", "/Users/t/Applications/Alpha.app"])
        #expect(!deps.isEmpty)
    }

    @Test("Explanations state the fact without overclaiming")
    func explanations() {
        let family = SharedDependencies.explain(.vendorFamily(vendor: "org.example", appNames: ["Alpha", "Beta"]))
        #expect(family.contains("org.example"))
        #expect(family.contains("Alpha"))
        #expect(family.localizedCaseInsensitiveContains("not"))

        let helper = SharedDependencies.explain(
            .crossOwnedHelper(helperID: "com.other.beta", owner: "Alpha", other: "Beta"))
        #expect(helper.contains("Alpha"))
        #expect(helper.contains("Beta"))
        #expect(helper.contains("com.other.beta"))

        let duplicate = SharedDependencies.explain(
            .duplicateBundle(bundleID: "org.example.alpha", appNames: ["Alpha", "Alpha"]))
        #expect(duplicate.contains("org.example.alpha"))
    }

    @Test("Empty app list yields nothing")
    func emptyInput() {
        let deps = SharedDependencies.from(apps: [])
        #expect(deps.isEmpty)
        #expect(deps.families.isEmpty)
        #expect(deps.crossOwnedHelpers.isEmpty)
        #expect(deps.duplicates.isEmpty)
    }
}
