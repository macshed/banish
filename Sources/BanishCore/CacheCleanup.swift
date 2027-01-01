import Foundation

/// Caches and logs of an app that stays installed. Only items named exactly for
/// the app's own identifier (or its helpers, ShipIt) are offered, nothing is
/// preselected, and the app must not be running when they move.
public struct CacheCleanupScanner: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public func scan(_ app: InstalledApp, inventory: [InstalledApp]) async throws -> ScanResult {
        guard !app.protected else {
            throw BanishError.unsafe("This application is protected.")
        }

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id == app.bundleID else {
            throw BanishError.changed
        }

        let others = inventory.filter { $0.url.path != app.url.path }
        let duplicate = others.first { $0.bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame }
        let otherIDs = Set(others.flatMap { [$0.bundleID] + $0.helperIDs })
        let otherNames = Set(others.flatMap(\.names))
        var warnings = Set<String>()
        var found: [Candidate] = []

        for (category, root) in policy.roots where category == .cache || category == .logs {
            try Task.checkCancellation()

            do {
                try FileSafety.verifyAncestors(of: root)
                let rootInfo = try FileSafety.identity(root)
                guard rootInfo.directory else { continue }

                let entries = try FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])

                for url in entries {
                    let name = url.lastPathComponent
                    // Exact identifier only: Matcher's exact, own-helper and ShipIt matches.
                    guard let match = Matcher.classify(
                        filename: name, bundleID: app.bundleID, appName: app.name,
                        category: category, names: app.names, helperIDs: app.helperIDs,
                        otherIDs: otherIDs, otherNames: otherNames),
                          match.eligibility == .standard else { continue }

                    var eligibility: Eligibility = .manual
                    var reason = category == .cache
                        ? "Named exactly for the app. Clearing it only removes caches the app rebuilds."
                        : "Named exactly for the app. Clearing it only removes logs the app can write again."
                    if let other = duplicate {
                        eligibility = .blocked
                        reason = "Another copy of this app (\(other.url.path)) uses this data, so it stays."
                    }

                    do {
                        let identity = try FileSafety.identity(url)
                        guard identity.device == rootInfo.device else {
                            warnings.insert("A mounted item in \(category.rawValue) was skipped.")
                            continue
                        }
                        found.append(Candidate(
                            url: url, category: category, confidence: match.confidence,
                            eligibility: eligibility, reason: reason, bytes: nil,
                            identity: identity, rootIdentity: rootInfo,
                            bundleID: app.bundleID, appURL: app.url, source: .cacheCleanup))
                    } catch {
                        warnings.insert("A link or unreadable item in \(category.rawValue) was skipped.")
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch {
                warnings.insert("\(category.rawValue) could not be read.")
            }
        }

        let protected = ProtectedItems(paths: policy.protectedPaths)
        let measured = found.filter { $0.eligibility != .blocked && !protected.covers($0.url) }
        let sizes = await SizeCalculator.measureAll(measured.map(\.url))
        var bytes: [String: Int64] = [:]
        for (item, size) in zip(measured, sizes) { bytes[item.url.path] = size }

        let candidates = found
            .map { item in
                let blocked = protected.covers(item.url)
                return Candidate(
                    url: item.url, category: item.category, confidence: item.confidence,
                    eligibility: blocked ? .blocked : item.eligibility,
                    reason: blocked
                        ? (protected.isProtected(item.url) ? "You protected this item." : "It contains an item you protected.")
                        : item.reason,
                    bytes: bytes[item.url.path], identity: item.identity,
                    rootIdentity: item.rootIdentity, bundleID: item.bundleID,
                    appURL: item.appURL, source: .cacheCleanup)
            }
            .sorted { left, right in
                if (left.bytes ?? -1) != (right.bytes ?? -1) {
                    return (left.bytes ?? -1) > (right.bytes ?? -1)
                }
                return left.url.lastPathComponent.localizedCaseInsensitiveCompare(
                    right.url.lastPathComponent) == .orderedAscending
            }

        return ScanResult(candidates: candidates, warnings: warnings.sorted(), notes: [])
    }
}
