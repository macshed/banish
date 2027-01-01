import Testing
import Foundation
@testable import BanishCore

private struct ProfileFixture {
    let home: URL
    let policy: PathPolicy

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-profiles-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/Logs", "Library/Containers",
                       "Library/Group Containers", "Library/Saved Application State",
                       "Library/HTTPStorages", "Library/WebKit", "Library/LaunchAgents", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
    }

    func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    @discardableResult
    func write(_ path: String, _ text: String = "data") throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }

    func folder(_ path: String) throws {
        try FileManager.default.createDirectory(at: url(path), withIntermediateDirectories: true)
    }

    func app(_ path: String, id: String, name: String) throws {
        try write(path + "/Contents/Info.plist")
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name], format: .xml, options: 0
        ).write(to: url(path + "/Contents/Info.plist"))
    }

    func inventory() throws -> [InstalledApp] { try AppDiscovery(policy: policy).load().apps }

    func scan(
        _ id: String, protected: ProtectedItems = ProtectedItems(), rules: CustomRules? = nil
    ) async throws -> (InstalledApp, ScanResult) {
        let all = try inventory()
        let app = try #require(all.first { $0.bundleID == id })
        let result = try await FootprintScanner(policy: policy, protectedItems: protected, customRules: rules)
            .scan(app, inventory: all)
        return (app, result)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

@Suite("App profile knowledge base")
struct AppProfileTableTests {
    @Test("Known families match by segment-boundary prefix or exact name only")
    func matching() {
        func family(_ id: String, _ name: String = "") -> String? {
            AppCleanupProfiles.profile(for: id, name: name)?.family
        }
        #expect(family("com.microsoft.Word") == "Microsoft Office")
        #expect(family("com.microsoft.Excel") == "Microsoft Office")
        #expect(family("com.microsoft.PowerPoint") == "Microsoft Office")
        #expect(family("com.microsoft.OneNote") == "Microsoft Office")
        #expect(family("com.microsoft.Outlook") == "Microsoft Office")
        #expect(family("com.microsoft.teams2") == "Microsoft Office")
        #expect(family("com.microsoft.OneDrive") == "Cloud storage")
        #expect(family("com.microsoft.VSCode") == "Developer tools")
        #expect(AppCleanupProfiles.profile(for: "com.microsoft.VSCode")?.displayName == "Visual Studio Code")
        #expect(family("com.adobe.Photoshop") == "Adobe")
        #expect(family("com.adobe") == "Adobe")
        #expect(family("com.google.Chrome") == "Chromium browsers")
        #expect(family("org.chromium.Chromium") == "Chromium browsers")
        #expect(family("company.thebrowser.Browser") == "Chromium browsers")
        #expect(family("com.brave.Browser") == "Chromium browsers")
        #expect(family("org.mozilla.firefox") == "Firefox")
        #expect(family("org.mozilla.firefoxdeveloperedition") == "Firefox")
        #expect(family("org.mozilla.nightly") == "Firefox")
        #expect(family("com.example.myfirefoxbuild") == "Firefox")
        #expect(family("com.tinyspeck.slackmacgap") == "Collaboration")
        #expect(family("com.hnc.Discord") == "Chat")
        #expect(family("com.spotify.client") == "Music")
        #expect(family("com.dropbox.Dropbox") == "Cloud storage")
        #expect(family("com.google.drivefs") == "Cloud storage")
        #expect(family("notion.id") == "Collaboration")
        #expect(family("com.figma.Desktop") == "Design")
        #expect(family("md.obsidian") == "Notes")
        #expect(family("com.unity3d.UnityEditor5.x") == "Game development")
        #expect(family("com.epicgames.EpicGamesLauncher") == "Game launchers")
        #expect(family("com.valvesoftware.steam") == "Game launchers")
        #expect(family("us.zoom.xos") == "Meetings")
        #expect(family("com.jetbrains.intellij") == "Developer tools")
        #expect(family("com.todesktop.230313mzl4w4u92") == "Developer tools")
        #expect(AppCleanupProfiles.profile(for: "com.todesktop.230313mzl4w4u92")?.displayName == "Cursor")
        #expect(family("com.exafunction.windsurf") == "Developer tools")
        #expect(family("com.apple.dt.Xcode") == "Developer tools")
        #expect(family("com.google.android.studio") == "Developer tools")
        #expect(family("com.docker.docker") == "Virtual machines and containers")
        #expect(family("dev.orbstack") == "Virtual machines and containers")
        #expect(family("com.parallels.desktop.console") == "Virtual machines and containers")
        #expect(family("com.vmware.fusion") == "Virtual machines and containers")
        #expect(family("com.logitech.manager") == "Hardware drivers")

        // Generic families from bundle-ID components.
        #expect(family("com.acme.vpn") == "VPN")
        #expect(family("com.expressvpn.app") == "VPN")
        #expect(family("com.acme.antivirus") == "Antivirus")
        #expect(family("com.acme.audio") == "Audio")
        #expect(family("com.acme.driver") == "Hardware drivers")

        // Segment boundary: a longer segment is not a prefix match.
        #expect(family("com.google.ChromeApp") == nil)
        #expect(family("com.adobeReader.app") == nil)
        #expect(family("org.example.sketchpad") == nil)
        #expect(family("com.docker.vpnkit") == nil)

        // Exact application-name fallback.
        #expect(family("org.example.word", "Microsoft Word") == "Microsoft Office")
        #expect(family("org.example.browser", "Google Chrome") == "Chromium browsers")
        #expect(family("org.example.x", "Sketchpad") == nil)
        #expect(family("org.example.x", "Google") == nil)
    }

    @Test("Every profile carries notes; dedicated uninstallers say so; data hints are unticked-only")
    func notesAndHints() {
        for profile in AppCleanupProfiles.all {
            #expect(!profile.notes.isEmpty, "\(profile.id)")
            #expect(!profile.displayName.isEmpty)
            #expect(!profile.family.isEmpty)
        }
        for id in ["adobe-creative-cloud", "epic-games", "steam", "zoom", "parallels", "vmware-fusion"] {
            let profile = AppCleanupProfiles.all.first { $0.id == id }
            #expect(profile?.notes.contains { $0.hasPrefix("This app ships its own uninstaller") } == true, "\(id)")
        }
        #expect(AppCleanupProfiles.profile(for: "com.google.Chrome")?.dataNames == ["Google"])
        #expect(AppCleanupProfiles.profile(for: "org.mozilla.firefox")?.dataNames == ["Firefox"])
        #expect(AppCleanupProfiles.profile(for: "com.google.Chrome")?.reasonForData()
            == "Profile data for Chrome. May hold bookmarks, passwords and history — kept unticked.")
        #expect(AppCleanupProfiles.profile(for: "com.microsoft.Word")?.notes.first?.contains("Group Containers") == true)
        #expect(AppCleanupProfiles.profile(for: "com.jetbrains.intellij")?.notes.first?.contains("project folders in your home folder are never touched") == true)
        #expect(AppCleanupProfiles.profile(for: "com.apple.dt.Xcode")?.notes.first?.contains("DerivedData") == true)
        #expect(AppCleanupProfiles.profile(for: "com.docker.docker")?.notes.first?.contains("Volumes") == true
            || AppCleanupProfiles.profile(for: "com.docker.docker")?.notes.first?.contains("volumes") == true)
        #expect(AppCleanupProfiles.profile(for: "com.tinyspeck.slackmacgap")?.notes.first?.contains("Electron") == true)
        #expect(AppCleanupProfiles.profile(for: "com.acme.vpn")?.notes.first?.contains("system extensions") == true)
    }
}

