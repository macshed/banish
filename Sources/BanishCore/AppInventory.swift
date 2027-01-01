import Foundation

public enum AppSource: String, Codable, Sendable {
    case appStore
    case homebrew
    case direct

    /// App Store receipt wins; otherwise a Caskroom path (or the symlink target
    /// the app was installed from) means Homebrew; everything else is direct.
    public static func classify(path: String, resolvedPath: String? = nil, isAppStore: Bool) -> AppSource {
        if isAppStore { return .appStore }
        if isCaskroom(path) || (resolvedPath.map(isCaskroom) ?? false) { return .homebrew }
        return .direct
    }

    private static func isCaskroom(_ path: String) -> Bool {
        path.hasPrefix("/opt/homebrew/Caskroom/") || path.hasPrefix("/usr/local/Caskroom/")
    }
}

public enum AppSort: String, CaseIterable, Identifiable, Sendable {
    case size = "Size"
    case lastUsed = "Longest unused"
    case name = "Name"
    case installDate = "Install date"
    case developer = "Developer"
    public var id: Self { self }
}

public struct AppFilters: Codable, Equatable, Sendable {
    public var running = false
    public var recentlyInstalled = false
    public var unused = false
    public var intelOnly = false
    public var duplicates = false
    public var homebrew = false
    public var appStore = false
    public var unsigned = false
    public var minBytes: Int64?

    public init() {}

    public var activeCount: Int {
        let flags = [running, recentlyInstalled, unused, intelOnly, duplicates, homebrew, appStore, unsigned]
        return flags.filter { $0 }.count + (minBytes == nil ? 0 : 1)
    }
}

public struct AppInventoryContext: Sendable {
    public let runningBundleIDs: Set<String>
    public let now: Date

    public init(runningBundleIDs: Set<String> = [], now: Date = Date()) {
        self.runningBundleIDs = runningBundleIDs
        self.now = now
    }
}

public struct AppSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let apps: [InstalledApp]
}

/// Pure search, filter, sort and grouping over a loaded app list.
public enum AppInventory {
    public static let recentInterval: TimeInterval = 30 * 86_400
    public static let unusedInterval: TimeInterval = 90 * 86_400
    public static let unknownDeveloper = "Unknown developer"

    // MARK: Insights

    /// Lowercased bundle IDs that more than one listed app shares.
    public static func duplicateIDs(in apps: [InstalledApp]) -> Set<String> {
        var counts: [String: Int] = [:]
        for app in apps where !app.broken && !app.bundleID.isEmpty {
            counts[app.bundleID.lowercased(), default: 0] += 1
        }
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    /// Lowercased bundle ID -> versions installed more than once.
    public static func multipleVersions(in apps: [InstalledApp]) -> [String: Set<String>] {
        var versions: [String: Set<String>] = [:]
        let duplicates = duplicateIDs(in: apps)
        for app in apps where duplicates.contains(app.bundleID.lowercased()) {
            versions[app.bundleID.lowercased(), default: []].insert(app.version)
        }
        return versions.filter { $0.value.count > 1 }
    }

    public static func isRunning(_ app: InstalledApp, running: Set<String>) -> Bool {
        guard !running.isEmpty else { return false }
        let ids = app.helperIDs.union(app.bundleID.isEmpty ? [] : [app.bundleID])
        return !running.isDisjoint(with: ids)
    }

    public static func isRecentlyInstalled(_ app: InstalledApp, now: Date) -> Bool {
        guard let installDate = app.installDate else { return false }
        return installDate >= now.addingTimeInterval(-recentInterval)
    }

    /// No recorded use, or last used longer than 90 days ago. System apps never count.
    public static func isUnused(_ app: InstalledApp, now: Date) -> Bool {
        guard !app.protected else { return false }
        guard let lastUsed = app.lastUsed else { return true }
        return lastUsed < now.addingTimeInterval(-unusedInterval)
    }

    public static func isIntelOnly(_ app: InstalledApp) -> Bool {
        app.architectures == "Intel"
    }

    public static func isUnsigned(_ app: InstalledApp) -> Bool {
        app.signature == nil
    }

    // MARK: Search

    private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var remaining = needle.makeIterator()
        guard var current = remaining.next() else { return true }
        for character in haystack where character == current {
            guard let next = remaining.next() else { return true }
            current = next
        }
        return false
    }

