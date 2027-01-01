import AppKit
import Darwin
import Foundation
import BanishCore

/// Read-only companion to the app: list, info, scan, leftovers, history, doctor,
/// version and completions. It never moves, deletes or modifies anything; use the
/// app for removal.
@main
enum BanishCLI {
    static let usage = """
    banish-cli — read-only command line view of Banish

    Usage:
      banish-cli list [--size] [--json]         Applications Banish can remove
      banish-cli info <app> [--json]            Facts about one app (name, bundle ID or path)
      banish-cli scan <app> [--json]            Files found for an app (name, bundle ID or path)
      banish-cli leftovers [--json]             Files left by apps that are gone
      banish-cli history [--json]               Removals recorded by Banish
      banish-cli doctor [--json]                Check Banish setup, history and data
      banish-cli version [--json]               Print the banish-cli version
      banish-cli completions <zsh|bash|fish>    Print a shell completion script
      banish-cli help [command]

    Global flags (accepted anywhere):
      --json                Print machine-readable JSON
      --verbose             Extra progress lines on stderr
      --quiet               Suppress non-essential output; with --json print only JSON
      --no-color            Disable ANSI colours (also off when not a TTY or NO_COLOR is set)
      --include-hidden      Include hidden candidates where applicable (leftovers)
      --exclude <id|name>   Exclude an app by bundle ID or name (repeatable; list, info,
                            scan and leftovers)
      --preserve-data       scan/leftovers: mark non-application, non-cache/log/savedState
                            items as preserved and leave them out of the recommended total
      --preserve-settings   scan/leftovers: mark preferences, support, containers and web
                            items as preserved and leave them out of the recommended total
      --dry-run             Accepted for every command and does nothing: banish-cli is read-only
      --help, -h            Show help (per command when given after a command)
      --version             Print the banish-cli version

    Exit codes:
      0  OK
      1  Generic error (including doctor finding a hard problem)
      2  Usage error (unknown command/flag, missing or ambiguous argument)
      3  No match for the query
      4  Not found or could not be read

    Banish never moves or deletes anything from the command line.
    """

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let options: CLIOptions
        do {
            options = try CLIOptions.parse(args)
        } catch {
            fail(code: .usage, message: error.localizedDescription + "\n\n" + usage)
        }

        let output = Output(options: options)

        if options.version {
            printVersion(options)
            return
        }

        guard let command = options.command else {
            print(usage)
            return
        }

        if options.help {
            print(helpText(for: command))
            return
        }

        if options.dryRun {
            output.verbose("banish-cli is read-only; --dry-run changes nothing.")
        }

