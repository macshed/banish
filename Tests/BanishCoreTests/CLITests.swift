import Testing
import Foundation
@testable import BanishCore

@Suite("CLI options and diagnostics")
struct CLITests {
    // MARK: Parsing

    @Test("Global flags are parsed anywhere and positionals keep their order")
    func parsesFlagsAnywhere() throws {
        let a = try CLIOptions.parse(["list", "--size", "--json"])
        #expect(a.command == "list")
        #expect(a.size && a.json && !a.verbose)
        #expect(a.arguments.isEmpty)

        let b = try CLIOptions.parse(["--verbose", "scan", "Blender", "--preserve-data", "--dry-run", "--no-color"])
        #expect(b.command == "scan")
        #expect(b.arguments == ["Blender"])
        #expect(b.verbose && b.preserveData && b.dryRun && b.noColor)
        #expect(!b.preserveSettings && !b.quiet && !b.includeHidden)

        let c = try CLIOptions.parse(["--json", "info", "Blender", "--preserve-settings", "--include-hidden", "--quiet"])
        #expect(c.command == "info")
        #expect(c.arguments == ["Blender"])
        #expect(c.json && c.preserveSettings && c.includeHidden && c.quiet)

        #expect(try CLIOptions.parse([]).command == nil)
        #expect(try CLIOptions.parse(["version", "--version"]).version)
        #expect(try CLIOptions.parse(["scan", "-h"]).help)
        #expect(try CLIOptions.parse(["help", "scan"]).arguments == ["scan"])
    }