@Suite("Protected data classes")
struct DataProtectionTests {
    @Test("Never-removable prefixes and path matching use / boundaries")
    func protectedPaths() {
        let home = URL(fileURLWithPath: "/Users/example")
        let prefixes = DataProtection.neverRemovable(relativeToHome: home)
        for relative in ["Documents", "Desktop", "Downloads", "Pictures", "Music", "Movies",
                         "Library/Mobile Documents", "Library/Developer", ".ollama", ".lmstudio",
                         "jan", ".cache", ".orbstack", "Library/CloudStorage",
                         "Library/Application Support/Steam/steamapps",
                         "Library/Application Support/Unity", "Library/Application Support/Parallels",
                         "Library/Group Containers", "Library/Containers/com.docker.docker"] {
            #expect(prefixes.contains("/Users/example/" + relative), "\(relative)")
        }

        func protected(_ path: String) -> Bool {
            DataProtection.isProtectedPath(home.appendingPathComponent(path), home: home)
        }
        for path in ["Documents/a", "Documents", "Desktop/b", "Downloads/c", "Pictures/d", "Music/e", "Movies/f",
                     "Library/Mobile Documents/com~apple~CloudDocs/x", "Library/Developer/Xcode/DerivedData",
                     ".ollama/models/x", ".lmstudio/models", "jan/model", ".cache/pip", ".orbstack/vm",
                     "Library/CloudStorage/Dropbox/x", "Library/Application Support/Steam/steamapps/common/game",
                     "Library/Application Support/Steam", "Library/Application Support/Unity/cache",
                     "Library/Application Support/Parallels/vm.pvm", "Library/Group Containers/group.foo/bar",
                     "Library/Containers/com.docker.docker/Data/vms"] {
            #expect(protected(path), "\(path)")
        }
        for path in ["Library/Caches/org.acme.a", "Library/Application Support/org.acme.a",
                     "Library/Preferences/org.acme.a.plist", "Documents2/a", "Library/Application Support/Steam2/x",
                     "Library/Group Containers2/x", "Library/Containers/com.docker.docker2/x",
                     "Library/Application Support/Unity2/x", ".ollama2/x"] {
            #expect(!protected(path), "\(path)")
        }
        #expect(!DataProtection.isProtectedPath(
            URL(fileURLWithPath: "/Users/example/Library/Caches/../Documents/x"), home: home))
        #expect(!DataProtection.isProtectedPath(URL(fileURLWithPath: "/Applications/Alpha.app"), home: home))
    }

    @Test("Protected-content markers are detected without following symlinks")
    func markers() throws {
        let fm = FileManager.default
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(fm.temporaryDirectory.path, &buffer)
        let root = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-markers-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        func folder(_ path: String) throws -> URL {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func file(_ path: String) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }

        let clean = try folder("clean")
        try file("clean/sub/readme.txt")
        #expect(!DataProtection.containsProtectedContent(clean))

        let git = try folder("git")
        try file("git/project/.git/config")
        #expect(DataProtection.containsProtectedContent(git))

        for (name, marker) in [("env", ".env"), ("rsa", "id_rsa"), ("p12", "cert.p12"), ("prov", "dev.mobileprovision"), ("key", "server.key")] {
            let dir = try folder(name)
            try file("\(name)/nested/\(marker)")
            #expect(DataProtection.containsProtectedContent(dir), "\(marker)")
            #expect(AppCleanupProfiles.containsProtectedContent(dir), "\(marker)")
        }

        // A symlink to private data is not followed and not treated as content.
        let target = try folder("outside")
        try file("outside/.git/config")
        let linked = try folder("linked")
        try fm.createSymbolicLink(at: linked.appendingPathComponent(".git"), withDestinationURL: target)
        #expect(!DataProtection.containsProtectedContent(linked))

        // A file that is itself a marker is protected.
        try file("loose/server.key")
        #expect(DataProtection.containsProtectedContent(root.appendingPathComponent("loose/server.key")))
    }
}

