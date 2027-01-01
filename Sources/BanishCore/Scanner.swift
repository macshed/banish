import Foundation

public struct Match: Sendable {
    public let confidence: Confidence
    public let eligibility: Eligibility
    public let reason: String
}

/// Exact identifiers and exact names only. No substring matching.
public enum Matcher {
    private static let genericNames: Set<String> = [
        "app", "apps", "data", "media", "cache", "caches", "logs", "helper",
        "shared", "system", "apple", "user", "users", "library", "documents",
        "backup", "backups", "application support", "preferences", "mobilesync",
        "banish", "google", "microsoft", "adobe", "mozilla", "jetbrains"
    ]

    /// The identifier an item's name stands for in that folder.
    private static func stem(_ filename: String, _ category: Category) -> String {
        for suffix in [".plist", ".savedState", ".binarycookies"] where filename.hasSuffix(suffix) {
            return String(filename.dropLast(suffix.count))
        }
        if category == .groups, filename.hasPrefix("group.") {
            return String(filename.dropFirst(6))
        }
        return filename
    }

    public static func classify(
        filename: String,
        bundleID: String,
        appName: String,
        category: Category,
        names: Set<String> = [],
        helperIDs: Set<String> = [],
        otherIDs: Set<String> = [],
        otherNames: Set<String> = []
    ) -> Match? {
        guard PathPolicy().permittedBundleID(bundleID),
              !PathPolicy.isProtectedName(filename) else {
            return nil
        }

        let stem = stem(filename, category)
        let lowerStem = stem.lowercased()

        // Another installed app with a more specific identifier owns it:
        // com.foo.app must not take com.foo.app.beta's files.
        let claimed = otherIDs.contains {
            let other = $0.lowercased()
            return other != bundleID.lowercased() &&
                (lowerStem == other ||
                 (other.count > bundleID.count && lowerStem.hasPrefix(other + ".")))
        }
        if claimed { return nil }

        let suffixOK: Bool
        switch category {
        case .preferences, .launchAgents: suffixOK = filename.hasSuffix(".plist")
        case .savedState: suffixOK = filename.hasSuffix(".savedState")
        default: suffixOK = true
        }

        // Only helpers that sit under the app's own identifier count as its data.
        let ownHelper = helperIDs.contains(stem) && stem.hasPrefix(bundleID + ".")
        let updater = stem == bundleID + ".ShipIt"
        let cookies = category == .web && filename == bundleID + ".binarycookies"

        if category == .groups {
            guard filename == "group." + bundleID else { return nil }
            return Match(
                confidence: .high, eligibility: .blocked,
                reason: "The name matches, but the app's signature does not claim this shared container."
            )
        }

        // Crash and diagnostic reports: `<id>.plist`, `<id>-<date>…` or `<AppName>-<date>…`.
        if category == .diagnostics {
            return classifyDiagnostic(
                filename, bundleID: bundleID, appName: appName,
                names: names, otherNames: otherNames)
        }

        let exact = filename == {
            switch category {
            case .preferences, .launchAgents: return bundleID + ".plist"
            case .savedState: return bundleID + ".savedState"
            default: return bundleID
            }
        }()

        if exact || cookies || (suffixOK && (ownHelper || updater)) {
            let who = exact || cookies ? "the app's identifier" : "a helper shipped with the app"
            switch category {
            case .cache, .logs, .savedState:
                return Match(
                    confidence: .high, eligibility: .standard,
                    reason: "Named exactly for \(who). The app rebuilds it."
                )
            default:
                return Match(
                    confidence: .high, eligibility: .manual,
                    reason: "Named exactly for \(who). May hold your settings or data."
                )
            }
        }

        if [.preferences, .launchAgents].contains(category),
           suffixOK, filename.hasPrefix(bundleID + ".") {
            return Match(
                confidence: .likely, eligibility: .manual,
                reason: "The name starts with the app's identifier. Check it belongs to this app."
            )
        }

        guard [.support, .cache, .logs].contains(category),
              names.union([appName]).contains(filename),
              filename.count >= 4,
              !genericNames.contains(filename.lowercased()),
              !otherNames.contains(where: { $0.caseInsensitiveCompare(filename) == .orderedSame }) else {
            return nil
        }

        return Match(
            confidence: .likely, eligibility: .manual,
            reason: "Named like the app. Names are not proof of ownership, so check before ticking."
        )
    }

