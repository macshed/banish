import Foundation

/// Plain-English knowledge about well-known app families. Data only: nothing
/// is downloaded or executed. Notes explain what Banish leaves alone, and
/// `dataNames` are optional hints for folders inside the approved Library
/// roots (always offered unticked, behind the same safety checks as any scan).
public struct CleanupProfile: Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let family: String
    /// Segment-boundary prefixes: `com.google.Chrome` matches the id itself and
    /// `com.google.Chrome.helper`, never `com.google.ChromeApp`.
    public let bundlePrefixes: [String]
    /// Exact application names (case-insensitive) as a fallback for ids that differ.
    public let displayNames: [String]
    public let notes: [String]
    /// Exact top-level folder names inside Application Support / Caches roots.
    public let dataNames: [String]
    public let dataReason: String?

    public init(
        id: String,
        displayName: String,
        family: String,
        bundlePrefixes: [String] = [],
        displayNames: [String] = [],
        notes: [String] = [],
        dataNames: [String] = [],
        dataReason: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.family = family
        self.bundlePrefixes = bundlePrefixes
        self.displayNames = displayNames
        self.notes = notes
        self.dataNames = dataNames
        self.dataReason = dataReason
    }

    /// Why an unticked data folder was listed.
    public func reasonForData() -> String {
        dataReason ?? "Data folder for \(displayName). May hold your settings, profiles or saved work — kept unticked."
    }
}

public enum AppCleanupProfiles {
    static let ownUninstaller =
        "This app ships its own uninstaller. Run it first: it can remove system components Banish cannot."
    static let extensionNote =
        "This app installs system extensions or network components that Banish cannot remove; use its own uninstaller."
    static let vmNote =
        "Virtual machines and Docker volumes are never removed — only the app itself and its caches are listed."

    private static func electron(_ appSupportName: String) -> String {
        "This is an Electron app. Its data is usually in Application Support/\(appSupportName), listed for you to review."
    }

    private static let office = CleanupProfile(
        id: "microsoft-office", displayName: "Microsoft Office", family: "Microsoft Office",
        bundlePrefixes: [
            "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.PowerPoint",
            "com.microsoft.OneNote", "com.microsoft.Outlook",
            "com.microsoft.teams", "com.microsoft.teams2"
        ],
        displayNames: [
            "Microsoft Word", "Microsoft Excel", "Microsoft PowerPoint",
            "Microsoft OneNote", "Microsoft Outlook", "Microsoft Teams"
        ],
        notes: ["Microsoft Office keeps shared licensing and fonts in /Library and Group Containers; those stay."])

    private static let adobe = CleanupProfile(
        id: "adobe-creative-cloud", displayName: "Adobe Creative Cloud", family: "Adobe",
        bundlePrefixes: ["com.adobe"],
        notes: [
            "Creative Cloud apps share a common folder and helper services; remove other Adobe apps first or use Adobe's uninstaller.",
            ownUninstaller
        ],
        dataNames: ["Adobe"],
        dataReason: "Adobe's shared application data and caches. May hold presets and sign-in details — kept unticked.")

    private static let chrome = CleanupProfile(
        id: "google-chrome", displayName: "Google Chrome", family: "Chromium browsers",
        bundlePrefixes: ["com.google.Chrome"], displayNames: ["Google Chrome"],
        notes: ["Profiles and bookmarks live in Application Support/Google/Chrome; Banish never selects that folder. Close Chrome before removing."],
        dataNames: ["Google"],
        dataReason: "Profile data for Chrome. May hold bookmarks, passwords and history — kept unticked.")

    private static let chromium = CleanupProfile(
        id: "chromium", displayName: "Chromium", family: "Chromium browsers",
        bundlePrefixes: ["org.chromium.Chromium"], displayNames: ["Chromium"],
        notes: ["Profiles and bookmarks live in Application Support/Chromium; Banish never selects that folder. Close Chromium before removing."],
        dataNames: ["Chromium"],
        dataReason: "Profile data for Chromium. May hold bookmarks, passwords and history — kept unticked.")

    private static let arc = CleanupProfile(
        id: "arc", displayName: "Arc", family: "Chromium browsers",
        bundlePrefixes: ["company.thebrowser.Browser"], displayNames: ["Arc"],
        notes: ["Spaces, tabs and profiles live in Application Support/Arc; Banish never selects that folder. Close Arc before removing."],
        dataNames: ["Arc"],
        dataReason: "Profile data for Arc. May hold spaces, history and passwords — kept unticked.")

