import Foundation

public enum DeveloperDataKind: String, CaseIterable, Codable, Sendable {
    case derivedData, simulators, archives, extensions, packageCache, container, model, vm, logs, appData, other

    public var title: String {
        switch self {
        case .derivedData: return "Derived data"
        case .simulators: return "Simulators"
        case .archives: return "Archives"
        case .extensions: return "Extensions"
        case .packageCache: return "Package cache"
        case .container: return "Container"
        case .model: return "Model data"
        case .vm: return "Virtual machines"
        case .logs: return "Logs"
        case .appData: return "App data"
        case .other: return "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .derivedData: return "hammer"
        case .simulators: return "iphone"
        case .archives: return "archivebox"
        case .extensions: return "puzzlepiece.extension"
        case .packageCache: return "shippingbox"
        case .container: return "cube.box"
        case .model: return "cube"
        case .vm: return "desktopcomputer"
        case .logs: return "doc.text"
        case .appData: return "folder"
        case .other: return "questionmark.folder"
        }
    }
}

/// One read-only developer data location. `removable` is always false: Banish
/// reports sizes and reveals the folder, it never ticks, moves or trashes these.
public struct DetectedDataGroup: Identifiable, Hashable, Sendable {
    public let title: String
    public let ownerAppName: String
    public let ownerBundleID: String
    public let kind: DeveloperDataKind
    public let path: URL
    public let bytes: Int64
    public let removable: Bool
    public let note: String

    public var id: String { "\(kind.rawValue)|\(path.path)" }

    public init(
        title: String,
        ownerAppName: String,
        ownerBundleID: String,
        kind: DeveloperDataKind,
        path: URL,
        bytes: Int64,
        note: String
    ) {
        self.title = title
        self.ownerAppName = ownerAppName
        self.ownerBundleID = ownerBundleID
        self.kind = kind
        self.path = path
        self.bytes = bytes
        self.removable = false
        self.note = note
    }
}

/// One extra data location a known app owns, relative to home. Paths are
/// never under Documents, Desktop, Downloads, iCloud Drive or CloudStorage.
public struct ProfileLocation: Sendable {
    public let path: String
    public let kind: DeveloperDataKind
    public let note: String
    public let title: String?
    /// When set, only direct children starting with this prefix are listed.
    public let childPrefix: String?
    /// When true, each direct child is listed as its own group.
    public let expandChildren: Bool
    /// For expanded children, the note shown instead of the parent's note.
    public let childNote: String?

    public init(
        path: String,
        kind: DeveloperDataKind,
        note: String,
        title: String? = nil,
        childPrefix: String? = nil,
        expandChildren: Bool = false,
        childNote: String? = nil
    ) {
        self.path = path
        self.kind = kind
        self.note = note
        self.title = title
        self.childPrefix = childPrefix
        self.expandChildren = expandChildren
        self.childNote = childNote
    }
}

public struct AppProfile: Sendable {
    public let name: String
    public let bundleIDs: [String]
    /// Additional bundle ID prefixes (JetBrains IDEs change IDs per product).
    public let bundleIDPrefixes: [String]
    public let names: [String]
    public let locations: [ProfileLocation]

    public init(
        name: String,
        bundleIDs: [String],
        bundleIDPrefixes: [String] = [],
        names: [String] = [],
        locations: [ProfileLocation]
    ) {
        self.name = name
        self.bundleIDs = bundleIDs
        self.bundleIDPrefixes = bundleIDPrefixes
        self.names = names
        self.locations = locations
    }
}

