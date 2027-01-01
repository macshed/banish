import Foundation

/// Output formats for a `ScanReport`. All are plain text and written to a local file only.
public enum ReportFormat: String, CaseIterable, Sendable {
    case json
    case csv
    case html

    public var fileExtension: String { rawValue }

    public var contentType: String {
        switch self {
        case .json: return "application/json"
        case .csv: return "text/csv"
        case .html: return "text/html"
        }
    }
}

/// One row of a report: a candidate file, a history item or a leftover.
public struct ReportItem: Codable, Equatable, Sendable {
    public var name: String
    public var path: String
    public var category: String
    public var confidence: String?
    public var eligibility: String?
    public var preselected: Bool
    public var bytes: Int64?
    public var bundleID: String?
    public var reason: String?
    public var outcome: String?
    public var message: String?
    public var source: String?

    public init(
        name: String, path: String, category: String, confidence: String? = nil,
        eligibility: String? = nil, preselected: Bool = false, bytes: Int64? = nil,
        bundleID: String? = nil, reason: String? = nil, outcome: String? = nil,
        message: String? = nil, source: String? = nil
    ) {
        self.name = name
        self.path = path
        self.category = category
        self.confidence = confidence
        self.eligibility = eligibility
        self.preselected = preselected
        self.bytes = bytes
        self.bundleID = bundleID
        self.reason = reason
        self.outcome = outcome
        self.message = message
        self.source = source
    }

    init(candidate: Candidate) {
        self.init(
            name: candidate.url.lastPathComponent,
            path: candidate.url.path,
            category: candidate.category.rawValue,
            confidence: candidate.confidence.rawValue,
            eligibility: candidate.eligibility.rawValue,
            preselected: candidate.preselected,
            bytes: candidate.bytes,
            bundleID: candidate.bundleID,
            reason: candidate.reason,
            source: candidate.source.rawValue
        )
    }
}

/// App facts read from the bundle (no serial numbers, hostnames or account names).
public struct ReportApp: Codable, Equatable, Sendable {
    public var name: String
    public var bundleID: String
    public var version: String
    public var path: String
    public var bytes: Int64?
    public var architectures: String?
    public var minimumOS: String?
    public var signature: String?
    public var sandboxed: Bool
    public var protected: Bool
    public var lastUsed: Date?

    public init(
        name: String, bundleID: String, version: String, path: String, bytes: Int64? = nil,
        architectures: String? = nil, minimumOS: String? = nil, signature: String? = nil,
        sandboxed: Bool = false, protected: Bool = false, lastUsed: Date? = nil
    ) {
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.path = path
        self.bytes = bytes
        self.architectures = architectures
        self.minimumOS = minimumOS
        self.signature = signature
        self.sandboxed = sandboxed
        self.protected = protected
        self.lastUsed = lastUsed
    }

    init(app: InstalledApp) {
        self.init(
            name: app.name, bundleID: app.bundleID, version: app.version, path: app.url.path,
            bytes: app.bytes, architectures: app.architectures, minimumOS: app.minimumOS,
            signature: app.signature, sandboxed: app.sandboxed, protected: app.protected,
            lastUsed: app.lastUsed
        )
    }
}

public struct ReportStorageGroup: Codable, Equatable, Sendable {
    public var category: String
    public var name: String
    public var path: String
    public var bytes: Int64
    public var itemCount: Int

    public init(category: String, name: String, path: String, bytes: Int64, itemCount: Int) {
        self.category = category
        self.name = name
        self.path = path
        self.bytes = bytes
        self.itemCount = itemCount
    }

    init(group: StorageGroup) {
        self.init(
            category: group.category.rawValue, name: group.name, path: group.url.path,
            bytes: group.bytes, itemCount: group.itemCount)
    }
}

public struct ReportHistoryItem: Codable, Equatable, Sendable {
    public var original: String
    public var trashed: String?
    public var outcome: String
    public var message: String
    public var bytes: Int64?
    public var category: String

    init(item: HistoryItem) {
        original = item.original.path
        trashed = item.trashed?.path
        outcome = item.outcome.rawValue
        message = item.message
        bytes = item.bytes
        category = item.category.rawValue
    }
}

