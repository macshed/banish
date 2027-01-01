import Foundation
import CoreFoundation

/// One Homebrew cask found in a Caskroom. Read-only metadata: Banish never runs `brew`.
public struct BrewCask: Sendable, Equatable, Identifiable {
    public let token: String
    public let version: String
    /// Paths where this cask's apps live or are linked (normally `/Applications/<App>.app`).
    public let appPaths: [String]
    public let receiptInfo: [String: String]
    /// The cask registers an app, but none of its apps is installed any more.
    public let stale: Bool
    /// App symlinks that point into the Caskroom but whose target is missing.
    public let brokenLinks: [String]

    public var id: String { token }

    public init(
        token: String,
        version: String,
        appPaths: [String] = [],
        receiptInfo: [String: String] = [:],
        stale: Bool = false,
        brokenLinks: [String] = []
    ) {
        self.token = token
        self.version = version
        self.appPaths = appPaths
        self.receiptInfo = receiptInfo
        self.stale = stale
        self.brokenLinks = brokenLinks
    }

    public var installedOnRequest: Bool {
        receiptInfo["installed_on_request"] == "true"
    }
}

/// Homebrew casks and the apps they manage, read from Caskroom folders only.
public struct BrewInventory: Sendable {
    public let roots: [URL]
    public let casks: [BrewCask]
    public let applicationRoots: [URL]

    public var staleCasks: [BrewCask] { casks.filter(\.stale) }
    public var brokenLinks: [String] { casks.flatMap(\.brokenLinks) }

    /// Roots from `HOMEBREW_PREFIX` when set, otherwise the two standard prefixes.
    public static func defaultRoots() -> [URL] {
        if let prefix = ProcessInfo.processInfo.environment["HOMEBREW_PREFIX"],
           !prefix.isEmpty, prefix.hasPrefix("/") {
            return [URL(fileURLWithPath: prefix)]
        }
        return [
            URL(fileURLWithPath: "/opt/homebrew"),
            URL(fileURLWithPath: "/usr/local")
        ]
    }

    /// Scans Caskroom metadata. `roots` is for tests or an unusual prefix.
    public static func scan(roots: [URL]? = nil, applicationRoots: [URL]? = nil) -> BrewInventory {
        BrewInventory(roots: roots, applicationRoots: applicationRoots)
    }

    public init(roots: [URL]? = nil, applicationRoots: [URL]? = nil) {
        let fm = FileManager.default
        let candidates = roots ?? Self.defaultRoots()
        let effective = candidates
            .map { URL(fileURLWithPath: Self.cleanPath($0.path)) }
            .filter { Self.isDirectory($0, fm) }
        let appRoots = (applicationRoots ?? [URL(fileURLWithPath: "/Applications")])
            .map { URL(fileURLWithPath: Self.cleanPath($0.path)) }
        self.roots = effective
        self.applicationRoots = appRoots
        self.casks = Self.readCasks(roots: effective, applicationRoots: appRoots)
    }

    /// The cask that manages this installed app, if any.
    public func cask(for app: InstalledApp) -> BrewCask? {
        cask(forPath: app.url.path, name: app.name, bundleID: app.bundleID)
    }

    public func cask(forPath path: String, name: String? = nil, bundleID: String? = nil) -> BrewCask? {
        let normalized = Self.cleanPath(path)
        if let direct = casks.first(where: { $0.appPaths.contains(normalized) }) {
            return direct
        }
        if let token = Self.caskToken(inPath: normalized, roots: roots),
           let match = casks.first(where: { $0.token == token }) {
            return match
        }

        var keys: [String] = []
        if let name { keys.append(Self.normalized(name)) }
        keys.append(Self.normalized(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent))
        if let bundleID, let tail = bundleID.split(separator: ".").last {
            keys.append(Self.normalized(String(tail)))
        }

        for key in keys where key.count >= 3 {
            if let hit = casks.first(where: { cask in
                Self.normalized(cask.token) == key ||
                cask.appPaths.contains {
                    Self.normalized(URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent) == key
                }
            }) {
                return hit
            }
        }
        return nil
    }

    /// Paths of installed apps that Homebrew manages, for discovery or filters.
    /// Includes Caskroom-installed app paths that exist and apps in the policy's
    /// application folders whose name matches a cask.
    public static func homebrewAppPaths(policy: PathPolicy = PathPolicy(), roots: [URL]? = nil) -> Set<String> {
        let fm = FileManager.default
        let inventory = scan(roots: roots, applicationRoots: policy.applicationRoots)
        var paths = Set<String>()
        for cask in inventory.casks {
            for path in cask.appPaths where fm.fileExists(atPath: path) {
                paths.insert(path)
            }
        }
        for root in policy.applicationRoots {
            let urls = appURLs(in: root, maxDepth: 1)
            for url in urls {
                let path = Self.cleanPath(url.path)
                if inventory.cask(forPath: path, name: url.deletingPathExtension().lastPathComponent) != nil {
                    paths.insert(path)
                }
            }
        }
        return paths
    }