/// Known application-specific data locations, matched by bundle ID or app name.
/// Everything here is read-only information for the Storage tab.
public enum AppProfiles {
    private static let jetBrains = AppProfile(
        name: "JetBrains IDE",
        bundleIDs: [],
        bundleIDPrefixes: ["com.jetbrains."],
        names: ["IntelliJ IDEA", "PyCharm", "WebStorm", "GoLand", "CLion", "Rider", "DataGrip",
                 "PhpStorm", "RubyMine", "AppCode", "Fleet", "RustRover", "Aqua", "DataSpell"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/JetBrains", kind: .appData,
                note: "IDE settings, indexes and plugins. Read-only here; remove old versions in the app or in Finder.",
                expandChildren: true),
            ProfileLocation(
                path: "Library/Caches/JetBrains", kind: .packageCache,
                note: "IDE caches and indexes. Read-only here; remove them in Finder.",
                expandChildren: true),
            ProfileLocation(
                path: "Library/Logs/JetBrains", kind: .logs,
                note: "IDE logs. Read-only here; remove them in Finder.",
                title: "JetBrains logs"),
        ])

    private static let androidStudio = AppProfile(
        name: "Android Studio",
        bundleIDs: ["com.google.android.studio"],
        names: ["Android Studio"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Google", kind: .appData,
                note: "Android Studio settings, SDKs and caches. Read-only here; remove old versions in the app or in Finder.",
                childPrefix: "AndroidStudio"),
            ProfileLocation(
                path: "Library/Caches/Google", kind: .packageCache,
                note: "Android Studio caches. Read-only here; remove them in Finder.",
                childPrefix: "AndroidStudio"),
        ])

    private static let vscode = AppProfile(
        name: "Visual Studio Code",
        bundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"],
        names: ["Visual Studio Code", "Code", "Code - Insiders"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Code", kind: .appData,
                note: "Settings, workspace storage and installed extensions. Read-only here."),
            ProfileLocation(
                path: "Library/Application Support/Code - Insiders", kind: .appData,
                note: "Settings, workspace storage and installed extensions. Read-only here.",
                title: "Code - Insiders"),
            ProfileLocation(
                path: ".vscode/extensions", kind: .extensions,
                note: "Installed extensions outside Library. Read-only information; remove them in the app or in Finder."),
        ])

    private static let cursor = AppProfile(
        name: "Cursor",
        bundleIDs: ["com.todesktop.230313mzl4w4u92"],
        names: ["Cursor"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Cursor", kind: .appData,
                note: "Settings, workspace storage and installed extensions. Read-only here."),
            ProfileLocation(
                path: ".cursor/extensions", kind: .extensions,
                note: "Installed extensions outside Library. Read-only information; remove them in the app or in Finder."),
        ])

    private static let windsurf = AppProfile(
        name: "Windsurf",
        bundleIDs: ["com.exafunction.windsurf"],
        names: ["Windsurf"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Windsurf", kind: .appData,
                note: "Settings, workspace storage and installed extensions. Read-only here."),
            ProfileLocation(
                path: ".windsurf/extensions", kind: .extensions,
                note: "Installed extensions outside Library. Read-only information; remove them in the app or in Finder."),
        ])

    private static let xcode = AppProfile(
        name: "Xcode",
        bundleIDs: ["com.apple.dt.Xcode"],
        names: ["Xcode"],
        locations: [
            ProfileLocation(
                path: "Library/Developer/Xcode/DerivedData", kind: .derivedData,
                note: "Build intermediates Xcode can rebuild. Read-only here; clear it in Xcode › Settings › Locations."),
            ProfileLocation(
                path: "Library/Developer/Xcode/Archives", kind: .archives,
                note: "Archived builds you may still need for distribution or symbolication. Never removed by Banish."),
            ProfileLocation(
                path: "Library/Developer/CoreSimulator/Devices", kind: .simulators,
                note: "Simulator devices and their data. Read-only here; manage them in Xcode or Finder."),
        ])

    private static let docker = AppProfile(
        name: "Docker",
        bundleIDs: ["com.docker.docker"],
        names: ["Docker", "Docker Desktop"],
        locations: [
            ProfileLocation(
                path: "Library/Containers/com.docker.docker/Data", kind: .container,
                note: "Docker's sandboxed container. Read-only; manage images and volumes in Docker › Settings › Resources."),
        ])

    private static let orbstack = AppProfile(
        name: "OrbStack",
        bundleIDs: ["dev.orbstack.OrbStack"],
        names: ["OrbStack"],
        locations: [
            ProfileLocation(
                path: ".orbstack", kind: .vm,
                note: "OrbStack machines, containers and images outside Library. Read-only information; manage them in OrbStack."),
        ])

    private static let vmware = AppProfile(
        name: "VMware Fusion",
        bundleIDs: ["com.vmware.fusion"],
        names: ["VMware Fusion", "VMware Fusion Pro"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/VMware Fusion", kind: .vm,
                note: "VMware Fusion application data. Virtual machines stay wherever you saved them; Banish never scans Documents."),
        ])

    private static let unity = AppProfile(
        name: "Unity",
        bundleIDs: ["com.unity3d.UnityEditor5.x", "com.unity3d.unityhub"],
        names: ["Unity", "Unity Editor", "Unity Hub"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Unity", kind: .appData,
                note: "Unity settings and package data. Read-only here."),
            ProfileLocation(
                path: "Library/Unity", kind: .packageCache,
                note: "Downloaded Unity packages and caches. Read-only here; manage them in Unity Hub."),
        ])

    private static let epic = AppProfile(
        name: "Epic Games",
        bundleIDs: ["com.epicgames.EpicGamesLauncher", "com.epicgames.UnrealEngine"],
        names: ["Epic Games Launcher", "Unreal Engine", "Epic Games"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Epic", kind: .appData,
                note: "Epic Games Launcher and Unreal Engine data. Read-only here."),
        ])

    private static let steam = AppProfile(
        name: "Steam",
        bundleIDs: ["com.valvesoftware.steam"],
        names: ["Steam"],
        locations: [
            ProfileLocation(
                path: "Library/Application Support/Steam", kind: .appData,
                note: "Steam and steamapps. Read-only here and never removed by Banish; manage games in Steam."),
        ])

    private static let chatAndSync: [AppProfile] = [
        AppProfile(name: "Discord", bundleIDs: ["com.hnc.Discord", "com.discordapp.Discord"], names: ["Discord"], locations: [
            ProfileLocation(path: "Library/Application Support/discord", kind: .appData,
                            note: "Discord cache and data. Read-only here; Banish can offer it when uninstalling Discord."),
        ]),
        AppProfile(name: "Slack", bundleIDs: ["com.tinyspeck.slackmacgap"], names: ["Slack"], locations: [
            ProfileLocation(path: "Library/Application Support/Slack", kind: .appData,
                            note: "Slack cache and data. Read-only here; Banish can offer it when uninstalling Slack."),
        ]),
        AppProfile(name: "Microsoft Teams", bundleIDs: ["com.microsoft.teams2", "com.microsoft.teams"], names: ["Microsoft Teams", "Microsoft Teams (work or school)"], locations: [
            ProfileLocation(path: "Library/Application Support/Microsoft/Teams", kind: .appData,
                            note: "Microsoft Teams cache and data. Read-only here."),
            ProfileLocation(path: "Library/Containers/com.microsoft.teams2", kind: .container,
                            note: "Microsoft Teams sandboxed container. Read-only here."),
        ]),
        AppProfile(name: "Zoom", bundleIDs: ["us.zoom.xos"], names: ["zoom.us", "Zoom"], locations: [
            ProfileLocation(path: "Library/Application Support/zoom.us", kind: .appData,
                            note: "Zoom data. Read-only here; Banish can offer it when uninstalling Zoom."),
        ]),
        AppProfile(name: "Spotify", bundleIDs: ["com.spotify.client"], names: ["Spotify"], locations: [
            ProfileLocation(path: "Library/Application Support/Spotify", kind: .appData,
                            note: "Spotify data. Read-only here; Banish can offer it when uninstalling Spotify."),
            ProfileLocation(path: "Library/Caches/com.spotify.client", kind: .packageCache,
                            note: "Spotify cache. Read-only here."),
        ]),
        AppProfile(name: "Dropbox", bundleIDs: ["com.getdropbox.dropbox"], names: ["Dropbox"], locations: [
            ProfileLocation(path: ".dropbox", kind: .appData,
                            note: "Dropbox metadata. Your synced files in ~/Dropbox are never touched."),
        ]),
        AppProfile(name: "OneDrive", bundleIDs: ["com.microsoft.OneDrive"], names: ["OneDrive"], locations: [
            ProfileLocation(path: "Library/Application Support/OneDrive", kind: .appData,
                            note: "OneDrive app data. Synced files, including anything in CloudStorage, are never touched."),
        ]),
        AppProfile(name: "Google Drive", bundleIDs: ["com.google.drivefs"], names: ["Google Drive", "Google Drive for desktop"], locations: [
            ProfileLocation(path: "Library/Application Support/Google/DriveFS", kind: .appData,
                            note: "DriveFS cache and metadata. Synced Google Drive files are never touched."),
        ]),
        AppProfile(name: "Notion", bundleIDs: ["notion.id"], names: ["Notion"], locations: [
            ProfileLocation(path: "Library/Application Support/Notion", kind: .appData,
                            note: "Notion cache and data. Read-only here."),
        ]),
        AppProfile(name: "Figma", bundleIDs: ["com.figma.Desktop"], names: ["Figma"], locations: [
            ProfileLocation(path: "Library/Application Support/Figma", kind: .appData,
                            note: "Figma cache and data. Read-only here."),
        ]),
        AppProfile(name: "Obsidian", bundleIDs: ["md.obsidian"], names: ["Obsidian"], locations: [
            ProfileLocation(path: "Library/Application Support/obsidian", kind: .appData,
                            note: "Obsidian settings and cache. Vaults stay where you keep them; Banish never scans Documents."),
        ]),
    ]

    /// Parallels is intentionally absent: its virtual machines live in
    /// ~/Documents/Parallels, which Banish never reads or lists.

    public static let all: [AppProfile] = [
        jetBrains, androidStudio, vscode, cursor, windsurf, xcode, docker, orbstack,
        vmware, unity, epic, steam,
    ] + chatAndSync

    public static func profile(for app: InstalledApp) -> AppProfile? {
        let id = app.bundleID.lowercased()
        let names = Set(([app.name] + app.names.map { $0 }).map { $0.lowercased() })
        return all.first { profile in
            profile.bundleIDs.contains { $0.lowercased() == id } ||
            profile.bundleIDPrefixes.contains { id.hasPrefix($0.lowercased()) } ||
            profile.names.contains { names.contains($0.lowercased()) }
        }
    }
}