public struct ReportHistoryEntry: Codable, Equatable, Sendable {
    public var id: UUID
    public var appName: String
    public var date: Date
    public var movedCount: Int
    public var movedBytes: Int64
    public var items: [ReportHistoryItem]

    init(entry: HistoryEntry) {
        id = entry.id
        appName = entry.appName
        date = entry.date
        movedCount = entry.movedCount
        movedBytes = entry.movedBytes
        items = entry.items.map(ReportHistoryItem.init(item:))
    }

    init(id: UUID, appName: String, date: Date, movedCount: Int, movedBytes: Int64, items: [ReportHistoryItem]) {
        self.id = id
        self.appName = appName
        self.date = date
        self.movedCount = movedCount
        self.movedBytes = movedBytes
        self.items = items
    }
}

/// A complete, self-describing report. `Codable` so JSON is just an encoding of it.
public struct ScanReport: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case appScan
        case dryRun
        case historyEntry
        case batchSummary
        case inventory
        case storage
        case leftovers

        public var label: String {
            switch self {
            case .appScan: return "App scan"
            case .dryRun: return "Dry-run plan"
            case .historyEntry: return "Removal record"
            case .batchSummary: return "Batch removal summary"
            case .inventory: return "Inventory"
            case .storage: return "Storage overview"
            case .leftovers: return "Leftovers scan"
            }
        }
    }

    public var kind: Kind
    public var title: String
    public var generatedAt: Date
    public var summary: String
    public var app: ReportApp?
    public var apps: [ReportApp]
    public var candidates: [ReportItem]
    public var storage: [ReportStorageGroup]
    public var history: [ReportHistoryEntry]
    public var warnings: [String]
    public var notes: [String]

    public init(
        kind: Kind, title: String, generatedAt: Date, summary: String = "",
        app: ReportApp? = nil, apps: [ReportApp] = [], candidates: [ReportItem] = [],
        storage: [ReportStorageGroup] = [], history: [ReportHistoryEntry] = [],
        warnings: [String] = [], notes: [String] = []
    ) {
        self.kind = kind
        self.title = title
        self.generatedAt = Self.wholeSeconds(generatedAt)
        self.summary = summary
        self.app = app
        self.apps = apps
        self.candidates = candidates
        self.storage = storage
        self.history = history
        self.warnings = warnings
        self.notes = notes
    }

    /// ISO 8601 keeps whole seconds, so a JSON round trip is lossless.
    private static func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    private static func bytesSummary(_ items: [ReportItem]) -> String {
        let total = items.compactMap(\.bytes).reduce(Int64(0), +)
        return "\(items.count) item\(items.count == 1 ? "" : "s") · \(formattedBytes(total))"
    }
}

// MARK: - Builders

extension ScanReport {
    /// (1) Before uninstalling: the app facts plus every file the scan found and why.
    public static func appScan(app: InstalledApp, scan: ScanResult, generatedAt: Date = Date()) -> ScanReport {
        let items = scan.candidates.map(ReportItem.init(candidate:))
        return ScanReport(
            kind: .appScan, title: app.name, generatedAt: generatedAt,
            summary: bytesSummary(items), app: ReportApp(app: app), candidates: items,
            warnings: scan.warnings, notes: scan.notes)
    }

    /// (4) Dry-run plan: only the items that would be moved, nothing changes on disk.
    public static func dryRunPlan(
        title: String, candidates: [Candidate], app: InstalledApp? = nil,
        warnings: [String] = [], generatedAt: Date = Date()
    ) -> ScanReport {
        let items = candidates.map(ReportItem.init(candidate:))
        return ScanReport(
            kind: .dryRun, title: title, generatedAt: generatedAt,
            summary: "Would move " + bytesSummary(items).lowercasedFirst,
            app: app.map(ReportApp.init(app:)), candidates: items, warnings: warnings,
            notes: ["Dry run: nothing listed here was moved."])
    }