@Suite("Profile hints and protected data in the app scan")
struct ProfileScanTests {
    @Test("Chrome lists Application Support/Google as an unticked profile hint")
    func chromeHint() async throws {
        let f = try ProfileFixture(); defer { f.remove() }
        try f.app("Applications/Google Chrome.app", id: "com.google.Chrome", name: "Google Chrome")
        try f.write("Library/Application Support/Google/Chrome/Default/Bookmarks")
        try f.write("Library/Caches/Google/Chrome/cache")

        let (_, result) = try await f.scan("com.google.Chrome")
        let support = try #require(result.candidates.first { $0.url.path == f.url("Library/Application Support/Google").path })
        #expect(support.eligibility == .manual)
        #expect(support.confidence == .likely)
        #expect(!support.preselected)
        #expect(support.reason == "Profile data for Chrome. May hold bookmarks, passwords and history — kept unticked.")
        let cache = try #require(result.candidates.first { $0.url.path == f.url("Library/Caches/Google").path })
        #expect(cache.eligibility == .manual)
        #expect(!cache.preselected)

        // Profile notes are appended once.
        let chromeNotes = result.notes.filter { $0.contains("Profiles and bookmarks live in Application Support/Google/Chrome") }
        #expect(chromeNotes.count == 1)
        #expect(result.notes.contains { $0.contains("Close Chrome before removing") })
        // The app itself is still the only preselected item.
        #expect(result.candidates.filter(\.preselected).map(\.url.lastPathComponent) == ["Google Chrome.app"])

        // A user protection wins over the profile hint and keeps it blocked.
        let protected = try await f.scan(
            "com.google.Chrome",
            protected: ProtectedItems(paths: [f.url("Library/Application Support/Google").path])).1
        let kept = try #require(protected.candidates.first { $0.url.path == f.url("Library/Application Support/Google").path })
        #expect(kept.eligibility == .blocked)
        #expect(kept.reason == "You protected this item.")
    }

