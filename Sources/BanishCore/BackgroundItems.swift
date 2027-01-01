import Foundation

public enum BackgroundItemKind: String, Codable, Sendable, CaseIterable {
    case loginItem
    case launchAgent
    case launchDaemon
    case privilegedHelper
    case xpc

    public var title: String {
        switch self {
        case .loginItem: return "Login Item"
        case .launchAgent: return "Launch Agent"
        case .launchDaemon: return "Launch Daemon"
        case .privilegedHelper: return "Privileged Helper"
        case .xpc: return "XPC Service"
        }
    }

    public var symbol: String {
        switch self {
        case .loginItem: return "person.crop.circle"
        case .launchAgent: return "bolt"
        case .launchDaemon: return "gearshape.2"
        case .privilegedHelper: return "lock.shield"
        case .xpc: return "puzzlepiece.extension"
        }
    }

    /// Plain-English explanation of what this kind of item does.
    public var purpose: String {
        switch self {
        case .loginItem:
            return "Opens automatically when you log in."
        case .launchAgent:
            return "Runs in the background when you log in."
        case .launchDaemon:
            return "Runs in the background for everyone on this Mac, starting at boot."
        case .privilegedHelper:
            return "Runs with administrator rights so an app can do tasks that need them."
        case .xpc:
            return "A service an app starts on demand to do part of its work."
        }
    }
}

public enum BackgroundItemScope: String, Codable, Sendable {
    case user
    case system
}

/// One background item on this Mac. Listing only: Banish never starts, stops or removes these.
public struct BackgroundItem: Identifiable, Sendable, Hashable {
    public var id: String { path }

    public let path: String
    public let label: String
    public let kind: BackgroundItemKind
    public let ownerAppName: String?
    public let ownerBundleID: String?
    public let scope: BackgroundItemScope
    /// True for items in the machine-wide `/Library` folders.
    public let requiresAdmin: Bool
    /// `nil` when running state was not checked (system items) or could not be read.
    public let running: Bool?

    public init(
        path: String,
        label: String,
        kind: BackgroundItemKind,
        ownerAppName: String? = nil,
        ownerBundleID: String? = nil,
        scope: BackgroundItemScope,
        requiresAdmin: Bool,
        running: Bool? = nil
    ) {
        self.path = path
        self.label = label
        self.kind = kind
        self.ownerAppName = ownerAppName
        self.ownerBundleID = ownerBundleID
        self.scope = scope
        self.requiresAdmin = requiresAdmin
        self.running = running
    }

    public var purpose: String { kind.purpose }

    public var adminNote: String? {
        requiresAdmin ? "Requires administrator to remove — Banish leaves it in place." : nil
    }
}

public struct BackgroundScanResult: Sendable {
    public let items: [BackgroundItem]
    public let warnings: [String]
    /// False when `launchctl list` could not be read, so running state is unknown.
    public let runningStatesKnown: Bool

    public init(items: [BackgroundItem], warnings: [String], runningStatesKnown: Bool) {
        self.items = items
        self.warnings = warnings
        self.runningStatesKnown = runningStatesKnown
    }
}

/// Lists login items, launch agents and daemons, privileged helpers and app-bundled
/// helpers. Read-only: it reads plists and `/Library` listings and, for user launch
/// agents, parses one `launchctl list`. Nothing is modified or removed.
public struct BackgroundItems: Sendable {
    public let policy: PathPolicy
    public let apps: [InstalledApp]
    private let runningLookup: (@Sendable () -> [String: Bool]?)?

    /// `runningLookup` defaults to a single read-only `launchctl list` call; pass `{ nil }`
    /// for no live state or a fixture in tests.
    public init(
        policy: PathPolicy = PathPolicy(),
        apps: [InstalledApp] = [],
        runningLookup: (@Sendable () -> [String: Bool]?)? = nil
    ) {
        self.policy = policy
        self.apps = apps.filter { !$0.protected }
        self.runningLookup = runningLookup
    }

