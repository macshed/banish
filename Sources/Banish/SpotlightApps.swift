import CoreServices
import Foundation
import BanishCore

/// Thread-safe holder for bundle IDs of apps Spotlight sees outside Banish's
/// application folders. Read by the leftover scanner and the cleanup recheck.
final class ExternalApps: @unchecked Sendable {
    static let shared = ExternalApps()
    private let lock = NSLock()
    private var ids = Set<String>()

    func replace(_ new: Set<String>) {
        lock.lock()
        ids = new
        lock.unlock()
    }

    func contains(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return ids.contains(id.lowercased())
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return ids.count
    }
}

/// A bounded Spotlight metadata query. No file contents are read; a timeout
/// returns whatever metadata the query gathered so far (possibly nothing).
@MainActor
enum SpotlightApps {
    static func refresh(policy: PathPolicy) async -> Set<String> {
        let items = await query(timeout: .milliseconds(1500))
        let ids = SpotlightInventory.externalBundleIDs(items, policy: policy)
        ExternalApps.shared.replace(ids)
        return ids
    }

    private static func query(timeout: Duration) async -> [SpotlightApp] {
        await withCheckedContinuation { continuation in
            let query = NSMetadataQuery()
            query.predicate = NSPredicate(format: "kMDItemContentType == 'com.apple.application-bundle'")
            query.searchScopes = [NSMetadataQueryLocalComputerScope]
            query.notificationBatchingInterval = 0.2

            var finished = false
            var observers: [NSObjectProtocol] = []
            let lock = NSLock()

            func collect() -> [SpotlightApp] {
                (query.results as? [NSMetadataItem] ?? []).compactMap { item in
                    guard let id = item.value(forAttribute: kMDItemCFBundleIdentifier as String) as? String,
                          let path = item.value(forAttribute: kMDItemPath as String) as? String else {
                        return nil
                    }
                    return SpotlightApp(path: path, bundleID: id)
                }
            }

            func finish() {
                lock.lock()
                let alreadyFinished = finished
                finished = true
                lock.unlock()
                guard !alreadyFinished else { return }
                query.stop()
                for observer in observers { NotificationCenter.default.removeObserver(observer) }
                continuation.resume(returning: collect())
            }

            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
            ) { _ in MainActor.assumeIsolated { finish() } })

            query.start()
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                finish()
            }
        }
    }
}