    @Test("Firefox and unrelated apps do not get Chrome's folders")
    func firefoxAndOtherApps() async throws {
        let f = try ProfileFixture(); defer { f.remove() }
        try f.app("Applications/Firefox.app", id: "org.mozilla.firefox", name: "Firefox")
        try f.write("Library/Application Support/Google/Chrome/Default/Bookmarks")
        try f.write("Library/Application Support/Firefox/Profiles/abc/prefs.js")

        let (_, firefox) = try await f.scan("org.mozilla.firefox")
        #expect(!firefox.candidates.contains { $0.url.path == f.url("Library/Application Support/Google").path })
        // The Firefox folder is already matched by exact app name; either way it is unticked.
        let profileFolder = try #require(firefox.candidates.first { $0.url.path == f.url("Library/Application Support/Firefox").path })
        #expect(profileFolder.eligibility == .manual)
        #expect(profileFolder.confidence == .likely)
        #expect(!profileFolder.preselected)
        #expect(firefox.notes.contains { $0.contains("Profiles and bookmarks live in Application Support/Firefox") })
        #expect(!firefox.candidates.contains { $0.reason.contains("Profile data for Chrome") })

        try f.app("Applications/Sketchpad.app", id: "org.example.sketchpad", name: "Sketchpad")
        let (_, other) = try await f.scan("org.example.sketchpad")
        #expect(!other.candidates.contains { $0.url.path == f.url("Library/Application Support/Google").path })
        #expect(!other.candidates.contains { $0.eligibility == .manual && $0.reason.contains("Profile data") })
        #expect(!other.notes.contains { $0.contains("Profile data") || $0.contains("Profiles and bookmarks") })

        // A profile folder whose name is not the app name uses the profile's reason.
        try f.app("Applications/IntelliJ IDEA.app", id: "com.jetbrains.intellij", name: "IntelliJ IDEA")
        try f.write("Library/Application Support/JetBrains/IntelliJIdea2024.1/options.xml")
        let (_, jetbrains) = try await f.scan("com.jetbrains.intellij")
        let hint = try #require(jetbrains.candidates.first { $0.url.path == f.url("Library/Application Support/JetBrains").path })
        #expect(hint.eligibility == .manual)
        #expect(hint.confidence == .likely)
        #expect(!hint.preselected)
        #expect(hint.reason == "JetBrains caches and settings for installed IDEs. Project folders stay where they are — kept unticked.")
    }