    public func scan() -> BackgroundScanResult {
        let fm = FileManager.default
        let lookup = runningLookup ?? { Self.launchctlRunning() }
        let running = lookup()
        let index = AppIndex(apps: apps)
        var items: [BackgroundItem] = []
        var warnings = Set<String>()
        var seen = Set<String>()

        func add(_ item: BackgroundItem) {
            guard seen.insert(item.path).inserted else { return }
            items.append(item)
        }

        func scanLaunchPlists(
            _ folder: URL, kind: BackgroundItemKind, scope: BackgroundItemScope, requiresAdmin: Bool
        ) {
            let entries: [String]
            do {
                entries = try fm.contentsOfDirectory(atPath: folder.path)
            } catch let error as NSError
                where error.domain == NSCocoaErrorDomain &&
                    (error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError) {
                return
            } catch {
                warnings.insert("Some items in \(folder.lastPathComponent) could not be read.")
                return
            }

            for name in entries.sorted() where !name.hasPrefix(".") && name.hasSuffix(".plist") {
                let url = folder.appendingPathComponent(name)
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                // Missing or linked plists are skipped.
                guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
                guard let data = try? Data(contentsOf: url),
                      let dictionary = try? PropertyListSerialization.propertyList(
                        from: data, format: nil) as? [String: Any] else {
                    warnings.insert("\(name) could not be read.")
                    continue
                }

                let fallbackLabel = name.hasSuffix(".plist")
                    ? String(name.dropLast(6)) : name
                let label = (dictionary["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedLabel = (label?.isEmpty ?? true) ? fallbackLabel : label!
                let program = dictionary["Program"] as? String ??
                    (dictionary["ProgramArguments"] as? [String])?.first
                let associated = dictionary["AssociatedBundleIdentifiers"] as? [String] ??
                    (dictionary["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
                let owner = index.owner(program: program, associatedIDs: associated, identifier: resolvedLabel)
                let live: Bool? = (scope == .user && kind == .launchAgent)
                    ? running.map { $0[resolvedLabel] ?? false } : nil

                add(BackgroundItem(
                    path: url.path,
                    label: resolvedLabel,
                    kind: kind,
                    ownerAppName: owner?.name,
                    ownerBundleID: owner?.bundleID,
                    scope: scope,
                    requiresAdmin: requiresAdmin,
                    running: live))
            }
        }

        // User launch agents.
        scanLaunchPlists(
            policy.library.appendingPathComponent("LaunchAgents"),
            kind: .launchAgent, scope: .user, requiresAdmin: false)

        // Machine-wide items in /Library: listed read-only, never moved by Banish.
        let system = policy.systemLibrary
        scanLaunchPlists(
            system.appendingPathComponent("LaunchAgents"),
            kind: .launchAgent, scope: .system, requiresAdmin: true)
        scanLaunchPlists(
            system.appendingPathComponent("LaunchDaemons"),
            kind: .launchDaemon, scope: .system, requiresAdmin: true)

        // Privileged helpers, e.g. /Library/PrivilegedHelperTools/com.example.app.helper.
        let helpers = system.appendingPathComponent("PrivilegedHelperTools")
        let helperNames = (try? fm.contentsOfDirectory(atPath: helpers.path)) ?? []
        for name in helperNames.sorted() where !name.hasPrefix(".") {
            let url = helpers.appendingPathComponent(name)
            let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values?.isSymbolicLink != true else { continue }
            guard fm.fileExists(atPath: url.path) else { continue }
            let owner = index.owner(ofHelperNamed: name)
            add(BackgroundItem(
                path: url.path,
                label: name,
                kind: .privilegedHelper,
                ownerAppName: owner?.name,
                ownerBundleID: owner?.bundleID,
                scope: .system,
                requiresAdmin: true,
                running: nil))
        }

        // Helpers and login items bundled inside installed apps.
        let folders: [(String, BackgroundItemKind)] = [
            ("Contents/Library/LoginItems", .loginItem),
            ("Contents/XPCServices", .xpc),
            ("Contents/Helpers", .xpc)
        ]
        for app in apps {
            for (folder, kind) in folders {
                let directory = app.url.appendingPathComponent(folder)
                guard let entries = try? fm.contentsOfDirectory(atPath: directory.path) else { continue }
                for name in entries.sorted() where !name.hasPrefix(".") {
                    let url = directory.appendingPathComponent(name)
                    let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
                    guard values?.isSymbolicLink != true, fm.fileExists(atPath: url.path) else { continue }

                    var label = name
                    let info = url.appendingPathComponent("Contents/Info.plist")
                    if let data = try? Data(contentsOf: info),
                       let dictionary = try? PropertyListSerialization.propertyList(
                        from: data, format: nil) as? [String: Any] {
                        if let id = dictionary["CFBundleIdentifier"] as? String, !id.isEmpty {
                            label = id
                        } else if let display = dictionary["CFBundleDisplayName"] as? String ??
                            dictionary["CFBundleName"] as? String, !display.isEmpty {
                            label = display
                        }
                    }
                    add(BackgroundItem(
                        path: url.path,
                        label: label,
                        kind: kind,
                        ownerAppName: app.name,
                        ownerBundleID: app.bundleID,
                        scope: .user,
                        requiresAdmin: false,
                        running: nil))
                }
            }
        }

        let rank: [BackgroundItemKind: Int] = [
            .loginItem: 0, .launchAgent: 1, .xpc: 2, .privilegedHelper: 3, .launchDaemon: 4
        ]
        items.sort { left, right in
            if left.scope != right.scope { return left.scope == .user }
            let leftOwner = left.ownerAppName ?? "\u{10FFFF}"
            let rightOwner = right.ownerAppName ?? "\u{10FFFF}"
            if leftOwner.localizedCaseInsensitiveCompare(rightOwner) != .orderedSame {
                return leftOwner.localizedCaseInsensitiveCompare(rightOwner) == .orderedAscending
            }
            let leftRank = rank[left.kind] ?? 9
            let rightRank = rank[right.kind] ?? 9
            if leftRank != rightRank { return leftRank < rightRank }
            return left.label.localizedCaseInsensitiveCompare(right.label) == .orderedAscending
        }

        return BackgroundScanResult(
            items: items,
            warnings: warnings.sorted(),
            runningStatesKnown: running != nil)
    }

    /// Read-only: parses `launchctl list` (PID, status, label) into label → is running.
    /// Returns nil when launchctl cannot be run or fails.
    public static func launchctlRunning() -> [String: Bool]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["list"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return parseLaunchctlList(String(decoding: data, as: UTF8.self))
    }

    static func parseLaunchctlList(_ text: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 3 else { continue }
            let pid = parts[0]
            let label = parts[2]
            guard !label.isEmpty else { continue }
            result[label] = !pid.isEmpty && pid != "-"
        }
        return result
    }
}

/// Matches background items to the installed apps that own them.
private struct AppIndex {
    let apps: [InstalledApp]
    let byPath: [String: InstalledApp]
    let byBundleID: [String: InstalledApp]
    let byIdentifier: [String: InstalledApp]

    init(apps: [InstalledApp]) {
        self.apps = apps
        self.byPath = Dictionary(
            apps.map { ($0.url.standardizedFileURL.path, $0) }, uniquingKeysWith: { a, _ in a })
        var bundles: [String: InstalledApp] = [:]
        var identifiers: [String: InstalledApp] = [:]
        for app in apps {
            bundles[app.bundleID] = bundles[app.bundleID] ?? app
            identifiers[app.bundleID] = identifiers[app.bundleID] ?? app
            for helper in app.helperIDs {
                identifiers[helper] = identifiers[helper] ?? app
            }
        }
        self.byBundleID = bundles
        self.byIdentifier = identifiers
    }

    struct Owner {
        let name: String?
        let bundleID: String?
    }

    /// From the program a launch agent runs, the identifiers it declares, or its label.
    func owner(program: String?, associatedIDs: [String], identifier: String) -> Owner? {
        if let program, let bundlePath = Self.appBundlePath(containing: program) {
            if let app = byPath[URL(fileURLWithPath: bundlePath).standardizedFileURL.path] {
                return Owner(name: app.name, bundleID: app.bundleID)
            }
            let info = URL(fileURLWithPath: bundlePath).appendingPathComponent("Contents/Info.plist")
            if let data = try? Data(contentsOf: info),
               let dictionary = try? PropertyListSerialization.propertyList(
                from: data, format: nil) as? [String: Any],
               let id = dictionary["CFBundleIdentifier"] as? String {
                let name = dictionary["CFBundleDisplayName"] as? String ??
                    dictionary["CFBundleName"] as? String ??
                    URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
                return Owner(name: name, bundleID: id)
            }
            let name = URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
            return Owner(name: name, bundleID: nil)
        }

        for id in associatedIDs {
            if let app = match(identifier: id) {
                return Owner(name: app.name, bundleID: app.bundleID)
            }
        }
        if let first = associatedIDs.first {
            return Owner(name: nil, bundleID: first)
        }

        if let app = match(identifier: identifier) {
            return Owner(name: app.name, bundleID: app.bundleID)
        }
        return nil
    }

    /// For `/Library/PrivilegedHelperTools` entries, usually named after a bundle ID.
    func owner(ofHelperNamed name: String) -> Owner? {
        if let app = match(identifier: name) {
            return Owner(name: app.name, bundleID: app.bundleID)
        }
        let normalized = BrewInventory.normalized(name)
        guard normalized.count >= 6 else { return nil }
        let matches = apps.filter { app in
            let token = BrewInventory.normalized(app.bundleID)
            let appName = BrewInventory.normalized(app.name)
            return (token.count >= 6 && normalized.contains(token)) ||
                (appName.count >= 4 && normalized.contains(appName))
        }
        if let app = matches.max(by: { BrewInventory.normalized($0.bundleID).count < BrewInventory.normalized($1.bundleID).count }) {
            return Owner(name: app.name, bundleID: app.bundleID)
        }
        return nil
    }

    /// Exact bundle ID, one of the app's helper IDs, or a helper-style child of its bundle ID.
    private func match(identifier: String) -> InstalledApp? {
        if let exact = byIdentifier[identifier] { return exact }
        let lower = identifier.lowercased()
        var best: InstalledApp?
        var bestLength = 0
        for app in apps {
            let id = app.bundleID.lowercased()
            guard lower.hasPrefix(id + "."), id.count > bestLength else { continue }
            best = app
            bestLength = id.count
        }
        return best
    }

    /// `/Applications/Foo.app/Contents/MacOS/Foo` → `/Applications/Foo.app`.
    static func appBundlePath(containing program: String) -> String? {
        guard program.hasPrefix("/") else { return nil }
        if program.hasSuffix(".app") { return program }
        guard let range = program.range(of: ".app/") else { return nil }
        return String(program[..<range.lowerBound]) + ".app"
    }
}