    public static func matches(_ app: InstalledApp, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let fields = [
            app.name, app.bundleID, app.url.path,
            app.developer ?? "", app.teamID ?? ""
        ].map { $0.lowercased() }
        // Every whitespace-separated token must match some field, either as a
        // substring or as a subsequence ("vsc" -> "Visual Studio Code").
        return trimmed.split(whereSeparator: \.isWhitespace).allSatisfy { token in
            let part = String(token)
            return fields.contains { $0.contains(part) || isSubsequence(part, of: $0) }
        }
    }

    // MARK: Filter

    public static func filtered(
        _ apps: [InstalledApp],
        query: String,
        filters: AppFilters,
        context: AppInventoryContext
    ) -> [InstalledApp] {
        let duplicates = filters.duplicates ? duplicateIDs(in: apps) : []
        return apps.filter { app in
            guard matches(app, query: query) else { return false }
            if filters.running && !isRunning(app, running: context.runningBundleIDs) { return false }
            if filters.recentlyInstalled && !isRecentlyInstalled(app, now: context.now) { return false }
            if filters.unused && !isUnused(app, now: context.now) { return false }
            if filters.intelOnly && !isIntelOnly(app) { return false }
            if filters.duplicates && !duplicates.contains(app.bundleID.lowercased()) { return false }
            if filters.homebrew && app.source != .homebrew { return false }
            if filters.appStore && app.source != .appStore { return false }
            if filters.unsigned && !isUnsigned(app) { return false }
            if let minBytes = filters.minBytes, (app.bytes ?? -1) < minBytes { return false }
            return true
        }
    }

    // MARK: Sort

    private static func nameOrder(_ left: InstalledApp, _ right: InstalledApp) -> Bool {
        let order = left.name.localizedCaseInsensitiveCompare(right.name)
        return order == .orderedSame ? left.url.path < right.url.path : order == .orderedAscending
    }

    public static func sorted(_ apps: [InstalledApp], by sort: AppSort) -> [InstalledApp] {
        apps.sorted { left, right in
            switch sort {
            case .size:
                if left.bytes != right.bytes { return (left.bytes ?? -1) > (right.bytes ?? -1) }
            case .lastUsed:
                if left.lastUsed != right.lastUsed {
                    return (left.lastUsed ?? .distantPast) < (right.lastUsed ?? .distantPast)
                }
            case .name:
                break
            case .installDate:
                if left.installDate != right.installDate {
                    return (left.installDate ?? .distantPast) > (right.installDate ?? .distantPast)
                }
            case .developer:
                let l = left.developer?.trimmingCharacters(in: .whitespaces) ?? ""
                let r = right.developer?.trimmingCharacters(in: .whitespaces) ?? ""
                if l.isEmpty != r.isEmpty { return !l.isEmpty }
                if l != r {
                    let order = l.localizedCaseInsensitiveCompare(r)
                    return order == .orderedSame ? l < r : order == .orderedAscending
                }
            }
            return nameOrder(left, right)
        }
    }

    /// What the Apps list shows: protected apps stay hidden unless they are
    /// broken bundles (listed for information, never removable).
    public static func visible(
        _ apps: [InstalledApp],
        query: String,
        filters: AppFilters,
        context: AppInventoryContext,
        sort: AppSort
    ) -> [InstalledApp] {
        let listed = apps.filter { !$0.protected || $0.broken }
        return sorted(filtered(listed, query: query, filters: filters, context: context), by: sort)
    }

    /// Groups already-sorted apps by developer, keeping that order inside each
    /// section. Sections sort by developer; "Unknown developer" comes last.
    public static func sections(_ apps: [InstalledApp]) -> [AppSection] {
        var groups: [String: [InstalledApp]] = [:]
        for app in apps {
            let developer = app.developer?.trimmingCharacters(in: .whitespaces) ?? ""
            let title = developer.isEmpty ? unknownDeveloper : developer
            groups[title, default: []].append(app)
        }
        return groups.keys.sorted { left, right in
            let leftUnknown = left == unknownDeveloper
            let rightUnknown = right == unknownDeveloper
            if leftUnknown != rightUnknown { return !leftUnknown }
            let order = left.localizedCaseInsensitiveCompare(right)
            return order == .orderedSame ? left < right : order == .orderedAscending
        }
        .map { AppSection(id: $0, title: $0, apps: groups[$0] ?? []) }
    }
}