/// Read-only developer data detection. Never returns anything under Documents,
/// Desktop, Downloads, iCloud Drive or CloudStorage, and never offers removal.
public enum DeveloperData {
    private struct Descriptor {
        let url: URL
        let title: String
        let kind: DeveloperDataKind
        let note: String
        let owner: InstalledApp
    }

    private static let forbidden = [
        "Documents", "Desktop", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
    ]

    public static func scan(
        policy: PathPolicy = PathPolicy(),
        installedApps: [InstalledApp]
    ) async -> [DetectedDataGroup] {
        let home = policy.home
        var descriptors: [Descriptor] = []
        var seen = Set<String>()

        func allowed(_ url: URL) -> Bool {
            guard FileSafety.isCanonicalPath(url),
                  url.path.hasPrefix(home.path + "/") else { return false }
            let relative = String(url.path.dropFirst(home.path.count + 1))
            return !forbidden.contains { relative == $0 || relative.hasPrefix($0 + "/") }
        }

        func add(_ url: URL, title: String, kind: DeveloperDataKind, note: String, app: InstalledApp) {
            guard allowed(url), seen.insert(url.path).inserted else { return }
            // Only real directories and regular files: symlinks are not followed.
            guard (try? FileSafety.identity(url)) != nil else { return }
            descriptors.append(Descriptor(url: url, title: title, kind: kind, note: note, owner: app))
        }

        for app in installedApps {
            if Task.isCancelled { return [] }
            guard let profile = AppProfiles.profile(for: app) else { continue }
            for location in profile.locations {
                let base = home.appendingPathComponent(location.path)
                if let prefix = location.childPrefix {
                    let names = (try? FileManager.default.contentsOfDirectory(atPath: base.path))?.sorted() ?? []
                    for name in names where name.hasPrefix(prefix) {
                        add(base.appendingPathComponent(name), title: name, kind: location.kind,
                            note: location.note, app: app)
                    }
                } else if location.expandChildren {
                    let names = (try? FileManager.default.contentsOfDirectory(atPath: base.path))?.sorted() ?? []
                    for name in names where !name.hasPrefix(".") {
                        add(base.appendingPathComponent(name), title: name, kind: location.kind,
                            note: location.childNote ?? location.note, app: app)
                    }
                } else {
                    add(base, title: location.title ?? base.lastPathComponent, kind: location.kind,
                        note: location.note, app: app)
                }
            }
        }

        let sizes = await SizeCalculator.measureAll(descriptors.map(\.url))
        guard !Task.isCancelled else { return [] }

        var groups: [DetectedDataGroup] = []
        for (descriptor, size) in zip(descriptors, sizes) {
            guard let size else { continue }
            groups.append(DetectedDataGroup(
                title: descriptor.title,
                ownerAppName: descriptor.owner.name,
                ownerBundleID: descriptor.owner.bundleID,
                kind: descriptor.kind,
                path: descriptor.url,
                bytes: size,
                note: descriptor.note
            ))
        }

        return groups.sorted { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            let byTitle = left.title.localizedCaseInsensitiveCompare(right.title)
            if byTitle != .orderedSame { return byTitle == .orderedAscending }
            return left.path.path < right.path.path
        }
    }
}