    // MARK: - Reading

    private struct Draft {
        let token: String
        var version: String
        var appNames: Set<String> = []
        var appPaths: Set<String> = []
        var receiptInfo: [String: String] = [:]
        var brokenLinks: Set<String> = []
    }

    private static func readCasks(roots: [URL], applicationRoots: [URL]) -> [BrewCask] {
        let fm = FileManager.default
        var drafts: [String: Draft] = [:]
        var order: [String] = []

        for root in roots {
            let caskroom = root.appendingPathComponent("Caskroom")
            guard let tokens = try? fm.contentsOfDirectory(atPath: caskroom.path) else { continue }
            for token in tokens.sorted() where !token.hasPrefix(".") {
                if drafts[token] != nil { continue }
                let caskDir = caskroom.appendingPathComponent(token)
                guard isDirectory(caskDir, fm) else { continue }

                let entries = (try? fm.contentsOfDirectory(atPath: caskDir.path)) ?? []
                let versionDirs = entries.filter {
                    !$0.hasPrefix(".") && isDirectory(caskDir.appendingPathComponent($0), fm)
                }
                let metadataVersions = ((try? fm.contentsOfDirectory(
                    atPath: caskDir.appendingPathComponent(".metadata").path)) ?? [])
                    .filter { !$0.hasPrefix(".") }
                let sortedVersions = versionDirs.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                let sortedMetadata = metadataVersions.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                guard let version = sortedVersions.last ?? sortedMetadata.last else { continue }

                var draft = Draft(token: token, version: version)

                // Apps staged inside the version folder, e.g. Caskroom/<cask>/<version>/Foo.app.
                if versionDirs.contains(version) {
                    let versionDir = caskDir.appendingPathComponent(version)
                    let staged = (try? fm.contentsOfDirectory(atPath: versionDir.path)) ?? []
                    draft.appNames.formUnion(staged.filter { $0.hasSuffix(".app") })
                }

                let receipt = readReceipt(
                    caskDir: caskDir, version: version,
                    metadataVersions: sortedMetadata, fm: fm)
                draft.receiptInfo = flatten(receipt)
                draft.appNames.formUnion(artifactApps(in: receipt))

                for name in draft.appNames {
                    draft.appPaths.insert(URL(fileURLWithPath: "/Applications").appendingPathComponent(name).path)
                }

                drafts[token] = draft
                order.append(token)
            }
        }

        // Apps in the application folders: symlinks into a Caskroom, or copies named like a cask.
        let appEntries = applicationRoots.flatMap { root -> [(name: String, url: URL)] in
            ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).compactMap { name in
                guard name.hasSuffix(".app") else { return nil }
                return (name, root.appendingPathComponent(name))
            }
        }

        for entry in appEntries {
            let path = Self.cleanPath(entry.url.path)
            if let target = symlinkDestination(of: entry.url, fm: fm),
               let token = caskToken(inPath: target, roots: roots),
               drafts[token] != nil {
                drafts[token]?.appPaths.insert(path)
                if !fm.fileExists(atPath: path) {
                    drafts[token]?.brokenLinks.insert(path)
                }
                continue
            }

            let key = normalized(URL(fileURLWithPath: entry.name).deletingPathExtension().lastPathComponent)
            guard key.count >= 3 else { continue }
            for token in order where normalized(token) == key ||
                drafts[token]?.appNames.contains(where: {
                    normalized(URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent) == key
                }) == true {
                drafts[token]?.appPaths.insert(path)
            }
        }