    /// `filename` starts with `prefix`, then a separator and a `YYYY-MM-DD` date.
    static func hasDateSuffix(_ filename: String, prefix: String) -> Bool {
        guard filename.lowercased().hasPrefix(prefix.lowercased()),
              filename.count > prefix.count + 11 else { return false }
        let rest = filename.dropFirst(prefix.count)
        guard rest.first == "-" || rest.first == "_" else { return false }
        return String(rest.dropFirst()).range(
            of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil
    }

    private static func classifyDiagnostic(
        _ filename: String, bundleID: String, appName: String,
        names: Set<String>, otherNames: Set<String>
    ) -> Match? {
        if filename == bundleID || filename == bundleID + ".plist" {
            return Match(
                confidence: .high, eligibility: .standard,
                reason: "Named exactly for the app's identifier. The app writes it again if needed."
            )
        }

        let lower = filename.lowercased()
        guard [".ips", ".crash", ".diag"].contains(where: { lower.hasSuffix($0) }) else { return nil }

        if hasDateSuffix(filename, prefix: bundleID) {
            return Match(
                confidence: .high, eligibility: .standard,
                reason: "This report is named for the app's identifier and a date. The app writes it again if needed."
            )
        }

        for name in names.union([appName])
        where name.count >= 4 &&
            !genericNames.contains(name.lowercased()) &&
            !otherNames.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            if hasDateSuffix(filename, prefix: name) {
                return Match(
                    confidence: .likely, eligibility: .manual,
                    reason: "This report is named like the app. Names are not proof of ownership, so check before ticking."
                )
            }
        }

        return nil
    }
}

public struct FootprintScanner: Sendable {
    public let policy: PathPolicy
    public let protectedItems: ProtectedItems
    /// nil loads `rules.json` from disk for the policy's home when scanning.
    public let customRules: CustomRules?
    private let codeInfo: @Sendable (URL) -> CodeInfo

    public init(
        policy: PathPolicy = PathPolicy(),
        codeInfo: @escaping @Sendable (URL) -> CodeInfo = { CodeInfo.read($0) },
        protectedItems: ProtectedItems = ProtectedItems(),
        customRules: CustomRules? = nil
    ) {
        self.policy = policy
        self.protectedItems = protectedItems
        self.customRules = customRules
        self.codeInfo = codeInfo
    }

    private struct Found {
        let url: URL
        let category: Category
        let match: Match
        let identity: FileIdentity
        let root: FileIdentity
    }