    private static let brave = CleanupProfile(
        id: "brave", displayName: "Brave", family: "Chromium browsers",
        bundlePrefixes: ["com.brave.Browser"], displayNames: ["Brave Browser", "Brave"],
        notes: ["Profiles and bookmarks live in Application Support/BraveSoftware; Banish never selects that folder. Close Brave before removing."],
        dataNames: ["BraveSoftware"],
        dataReason: "Profile data for Brave. May hold bookmarks, passwords and history — kept unticked.")

    private static let firefox = CleanupProfile(
        id: "firefox", displayName: "Firefox", family: "Firefox",
        bundlePrefixes: ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"],
        displayNames: ["Firefox", "Firefox Developer Edition", "Firefox Nightly"],
        notes: ["Profiles and bookmarks live in Application Support/Firefox; Banish never selects that folder. Close Firefox before removing."],
        dataNames: ["Firefox"],
        dataReason: "Profile data for Firefox. May hold bookmarks, passwords and history — kept unticked.")

    private static let slack = CleanupProfile(
        id: "slack", displayName: "Slack", family: "Collaboration",
        bundlePrefixes: ["com.tinyspeck.slackmacgap"], displayNames: ["Slack"],
        notes: [electron("Slack")], dataNames: ["Slack"])

    private static let discord = CleanupProfile(
        id: "discord", displayName: "Discord", family: "Chat",
        bundlePrefixes: ["com.hnc.Discord"], displayNames: ["Discord"],
        notes: [electron("discord")], dataNames: ["discord"])

    private static let spotify = CleanupProfile(
        id: "spotify", displayName: "Spotify", family: "Music",
        bundlePrefixes: ["com.spotify.client"], displayNames: ["Spotify"],
        notes: ["Spotify keeps downloaded music and sign-in details in its application data; removing the app signs you out. Close Spotify before removing."],
        dataNames: ["Spotify"],
        dataReason: "Spotify's data. May hold downloaded music, sign-in details and cache — kept unticked.")

    private static let dropbox = CleanupProfile(
        id: "dropbox", displayName: "Dropbox", family: "Cloud storage",
        bundlePrefixes: ["com.dropbox.Dropbox"], displayNames: ["Dropbox"],
        notes: ["Dropbox keeps your synced files in its own folder in your home folder; Banish never touches synced files. Close Dropbox before removing."],
        dataNames: ["Dropbox"],
        dataReason: "Dropbox's local index and settings. Your synced files stay where they are — kept unticked.")

    private static let oneDrive = CleanupProfile(
        id: "onedrive", displayName: "OneDrive", family: "Cloud storage",
        bundlePrefixes: ["com.microsoft.OneDrive"], displayNames: ["Microsoft OneDrive", "OneDrive"],
        notes: ["OneDrive keeps your synced files in your home folder; Banish never touches synced files. Close OneDrive before removing."],
        dataNames: ["OneDrive"],
        dataReason: "OneDrive's local settings and cache. Your synced files stay where they are — kept unticked.")

    private static let googleDrive = CleanupProfile(
        id: "google-drive", displayName: "Google Drive", family: "Cloud storage",
        bundlePrefixes: ["com.google.drivefs"], displayNames: ["Google Drive"],
        notes: ["Google Drive's local mirror lives in your home folder; Banish never touches synced files. Quit Google Drive before removing."],
        dataNames: ["Google"],
        dataReason: "DriveFS cache and sign-in data for Google Drive. Your synced files stay where they are — kept unticked.")

    private static let notion = CleanupProfile(
        id: "notion", displayName: "Notion", family: "Collaboration",
        bundlePrefixes: ["notion.id"], displayNames: ["Notion"],
        notes: [electron("Notion")], dataNames: ["Notion"])

    private static let figma = CleanupProfile(
        id: "figma", displayName: "Figma", family: "Design",
        bundlePrefixes: ["com.figma.Desktop"], displayNames: ["Figma"],
        notes: [electron("Figma")], dataNames: ["Figma"])

    private static let obsidian = CleanupProfile(
        id: "obsidian", displayName: "Obsidian", family: "Notes",
        bundlePrefixes: ["md.obsidian"], displayNames: ["Obsidian"],
        notes: ["Your notes are Markdown files in vault folders you chose (often in Documents); Banish never touches vaults."],
        dataNames: ["obsidian"],
        dataReason: "Obsidian's settings and plugin data. Your vaults stay where they are — kept unticked.")