    @Test("Existing scanner notes are preserved and an own-uninstaller note is not doubled")
    func notesAreDeduped() async throws {
        let f = try ProfileFixture(); defer { f.remove() }
        try f.app("Applications/Adobe Photoshop/Adobe Photoshop.app", id: "com.adobe.Photoshop", name: "Adobe Photoshop")
        try f.write("Applications/Adobe Photoshop/Uninstall Adobe Photoshop.app/Contents/Info.plist")
        try f.folder("Applications/Adobe Photoshop/Adobe Photoshop.app/Contents/Library/SystemExtensions/net.adobe.ext")
        try f.folder("Library/Application Support/Adobe/Common")

        let (_, result) = try await f.scan("com.adobe.Photoshop")
        #expect(result.notes.contains { $0.contains("system extension") })
        #expect(result.notes.contains { $0.contains("Creative Cloud apps share a common folder") })
        #expect(result.notes.filter { $0.hasPrefix("This app ships its own uninstaller") }.count == 1)
        let adobe = try #require(result.candidates.first { $0.url.path == f.url("Library/Application Support/Adobe").path })
        #expect(adobe.eligibility == .manual)
        #expect(adobe.confidence == .likely)
    }

    @Test("Folders holding keys, secrets or signing material are blocked, never removed")
    func protectedContentBlocks() async throws {
        let f = try ProfileFixture(); defer { f.remove() }
        let cases: [(id: String, marker: String, candidate: String)] = [
            ("org.acme.a", "Library/Application Support/org.acme.a/.git/config", "Library/Application Support/org.acme.a"),
            ("org.acme.b", "Library/Caches/org.acme.b/server.key", "Library/Caches/org.acme.b"),
            ("org.acme.g", "Library/Application Support/org.acme.g/id_rsa", "Library/Application Support/org.acme.g"),
            ("org.acme.d", "Library/Application Support/org.acme.d/.env", "Library/Application Support/org.acme.d"),
            ("org.acme.e", "Library/Caches/org.acme.e/cert.p12", "Library/Caches/org.acme.e"),
            ("org.acme.z", "Library/Caches/org.acme.z/dev.mobileprovision", "Library/Caches/org.acme.z")
        ]
        for item in cases {
            let name = String(item.id.split(separator: ".").last!).capitalized
            try f.app("Applications/\(name).app", id: item.id, name: name)
            try f.write(item.marker)
        }
        // The app bundle itself may ship a .key file; it is still removable.
        try f.write("Applications/A.app/Contents/Resources/demo.key")

        for item in cases {
            let (_, result) = try await f.scan(item.id)
            let candidate = try #require(result.candidates.first { $0.url.path == f.url(item.candidate).path })
            #expect(candidate.eligibility == .blocked, "\(item.marker)")
            #expect(!candidate.preselected, "\(item.marker)")
            #expect(candidate.reason == DataProtection.protectedDataReason, "\(item.marker)")
        }

        let (_, alpha) = try await f.scan("org.acme.a")
        let app = try #require(alpha.candidates.first { $0.category == .application })
        #expect(app.eligibility == .standard)
        #expect(app.preselected)

        // A clean cache named exactly for the app is still removable.
        try f.app("Applications/Clean.app", id: "org.acme.clean", name: "Clean")
        try f.write("Library/Caches/org.acme.clean/cache.bin")
        let (_, clean) = try await f.scan("org.acme.clean")
        let cache = try #require(clean.candidates.first { $0.category == .cache })
        #expect(cache.eligibility == .standard)
        #expect(cache.preselected)
    }

    @Test("Steam's folder is blocked because game saves and steamapps live inside it")
    func steamFolderBlocked() async throws {
        let f = try ProfileFixture(); defer { f.remove() }
        try f.app("Applications/Steam.app", id: "com.valvesoftware.steam", name: "Steam")
        try f.write("Library/Application Support/Steam/steamapps/common/game/save.dat")

        let (_, result) = try await f.scan("com.valvesoftware.steam")
        let steam = try #require(result.candidates.first { $0.url.path == f.url("Library/Application Support/Steam").path })
        #expect(steam.eligibility == .blocked)
        #expect(steam.reason == DataProtection.protectedDataReason)
        #expect(!steam.preselected)
        #expect(result.notes.contains { $0.contains("steamapps") })
        #expect(result.notes.contains { $0.hasPrefix("This app ships its own uninstaller") })
    }
}