        do {
            switch command {
            case "version":
                printVersion(options)
            case "list":
                try await list(options: options, output: output)
            case "info":
                try await info(options: options, output: output)
            case "scan":
                let query = options.arguments.joined(separator: " ")
                guard !query.isEmpty else {
                    fail(code: .usage, message: "Usage: banish-cli scan <name|bundle-id|path> [--json]")
                }
                try await scan(query: query, options: options, output: output)
            case "leftovers":
                try await leftovers(options: options, output: output)
            case "history":
                try await history(options: options, output: output)
            case "doctor":
                try await doctor(options: options, output: output)
            case "completions":
                try completions(options: options)
            case "help":
                if let topic = options.arguments.first {
                    print(helpText(for: topic))
                } else {
                    print(usage)
                }
            default:
                fail(code: .usage, message: "Unknown command “\(command)”.\n\n" + usage)
            }
        } catch is CancellationError {
            fail(code: .error, message: "Cancelled.")
        } catch let error as POSIXError where error.code == .ENOENT {
            fail(code: .notFound, message: error.localizedDescription)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            fail(code: .notFound, message: error.localizedDescription)
        } catch {
            fail(code: .error, message: error.localizedDescription)
        }
    }

    static func fail(_ message: String) -> Never {
        fail(code: .error, message: message)
    }

    static func fail(code: CLIExit, message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(code.rawValue)
    }

    static func helpText(for command: String) -> String {
        switch command {
        case "list":
            return """
            Usage: banish-cli list [--size] [--json] [--exclude <id|name>] [--quiet]
            Lists removable applications. --size measures each app's size on disk.
            """
        case "info":
            return """
            Usage: banish-cli info <name|bundle-id|path> [--json] [--exclude <id|name>]
            Shows facts about one app: name, bundle ID, version, path, measured size,
            architectures, minimum OS, signature, sandboxed, last used, protected and helpers.
            """
        case "scan":
            return """
            Usage: banish-cli scan <name|bundle-id|path> [--json] [--preserve-data]
                                   [--preserve-settings] [--exclude <id|name>]
            Lists the files Banish found for an app. With --preserve-data or --preserve-settings,
            matching items are marked "preserved": true and left out of the recommended total.
            Nothing is moved.
            """
        case "leftovers":
            return """
            Usage: banish-cli leftovers [--json] [--include-hidden] [--exclude <id|name>]
                                        [--preserve-data] [--preserve-settings]
            Lists files left by apps that are gone. --include-hidden also lists hidden items
            as kept (blocked). Nothing is moved.
            """
        case "history":
            return """
            Usage: banish-cli history [--json]
            Lists removals recorded by Banish. Read-only: never repairs or changes history.
            """
        case "doctor":
            return """
            Usage: banish-cli doctor [--json]
            Reports macOS and Banish versions, app bundle presence, Full Disk Access (can it
            list ~/Library/Containers and ~/.Trash?), history and backup integrity, leftover
            scan readiness, size cache presence and localization files when run from dist/.
            Exit 0 normally, or 1 when history is damaged with no readable backup.
            """
        case "version":
            return """
            Usage: banish-cli version [--json]   (also: banish-cli --version)
            Prints the banish-cli version (BANISH_VERSION overrides the built-in value).
            """
        case "completions":
            return """
            Usage: banish-cli completions <zsh|bash|fish>
            Prints a shell completion script for commands and flags.
            """
        case "help":
            return "Usage: banish-cli help [command]\n"
        default:
            return usage
        }
    }

    static func printVersion(_ options: CLIOptions) {
        let version = BanishVersion.value()
        if options.json {
            try? printJSON(["version": version])
        } else {
            print("banish-cli \(version)")
        }
    }

    static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        print(String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    static func executableDirectory() -> URL {
        let executable = Bundle.main.executableURL ??
            URL(fileURLWithPath: CommandLine.arguments[0])
        return executable.resolvingSymlinksInPath().deletingLastPathComponent()
    }

    /// Output routing: JSON mode prints only JSON on stdout; --quiet drops extras.
    struct Output: Sendable {
        let options: CLIOptions
        let style: CLIStyle

        init(options: CLIOptions) {
            self.options = options
            self.style = CLIStyle(enabled: CLIOptions.colorEnabled(
                isTTY: isatty(STDOUT_FILENO) != 0,
                noColor: options.noColor
            ))
        }

        /// Essential human line.
        func line(_ text: String = "") {
            guard !options.json else { return }
            print(text)
        }

        /// Non-essential human line (summaries, notes); dropped by --quiet.
        func detail(_ text: String = "") {
            guard !options.json, !options.quiet else { return }
            print(text)
        }

        func warning(_ text: String) {
            guard !options.json, !options.quiet else { return }
            print("\(style.yellow("warning:")) \(text)")
        }

        func verbose(_ text: String) {
            guard options.verbose, !options.quiet else { return }
            FileHandle.standardError.write(Data(("banish-cli: " + text + "\n").utf8))
        }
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

    struct InfoOut: Codable {
        let name: String
        let bundleID: String
        let version: String
        let path: String
        let bytes: Int64?
        let architectures: String?
        let minimumOS: String?
        let signature: String?
        let sandboxed: Bool
        let lastUsed: Date?
        let protected: Bool
        let helperIDs: [String]
    }

    struct CandidateOut: Codable {
        let path: String
        let category: String
        let certainty: String
        let eligibility: String
        let defaultTick: Bool
        let bytes: Int64?
        let reason: String
        let preserved: Bool
    }

    struct ScanOut: Codable {
        let app: String
        let bundleID: String
        let candidates: [CandidateOut]
        let notes: [String]
        let warnings: [String]
        let recommendedItems: Int
        let recommendedBytes: Int64
    }

    struct HistoryOut: Codable {
        let app: String
        let date: Date
        let moved: Int
        let items: Int
        let bytes: Int64
    }

    struct DoctorOut: Codable {
        struct AppBundleOut: Codable {
            let found: Bool
            let path: String?
            let searched: [String]
        }
        struct FullDiskAccessOut: Codable {
            let containersReadable: Bool
            let trashReadable: Bool
            let hint: String?
        }
        struct HistoryStatusOut: Codable {
            let path: String
            let exists: Bool
            let readable: Bool
            let valid: Bool
            let entries: Int
            let backupPath: String
            let backupExists: Bool
            let backupValid: Bool
            let backupEntries: Int
            let damaged: Bool
            let hardProblem: Bool
            let detail: String?
        }
        struct LeftoversReadyOut: Codable {
            let ready: Bool
            let apps: Int
            let inventoryWarnings: [String]
            let historyReadable: Bool
        }
        struct SizeCacheOut: Codable {
            let path: String
            let exists: Bool
            let valid: Bool
            let entries: Int
        }
        struct LocalizationOut: Codable {
            let appResources: String
            let catalog: Bool
            let lprojs: [String]
        }

        let version: String
        let macOS: String
        let appBundle: AppBundleOut
        let fullDiskAccess: FullDiskAccessOut
        let history: HistoryStatusOut
        let leftovers: LeftoversReadyOut
        let sizeCache: SizeCacheOut
        let localization: LocalizationOut?
        let problems: [String]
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

    /// Exact name/bundle ID/path wins; otherwise substring of name or bundle ID.
    /// Unprotected apps are preferred when a system copy also matches.
    static func matchApps(
        _ query: String,
        in apps: [InstalledApp],
        includeProtected: Bool,
        options: CLIOptions
    ) -> [InstalledApp] {
        let lower = query.lowercased()
        let pool = apps.filter {
            (includeProtected || !$0.protected) &&
                !options.isExcluded(bundleID: $0.bundleID, name: $0.name)
        }
        let exact = pool.filter {
            $0.name.lowercased() == lower ||
                $0.bundleID.lowercased() == lower ||
                $0.url.path.lowercased() == lower
        }
        let matched = exact.isEmpty
            ? pool.filter {
                $0.name.lowercased().contains(lower) ||
                    $0.bundleID.lowercased().contains(lower)
            }
            : exact
        let preferred = matched.filter { !$0.protected }
        return preferred.isEmpty ? matched : preferred
    }

    static func list(options: CLIOptions, output: Output) async throws {
        let result = try AppDiscovery().load()
        let apps = result.apps.filter {
            !$0.protected && !options.isExcluded(bundleID: $0.bundleID, name: $0.name)
        }
        if options.size {
            output.verbose("Measuring \(apps.count) apps…")
        }
        let sizes: [Int64?] = options.size ? await SizeCalculator.measureAll(apps.map(\.url)) : []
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

        if options.json {
            try printJSON(list)
            return
        }

        for app in list {
            var details = [app.version]
            if let bytes = app.bytes { details.append(formattedBytes(bytes)) }
            if let arch = app.architectures { details.append(arch) }
            if let signature = app.signature { details.append(signature) }
            if app.sandboxed { details.append("sandboxed") }
            output.line("\(output.style.bold(app.name))  (\(details.joined(separator: " · ")))")
            output.line("  \(app.bundleID)  \(app.path)")
        }
        output.detail("\n\(list.count) apps. Use scan <app> to see the files it leaves behind.")
        for warning in result.warnings { output.warning(warning) }
    }

    static func info(options: CLIOptions, output: Output) async throws {
        let query = options.arguments.joined(separator: " ")
        guard !query.isEmpty else {
            fail(code: .usage, message: "Usage: banish-cli info <name|bundle-id|path> [--json]")
        }
        let inventory = try AppDiscovery().load()
        let matches = matchApps(query, in: inventory.apps, includeProtected: true, options: options)
        guard !matches.isEmpty else {
            fail(code: .noMatch, message: "No app matches “\(query)”.")
        }
        guard matches.count == 1 else {
            fail(code: .usage, message: "More than one app matches:\n" +
                matches.map { "  \($0.name) (\($0.bundleID))" }.joined(separator: "\n"))
        }

        let app = matches[0]
        output.verbose("Measuring \(app.name)…")
        let bytes: Int64
        do {
            bytes = try SizeCalculator.measure(app.url)
        } catch {
            fail(code: .notFound, message: "Could not read \(app.name) at \(app.url.path): \(error.localizedDescription)")
        }

        let out = InfoOut(
            name: app.name, bundleID: app.bundleID, version: app.version,
            path: app.url.path, bytes: bytes, architectures: app.architectures,
            minimumOS: app.minimumOS, signature: app.signature, sandboxed: app.sandboxed,
            lastUsed: app.lastUsed, protected: app.protected,
            helperIDs: app.helperIDs.sorted()
        )

        if options.json {
            try printJSON(out)
            return
        }

        output.line("Name:           \(output.style.bold(out.name))")
        output.line("Bundle ID:      \(out.bundleID)")
        output.line("Version:        \(out.version)")
        output.line("Path:           \(out.path)")
        output.line("Size:           \(formattedBytes(out.bytes))")
        output.line("Architectures:  \(out.architectures ?? "Unknown")")
        output.line("Minimum OS:     \(out.minimumOS ?? "Unknown")")
        output.line("Signature:      \(out.signature ?? "Not signed")")
        output.line("Sandboxed:      \(out.sandboxed ? "yes" : "no")")
        output.line("Last used:      \(out.lastUsed.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "Unknown")")
        output.line("Protected:      \(out.protected ? "yes" : "no")")
        if !out.helperIDs.isEmpty {
            output.line("Helpers:        \(out.helperIDs.joined(separator: ", "))")
        }
    }

    static func scan(query: String, options: CLIOptions, output: Output) async throws {
        let inventory = try AppDiscovery().load()
        let matches = matchApps(query, in: inventory.apps, includeProtected: false, options: options)
        guard !matches.isEmpty else {
            fail(code: .noMatch, message: "No removable app matches “\(query)”.")
        }
        guard matches.count == 1 else {
            fail(code: .usage, message: "More than one app matches:\n" +
                matches.map { "  \($0.name) (\($0.bundleID))" }.joined(separator: "\n"))
        }

        let app = matches[0]
        output.verbose("Scanning \(app.name)…")
        let result = try await FootprintScanner().scan(app, inventory: inventory.apps)
        let candidates = result.candidates.map {
            CandidateOut(
                path: $0.url.path, category: $0.category.rawValue,
                certainty: certainty($0), eligibility: String(describing: $0.eligibility),
                defaultTick: $0.preselected, bytes: $0.bytes, reason: $0.reason,
                preserved: options.isPreserved($0.category)
            )
        }
        let recommended = options.recommended(in: result.candidates)
        let recommendedBytes = recommended.compactMap(\.bytes).reduce(0, +)

        if options.json {
            try printJSON(ScanOut(
                app: app.name, bundleID: app.bundleID, candidates: candidates,
                notes: result.notes, warnings: result.warnings,
                recommendedItems: recommended.count, recommendedBytes: recommendedBytes
            ))
            return
        }

        output.line("\(output.style.bold(app.name)) \(app.version) · \(app.bundleID)")
        output.detail("  \(app.architectures ?? "Unknown")\(app.sandboxed ? " · sandboxed" : "")")
        output.detail("  Nothing is moved by this command.\n")
        let sorted = result.candidates.sorted {
            ($0.category == .application ? 0 : 1, $0.url.path) <
                ($1.category == .application ? 0 : 1, $1.url.path)
        }
        for item in sorted {
            let ticked = item.preselected && item.eligibility != .blocked
            var mark = ticked ? "[ticked by default]" : ""
            if options.isPreserved(item.category), let flags = options.preserveSummary {
                let kept = "[preserved by \(flags)]"
                mark = mark.isEmpty ? kept : "\(mark) \(kept)"
            }
            output.line("\(certainty(item))  \(item.category.rawValue)  \(item.bytes.map { formattedBytes($0) } ?? "?")  \(mark)")
            output.line("  \(item.url.path)")
            output.line("  \(item.reason)")
        }
        for note in result.notes { output.detail("\nNote: \(note)") }
        for warning in result.warnings { output.detail("\nWarning: \(warning)") }
        let totalBytes = result.candidates.compactMap(\.bytes).reduce(0, +)
        if options.hasPreserveFlags {
            output.detail("\n\(result.candidates.count) items, \(formattedBytes(totalBytes)). Recommended with preserve flags: \(recommended.count) items, \(formattedBytes(recommendedBytes)).")
        } else {
            output.detail("\n\(result.candidates.count) items, \(formattedBytes(totalBytes)).")
        }
    }

    static func leftovers(options: CLIOptions, output: Output) async throws {
        let inventory = try AppDiscovery().load()
        // Read history and its backup directly: the CLI never writes or repairs them.
        let inspection = HistoryDiagnostics.inspect()
        let records = inspection.entries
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
        output.verbose(options.includeHidden ? "Scanning leftovers (including hidden items)…" : "Scanning leftovers…")
        let result = await OrphanScanner(includeHidden: options.includeHidden, isKnownApp: isKnown)
            .scan(installedBundleIDs: installed, frozenBundleIDs: removed, inventoryComplete: complete)
        let candidates = result.candidates.filter {
            !options.isExcluded(bundleID: $0.bundleID, name: $0.url.lastPathComponent)
        }

        if options.json {
            try printJSON(candidates.map {
                CandidateOut(
                    path: $0.url.path, category: $0.category.rawValue,
                    certainty: certainty($0), eligibility: String(describing: $0.eligibility),
                    defaultTick: $0.preselected, bytes: $0.bytes, reason: $0.reason,
                    preserved: options.isPreserved($0.category)
                )
            })
            return
        }

        if !complete {
            output.detail("Note: leftover removal stays off until every app can be inspected and history is readable.")
        }
        if candidates.isEmpty { output.line("No leftovers found.") }
        for item in candidates {
            let state = item.eligibility == .manual ? "can be removed" : "kept"
            var text = "\(state)  \(item.bytes.map { formattedBytes($0) } ?? "?")  \(item.url.path)"
            if options.isPreserved(item.category), let flags = options.preserveSummary {
                text += "  [preserved by \(flags)]"
            }
            output.line(text)
            output.line("  \(item.reason)")
        }
        for warning in result.warnings { output.warning(warning) }
    }

    static func history(options: CLIOptions, output: Output) async throws {
        let inspection = HistoryDiagnostics.inspect()
        guard let entries = inspection.entries else {
            fail(code: .notFound, message: inspection.problem ?? "History could not be read.")
        }
        let rows = entries.map {
            HistoryOut(app: $0.appName, date: $0.date, moved: $0.movedCount,
                       items: $0.items.count, bytes: $0.movedBytes)
        }
        if options.json {
            try printJSON(rows)
            return
        }
        if rows.isEmpty { output.line("Nothing removed yet.") }
        for entry in rows {
            output.line("\(entry.date.formatted(date: .abbreviated, time: .shortened))  \(entry.app)  \(entry.moved)/\(entry.items) items  \(formattedBytes(entry.bytes))")
        }
        if inspection.damaged {
            output.warning("History file is damaged; showing \(inspection.backupEntriesCount) entries from the backup copy.")
        }
    }

    static func doctor(options: CLIOptions, output: Output) async throws {
        let fm = FileManager.default
        let policy = PathPolicy()
        let home = policy.home
        let version = BanishVersion.value()

        let os = ProcessInfo.processInfo.operatingSystemVersion
        let macOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"

        let execDir = executableDirectory()
        var searched = [
            "/Applications/Banish.app",
            home.appendingPathComponent("Applications/Banish.app").path
        ]
        let sibling = execDir.appendingPathComponent("Banish.app").path
        if !searched.contains(sibling) { searched.append(sibling) }
        if let installed = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: "com.sollama123.Banish")?.path,
           !searched.contains(installed) {
            searched.append(installed)
        }
        var foundPath: String?
        for path in searched {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                foundPath = path
                break
            }
        }
        let appBundle = DoctorOut.AppBundleOut(found: foundPath != nil, path: foundPath, searched: searched)

        let containersReadable = (try? fm.contentsOfDirectory(
            atPath: policy.library.appendingPathComponent("Containers").path)) != nil
        let trashReadable = (try? fm.contentsOfDirectory(
            atPath: home.appendingPathComponent(".Trash").path)) != nil
        let hint: String? = containersReadable && trashReadable ? nil :
            "Grant Full Disk Access to banish-cli (or Banish) in System Settings › Privacy & Security to inspect sandbox containers and the Trash."
        let fullDiskAccess = DoctorOut.FullDiskAccessOut(
            containersReadable: containersReadable, trashReadable: trashReadable, hint: hint)

        let inspection = HistoryDiagnostics.inspect(policy: policy)
        let historyOut = DoctorOut.HistoryStatusOut(
            path: inspection.historyURL.path, exists: inspection.historyExists,
            readable: inspection.historyReadable, valid: inspection.historyValid,
            entries: inspection.entriesCount, backupPath: inspection.backupURL.path,
            backupExists: inspection.backupExists, backupValid: inspection.backupValid,
            backupEntries: inspection.backupEntriesCount, damaged: inspection.damaged,
            hardProblem: inspection.hasHardProblem, detail: inspection.problem
        )

        let inventory = try AppDiscovery(policy: policy).load()
        let historyUsable = inspection.entries != nil
        let ready = inventory.warnings.isEmpty && historyUsable
        let leftoversOut = DoctorOut.LeftoversReadyOut(
            ready: ready, apps: inventory.apps.count,
            inventoryWarnings: inventory.warnings, historyReadable: historyUsable)

        let cacheURL = SizeCacheDiagnostics.url(policy: policy)
        let cache = SizeCacheDiagnostics.inspect(url: cacheURL)
        let cacheOut = DoctorOut.SizeCacheOut(
            path: cacheURL.path, exists: cache.exists, valid: cache.valid, entries: cache.entries)

        // shortcut: localization is only reported when the CLI sits in dist/ next to Banish.app.
        var localization: DoctorOut.LocalizationOut?
        if execDir.lastPathComponent == "dist" {
            let resources = execDir.appendingPathComponent("Banish.app/Contents/Resources")
            let lprojs = ((try? fm.contentsOfDirectory(atPath: resources.path)) ?? [])
                .filter { $0.hasSuffix(".lproj") }.sorted()
            let catalog = execDir.deletingLastPathComponent()
                .appendingPathComponent("Sources/Banish/Resources/Localizable.xcstrings")
            localization = DoctorOut.LocalizationOut(
                appResources: resources.path,
                catalog: fm.fileExists(atPath: catalog.path),
                lprojs: lprojs
            )
        }

        var problems: [String] = []
        if inspection.hasHardProblem {
            problems.append("History is damaged and no readable backup was found at \(inspection.backupURL.path).")
        }

        let out = DoctorOut(
            version: version, macOS: macOS, appBundle: appBundle,
            fullDiskAccess: fullDiskAccess, history: historyOut, leftovers: leftoversOut,
            sizeCache: cacheOut, localization: localization, problems: problems
        )

        if options.json {
            try printJSON(out)
        } else {
            output.line("banish-cli \(version) · macOS \(macOS)")
            if let foundPath {
                output.line("App bundle: found at \(foundPath)")
            } else {
                output.line("App bundle: not found (looked in \(searched.joined(separator: ", ")))")
            }
            let containers = containersReadable
                ? output.style.green("readable") : output.style.yellow("not readable")
            let trash = trashReadable
                ? output.style.green("readable") : output.style.yellow("not readable")
            output.line("Full Disk Access: ~/Library/Containers \(containers), ~/.Trash \(trash)")
            if let hint { output.line("  \(hint)") }

            let historyLine: String
            if !inspection.historyExists {
                historyLine = "none yet (no removals recorded)"
            } else if inspection.historyValid {
                historyLine = "\(output.style.green("readable")), \(inspection.entriesCount) entries"
            } else if inspection.backupValid {
                historyLine = "\(output.style.yellow("damaged")); backup has \(inspection.backupEntriesCount) entries and is readable"
            } else {
                historyLine = output.style.red("DAMAGED and no readable backup")
            }
            output.line("History: \(historyLine)")
            output.line("  file: \(inspection.historyURL.path)")
            let backupLine: String
            if !inspection.backupExists {
                backupLine = "absent"
            } else if inspection.backupValid {
                backupLine = "present and valid (\(inspection.backupEntriesCount) entries)"
            } else {
                backupLine = "present but damaged"
            }
            output.line("  backup: \(backupLine) at \(inspection.backupURL.path)")
            if let detail = inspection.problem { output.line("  \(detail)") }

            let leftoversState = ready ? output.style.green("ready") : output.style.yellow("not ready")
            output.line("Leftovers: \(leftoversState) (\(inventory.apps.count) apps, \(inventory.warnings.count) inventory warnings, history \(historyUsable ? "readable" : "unreadable"))")
            for warning in inventory.warnings { output.line("  warning: \(warning)") }

            let cacheLine: String
            if !cache.exists {
                cacheLine = "absent"
            } else if cache.valid {
                cacheLine = "\(cache.entries) entries"
            } else {
                cacheLine = "present but unreadable"
            }
            output.line("Size cache: \(cacheLine) at \(cacheURL.path)")

            if let localization {
                let names = localization.lprojs.isEmpty ? "none" : localization.lprojs.joined(separator: ", ")
                output.line("Localization: \(names) in \(localization.appResources)\(localization.catalog ? "; source catalog present" : "")")
            }
            for problem in problems { output.line("\(output.style.red("Problem:")) \(problem)") }
            output.line(problems.isEmpty ? "No hard problems found." : "Hard problems found.")
        }

        if !problems.isEmpty { exit(CLIExit.error.rawValue) }
    }

    static func completions(options: CLIOptions) throws {
        guard let shell = options.arguments.first else {
            fail(code: .usage, message: "Usage: banish-cli completions <zsh|bash|fish>")
        }
        guard options.arguments.count == 1, let script = CLICompletions.script(for: shell) else {
            fail(code: .usage, message: "Unsupported shell “\(shell)”. Use zsh, bash or fish.")
        }
        print(script, terminator: "")
    }
}
