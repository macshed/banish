import AppKit
import Foundation
import BanishCore

/// Read-only companion to the app: list, scan, leftovers and history.
/// It never moves or deletes anything; use the app for removal.
@main
enum BanishCLI {
    static let usage = """
    banish-cli — read-only command line view of Banish

    Usage:
      banish-cli list [--size] [--json]         Applications Banish can remove
      banish-cli scan <app> [--json]            Files found for an app (name, bundle ID or path)
      banish-cli leftovers [--json]             Files left by apps that are gone
      banish-cli history [--json]               Removals recorded by Banish
      banish-cli help

    Banish never moves or deletes anything from the command line.
    """

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let json = args.contains("--json")
        let size = args.contains("--size")
        let words = args.filter { !["--json", "--size"].contains($0) }

        guard let command = words.first else {
            print(usage)
            return
        }

        do {
            switch command {
            case "list":
                try await list(measure: size, json: json)
            case "scan":
                let query = words.dropFirst().joined(separator: " ")
                guard !query.isEmpty else { fail("Usage: banish-cli scan <name|bundle-id|path>") }
                try await scan(query: query, json: json)
            case "leftovers":
                try await leftovers(json: json)
            case "history":
                try await history(json: json)
            case "help", "--help", "-h":
                print(usage)
            default:
                fail("Unknown command “\(command)”.\n\n" + usage)
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }

    static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        print(String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    struct AppOut: Codable {
        let name: String
        let bundleID: String
        let version: String
        let path: String
        let bytes: Int64?
        let architectures: String?
        let minimumOS: String?
        let signature: String?
        let sandboxed: Bool
        let protected: Bool
        let lastUsed: Date?
    }

    struct CandidateOut: Codable {
        let path: String
        let category: String
        let certainty: String
        let eligibility: String
        let defaultTick: Bool
        let bytes: Int64?
        let reason: String
    }

    struct ScanOut: Codable {
        let app: String
        let bundleID: String
        let candidates: [CandidateOut]
        let notes: [String]
        let warnings: [String]
    }

    struct HistoryOut: Codable {
        let app: String
        let date: Date
        let moved: Int
        let items: Int
        let bytes: Int64
    }

    static func certainty(_ item: Candidate) -> String {
        if item.eligibility == .blocked { return "kept" }
        switch item.confidence {
        case .high: return item.preselected ? "certain" : "exact"
        case .likely: return "likely"
        case .review: return "unsure"
        }
    }

    static func lastUsed(_ date: Date?) -> String? {
        guard let date else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    static func list(measure: Bool, json: Bool) async throws {
        let result = try AppDiscovery().load()
        let apps = result.apps.filter { !$0.protected }
        let sizes: [Int64?] = measure ? await SizeCalculator.measureAll(apps.map(\.url)) : []
        var list: [AppOut] = apps.enumerated().map { index, app in
            AppOut(
                name: app.name, bundleID: app.bundleID, version: app.version,
                path: app.url.path, bytes: index < sizes.count ? sizes[index] : app.bytes,
                architectures: app.architectures, minimumOS: app.minimumOS,
                signature: app.signature, sandboxed: app.sandboxed,
                protected: app.protected, lastUsed: app.lastUsed
            )
        }
        list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        if json {
            try printJSON(list)
            return
        }

        for app in list {
            var details = [app.version]
            if let bytes = app.bytes { details.append(formattedBytes(bytes)) }
            if let arch = app.architectures { details.append(arch) }
            if let signature = app.signature { details.append(signature) }
            if app.sandboxed { details.append("sandboxed") }
            print("\(app.name)  (\(details.joined(separator: " · ")))")
            print("  \(app.bundleID)  \(app.path)")
        }
        print("\n\(list.count) apps. Use scan <app> to see the files it leaves behind.")
        for warning in result.warnings { print("warning: \(warning)") }
    }

    static func scan(query: String, json: Bool) async throws {
        let inventory = try AppDiscovery().load()
        let lower = query.lowercased()
        var matches = inventory.apps.filter {
            !$0.protected && ($0.name.lowercased() == lower ||
                $0.bundleID.lowercased() == lower ||
                $0.url.path.lowercased() == lower)
        }
        if matches.isEmpty {
            matches = inventory.apps.filter {
                !$0.protected && ($0.name.lowercased().contains(lower) ||
                    $0.bundleID.lowercased().contains(lower))
            }
        }
        guard !matches.isEmpty else { fail("No removable app matches “\(query)”.") }
        guard matches.count == 1 else {
            fail("More than one app matches:\n" + matches.map { "  \($0.name) (\($0.bundleID))" }.joined(separator: "\n"))
        }

        let app = matches[0]
        let result = try await FootprintScanner().scan(app, inventory: inventory.apps)
        let candidates = result.candidates.map {
            CandidateOut(
                path: $0.url.path, category: $0.category.rawValue,
                certainty: certainty($0), eligibility: String(describing: $0.eligibility),
                defaultTick: $0.preselected, bytes: $0.bytes, reason: $0.reason
            )
        }

        if json {
            try printJSON(ScanOut(app: app.name, bundleID: app.bundleID, candidates: candidates,
                                  notes: result.notes, warnings: result.warnings))
            return
        }

        print("\(app.name) \(app.version) · \(app.bundleID)")
        if let arch = app.architectures { print("  \(arch)\(app.sandboxed ? " · sandboxed" : "")") }
        print("  Nothing is moved by this command.\n")
        let sorted = result.candidates.sorted {
            ($0.category == .application ? 0 : 1, $0.url.path) < ($1.category == .application ? 0 : 1, $1.url.path)
        }
        for item in sorted {
            let mark = item.preselected && item.eligibility != .blocked ? "[ticked by default]" : ""
            print("\(certainty(item))  \(item.category.rawValue)  \(item.bytes.map { formattedBytes($0) } ?? "?")  \(mark)")
            print("  \(item.url.path)")
            print("  \(item.reason)")
        }
        for note in result.notes { print("\nNote: \(note)") }
        for warning in result.warnings { print("\nWarning: \(warning)") }
        print("\n\(result.candidates.count) items, \(formattedBytes(result.candidates.compactMap(\.bytes).reduce(0, +))).")
    }

    static func leftovers(json: Bool) async throws {
        let inventory = try AppDiscovery().load()
        let operations = OperationCoordinator()
        let records = try? await operations.history()
        var removed: [String: String] = [:]
        for entry in records ?? [] {
            for item in entry.items where item.category == .application && item.outcome == .moved {
                removed[item.bundleID] = removed[item.bundleID] ?? entry.appName
            }
        }
        let installed = Set(inventory.apps.flatMap { [$0.bundleID] + $0.helperIDs })
        let complete = inventory.warnings.isEmpty && records != nil
        let isKnown: @Sendable (String) -> Bool = { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
            return !url.pathComponents.contains(".Trash") && !url.pathComponents.contains(".Trashes")
        }
        let result = await OrphanScanner(isKnownApp: isKnown)
            .scan(installedBundleIDs: installed, frozenBundleIDs: removed, inventoryComplete: complete)

        if json {
            try printJSON(result.candidates.map {
                CandidateOut(
                    path: $0.url.path, category: $0.category.rawValue,
                    certainty: certainty($0), eligibility: String(describing: $0.eligibility),
                    defaultTick: $0.preselected, bytes: $0.bytes, reason: $0.reason
                )
            })
            return
        }

        if !complete {
            print("Note: leftover removal stays off until every app can be inspected and history is readable.")
        }
        if result.candidates.isEmpty { print("No leftovers found.") }
        for item in result.candidates {
            let state = item.eligibility == .manual ? "can be removed" : "kept"
            print("\(state)  \(item.bytes.map { formattedBytes($0) } ?? "?")  \(item.url.path)")
            print("  \(item.reason)")
        }
        for warning in result.warnings { print("warning: \(warning)") }
    }

    static func history(json: Bool) async throws {
        let entries = try await OperationCoordinator().history()
        let rows = entries.map {
            HistoryOut(app: $0.appName, date: $0.date, moved: $0.movedCount,
                       items: $0.items.count, bytes: $0.movedBytes)
        }
        if json {
            try printJSON(rows)
            return
        }
        if rows.isEmpty { print("Nothing removed yet.") }
        for entry in rows {
            print("\(entry.date.formatted(date: .abbreviated, time: .shortened))  \(entry.app)  \(entry.moved)/\(entry.items) items  \(formattedBytes(entry.bytes))")
        }
    }
}