    /// (2) One removal recorded in History.
    public static func historyEntry(_ entry: HistoryEntry, generatedAt: Date = Date()) -> ScanReport {
        let items = entry.items.map { item in
            ReportItem(
                name: item.original.lastPathComponent, path: item.original.path,
                category: item.category.rawValue, bytes: item.bytes, bundleID: item.bundleID,
                outcome: item.outcome.rawValue, message: item.message,
                source: item.source?.rawValue)
        }
        return ScanReport(
            kind: .historyEntry, title: entry.appName, generatedAt: generatedAt,
            summary: "\(entry.movedCount) of \(entry.items.count) moved · \(formattedBytes(entry.movedBytes))",
            candidates: items, history: [ReportHistoryEntry(entry: entry)])
    }

    /// (2) Several removals done together, with any apps that failed.
    public static func historyBatch(
        _ entries: [HistoryEntry], failures: [String] = [], generatedAt: Date = Date()
    ) -> ScanReport {
        let items = entries.flatMap { entry in
            entry.items.map { item in
                ReportItem(
                    name: item.original.lastPathComponent, path: item.original.path,
                    category: item.category.rawValue, bytes: item.bytes, bundleID: item.bundleID,
                    outcome: item.outcome.rawValue, message: item.message,
                    source: item.source?.rawValue)
            }
        }
        let moved = entries.reduce(0) { $0 + $1.movedCount }
        let bytes = entries.reduce(Int64(0)) { $0 + $1.movedBytes }
        let title = "\(entries.count) app\(entries.count == 1 ? "" : "s") removed"
        return ScanReport(
            kind: .batchSummary, title: title, generatedAt: generatedAt,
            summary: "\(moved) item\(moved == 1 ? "" : "s") moved · \(formattedBytes(bytes))",
            candidates: items, history: entries.map(ReportHistoryEntry.init(entry:)),
            warnings: failures)
    }

    /// (3) Whole-Mac inventory: installed apps, storage groups and leftovers.
    public static func inventory(
        apps: [InstalledApp], storage: [StorageGroup],
        leftovers: CleanupScanResult? = nil, generatedAt: Date = Date()
    ) -> ScanReport {
        let leftoverItems = (leftovers?.candidates ?? []).map(ReportItem.init(candidate:))
        let summary = "\(apps.count) app\(apps.count == 1 ? "" : "s") · "
            + "\(storage.count) folder\(storage.count == 1 ? "" : "s") · "
            + "\(leftoverItems.count) leftover\(leftoverItems.count == 1 ? "" : "s")"
        return ScanReport(
            kind: .inventory, title: "Banish inventory", generatedAt: generatedAt, summary: summary,
            apps: apps.map(ReportApp.init(app:)), candidates: leftoverItems,
            storage: storage.map(ReportStorageGroup.init(group:)),
            warnings: leftovers?.warnings ?? [])
    }

    /// Storage tab overview (read-only folders).
    public static func storage(_ groups: [StorageGroup], generatedAt: Date = Date()) -> ScanReport {
        let total = groups.reduce(Int64(0)) { $0 + $1.bytes }
        return ScanReport(
            kind: .storage, title: "Storage overview", generatedAt: generatedAt,
            summary: "\(groups.count) folder\(groups.count == 1 ? "" : "s") · \(formattedBytes(total))",
            storage: groups.map(ReportStorageGroup.init(group:)))
    }

    /// Leftovers scan result.
    public static func leftovers(_ result: CleanupScanResult, generatedAt: Date = Date()) -> ScanReport {
        let items = result.candidates.map(ReportItem.init(candidate:))
        return ScanReport(
            kind: .leftovers, title: "Leftovers", generatedAt: generatedAt,
            summary: bytesSummary(items), candidates: items, warnings: result.warnings)
    }
}

private extension String {
    var lowercasedFirst: String {
        guard let first else { return self }
        return first.lowercased() + dropFirst()
    }
}

// MARK: - Encoders

extension ScanReport {
    /// Suggested file name, e.g. `Banish-Sketchpad-scan.json` or `Banish-Sketchpad-redacted.json`.
    public func suggestedFilename(format: ReportFormat, redacted: Bool = false) -> String {
        let base = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = base.isEmpty ? "Banish-Report" : "Banish-" + base.replacingOccurrences(of: " ", with: "-")
        let suffix = redacted ? "-redacted" : ""
        return "\(prefix)-\(kind.rawValue)\(suffix).\(format.fileExtension)"
    }

