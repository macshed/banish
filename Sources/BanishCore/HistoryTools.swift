import Foundation

// MARK: - Filtering

public enum HistoryDateRange: String, CaseIterable, Identifiable, Sendable {
    case all
    case last7Days
    case last30Days
    case thisYear

    public var id: Self { self }
}

public struct HistoryFilter: Sendable {
    public var search: String
    public var appName: String?
    public var range: HistoryDateRange

    public init(search: String = "", appName: String? = nil, range: HistoryDateRange = .all) {
        self.search = search
        self.appName = appName
        self.range = range
    }

    /// Distinct app names in an entry list, sorted for a menu.
    public static func appNames(in entries: [HistoryEntry]) -> [String] {
        Array(Set(entries.map(\.appName))).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func apply(
        to entries: [HistoryEntry],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [HistoryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let cutoff: Date? = switch range {
        case .all: nil
        case .last7Days: now.addingTimeInterval(-7 * 86_400)
        case .last30Days: now.addingTimeInterval(-30 * 86_400)
        case .thisYear: nil
        }

        return entries.filter { entry in
            if let appName, entry.appName != appName { return false }
            if let cutoff, entry.date < cutoff { return false }
            if range == .thisYear,
               calendar.component(.year, from: entry.date) != calendar.component(.year, from: now) {
                return false
            }
            guard !query.isEmpty else { return true }
            return entry.appName.localizedCaseInsensitiveContains(query) ||
                entry.items.contains { $0.original.path.localizedCaseInsensitiveContains(query) }
        }
    }
}

// MARK: - Export

public enum HistoryExport {
    public struct FormatError: LocalizedError {
        public var errorDescription: String? { "The history file could not be encoded." }
    }

    /// The full history as pretty-printed JSON, dates in ISO 8601.
    public static func json(_ entries: [HistoryEntry]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(entries)
        guard let string = String(data: data, encoding: .utf8) else {
            throw FormatError()
        }
        return string
    }

    /// One row per item. Columns: date, app, item path, category, bytes, outcome, message, trashed path.
    public static func csv(_ entries: [HistoryEntry]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        var lines = ["date,app,item path,category,bytes,outcome,message,trashed path"]

        for entry in entries {
            let date = formatter.string(from: entry.date)
            for item in entry.items {
                lines.append([
                    date,
                    entry.appName,
                    item.original.path,
                    item.category.rawValue,
                    item.bytes.map(String.init) ?? "",
                    item.outcome.rawValue,
                    item.message,
                    item.trashed?.path ?? ""
                ].map(escape).joined(separator: ","))
            }
        }

        return lines.joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        let needsQuotes = field.contains(",") || field.contains("\"") ||
            field.contains("\n") || field.contains("\r")
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
