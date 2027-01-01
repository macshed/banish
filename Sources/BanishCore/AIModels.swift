import Foundation
import Darwin

public enum AIModelKind: String, CaseIterable, Codable, Sendable {
    case ollama, lmStudio, jan, gpt4all, huggingFace, mlx, gguf, other

    public var title: String {
        switch self {
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .jan: return "Jan"
        case .gpt4all: return "GPT4All"
        case .huggingFace: return "Hugging Face"
        case .mlx: return "MLX"
        case .gguf: return "GGUF"
        case .other: return "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .ollama: return "brain"
        case .lmStudio: return "cube"
        case .jan: return "sparkles"
        case .gpt4all: return "bubble.left.and.bubble.right"
        case .huggingFace: return "shippingbox"
        case .mlx: return "cpu"
        case .gguf: return "doc"
        case .other: return "folder"
        }
    }
}

/// One model or model folder found in a known AI data location. Read-only
/// information: Banish never removes model weights.
public struct AIModelGroup: Identifiable, Hashable, Sendable {
    public let name: String
    public let path: URL
    public let kind: AIModelKind
    public let bytes: Int64
    public let fileCount: Int
    /// Files that look like an interrupted download (`.part`, `.download`, `.tmp`,
    /// `.incomplete`, `-partial` or a name containing "incomplete").
    public let incompleteCount: Int
    public let isShared: Bool
    /// Installed apps (or the generic shared label for Hugging Face / MLX) that use it.
    public let usedBy: [String]
    public let appBundleID: String?
    public let containsGGUF: Bool

    public var id: String { path.path }
    public var incomplete: Bool { incompleteCount > 0 }
    public var shared: Bool { isShared }

    public init(
        name: String,
        path: URL,
        kind: AIModelKind,
        bytes: Int64,
        fileCount: Int,
        incompleteCount: Int,
        isShared: Bool,
        usedBy: [String],
        appBundleID: String?,
        containsGGUF: Bool
    ) {
        self.name = name
        self.path = path
        self.kind = kind
        self.bytes = bytes
        self.fileCount = fileCount
        self.incompleteCount = incompleteCount
        self.isShared = isShared
        self.usedBy = usedBy
        self.appBundleID = appBundleID
        self.containsGGUF = containsGGUF
    }
}

/// The same file name and size appears in more than one model group.
public struct AIModelDuplicate: Identifiable, Hashable, Sendable {
    public let name: String
    public let bytes: Int64
    public let groupPaths: [URL]

    public var id: String { "\(name)|\(bytes)" }

    public init(name: String, bytes: Int64, groupPaths: [URL]) {
        self.name = name
        self.bytes = bytes
        self.groupPaths = groupPaths
    }
}

public struct AIModelScan: Sendable {
    public let groups: [AIModelGroup]
    public let duplicates: [AIModelDuplicate]

    public init(groups: [AIModelGroup], duplicates: [AIModelDuplicate]) {
        self.groups = groups
        self.duplicates = duplicates
    }

    public var totalBytes: Int64 { groups.reduce(0) { $0 + $1.bytes } }
    public var incompleteGroups: [AIModelGroup] { groups.filter(\.incomplete) }
}

/// Read-only detection of AI application data and model storage. Never writes,
/// moves, deletes or follows symlinks.
public enum AIModels {
    public static let sharedUseLabel = "Shared by Hugging Face tools / MLX apps"
    public static let defaultsKey = "banish.modelDirectories"

    private struct Location: Sendable {
        let url: URL
        let kind: AIModelKind
        let title: String?
        let expand: Bool
        let skip: Set<String>
        let appBundleID: String?
    }

    private struct Descriptor {
        let url: URL
        let baseKind: AIModelKind
        let name: String
        let appBundleID: String?
    }

    private struct FileKey: Hashable {
        let name: String
        let size: Int64
    }

    private struct Stats {
        var fileCount = 0
        var incompleteCount = 0
        var containsGGUF = false
        var files: [(name: String, size: Int64)] = []
    }

    private struct InstalledAIApp {
        let name: String
        let family: AIModelKind
    }