    private static let unity = CleanupProfile(
        id: "unity", displayName: "Unity", family: "Game development",
        bundlePrefixes: ["com.unity3d.UnityEditor5.x"], displayNames: ["Unity"],
        notes: ["Unity projects and their Library folders in your home folder are never touched. Unity's shared caches and license data are protected and stay."],
        dataNames: ["Unity"],
        dataReason: "Unity's shared data. Licenses, projects and game saves stay — kept unticked.")

    private static let epic = CleanupProfile(
        id: "epic-games", displayName: "Epic Games Launcher", family: "Game launchers",
        bundlePrefixes: ["com.epicgames"], displayNames: ["Epic Games Launcher", "Epic Games"],
        notes: [
            "This app ships its own uninstaller. Run it first: it can remove game services Banish cannot.",
            "Downloaded games and their saves live outside your Library; they are never removed."
        ],
        dataNames: ["Epic Games"],
        dataReason: "Epic Games Launcher's data. Installed games and saves stay — kept unticked.")

    private static let steam = CleanupProfile(
        id: "steam", displayName: "Steam", family: "Game launchers",
        bundlePrefixes: ["com.valvesoftware.steam"], displayNames: ["Steam"],
        notes: [
            "This app ships its own uninstaller. Run it first if you also want Steam's installed games removed.",
            "Games and saves in Application Support/Steam/steamapps are protected and stay."
        ],
        dataNames: ["Steam"],
        dataReason: "Steam's data. Games and saves stay — kept unticked.")

    private static let zoom = CleanupProfile(
        id: "zoom", displayName: "Zoom", family: "Meetings",
        bundlePrefixes: ["us.zoom.xos"], displayNames: ["zoom.us", "Zoom"],
        notes: [extensionNote, ownUninstaller],
        dataNames: ["zoom.us"])

    private static let jetbrains = CleanupProfile(
        id: "jetbrains", displayName: "JetBrains IDE", family: "Developer tools",
        bundlePrefixes: ["com.jetbrains"],
        notes: ["IDE caches and plugins may be re-downloaded; project folders in your home folder are never touched."],
        dataNames: ["JetBrains"],
        dataReason: "JetBrains caches and settings for installed IDEs. Project folders stay where they are — kept unticked.")

    private static let vscode = CleanupProfile(
        id: "vscode", displayName: "Visual Studio Code", family: "Developer tools",
        bundlePrefixes: ["com.microsoft.VSCode"], displayNames: ["Visual Studio Code", "Code"],
        notes: ["This is an Electron app. Its data is usually in Application Support/Code, listed for you to review. Extensions can be re-downloaded; project folders are never touched."],
        dataNames: ["Code"])

    private static let cursor = CleanupProfile(
        id: "cursor", displayName: "Cursor", family: "Developer tools",
        bundlePrefixes: ["com.todesktop"], displayNames: ["Cursor"],
        notes: [electron("Cursor")], dataNames: ["Cursor"])

    private static let windsurf = CleanupProfile(
        id: "windsurf", displayName: "Windsurf", family: "Developer tools",
        bundlePrefixes: ["com.exafunction.windsurf"], displayNames: ["Windsurf"],
        notes: [electron("Windsurf")], dataNames: ["Windsurf"])

    private static let xcode = CleanupProfile(
        id: "xcode", displayName: "Xcode", family: "Developer tools",
        bundlePrefixes: ["com.apple.dt.Xcode"], displayNames: ["Xcode"],
        notes: ["Xcode's DerivedData and simulators are developer data; see the Storage tab."])

    private static let androidStudio = CleanupProfile(
        id: "android-studio", displayName: "Android Studio", family: "Developer tools",
        bundlePrefixes: ["com.google.android.studio"], displayNames: ["Android Studio"],
        notes: ["Android Studio's SDKs, emulators and Gradle caches are developer data; project folders in your home folder are never touched."],
        dataNames: ["Google"],
        dataReason: "Android Studio's settings and caches inside Google's application data. Projects and emulators stay — kept unticked.")

