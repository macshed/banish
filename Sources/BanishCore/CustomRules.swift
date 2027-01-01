import Foundation
import Darwin

/// One user-written cleanup rule. Plain data only: paths relative to the home
/// folder inside approved Library roots. Never absolute, never globs, never scripts.
public struct CustomRule: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var bundleID: String
    public var name: String
    public var paths: [String]
    public var enabled: Bool
    public var note: String

    public init(
        id: UUID = UUID(),
        bundleID: String,
        name: String,
        paths: [String],
        enabled: Bool = true,
        note: String = ""
    ) {
        self.id = id
        self.bundleID = bundleID
        self.name = name
        self.paths = paths
        self.enabled = enabled
        self.note = note
    }
}

/// Stored as a sorted-free JSON array in `~/Library/Application Support/Banish/rules.json`
/// (0600, atomic). A missing file is empty; a damaged one is empty with a warning.
public struct CustomRules: Sendable, Equatable {
    public private(set) var rules: [CustomRule]
    public let warning: String?

    public static let maxRules = 500
    public static let maxPaths = 100
    public static let maxNameLength = 80
    public static let maxFileBytes = 2_000_000

    public init(rules: [CustomRule] = [], warning: String? = nil) {
        self.rules = rules
        self.warning = warning
    }

    /// Approved Library roots and the category each one belongs to.
    public static let approvedFolders: [(folder: String, category: Category)] = [
        ("Library/Caches", .cache),
        ("Library/Logs", .logs),
        ("Library/Preferences", .preferences),
        ("Library/Application Support", .support),
        ("Library/Containers", .containers),
        ("Library/Saved Application State", .savedState),
        ("Library/HTTPStorages", .web),
        ("Library/WebKit", .web),
        ("Library/LaunchAgents", .launchAgents)
    ]

    public static func url(for policy: PathPolicy) -> URL {
        policy.library.appendingPathComponent("Application Support/Banish/rules.json")
    }

    // MARK: - Persistence

    public static func load(policy: PathPolicy) -> CustomRules {
        let file = Self.url(for: policy)
        guard FileManager.default.fileExists(atPath: file.path) else { return CustomRules() }
        do {
            try FileSafety.verifyAncestors(of: file)
            let data = try Data(contentsOf: file)
            guard data.count <= maxFileBytes else {
                return CustomRules(warning: "The custom rules file could not be read, so no custom rules are active.")
            }
            let decoded = try JSONDecoder().decode([CustomRule].self, from: data)
            return CustomRules(rules: try decoded.map { try validated($0, policy: policy) })
        } catch let error as POSIXError where error.code == .ENOENT {
            return CustomRules()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return CustomRules()
        } catch {
            return CustomRules(warning: "The custom rules file could not be read, so no custom rules are active.")
        }
    }