    /// Known model locations under `home`, read-only.
    public static func knownLocations(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL: AIModelKind] {
        var result: [URL: AIModelKind] = [:]
        for location in known(home: home) { result[location.url] = location.kind }
        return result
    }

    private static func known(home: URL) -> [Location] {
        [
            Location(url: home.appendingPathComponent(".ollama/models"), kind: .ollama,
                     title: "Ollama models", expand: false, skip: [], appBundleID: "com.electron.ollama"),
            Location(url: home.appendingPathComponent(".lmstudio/models"), kind: .lmStudio,
                     title: nil, expand: true, skip: [], appBundleID: "ai.elementlabs.lmstudio"),
            Location(url: home.appendingPathComponent(".cache/lm-studio/models"), kind: .lmStudio,
                     title: nil, expand: true, skip: [], appBundleID: "ai.elementlabs.lmstudio"),
            Location(url: home.appendingPathComponent(".lmstudio"), kind: .other,
                     title: nil, expand: true, skip: ["models"], appBundleID: "ai.elementlabs.lmstudio"),
            Location(url: home.appendingPathComponent("jan"), kind: .jan,
                     title: nil, expand: true, skip: [], appBundleID: "app.jan.Jan"),
            Location(url: home.appendingPathComponent("Library/Application Support/Jan/data/models"), kind: .jan,
                     title: nil, expand: true, skip: [], appBundleID: "app.jan.Jan"),
            Location(url: home.appendingPathComponent("Library/Application Support/nomic.ai/GPT4All"), kind: .gpt4all,
                     title: "GPT4All models", expand: false, skip: [], appBundleID: "com.nomic.gpt4all"),
            Location(url: home.appendingPathComponent(".cache/huggingface/hub"), kind: .huggingFace,
                     title: nil, expand: true, skip: [], appBundleID: nil),
            Location(url: home.appendingPathComponent(".cache/huggingface"), kind: .huggingFace,
                     title: nil, expand: true, skip: ["hub"], appBundleID: nil),
            Location(url: home.appendingPathComponent("Library/Caches/mlx"), kind: .mlx,
                     title: nil, expand: true, skip: [], appBundleID: nil),
        ]
    }