    @Test("Exclusions are repeatable, support = and reject missing or empty values")
    func parsesExcludes() throws {
        let options = try CLIOptions.parse([
            "list", "--exclude", "com.foo.App", "--exclude=Foo App", "--exclude", "Bar"
        ])
        #expect(options.command == "list")
        #expect(options.excludes == ["com.foo.App", "Foo App", "Bar"])
        #expect(options.isExcluded(bundleID: "com.foo.app", name: nil))
        #expect(options.isExcluded(bundleID: "other.id", name: "foo app"))
        #expect(!options.isExcluded(bundleID: "com.bar.app", name: "Other"))
        #expect(options.isExcluded(bundleID: "com.bar.app", name: "Bar"))

        #expect(throws: CLIParseError.missingValue("--exclude")) {
            try CLIOptions.parse(["list", "--exclude"])
        }
        #expect(throws: CLIParseError.emptyValue("--exclude")) {
            try CLIOptions.parse(["list", "--exclude", "   "])
        }
        #expect(throws: CLIParseError.emptyValue("--exclude")) {
            try CLIOptions.parse(["list", "--exclude="])
        }
        #expect(!(try CLIOptions.parse(["list"])).isExcluded(bundleID: "com.foo.app", name: "Foo"))
    }

    @Test("Unknown options and inline values on boolean flags are usage errors")
    func rejectsBadOptions() {
        #expect(throws: CLIParseError.unknownOption("--bogus")) {
            try CLIOptions.parse(["list", "--bogus"])
        }
        #expect(throws: CLIParseError.unknownOption("--json=false")) {
            try CLIOptions.parse(["list", "--json=false"])
        }
        #expect(throws: CLIParseError.unknownOption("-x")) {
            try CLIOptions.parse(["-x"])
        }
    }

    @Test("A double dash stops option parsing so queries may start with a dash")
    func doubleDashIsLiteral() throws {
        let options = try CLIOptions.parse(["scan", "--", "--json", "extra"])
        #expect(options.command == "scan")
        #expect(options.arguments == ["--json", "extra"])
        #expect(!options.json)
    }

    @Test("Exit codes are the documented numbers")
    func exitCodes() {
        #expect(CLIExit.ok.rawValue == 0)
        #expect(CLIExit.error.rawValue == 1)
        #expect(CLIExit.usage.rawValue == 2)
        #expect(CLIExit.noMatch.rawValue == 3)
        #expect(CLIExit.notFound.rawValue == 4)
    }

    // MARK: Preserve flags

    private func candidate(
        _ category: BanishCore.Category,
        confidence: Confidence = .high,
        eligibility: Eligibility = .standard,
        bytes: Int64? = 100
    ) -> Candidate {
        let identity = FileIdentity(device: 1, inode: 1, birthSeconds: 1, birthNanos: 0,
                                    modifiedSeconds: 1, modifiedNanos: 0, directory: true)
        return Candidate(
            url: URL(fileURLWithPath: "/tmp/banish-cli-test/\(category.rawValue)"),
            category: category, confidence: confidence, eligibility: eligibility,
            reason: "test", bytes: bytes, identity: identity, rootIdentity: identity,
            bundleID: "com.example.app", appURL: URL(fileURLWithPath: "/Applications/Example.app")
        )
    }

    @Test("--preserve-data keeps non-application, non-cache/log/savedState items")
    func preserveDataClassification() {
        let options = try! CLIOptions.parse(["scan", "Example", "--preserve-data"])
        let preserved: Set<BanishCore.Category> = [.preferences, .support, .containers, .groups, .web, .launchAgents, .scripts, .diagnostics]
        for category in BanishCore.Category.allCases {
            #expect(options.isPreserved(category) == preserved.contains(category), "\(category)")
        }
        #expect(options.preserveSummary == "--preserve-data")
    }

    @Test("--preserve-settings keeps preferences, support, containers and web only")
    func preserveSettingsClassification() {
        let options = try! CLIOptions.parse(["scan", "Example", "--preserve-settings"])
        let preserved: Set<BanishCore.Category> = [.preferences, .support, .containers, .web]
        for category in BanishCore.Category.allCases {
            #expect(options.isPreserved(category) == preserved.contains(category), "\(category)")
        }
        #expect(options.preserveSummary == "--preserve-settings")
    }

    @Test("Both preserve flags combine; no flags preserve nothing")
    func preserveCombinations() {
        let both = try! CLIOptions.parse(["scan", "Example", "--preserve-data", "--preserve-settings"])
        let none = try! CLIOptions.parse(["scan", "Example"])
        let expected: Set<BanishCore.Category> = [.preferences, .support, .containers, .groups, .web, .launchAgents, .scripts, .diagnostics]
        for category in BanishCore.Category.allCases {
            #expect(both.isPreserved(category) == expected.contains(category), "\(category)")
            #expect(!none.isPreserved(category))
        }
        #expect(both.hasPreserveFlags && !none.hasPreserveFlags)
        #expect(both.preserveSummary == "--preserve-data and --preserve-settings")
        #expect(none.preserveSummary == nil)
    }

    @Test("Recommended candidates drop preserved, blocked and uncertain items")
    func recommendedAfterPreserve() {
        let app = candidate(.application)
        let cache = candidate(.cache)
        let logs = candidate(.logs)
        let saved = candidate(.savedState)
        let prefs = candidate(.preferences)
        let support = candidate(.support)
        let manualCache = candidate(.cache, eligibility: .manual)
        let blocked = candidate(.cache, eligibility: .blocked)
        let likely = candidate(.cache, confidence: .likely)
        let all = [app, cache, logs, saved, prefs, support, manualCache, blocked, likely]

        let ticked = [app, cache, logs, saved]
        let plain = try! CLIOptions.parse(["scan", "Example"])
        #expect(plain.recommended(in: all).map(\.id) == (ticked + [prefs, support]).map(\.id))

        let data = try! CLIOptions.parse(["scan", "Example", "--preserve-data"])
        #expect(data.recommended(in: all).map(\.id) == ticked.map(\.id))

        let settings = try! CLIOptions.parse(["scan", "Example", "--preserve-settings"])
        #expect(settings.recommended(in: all).map(\.id) == ticked.map(\.id))

        let both = try! CLIOptions.parse(["scan", "Example", "--preserve-data", "--preserve-settings"])
        #expect(both.recommended(in: all).map(\.id) == ticked.map(\.id))
    }

    @Test("Preserved default-ticked support item leaves the recommended total")
    func recommendedCountsBytes() {
        let app = candidate(.application, bytes: 1000)
        let support = candidate(.support, bytes: 500)
        let prefs = candidate(.preferences, bytes: 25)
        let options = try! CLIOptions.parse(["scan", "Example", "--preserve-data"])
        let recommended = options.recommended(in: [app, support, prefs])
        #expect(recommended.map(\.id) == [app.id])
        #expect(recommended.compactMap(\.bytes).reduce(0, +) == 1000)
    }

    // MARK: Colour, version, completions

    @Test("Colour is off without a TTY, with NO_COLOR, with --no-color or TERM=dumb")
    func colourDecision() {
        #expect(CLIOptions.colorEnabled(isTTY: true, noColor: false, environment: ["TERM": "xterm"]))
        #expect(!CLIOptions.colorEnabled(isTTY: false, noColor: false, environment: ["TERM": "xterm"]))
        #expect(!CLIOptions.colorEnabled(isTTY: true, noColor: true, environment: ["TERM": "xterm"]))
        #expect(!CLIOptions.colorEnabled(isTTY: true, noColor: false, environment: ["NO_COLOR": "1"]))
        #expect(!CLIOptions.colorEnabled(isTTY: true, noColor: false, environment: ["TERM": "dumb"]))

        let plain = CLIStyle(enabled: false).bold("App")
        #expect(plain == "App")
        let styled = CLIStyle(enabled: true).bold("App")
        #expect(styled == "\u{1B}[1mApp\u{1B}[0m")
        #expect(CLIStyle(enabled: true).green("ok") == "\u{1B}[32mok\u{1B}[0m")
        #expect(CLIStyle(enabled: true).red("bad") == "\u{1B}[31mbad\u{1B}[0m")
    }

    @Test("Version is constant unless BANISH_VERSION overrides it")
    func versionValue() {
        #expect(BanishVersion.current == "0.3.0")
        #expect(BanishVersion.value(environment: [:]) == BanishVersion.current)
        #expect(BanishVersion.value(environment: ["BANISH_VERSION": "9.9.9"]) == "9.9.9")
        #expect(BanishVersion.value(environment: ["BANISH_VERSION": "  "]) == BanishVersion.current)
    }

    @Test("Completions exist for zsh, bash and fish and mention every command and flag")
    func completions() throws {
        for shell in CLIShell.allCases {
            let script = try #require(CLICompletions.script(for: shell.rawValue))
            #expect(!script.isEmpty)
            for command in CLICompletions.commands {
                #expect(script.contains(command), "\(shell): \(command)")
            }
            for flag in CLICompletions.flags {
                // Bash and fish list flags without the leading dashes in some forms;
                // the full flag text appears in zsh, the bare name in bash/fish.
                let bare = flag.drop(while: { $0 == "-" })
                #expect(script.contains(String(bare)), "\(shell): \(flag)")
            }
        }
        #expect(CLICompletions.script(for: "ZSH") != nil)
        #expect(CLICompletions.script(for: "tcsh") == nil)
        #expect(CLICompletions.script(for: "") == nil)
    }

    // MARK: Read-only diagnostics

    private func makeHome() throws -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        let home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-cli-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func encodedHistory(_ count: Int) throws -> Data {
        let entries = (0..<count).map {
            HistoryEntry(id: UUID(), appName: "App \($0)",
                         date: Date(timeIntervalSince1970: TimeInterval($0)), items: [])
        }
        return try JSONEncoder().encode(entries)
    }

    @Test("History diagnostics: missing history is healthy and empty")
    func historyMissing() {
        let inspection = HistoryDiagnostics.inspect(
            historyURL: URL(fileURLWithPath: "/nonexistent/banish/history.json"),
            backupURL: URL(fileURLWithPath: "/nonexistent/banish/history.backup.json"))
        #expect(!inspection.historyExists)
        #expect(!inspection.damaged)
        #expect(!inspection.hasHardProblem)
        #expect(inspection.entries?.isEmpty == true)
        #expect(inspection.entriesCount == 0)
        #expect(inspection.problem == nil)
    }

    @Test("History diagnostics: valid history counts entries and optional backup")
    func historyValid() throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("history.json")
        let backup = home.appendingPathComponent("history.backup.json")
        try encodedHistory(2).write(to: file)

        let withoutBackup = HistoryDiagnostics.inspect(historyURL: file, backupURL: backup)
        #expect(withoutBackup.historyExists && withoutBackup.historyReadable && withoutBackup.historyValid)
        #expect(!withoutBackup.backupExists && !withoutBackup.backupValid)
        #expect(withoutBackup.entriesCount == 2)
        #expect(!withoutBackup.damaged && !withoutBackup.hasHardProblem)
        #expect(withoutBackup.problem == nil)

        try encodedHistory(5).write(to: backup)
        let withBackup = HistoryDiagnostics.inspect(historyURL: file, backupURL: backup)
        #expect(withBackup.backupExists && withBackup.backupValid)
        #expect(withBackup.backupEntriesCount == 5)
        #expect(withBackup.entriesCount == 2)
        #expect(withBackup.problem == nil)
    }

    @Test("History diagnostics: damaged history falls back to a readable backup")
    func historyDamagedWithBackup() throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("history.json")
        let backup = home.appendingPathComponent("history.backup.json")
        let backupData = try encodedHistory(3)
        try Data("{not json".utf8).write(to: file)
        try backupData.write(to: backup)

        let inspection = HistoryDiagnostics.inspect(historyURL: file, backupURL: backup)
        #expect(inspection.historyExists && !inspection.historyValid)
        #expect(inspection.damaged)
        #expect(!inspection.hasHardProblem)
        #expect(inspection.entriesCount == 3)
        #expect(inspection.problem?.contains("backup") == true)

        // Inspection must not modify either file.
        #expect(try String(contentsOf: file, encoding: .utf8) == "{not json")
        #expect(try Data(contentsOf: backup) == backupData)
    }

    @Test("History diagnostics: damaged history without a readable backup is a hard problem")
    func historyDamagedWithoutBackup() throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("history.json")
        let backup = home.appendingPathComponent("history.backup.json")
        try Data("{not json".utf8).write(to: file)

        let noBackup = HistoryDiagnostics.inspect(historyURL: file, backupURL: backup)
        #expect(noBackup.damaged && noBackup.hasHardProblem)
        #expect(noBackup.entries == nil)
        #expect(noBackup.problem?.contains("No readable backup") == true)

        try Data("[]".utf8).write(to: file)
        try Data("garbage".utf8).write(to: backup)
        let badBackup = HistoryDiagnostics.inspect(historyURL: file, backupURL: backup)
        #expect(badBackup.historyValid)
        #expect(badBackup.backupExists && !badBackup.backupValid)
        #expect(!badBackup.damaged && !badBackup.hasHardProblem)
    }

    @Test("Size cache diagnostics: absent, valid and damaged")
    func sizeCacheDiagnostics() throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appendingPathComponent("size-cache.json")

        let missing = SizeCacheDiagnostics.inspect(url: url)
        #expect(!missing.exists && !missing.valid && missing.entries == 0)

        let identity = FileIdentity(device: 1, inode: 1, birthSeconds: 1, birthNanos: 0,
                                    modifiedSeconds: 1, modifiedNanos: 0, directory: true)
        let cache = ["/Applications/A.app": CachedSize(identity: identity, bytes: 42)]
        try JSONEncoder().encode(cache).write(to: url)
        let valid = SizeCacheDiagnostics.inspect(url: url)
        #expect(valid.exists && valid.valid && valid.entries == 1)

        try Data("not a cache".utf8).write(to: url)
        let damaged = SizeCacheDiagnostics.inspect(url: url)
        #expect(damaged.exists && !damaged.valid && damaged.entries == 0)
    }

    @Test("Leftovers only list hidden items as kept when includeHidden is requested")
    func leftoversIncludeHidden() async throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        for folder in ["Library/Caches", "Library/Preferences", "Library/Logs",
                       "Library/Application Support"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data("x".utf8).write(to: home.appendingPathComponent("Library/Caches/net.other.tool"))
        try Data("x".utf8).write(to: home.appendingPathComponent("Library/Preferences/.hidden.plist"))
        let policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])

        let normal = await OrphanScanner(policy: policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        #expect(normal.candidates.map(\.bundleID) == ["net.other.tool"])

        let withHidden = await OrphanScanner(policy: policy, includeHidden: true)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        #expect(withHidden.candidates.count == 2)
        let hidden = try #require(withHidden.candidates.first { $0.url.lastPathComponent == ".hidden.plist" })
        #expect(hidden.eligibility == .blocked)
        #expect(!hidden.preselected)
        #expect(hidden.reason.contains("Hidden"))
        let normalItem = try #require(withHidden.candidates.first { $0.bundleID == "net.other.tool" })
        #expect(normalItem.eligibility == .manual)
    }
}
