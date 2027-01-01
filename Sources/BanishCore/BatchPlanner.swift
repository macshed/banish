import Foundation

/// One app's share of a batch removal: the app and the certain files to move with it.
public struct BatchRemovalItem: Sendable {
    public let app: InstalledApp
    public let plan: [Candidate]

    public init(app: InstalledApp, plan: [Candidate]) {
        self.app = app
        self.plan = plan
    }

    public var movedBytes: Int64 {
        plan.compactMap(\.bytes).reduce(0, +)
    }
}

/// Plans one removal pass for several apps at once.
public enum BatchPlanner {
    /// Per-app plans of only the preselected (certain) items, apps in the order given.
    /// A path claimed by more than one selected app is moved once, by the first app.
    /// Blocked items (including data shared by a duplicate copy of an app) never move.
    public static func make(apps: [InstalledApp], scans: [String: ScanResult]) -> [BatchRemovalItem] {
        var claimed = Set<String>()
        var result: [BatchRemovalItem] = []

        for app in apps where !app.protected {
            guard let scan = scans[app.url.path] else { continue }

            let preselected = Set(scan.candidates.filter(\.preselected).map(\.id))
            let plan = RemovalPlanner.make(candidates: scan.candidates, selection: preselected)
                .filter { candidate in
                    candidate.eligibility != .blocked &&
                        candidate.bundleID == app.bundleID &&
                        candidate.appURL.path == app.url.path &&
                        claimed.insert(candidate.url.path).inserted
                }

            if !plan.isEmpty {
                result.append(BatchRemovalItem(app: app, plan: plan))
            }
        }

        return result
    }
}