    public func scan(_ app: InstalledApp, inventory: [InstalledApp]) async throws -> ScanResult {
        guard !app.protected else {
            throw BanishError.unsafe("This application is protected.")
        }

        let appRoot = try policy.authorizedRoot(for: app.url, category: .application)

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id == app.bundleID else {
            throw BanishError.changed
        }

        let others = inventory.filter { $0.url.path != app.url.path }
        let duplicate = others.first { $0.bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame }
        let otherIDs = Set(others.flatMap { [$0.bundleID] + $0.helperIDs })
        let otherNames = Set(others.flatMap(\.names))
        let profile = AppCleanupProfiles.profile(for: app.bundleID, name: app.name)
        var warnings = Set<String>()

        var found = [Found(
            url: app.url,
            category: .application,
            match: Match(confidence: .high, eligibility: .standard, reason: "The app itself."),
            identity: app.identity,
            root: try FileSafety.identity(appRoot)
        )]

        // App groups come from the signature; only those no other app declares are offered.
        let signed = codeInfo(app.url)
        var sharedGroups: [String: String] = [:]
        if !signed.appGroups.isEmpty {
            for other in others {
                for group in codeInfo(other.url).appGroups where signed.appGroups.contains(group) {
                    sharedGroups[group] = other.name
                }
            }
        }

        for (category, root) in policy.roots {
            try Task.checkCancellation()

            do {
                try FileSafety.verifyAncestors(of: root)
                let rootInfo = try FileSafety.identity(root)
                guard rootInfo.directory else { continue }

                let entries = try FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
                )

                for url in entries {
                    let name = url.lastPathComponent
                    var match = Matcher.classify(
                        filename: name,
                        bundleID: app.bundleID,
                        appName: app.name,
                        category: category,
                        names: app.names,
                        helperIDs: app.helperIDs,
                        otherIDs: otherIDs,
                        otherNames: otherNames
                    )

                    if category == .groups, signed.appGroups.contains(name),
                       !PathPolicy.isProtectedName(name) {
                        if let other = sharedGroups[name] {
                            match = Match(
                                confidence: .high, eligibility: .blocked,
                                reason: "Shared with \(other), so it stays."
                            )
                        } else {
                            match = Match(
                                confidence: .high, eligibility: .manual,
                                reason: "A shared container declared in the app's signature. Other apps from the same developer may read it."
                            )
                        }
                    }

                    // A container's folder name is not proof of ownership: check its metadata.
                    if [.containers, .groups].contains(category), let current = match {
                        let stored = ContainerMetadata.identifier(of: url)
                        if stored?.caseInsensitiveCompare(name) != .orderedSame {
                            match = Match(
                                confidence: current.confidence,
                                eligibility: .blocked,
                                reason: stored.map {
                                    "The container metadata says it belongs to \($0), not \(name), so it stays."
                                } ?? "Banish could not verify who owns this container. Grant Full Disk Access in Settings to check it."
                            )
                        } else if category == .containers {
                            match = Match(
                                confidence: current.confidence,
                                eligibility: current.eligibility,
                                reason: "Container metadata names the app. May hold your settings or data."
                            )
                        }
                    }

                    if let other = duplicate, let current = match {
                        match = Match(
                            confidence: current.confidence, eligibility: .blocked,
                            reason: "Another copy of this app (\(other.url.path)) uses this data, so it stays."
                        )
                    }

                    // Source repos, env files, signing material and keys keep the folder.
                    if let current = match, current.eligibility != .blocked,
                       policy.containsProtectedContent(url) {
                        match = Match(
                            confidence: current.confidence, eligibility: .blocked,
                            reason: DataProtection.protectedDataReason
                        )
                    }

                    // A launch agent that runs a program inside this bundle is certainly its own.
                    if category == .launchAgents, name.hasSuffix(".plist"),
                       !PathPolicy.isProtectedName(name),
                       Self.launches(url, inside: app.url) {
                        match = Match(
                            confidence: .high, eligibility: .standard,
                            reason: "This background item starts a program inside the app."
                        )
                    }

                    // A known app family may hint at its data folders, unticked only.
                    // Never replaces an existing match, including a blocked one.
                    if match == nil, category == .support || category == .cache,
                       let profile, profile.dataNames.contains(name),
                       !PathPolicy.isProtectedName(name) {
                        match = Match(
                            confidence: .likely, eligibility: .manual,
                            reason: profile.reasonForData())
                    }

                    guard let match else { continue }

                    do {
                        let identity = try FileSafety.identity(url)
                        guard identity.device == rootInfo.device else {
                            warnings.insert("A mounted item in \(category.rawValue) was skipped.")
                            continue
                        }
                        found.append(Found(
                            url: url, category: category, match: match,
                            identity: identity, root: rootInfo
                        ))
                    } catch {
                        warnings.insert("A link or unreadable item in \(category.rawValue) was skipped.")
                    }
                }
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch {
                warnings.insert("\(category.rawValue) could not be read.")
            }
        }

        // Local custom rules only add unticked suggestions for this exact app.
        // A path that already has a candidate (especially a blocked one) keeps it.
        let activeRules = (customRules ?? CustomRules.load(policy: policy)).enabledRules(for: app.bundleID)
        if !activeRules.isEmpty {
            var seen = Set(found.map(\.url.path))
            for rule in activeRules {
                for relative in rule.paths {
                    guard let resolved = try? CustomRules.resolvePath(relative, policy: policy),
                          !seen.contains(resolved.url.path),
                          !PathPolicy.isProtectedName(resolved.url.lastPathComponent),
                          !claimedByAnotherApp(
                            resolved.url, category: resolved.category, app: app, others: others) else { continue }
                    do {
                        let rootInfo = try FileSafety.identity(resolved.root)
                        guard rootInfo.directory else { continue }
                        let identity = try FileSafety.identity(resolved.url)
                        guard identity.device == rootInfo.device else {
                            warnings.insert("A mounted item in \(resolved.category.rawValue) was skipped.")
                            continue
                        }
                        seen.insert(resolved.url.path)
                        found.append(Found(
                            url: resolved.url, category: resolved.category,
                            match: Match(
                                confidence: .likely, eligibility: .manual,
                                reason: "Your custom rule “\(rule.name)”."),
                            identity: identity, root: rootInfo))
                    } catch {
                        continue
                    }
                }
            }
        }

        let protected = ProtectedItems(paths: protectedItems.paths + policy.protectedPaths)

        // Blocked items are never moved, so don't spend time sizing them.
        let measured = found.filter { $0.match.eligibility != .blocked && !protected.covers($0.url) }
        let sizes = await SizeCalculator.measureAll(measured.map(\.url))
        var bytes: [String: Int64] = [:]
        for (item, size) in zip(measured, sizes) { bytes[item.url.path] = size }
        try Task.checkCancellation()

        let candidates = found.map { item -> Candidate in
            var match = item.match
            if protected.covers(item.url) {
                match = Match(
                    confidence: match.confidence, eligibility: .blocked,
                    reason: protected.isProtected(item.url)
                        ? "You protected this item."
                        : "It contains an item you protected.")
            } else if item.category != .application, match.eligibility != .blocked,
                      DataProtection.isProtectedPath(item.url, home: policy.home) ||
                      AppCleanupProfiles.containsProtectedContent(item.url) {
                match = Match(
                    confidence: match.confidence, eligibility: .blocked,
                    reason: DataProtection.protectedDataReason)
            }
            return Candidate(
                url: item.url,
                category: item.category,
                confidence: match.confidence,
                eligibility: match.eligibility,
                reason: match.reason,
                bytes: bytes[item.url.path],
                identity: item.identity,
                rootIdentity: item.root,
                bundleID: app.bundleID,
                appURL: app.url
            )
        }

        return ScanResult(
            candidates: candidates,
            warnings: warnings.sorted(),
            notes: notes(for: app)
        )
    }

