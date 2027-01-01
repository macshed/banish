import Foundation

/// Read-only view of the history file and its backup. Unlike OperationCoordinator,
/// inspecting never writes, repairs or recovers anything.
public struct HistoryInspection: Sendable {
    public let historyURL: URL
    public let backupURL: URL
    public let historyExists: Bool
    public let historyReadable: Bool
    public let historyValid: Bool
    public let backupExists: Bool
    public let backupValid: Bool
    /// Entries from the history file, or from the backup when the history is damaged;
    /// nil when the history exists but neither copy can be decoded.
    public let entries: [HistoryEntry]?
    public let backupEntriesCount: Int
    public let problem: String?

    public var entriesCount: Int { entries?.count ?? 0 }
    public var damaged: Bool { historyExists && !historyValid }
    public var hasHardProblem: Bool { historyExists && !historyValid && !backupValid }
}

public enum HistoryDiagnostics {
    public static func historyURL(policy: PathPolicy = PathPolicy()) -> URL {
        policy.library.appendingPathComponent("Application Support/Banish/history.json")
    }

    public static func backupURL(for historyURL: URL) -> URL {
        historyURL.deletingLastPathComponent().appendingPathComponent("history.backup.json")
    }

    public static func inspect(
        policy: PathPolicy = PathPolicy(),
        historyURL: URL? = nil
    ) -> HistoryInspection {
        let file = historyURL ?? Self.historyURL(policy: policy)
        return inspect(historyURL: file, backupURL: backupURL(for: file))
    }

    public static func inspect(historyURL: URL, backupURL: URL) -> HistoryInspection {
        let fm = FileManager.default
        let historyExists = fm.fileExists(atPath: historyURL.path)
        let backupExists = fm.fileExists(atPath: backupURL.path)

        var historyReadable = false
        var historyValid = false
        var historyEntries: [HistoryEntry]?
        var problem: String?

        if historyExists {
            if let data = try? Data(contentsOf: historyURL) {
                historyReadable = true
                if let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
                    historyValid = true
                    historyEntries = decoded
                } else {
                    problem = "History file is damaged and cannot be read."
                }
            } else {
                problem = "History file could not be read."
            }
        }

        var backupValid = false
        var backupEntries: [HistoryEntry]?
        if backupExists,
           let data = try? Data(contentsOf: backupURL),
           let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            backupValid = true
            backupEntries = decoded
        }

        let entries: [HistoryEntry]?
        if !historyExists {
            entries = []
        } else if historyValid {
            entries = historyEntries ?? []
        } else if backupValid {
            entries = backupEntries ?? []
            problem = (problem ?? "History file is damaged.") +
                " A readable backup is available and would be restored by the app."
        } else {
            entries = nil
            problem = (problem ?? "History file is damaged.") +
                " No readable backup was found."
        }

        return HistoryInspection(
            historyURL: historyURL,
            backupURL: backupURL,
            historyExists: historyExists,
            historyReadable: historyReadable,
            historyValid: historyValid,
            backupExists: backupExists,
            backupValid: backupValid,
            entries: entries,
            backupEntriesCount: backupEntries?.count ?? 0,
            problem: problem
        )
    }
}

public struct SizeCacheStatus: Sendable, Equatable {
    public let exists: Bool
    public let valid: Bool
    public let entries: Int
}

public enum SizeCacheDiagnostics {
    public static func url(policy: PathPolicy = PathPolicy()) -> URL {
        policy.library.appendingPathComponent("Application Support/Banish/size-cache.json")
    }

    public static func inspect(url: URL) -> SizeCacheStatus {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return SizeCacheStatus(exists: false, valid: false, entries: 0)
        }
        guard let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode([String: CachedSize].self, from: data) else {
            return SizeCacheStatus(exists: true, valid: false, entries: 0)
        }
        return SizeCacheStatus(exists: true, valid: true, entries: cache.count)
    }
}