    public func save(policy: PathPolicy) throws {
        let fm = FileManager.default
        let file = Self.url(for: policy)
        let folder = file.deletingLastPathComponent()

        try FileSafety.verifyAncestors(of: folder)
        do {
            let info = try FileSafety.identity(folder)
            guard info.directory else {
                throw BanishError.unsafe("Custom rules storage is not a directory.")
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            try fm.createDirectory(
                at: folder, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
        }

        try FileSafety.verifyAncestors(of: file)
        do {
            let info = try FileSafety.identity(file)
            guard !info.directory else {
                throw BanishError.unsafe("Custom rules storage is not a regular file.")
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            // New file.
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(rules)
        try data.write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: - Validation

    /// Trims the name and checks the identifier, then validates every path.
    public static func validated(_ rule: CustomRule, policy: PathPolicy) throws -> CustomRule {
        var copy = rule
        copy.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !copy.name.isEmpty, copy.name.count <= maxNameLength else {
            throw BanishError.unsafe("Give the rule a name of 1 to \(maxNameLength) characters.")
        }
        guard PathPolicy.isIdentifierShaped(copy.bundleID),
              !PathPolicy.isProtectedName(copy.bundleID.lowercased()),
              copy.bundleID.lowercased() != "com.apple",
              !copy.bundleID.lowercased().hasPrefix("com.apple.") else {
            throw BanishError.unsafe("The rule’s bundle identifier is not valid.")
        }
        guard !copy.paths.isEmpty else {
            throw BanishError.unsafe("A rule needs at least one path.")
        }
        guard copy.paths.count <= maxPaths else {
            throw BanishError.unsafe("A rule can list at most \(maxPaths) paths.")
        }
        guard copy.note.count <= 500 else {
            throw BanishError.unsafe("A rule note can be at most 500 characters.")
        }
        copy.paths = try copy.paths.map { try normalizedPath($0, policy: policy).relative }
        return copy
    }

    /// Validates one relative path and returns its canonical form.
    public static func validatePath(_ relative: String, policy: PathPolicy) throws -> URL {
        try resolvePath(relative, policy: policy).url
    }

    /// Validates one relative path and returns the URL, category and root.
    public static func resolvePath(
        _ relative: String, policy: PathPolicy
    ) throws -> (url: URL, category: Category, root: URL, relative: String) {
        let trimmed = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~"),
              !trimmed.contains("\\"), !trimmed.contains("\0"),
              !trimmed.contains("*"), !trimmed.contains("?"),
              !trimmed.contains("["), !trimmed.contains("]"),
              !trimmed.contains("{"), !trimmed.contains("}") else {
            throw BanishError.unsafe("A rule path must be a plain path relative to your home folder, inside an approved Library folder.")
        }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty, !trimmed.contains("//"), !trimmed.hasPrefix("//") else {
            throw BanishError.unsafe("A rule path must be a plain path relative to your home folder, inside an approved Library folder.")
        }
        guard !parts.contains("."), !parts.contains("..") else {
            throw BanishError.unsafe("A rule path cannot contain “.” or “..”.")
        }

        let normalized = parts.joined(separator: "/")
        guard let approved = approvedFolders
            .filter({ normalized.hasPrefix($0.folder + "/") })
            .max(by: { $0.folder.count < $1.folder.count }) else {
            throw BanishError.unsafe("A rule path must be inside an approved Library folder: Caches, Logs, Preferences, Application Support, Containers, Saved Application State, HTTPStorages, WebKit or LaunchAgents.")
        }

        let url = policy.home.appendingPathComponent(normalized)
        guard FileSafety.isCanonicalPath(url),
              url.path.hasPrefix(policy.home.appendingPathComponent(approved.folder).path + "/") else {
            throw BanishError.unsafe("A rule path must be inside an approved Library folder and below it.")
        }
        let root = try policy.authorizedRoot(for: url, category: approved.category)
        try rejectSymlinks(from: policy.home, to: url)
        return (url, approved.category, root, normalized)
    }

    /// Rejects a symlink anywhere from home down to the rule path, even before
    /// the path exists, so a rule can never be redirected outside the root.
    static func rejectSymlinks(from home: URL, to url: URL) throws {
        let homeParts = home.pathComponents
        let parts = url.pathComponents
        guard parts.count >= homeParts.count, Array(parts.prefix(homeParts.count)) == homeParts else {
            throw BanishError.unsafe("A rule path must be inside your home folder.")
        }
        var current = home
        let remaining = Array(parts.dropFirst(homeParts.count))
        for (index, component) in remaining.enumerated() {
            current.appendPathComponent(component)
            var info = stat()
            let result = current.withUnsafeFileSystemRepresentation { path -> Int32 in
                guard let path else { return -1 }
                return Darwin.lstat(path, &info)
            }
            if result == 0 {
                let type = info.st_mode & mode_t(S_IFMT)
                let isLast = index == remaining.count - 1
                let allowed = isLast ? (type == mode_t(S_IFDIR) || type == mode_t(S_IFREG)) : type == mode_t(S_IFDIR)
                guard allowed else {
                    throw BanishError.unsafe("A rule path cannot go through a symbolic link or a special file.")
                }
            } else if errno != ENOENT {
                throw BanishError.unsafe("A rule path could not be checked.")
            }
        }
    }

    static func normalizedPath(_ relative: String, policy: PathPolicy) throws -> (relative: String, url: URL, category: Category, root: URL) {
        let resolved = try resolvePath(relative, policy: policy)
        return (resolved.relative, resolved.url, resolved.category, resolved.root)
    }

    // MARK: - Editing

    public mutating func add(_ rule: CustomRule, policy: PathPolicy) throws {
        let validated = try Self.validated(rule, policy: policy)
        if let index = rules.firstIndex(where: { $0.id == validated.id }) {
            rules[index] = validated
        } else {
            guard rules.count < Self.maxRules else {
                throw BanishError.unsafe("Banish can keep at most \(Self.maxRules) custom rules.")
            }
            rules.append(validated)
        }
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return false }
        rules.remove(at: index)
        return true
    }

    @discardableResult
    public mutating func setEnabled(_ enabled: Bool, id: UUID) -> Bool {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return false }
        rules[index].enabled = enabled
        return true
    }

    public func enabledRules(for bundleID: String) -> [CustomRule] {
        let wanted = bundleID.lowercased()
        return rules.filter { $0.enabled && $0.bundleID.lowercased() == wanted }
    }

    // MARK: - Export / import

    public func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(rules)
    }

    /// Decodes and validates an imported array of rules without changing any store.
    public static func decodeImport(_ data: Data, policy: PathPolicy) throws -> [CustomRule] {
        guard data.count <= maxFileBytes else {
            throw BanishError.unsafe("That rules file is too large.")
        }
        let decoded: [CustomRule]
        do {
            decoded = try JSONDecoder().decode([CustomRule].self, from: data)
        } catch {
            throw BanishError.unsafe("That file is not a Banish rules export.")
        }
        guard decoded.count <= maxRules else {
            throw BanishError.unsafe("Banish can keep at most \(maxRules) custom rules.")
        }
        return try decoded.map { try validated($0, policy: policy) }
    }

    /// Merges imported rules by id (imported versions replace the same id).
    public mutating func merge(_ imported: [CustomRule], policy: PathPolicy) throws {
        var merged = rules
        for raw in imported {
            let rule = try Self.validated(raw, policy: policy)
            if let index = merged.firstIndex(where: { $0.id == rule.id }) {
                merged[index] = rule
            } else {
                guard merged.count < Self.maxRules else {
                    throw BanishError.unsafe("Banish can keep at most \(Self.maxRules) custom rules.")
                }
                merged.append(rule)
            }
        }
        rules = merged
    }
}