    /// A folder named exactly for another installed app is that app's data, not
    /// something a custom rule for this app may claim.
    private func claimedByAnotherApp(
        _ url: URL, category: Category, app: InstalledApp, others: [InstalledApp]
    ) -> Bool {
        others.contains { other in
            let rest = [app] + others.filter { $0.url.path != other.url.path }
            return Matcher.classify(
                filename: url.lastPathComponent, bundleID: other.bundleID,
                appName: other.name, category: category, names: other.names,
                helperIDs: other.helperIDs,
                otherIDs: Set(rest.flatMap { [$0.bundleID] + $0.helperIDs }),
                otherNames: Set(rest.flatMap(\.names))
            ) != nil
        }
    }

    static func launches(_ plist: URL, inside app: URL) -> Bool {
        guard let data = try? Data(contentsOf: plist),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }

        let program = values["Program"] as? String ??
            (values["ProgramArguments"] as? [String])?.first

        guard let program, !program.contains("/../") else { return false }
        return program.hasPrefix(app.path + "/")
    }

    private func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    private func notes(for app: InstalledApp) -> [String] {
        var notes: [String] = []
        let id = app.bundleID

        if !names(in: app.url.appendingPathComponent("Contents/Library/SystemExtensions")).isEmpty {
            notes.append("This app installs a system extension. Turn it off in the app (or in System Settings › General › Login Items & Extensions) before removing it.")
        }

        let uninstallers = (names(in: app.url.deletingLastPathComponent()) +
            names(in: app.url.appendingPathComponent("Contents/Resources")))
            .filter { $0.hasSuffix(".app") && $0.lowercased().contains("uninstall") }
        let vendorFolder = !policy.applicationRoots.contains {
            $0.path == app.url.deletingLastPathComponent().path
        }
        let own = uninstallers.filter { name in
            vendorFolder || app.names.contains { name.localizedCaseInsensitiveContains($0) }
        }
        if let first = own.first {
            notes.append("This app ships its own uninstaller (\(first)). Run it first: it can remove system parts Banish cannot.")
        }

        var system: [String] = []
        for folder in ["LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools", "Application Support"] {
            let url = policy.systemLibrary.appendingPathComponent(folder)
            for name in names(in: url) {
                let stem = name.hasSuffix(".plist") ? String(name.dropLast(6)) : name
                if stem == id || stem.hasPrefix(id + ".") ||
                    (folder == "Application Support" && app.names.contains(name)) {
                    system.append(url.appendingPathComponent(name).path)
                }
            }
        }
        if !system.isEmpty {
            notes.append("Left in place because removing them needs an administrator password: " + system.joined(separator: ", "))
        }

        if names(in: policy.receipts).contains(where: { $0 == id + ".plist" || ($0.hasPrefix(id + ".") && $0.hasSuffix(".plist")) }) {
            notes.append("Installed with a package, which may have put files outside your Library.")
        }

        if let profile = AppCleanupProfiles.profile(for: app.bundleID, name: app.name) {
            for note in profile.notes {
                let ownUninstaller = "This app ships its own uninstaller"
                if notes.contains(note) { continue }
                if note.hasPrefix(ownUninstaller),
                   notes.contains(where: { $0.hasPrefix(ownUninstaller) }) { continue }
                notes.append(note)
            }
        }

        return notes
    }
}

public enum RemovalPlanner {
    /// Approved, never blocked, no nested duplicates, and the app first: if the
    /// app itself cannot be moved, its data is left alone.
    public static func make(candidates: [Candidate], selection: Set<String>) -> [Candidate] {
        let approved = candidates.filter {
            selection.contains($0.id) && $0.eligibility != .blocked
        }
        .sorted { $0.url.pathComponents.count < $1.url.pathComponents.count }

        var result: [Candidate] = []

        for candidate in approved {
            let overlaps = result.contains {
                candidate.url.pathComponents.starts(with: $0.url.pathComponents)
            }
            if !overlaps { result.append(candidate) }
        }

        return result.filter { $0.category == .application } +
            result.filter { $0.category != .application }
    }
}