        return order.compactMap { token in
            guard let draft = drafts[token] else { return nil }
            let paths = draft.appPaths.sorted()
            let broken = draft.brokenLinks.sorted()
            let installed = draft.appPaths.contains { fm.fileExists(atPath: $0) }
            let stale = !draft.appNames.isEmpty && !installed
            return BrewCask(
                token: draft.token,
                version: draft.version,
                appPaths: paths,
                receiptInfo: draft.receiptInfo,
                stale: stale,
                brokenLinks: broken)
        }
    }

    private static func readReceipt(
        caskDir: URL, version: String, metadataVersions: [String], fm: FileManager
    ) -> [String: Any] {
        var candidates: [URL] = []
        let versionDir = caskDir.appendingPathComponent(version)
        let nestedMetadata = versionDir.appendingPathComponent(".metadata")
        let nested = ((try? fm.contentsOfDirectory(atPath: nestedMetadata.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .reversed()
        for item in nested {
            candidates.append(nestedMetadata.appendingPathComponent(item).appendingPathComponent("INSTALL_RECEIPT.json"))
        }
        for item in metadataVersions.reversed() {
            candidates.append(caskDir.appendingPathComponent(".metadata")
                .appendingPathComponent(item).appendingPathComponent("INSTALL_RECEIPT.json"))
        }
        candidates.append(versionDir.appendingPathComponent("INSTALL_RECEIPT.json"))

        for url in candidates {
            guard let data = try? Data(contentsOf: url), data.count <= 4_000_000,
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let dictionary = object as? [String: Any] else { continue }
            return dictionary
        }
        return [:]
    }

    private static func flatten(_ receipt: [String: Any]) -> [String: String] {
        var info: [String: String] = [:]
        for (key, value) in receipt {
            switch value {
            case let string as String:
                info[key] = string
            case let number as NSNumber:
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    info[key] = number.boolValue ? "true" : "false"
                } else {
                    info[key] = number.stringValue
                }
            case let dictionary as [String: Any]:
                if let data = try? JSONSerialization.data(withJSONObject: dictionary, options: [.sortedKeys]),
                   let string = String(data: data, encoding: .utf8) {
                    info[key] = string.replacingOccurrences(of: "\\/", with: "/")
                }
            case let array as [Any]:
                if let data = try? JSONSerialization.data(withJSONObject: array, options: [.sortedKeys]),
                   let string = String(data: data, encoding: .utf8) {
                    info[key] = string.replacingOccurrences(of: "\\/", with: "/")
                }
            default:
                break
            }
        }
        return info
    }

    /// App bundles named by the receipt's `artifacts` entries, e.g. `{"app": ["Foo.app"]}`.
    private static func artifactApps(in receipt: [String: Any]) -> Set<String> {
        var names = Set<String>()
        if let artifacts = receipt["artifacts"] as? [Any] {
            for artifact in artifacts {
                if let dictionary = artifact as? [String: Any] {
                    if let apps = dictionary["app"] as? [String] {
                        names.formUnion(apps.filter { $0.hasSuffix(".app") })
                    } else if let app = dictionary["app"] as? String, app.hasSuffix(".app") {
                        names.insert(app)
                    }
                }
            }
        }
        if let apps = receipt["app"] as? [String] {
            names.formUnion(apps.filter { $0.hasSuffix(".app") })
        } else if let app = receipt["app"] as? String, app.hasSuffix(".app") {
            names.insert(app)
        }
        return names
    }

    private static func symlinkDestination(of url: URL, fm: FileManager) -> String? {
        guard let attributes = try? fm.attributesOfItem(atPath: url.path),
              (attributes[.type] as? FileAttributeType) == .typeSymbolicLink,
              let destination = try? fm.destinationOfSymbolicLink(atPath: url.path) else {
            return nil
        }
        let resolved: String
        if destination.hasPrefix("/") {
            resolved = destination
        } else {
            resolved = url.deletingLastPathComponent().appendingPathComponent(destination).path
        }
        return cleanPath(resolved)
    }

    private static func caskToken(inPath path: String, roots: [URL]) -> String? {
        let normalizedPath = cleanPath(path)
        for root in roots {
            let prefix = cleanPath(root.appendingPathComponent("Caskroom").path) + "/"
            guard normalizedPath.hasPrefix(prefix) else { continue }
            let remainder = normalizedPath.dropFirst(prefix.count)
            guard let token = remainder.split(separator: "/").first, !token.isEmpty else { continue }
            return String(token)
        }
        return nil
    }

    private static func appURLs(in root: URL, maxDepth: Int) -> [URL] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var result: [URL] = []
        for url in children {
            let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if values?.isSymbolicLink == true {
                if url.pathExtension.lowercased() == "app" { result.append(url) }
                continue
            }
            if url.pathExtension.lowercased() == "app" {
                result.append(url)
            } else if maxDepth > 0, values?.isDirectory == true {
                result += appURLs(in: url, maxDepth: maxDepth - 1)
            }
        }
        return result
    }

    static func normalized(_ name: String) -> String {
        var stem = name
        if stem.lowercased().hasSuffix(".app") { stem = String(stem.dropLast(4)) }
        let scalars = stem.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    static func cleanPath(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") { result.removeLast() }
        return result
    }

    private static func isDirectory(_ url: URL, _ fm: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