    private static let docker = CleanupProfile(
        id: "docker", displayName: "Docker Desktop", family: "Virtual machines and containers",
        bundlePrefixes: ["com.docker.docker"], displayNames: ["Docker Desktop", "Docker"],
        notes: [vmNote],
        dataNames: ["Docker Desktop"],
        dataReason: "Docker Desktop's settings and caches. Docker volumes stay — kept unticked.")

    private static let orbstack = CleanupProfile(
        id: "orbstack", displayName: "OrbStack", family: "Virtual machines and containers",
        bundlePrefixes: ["dev.orbstack"], displayNames: ["OrbStack"],
        notes: ["Virtual machines and containers are never removed — only the app itself and its caches are listed."],
        dataNames: ["OrbStack"],
        dataReason: "OrbStack's settings and caches. Virtual machines and containers stay — kept unticked.")

    private static let parallels = CleanupProfile(
        id: "parallels", displayName: "Parallels Desktop", family: "Virtual machines and containers",
        bundlePrefixes: ["com.parallels.desktop"], displayNames: ["Parallels Desktop"],
        notes: [vmNote, ownUninstaller],
        dataNames: ["Parallels"],
        dataReason: "Parallels Desktop's settings and caches. Virtual machines stay — kept unticked.")

    private static let vmware = CleanupProfile(
        id: "vmware-fusion", displayName: "VMware Fusion", family: "Virtual machines and containers",
        bundlePrefixes: ["com.vmware.fusion"], displayNames: ["VMware Fusion"],
        notes: ["Virtual machines are never removed — only the app itself and its caches are listed.", ownUninstaller],
        dataNames: ["VMware Fusion"],
        dataReason: "VMware Fusion's settings and caches. Virtual machines stay — kept unticked.")

    private static let logitech = CleanupProfile(
        id: "logitech", displayName: "Logitech", family: "Hardware drivers",
        bundlePrefixes: ["com.logitech"], displayNames: ["Logi Options+", "Logitech Options", "Logi Bolt"],
        notes: [extensionNote])

    private static let genericVPN = CleanupProfile(
        id: "generic-vpn", displayName: "VPN", family: "VPN", notes: [extensionNote])
    private static let genericAntivirus = CleanupProfile(
        id: "generic-antivirus", displayName: "Security software", family: "Antivirus", notes: [extensionNote])
    private static let genericAudio = CleanupProfile(
        id: "generic-audio", displayName: "Audio software", family: "Audio", notes: [extensionNote])
    private static let genericDriver = CleanupProfile(
        id: "generic-driver", displayName: "Hardware driver", family: "Hardware drivers", notes: [extensionNote])

    /// Explicit table first, then Firefox-by-id, then the generic families.
    public static let all: [CleanupProfile] = [
        office, adobe, chrome, chromium, arc, brave, firefox,
        slack, discord, spotify, dropbox, oneDrive, googleDrive,
        notion, figma, obsidian, unity, epic, steam, zoom,
        jetbrains, vscode, cursor, windsurf, xcode, androidStudio,
        docker, orbstack, parallels, vmware, logitech
    ]

    /// Exact prefix (segment boundary) or exact display-name matching only.
    public static func profile(for bundleID: String, name: String = "") -> CleanupProfile? {
        let id = bundleID.lowercased()

        for profile in all where profile.bundlePrefixes.contains(where: { prefixMatches(id, $0) }) {
            return profile
        }

        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !wanted.isEmpty {
            for profile in all where profile.displayNames.contains(where: { $0.lowercased() == wanted }) {
                return profile
            }
        }

        let components = id.split(separator: ".").map(String.init)
        if components.contains(where: { $0.contains("firefox") }) { return firefox }
        if components.contains(where: { $0 == "vpn" || $0.hasSuffix("vpn") }) { return genericVPN }
        if components.contains(where: { $0 == "antivirus" || $0.hasSuffix("antivirus") }) { return genericAntivirus }
        if components.contains(where: { $0 == "audio" || $0.hasSuffix("audio") }) { return genericAudio }
        if components.contains(where: { $0 == "driver" || $0.hasSuffix("driver") }) { return genericDriver }
        return nil
    }

    static func prefixMatches(_ lowerID: String, _ prefix: String) -> Bool {
        let p = prefix.lowercased()
        return lowerID == p || lowerID.hasPrefix(p + ".")
    }

    /// Protected-content markers (keys, signing material, `.git`, `.env`).
    public static func containsProtectedContent(_ url: URL) -> Bool {
        DataProtection.containsProtectedContent(url)
    }
}