    /// User-added model folders from `banish.modelDirectories` (absolute paths).
    public static func configuredLocations(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        defaults: UserDefaults = .standard
    ) -> [URL] {
        (defaults.stringArray(forKey: defaultsKey) ?? [])
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0) }
            .filter { $0.path != "/" && $0.path != home.path }
    }

    private static func kind(forPath path: String) -> AIModelKind {
        let lower = path.lowercased()
        if lower.contains("/.ollama") || lower.contains("/ollama") { return .ollama }
        if lower.contains("lmstudio") || lower.contains("lm-studio") || lower.contains("lm studio") { return .lmStudio }
        if lower.contains("gpt4all") { return .gpt4all }
        if lower.contains("/jan") { return .jan }
        if lower.contains("huggingface") || lower.contains("hugging face") { return .huggingFace }
        if lower.contains("mlx") { return .mlx }
        return .other
    }

    /// Scans known model locations (or exactly `modelDirectories` when given) and
    /// returns read-only groups with allocated sizes. Nothing here is removable.
    public static func scan(
        modelDirectories: [URL]? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationRoots: [URL]? = nil
    ) async throws -> AIModelScan {
        try Task.checkCancellation()

        let apps = installedAIApps(in: applicationRoots ?? [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications"),
        ])

        let locations: [Location]
        if let modelDirectories {
            locations = modelDirectories.compactMap { url in
                guard FileSafety.isCanonicalPath(url), url.path != "/", url.path != home.path else { return nil }
                return Location(url: url, kind: kind(forPath: url.path), title: nil,
                                expand: true, skip: [], appBundleID: nil)
            }
        } else {
            let custom = configuredLocations(home: home).map { url in
                Location(url: url, kind: kind(forPath: url.path), title: nil,
                         expand: true, skip: [], appBundleID: nil)
            }
            locations = known(home: home) + custom
        }

        var descriptors: [Descriptor] = []
        var seen = Set<String>()
        for location in locations {
            try Task.checkCancellation()
            for descriptor in expand(location) where seen.insert(descriptor.url.path).inserted {
                descriptors.append(descriptor)
            }
        }

        var measured: [(Descriptor, Stats, AIModelKind)] = []
        for descriptor in descriptors {
            try Task.checkCancellation()
            guard let stats = stats(of: descriptor.url) else { continue }
            var kind = descriptor.baseKind
            if kind == .other, stats.containsGGUF { kind = .gguf }
            measured.append((descriptor, stats, kind))
        }

        try Task.checkCancellation()
        let sizes = await SizeCalculator.measureAll(measured.map { $0.0.url })
        try Task.checkCancellation()

        var groups: [AIModelGroup] = []
        for ((descriptor, stats, kind), size) in zip(measured, sizes) {
            guard let size else { continue }
            let usedBy = usedBy(kind, apps: apps)
            groups.append(AIModelGroup(
                name: descriptor.name,
                path: descriptor.url,
                kind: kind,
                bytes: size,
                fileCount: stats.fileCount,
                incompleteCount: stats.incompleteCount,
                isShared: usedBy.count > 1 || kind == .huggingFace || kind == .mlx,
                usedBy: usedBy,
                appBundleID: descriptor.appBundleID,
                containsGGUF: stats.containsGGUF
            ))
        }

        groups.sort { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            let byName = left.name.localizedCaseInsensitiveCompare(right.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return left.path.path < right.path.path
        }

        return AIModelScan(groups: groups, duplicates: duplicates(in: measured))
    }

    // MARK: - Locations

    private static func expand(_ location: Location) -> [Descriptor] {
        guard FileSafety.isCanonicalPath(location.url),
              let identity = try? FileSafety.identity(location.url) else { return [] }

        if !identity.directory {
            guard location.url.pathExtension.lowercased() == "gguf" else { return [] }
            return [Descriptor(url: location.url, baseKind: .gguf, name: location.url.lastPathComponent,
                               appBundleID: location.appBundleID)]
        }

        guard location.expand else {
            return [Descriptor(url: location.url, baseKind: location.kind,
                               name: location.title ?? location.url.lastPathComponent,
                               appBundleID: location.appBundleID)]
        }

        let names = (try? FileManager.default.contentsOfDirectory(atPath: location.url.path))?
            .sorted() ?? []
        var result: [Descriptor] = []
        for name in names where !name.hasPrefix(".") && !location.skip.contains(name) {
            let url = location.url.appendingPathComponent(name)
            guard FileSafety.isCanonicalPath(url), let info = lstatInfo(url.path) else { continue }
            if info.isDirectory {
                var kind = location.kind
                let lower = name.lowercased()
                if kind == .huggingFace, lower.contains("mlx") { kind = .mlx }
                result.append(Descriptor(url: url, baseKind: kind, name: name,
                                         appBundleID: location.appBundleID))
            } else if info.isRegular, name.lowercased().hasSuffix(".gguf") {
                result.append(Descriptor(url: url, baseKind: .gguf, name: name,
                                         appBundleID: location.appBundleID))
            }
        }
        return result
    }

    private static func lstatInfo(_ path: String) -> (isDirectory: Bool, isRegular: Bool, size: Int64)? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        let type = info.st_mode & mode_t(S_IFMT)
        return (type == mode_t(S_IFDIR), type == mode_t(S_IFREG), Int64(info.st_size))
    }

    // MARK: - File stats

    static func isIncompleteName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.contains("incomplete") { return true }
        return [".part", ".download", ".tmp", "-partial"].contains { lower.hasSuffix($0) }
    }

    /// Read-only walk without following symlinks. Unreadable folders are skipped.
    private static func stats(of url: URL) -> Stats? {
        var stats = Stats()
        guard let root = lstatInfo(url.path) else { return nil }

        if root.isRegular {
            stats.fileCount = 1
            if isIncompleteName(url.lastPathComponent) { stats.incompleteCount = 1 }
            if url.pathExtension.lowercased() == "gguf" { stats.containsGGUF = true }
            stats.files.append((url.lastPathComponent, root.size))
            return stats
        }
        guard root.isDirectory else { return nil }

        var pending = [url.path]
        var visited = 0
        while let directory = pending.popLast() {
            if Task.isCancelled { return nil }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { continue }
            for name in names {
                visited += 1
                // shortcut: stop listing files for duplicate checks past 200k entries; sizes still count.
                if visited > 200_000 { return stats }
                let path = directory + "/" + name
                guard let info = lstatInfo(path) else { continue }
                if info.isDirectory {
                    pending.append(path)
                } else if info.isRegular {
                    stats.fileCount += 1
                    if isIncompleteName(name) { stats.incompleteCount += 1 }
                    if name.lowercased().hasSuffix(".gguf") { stats.containsGGUF = true }
                    if stats.files.count < 50_000 { stats.files.append((name, info.size)) }
                } else if name.lowercased().hasSuffix(".gguf") {
                    // Hugging Face snapshots link to blobs; the name still tells us it is a GGUF weight.
                    stats.containsGGUF = true
                }
            }
        }
        return stats
    }

    private static func duplicates(in measured: [(Descriptor, Stats, AIModelKind)]) -> [AIModelDuplicate] {
        var owners: [FileKey: [URL]] = [:]
        for (descriptor, stats, _) in measured {
            for file in stats.files where file.size > 0 {
                owners[FileKey(name: file.name, size: file.size), default: []].append(descriptor.url)
            }
        }
        return owners.compactMap { key, urls -> AIModelDuplicate? in
            guard urls.count > 1 else { return nil }
            return AIModelDuplicate(name: key.name, bytes: key.size, groupPaths: urls)
        }
        .sorted { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            return left.name < right.name
        }
    }

    // MARK: - Installed apps

    private static func installedAIApps(in roots: [URL]) -> [InstalledAIApp] {
        struct Family {
            let kind: AIModelKind
            let bundleIDs: Set<String>
            let names: Set<String>
        }
        let families = [
            Family(kind: .ollama, bundleIDs: ["com.electron.ollama"], names: ["ollama"]),
            Family(kind: .lmStudio, bundleIDs: ["ai.elementlabs.lmstudio"], names: ["lm studio"]),
            Family(kind: .jan, bundleIDs: ["app.jan.jan", "ai.jan.jan"], names: ["jan"]),
            Family(kind: .gpt4all, bundleIDs: ["com.nomic.gpt4all"], names: ["gpt4all"]),
        ]

        var found: [InstalledAIApp] = []
        var seen = Set<String>()

        func visit(_ folder: URL, depth: Int) {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
            for name in names.sorted() where !name.hasPrefix(".") {
                let url = folder.appendingPathComponent(name)
                guard let info = lstatInfo(url.path) else { continue }
                if name.lowercased().hasSuffix(".app") {
                    guard info.isDirectory, let meta = try? AppDiscovery.metadata(at: url) else { continue }
                    let id = meta.id.lowercased()
                    let appNames = Set([meta.name.lowercased(), url.deletingPathExtension().lastPathComponent.lowercased()])
                    guard let family = families.first(where: { $0.bundleIDs.contains(id) || !$0.names.isDisjoint(with: appNames) }),
                          seen.insert(id).inserted else { continue }
                    found.append(InstalledAIApp(name: meta.name, family: family.kind))
                } else if depth == 0, info.isDirectory {
                    visit(url, depth: 1)
                }
            }
        }

        for root in roots {
            guard FileSafety.isCanonicalPath(root), let identity = try? FileSafety.identity(root),
                  identity.directory else { continue }
            visit(root, depth: 0)
        }
        return found
    }

    private static func usedBy(_ kind: AIModelKind, apps: [InstalledAIApp]) -> [String] {
        switch kind {
        case .ollama, .lmStudio, .jan, .gpt4all:
            return apps.filter { $0.family == kind }.map(\.name).sorted()
        case .huggingFace, .mlx:
            return [sharedUseLabel] + apps.filter { $0.family == .huggingFace || $0.family == .mlx }.map(\.name)
        case .gguf, .other:
            return apps.map(\.name).sorted()
        }
    }
}