    /// The bytes to write or copy. `redacted` strips the home path and user names.
    public func data(format: ReportFormat, redacted: Bool = false, home: URL) -> Data {
        let report = redacted ? Redaction.redacted(self, home: home) : self
        switch format {
        case .json: return report.jsonData()
        case .csv: return Data(report.csvString().utf8)
        case .html: return Data(report.htmlString().utf8)
        }
    }

    public func jsonData() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        // Encoding a struct of strings, numbers and dates cannot fail.
        return (try? encoder.encode(self)) ?? Data()
    }

    public func csvString() -> String {
        var rows: [[String]] = []
        switch kind {
        case .storage:
            rows.append(["Category", "Name", "Path", "Size (bytes)", "Items"])
            rows += storage.map { [$0.category, $0.name, $0.path, String($0.bytes), String($0.itemCount)] }
        case .inventory:
            rows += Self.appRows(apps)
            if !storage.isEmpty {
                rows.append([])
                rows.append(["Storage category", "Storage name", "Storage path", "Size (bytes)", "Items"])
                rows += storage.map { [$0.category, $0.name, $0.path, String($0.bytes), String($0.itemCount)] }
            }
            if !candidates.isEmpty {
                rows.append([])
                rows += Self.candidateRows(candidates)
            }
        case .appScan, .dryRun, .historyEntry, .batchSummary, .leftovers:
            rows += Self.candidateRows(candidates)
        }
        return rows.map { $0.map(Self.csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    private static func candidateRows(_ items: [ReportItem]) -> [[String]] {
        var rows = [["Category", "Name", "Path", "Confidence", "Eligibility", "Preselected",
                     "Size (bytes)", "Bundle ID", "Outcome", "Reason", "Message"]]
        rows += items.map {
            [$0.category, $0.name, $0.path, $0.confidence ?? "", $0.eligibility ?? "",
             $0.preselected ? "yes" : "no", $0.bytes.map(String.init) ?? "", $0.bundleID ?? "",
             $0.outcome ?? "", $0.reason ?? "", $0.message ?? ""]
        }
        return rows
    }

    private static func appRows(_ apps: [ReportApp]) -> [[String]] {
        var rows = [["Name", "Bundle ID", "Version", "Path", "Size (bytes)", "Architectures",
                     "Minimum OS", "Signature", "Sandboxed", "Protected"]]
        rows += apps.map {
            [$0.name, $0.bundleID, $0.version, $0.path, $0.bytes.map(String.init) ?? "",
             $0.architectures ?? "", $0.minimumOS ?? "", $0.signature ?? "",
             $0.sandboxed ? "yes" : "no", $0.protected ? "yes" : "no"]
        }
        return rows
    }

    /// RFC 4180: quote fields containing a comma, quote or line break; double inner quotes.
    static func csvField(_ value: String) -> String {
        let needsQuotes = value.contains(",") || value.contains("\"")
            || value.contains("\n") || value.contains("\r")
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public func htmlString() -> String {
        var body = ""
        body += "<h1>\(Self.htmlEscape(title))</h1>\n"
        body += "<p class=\"meta\">\(Self.htmlEscape(kind.label)) · Generated \(Self.htmlEscape(Self.timestamp(generatedAt))) · Banish</p>\n"
        if !summary.isEmpty {
            body += "<p class=\"summary\">\(Self.htmlEscape(summary))</p>\n"
        }

        if let app {
            body += "<h2>App</h2>\n<table><tbody>\n"
            var appFacts: [(String, String)] = [
                ("Name", app.name), ("Bundle ID", app.bundleID), ("Version", app.version),
                ("Path", app.path), ("Size", formattedBytes(app.bytes)),
                ("Architectures", app.architectures ?? "—"), ("Minimum OS", app.minimumOS ?? "—"),
                ("Signature", app.signature ?? "Not signed"), ("Sandboxed", app.sandboxed ? "Yes" : "No"),
            ]
            if app.protected { appFacts.append(("Protected", "Yes")) }
            if let lastUsed = app.lastUsed {
                appFacts.append(("Last used", Self.timestamp(lastUsed)))
            }
            for (label, value) in appFacts {
                body += "<tr><th>\(Self.htmlEscape(label))</th><td>\(Self.htmlEscape(value))</td></tr>\n"
            }
            body += "</tbody></table>\n"
        }

        if !warnings.isEmpty {
            body += "<h2>Warnings</h2>\n<ul>\n"
            body += warnings.map { "<li>\(Self.htmlEscape($0))</li>" }.joined(separator: "\n")
            body += "\n</ul>\n"
        }
        if !notes.isEmpty {
            body += "<h2>Notes</h2>\n<ul>\n"
            body += notes.map { "<li>\(Self.htmlEscape($0))</li>" }.joined(separator: "\n")
            body += "\n</ul>\n"
        }

        if !candidates.isEmpty {
            let heading = kind == .historyEntry || kind == .batchSummary ? "Items" : "Files found"
            body += "<h2>\(heading)</h2>\n"
            if kind == .historyEntry || kind == .batchSummary {
                body += "<table><thead><tr><th>Category</th><th>Name</th><th>Path</th><th>Size</th><th>Outcome</th><th>Message</th></tr></thead><tbody>\n"
                for item in candidates {
                    body += "<tr>\(Self.htmlCells([item.category, item.name, item.path, formattedBytes(item.bytes), item.outcome ?? "", item.message ?? ""]))</tr>\n"
                }
            } else {
                body += "<table><thead><tr><th>Category</th><th>Name</th><th>Path</th><th>Confidence</th><th>Eligibility</th><th>Size</th><th>Reason</th></tr></thead><tbody>\n"
                for item in candidates {
                    body += "<tr>\(Self.htmlCells([item.category, item.name, item.path, item.confidence ?? "", item.eligibility ?? "", formattedBytes(item.bytes), item.reason ?? ""]))</tr>\n"
                }
            }
            body += "</tbody></table>\n"
        }

        if !apps.isEmpty {
            body += "<h2>Apps (\(apps.count))</h2>\n"
            body += "<table><thead><tr><th>Name</th><th>Version</th><th>Bundle ID</th><th>Size</th><th>Architectures</th><th>Minimum OS</th><th>Signature</th></tr></thead><tbody>\n"
            for app in apps {
                body += "<tr>\(Self.htmlCells([app.name, app.version, app.bundleID, formattedBytes(app.bytes), app.architectures ?? "—", app.minimumOS ?? "—", app.signature ?? "Not signed"]))</tr>\n"
            }
            body += "</tbody></table>\n"
        }

        if !storage.isEmpty {
            body += "<h2>Storage folders (\(storage.count))</h2>\n"
            body += "<table><thead><tr><th>Category</th><th>Name</th><th>Path</th><th>Size</th><th>Items</th></tr></thead><tbody>\n"
            for group in storage {
                body += "<tr>\(Self.htmlCells([group.category, group.name, group.path, formattedBytes(group.bytes), String(group.itemCount)]))</tr>\n"
            }
            body += "</tbody></table>\n"
        }

        if history.count > 1 || (kind != .historyEntry && !history.isEmpty) {
            body += "<h2>Removal history</h2>\n"
            body += "<table><thead><tr><th>App</th><th>Date</th><th>Moved</th><th>Size</th></tr></thead><tbody>\n"
            for entry in history {
                body += "<tr>\(Self.htmlCells([entry.appName, Self.timestamp(entry.date), "\(entry.movedCount) of \(entry.items.count)", formattedBytes(entry.movedBytes)]))</tr>\n"
            }
            body += "</tbody></table>\n"
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(Self.htmlEscape(title)) — Banish report</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 14px/1.45 -apple-system, BlinkMacSystemFont, "Helvetica Neue", Helvetica, Arial, sans-serif; margin: 32px auto; max-width: 1100px; padding: 0 20px; color: #1d1d1f; background: #ffffff; }
        h1 { font-size: 26px; margin: 0 0 4px; }
        h2 { font-size: 17px; margin: 28px 0 8px; }
        .meta, .summary { color: #6e6e73; margin: 2px 0; }
        table { border-collapse: collapse; width: 100%; margin-top: 6px; font-size: 12.5px; }
        th, td { text-align: left; vertical-align: top; padding: 5px 8px; border-bottom: 1px solid #d2d2d7; word-break: break-word; }
        th { font-weight: 600; color: #3a3a3c; }
        tbody th { width: 160px; }
        code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
        footer { margin-top: 32px; padding-top: 12px; border-top: 1px solid #d2d2d7; color: #6e6e73; font-size: 12px; }
        @media (prefers-color-scheme: dark) {
          body { color: #f5f5f7; background: #1d1d1f; }
          .meta, .summary, footer { color: #a1a1a6; }
          th, td { border-color: #424245; }
          th { color: #d2d2d7; }
        }
        </style>
        </head>
        <body>
        \(body)<footer>Generated locally by Banish on this Mac. Nothing in this report was uploaded.</footer>
        </body>
        </html>

        """
    }

    private static func htmlCells(_ values: [String]) -> String {
        values.map { "<td>\(htmlEscape($0))</td>" }.joined()
    }

    static func htmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

// MARK: - Redaction

public enum Redaction {
    /// Replaces the home folder and any `/Users/<name>` with `~` in free text.
    public static func redact(_ text: String, home: URL) -> String {
        var output = text
        let homePath = home.standardizedFileURL.path
        if homePath.count > 1, homePath != "/" {
            output = output.replacingOccurrences(of: homePath, with: "~")
        }
        return replacingUserPaths(output)
    }

    private static func replacingUserPaths(_ text: String) -> String {
        let marker = Array("/Users/".utf8)
        let bytes = Array(text.utf8)
        var output = [UInt8]()
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            if index + marker.count <= bytes.count,
               Array(bytes[index..<(index + marker.count)]) == marker {
                var end = index + marker.count
                while end < bytes.count {
                    let byte = bytes[end]
                    if byte == UInt8(ascii: "/") || byte == UInt8(ascii: " ")
                        || byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
                        || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\"")
                        || byte == UInt8(ascii: "'") || byte == UInt8(ascii: ",")
                        || byte == UInt8(ascii: ")") || byte == UInt8(ascii: "]")
                        || byte == UInt8(ascii: ">") || byte == UInt8(ascii: ";") {
                        break
                    }
                    end += 1
                }
                if end > index + marker.count {
                    output.append(UInt8(ascii: "~"))
                    index = end
                    continue
                }
            }
            output.append(bytes[index])
            index += 1
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// A privacy-redacted copy: home paths and user names become `~`. Reports never
    /// contain serial numbers or hostnames in the first place.
    public static func redacted(_ report: ScanReport, home: URL) -> ScanReport {
        func clean(_ value: String) -> String { redact(value, home: home) }
        func clean(_ value: String?) -> String? { value.map(clean) }

        func clean(_ item: ReportItem) -> ReportItem {
            var out = item
            out.name = clean(item.name)
            out.path = clean(item.path)
            out.category = clean(item.category)
            out.confidence = clean(item.confidence)
            out.eligibility = clean(item.eligibility)
            out.bundleID = clean(item.bundleID)
            out.reason = clean(item.reason)
            out.outcome = clean(item.outcome)
            out.message = clean(item.message)
            out.source = clean(item.source)
            return out
        }

        func clean(_ app: ReportApp) -> ReportApp {
            var out = app
            out.name = clean(app.name)
            out.bundleID = clean(app.bundleID)
            out.version = clean(app.version)
            out.path = clean(app.path)
            out.architectures = clean(app.architectures)
            out.minimumOS = clean(app.minimumOS)
            out.signature = clean(app.signature)
            return out
        }

        func clean(_ group: ReportStorageGroup) -> ReportStorageGroup {
            var out = group
            out.category = clean(group.category)
            out.name = clean(group.name)
            out.path = clean(group.path)
            return out
        }

        func clean(_ entry: ReportHistoryEntry) -> ReportHistoryEntry {
            var out = entry
            out.appName = clean(entry.appName)
            out.items = entry.items.map { item in
                var copy = item
                copy.original = clean(item.original)
                copy.trashed = clean(item.trashed)
                copy.outcome = clean(item.outcome)
                copy.message = clean(item.message)
                copy.category = clean(item.category)
                return copy
            }
            return out
        }

        var result = report
        result.title = clean(report.title)
        result.summary = clean(report.summary)
        result.app = report.app.map(clean)
        result.apps = report.apps.map(clean)
        result.candidates = report.candidates.map(clean)
        result.storage = report.storage.map(clean)
        result.history = report.history.map(clean)
        result.warnings = report.warnings.map(clean)
        result.notes = report.notes.map(clean)
        return result
    }

    // MARK: Safe preview of small text files

    /// Extensions that are read-only text and safe to preview in the Explain panel.
    public static let previewExtensions: Set<String> = [
        "plist", "json", "txt", "log", "conf", "cfg", "xml", "strings", "md",
    ]

    public static let previewByteLimit = 64 * 1024

    /// True for keys whose value must never be shown: password/token/secret/key/credential.
    public static func isSensitiveKey(_ key: String) -> Bool {
        let lower = key.lowercased()
        let needles = ["password", "passwd", "pwd", "secret", "token", "key", "credential"]
        return needles.contains { lower.contains($0) }
    }

    /// A redacted preview for small `.plist`, `.json` and plain-text files, or nil when the
    /// file is too big or not one of the safe preview types. Never runs or evaluates anything.
    public static func preview(
        data: Data, filename: String, maxLines: Int = 80
    ) -> String? {
        guard data.count <= previewByteLimit, maxLines > 0 else { return nil }
        let ext = (filename as NSString).pathExtension.lowercased()
        guard previewExtensions.contains(ext) else { return nil }

        var lines: [String] = []
        var truncated = false

        func append(_ line: String) {
            if lines.count >= maxLines { truncated = true; return }
            lines.append(line)
        }

        func scalar(_ value: Any) -> String {
            if let string = value as? String { return string }
            if let number = value as? NSNumber { return number.stringValue }
            if value is NSNull { return "(none)" }
            return String(describing: value)
        }

        func flatten(_ object: Any, prefix: String, depth: Int) {
            if truncated || depth > 6 { return }
            if let dictionary = object as? [String: Any] {
                for key in dictionary.keys.sorted() {
                    let name = prefix.isEmpty ? key : prefix + "." + key
                    guard let value = dictionary[key] else { continue }
                    if value is [String: Any] || value is [Any] {
                        flatten(value, prefix: name, depth: depth + 1)
                    } else {
                        let shown = isSensitiveKey(name) ? "••••••" : scalar(value)
                        append("\(name) = \(shown)")
                    }
                }
            } else if let array = object as? [Any] {
                for (index, value) in array.enumerated() {
                    let name = "\(prefix)[\(index)]"
                    if value is [String: Any] || value is [Any] {
                        flatten(value, prefix: name, depth: depth + 1)
                    } else {
                        let shown = isSensitiveKey(name) ? "••••••" : scalar(value)
                        append("\(name) = \(shown)")
                    }
                }
            } else {
                let shown = isSensitiveKey(prefix) ? "••••••" : scalar(object)
                append("\(prefix) = \(shown)")
            }
        }

        var parsed = false
        if ext == "plist",
           let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) {
            flatten(object, prefix: "", depth: 0)
            parsed = true
        } else if ext == "json",
                  let object = try? JSONSerialization.jsonObject(with: data, options: []) {
            flatten(object, prefix: "", depth: 0)
            parsed = true
        }
        if !parsed {
            let text = String(decoding: data, as: UTF8.self)
            for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
                if truncated { break }
                append(redactLine(String(raw)))
            }
        }
        if truncated { lines.append("… more lines not shown") }
        return lines.joined(separator: "\n")
    }

    /// Redacts the value of a `key = value`, `key: value` or `"key": "value"` line.
    static func redactLine(_ line: String) -> String {
        let equals = line.range(of: "=")
        let colon = line.range(of: ":")
        let separator: Range<String.Index>
        switch (equals, colon) {
        case let (e?, c?): separator = e.lowerBound <= c.lowerBound ? e : c
        case let (e?, nil): separator = e
        case let (nil, c?): separator = c
        case (nil, nil): return line
        }
        let rawKey = String(line[..<separator.lowerBound])
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"'\t"))
        guard !rawKey.isEmpty, isSensitiveKey(rawKey) else { return line }
        var value = String(line[separator.upperBound...])
        // Keep JSON-style trailing punctuation out of the mask for readability.
        if value.hasSuffix(",") { value.removeLast() }
        let prefix = String(line[..<separator.upperBound])
        return prefix + " ••••••"
    }
}
