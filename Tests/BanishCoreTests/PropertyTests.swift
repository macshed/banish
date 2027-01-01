import Testing
import Foundation
@testable import BanishCore

/// Deterministic pseudo-random source so a failure always reproduces.
private struct FuzzRNG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// Properties that must hold for every path and filename, not just the examples.
@Suite("Authorization and matching properties")
struct PropertyTests {
    private let home = URL(fileURLWithPath: "/Users/fuzz")

    private var policy: PathPolicy {
        PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
    }

    private let pathBases = [
        "Library/Caches", "Library/Logs", "Library/Preferences",
        "Library/Preferences/ByHost", "Library/Application Support",
        "Library/Containers", "Library/Group Containers",
        "Library/Saved Application State", "Library/HTTPStorages",
        "Library/WebKit", "Library/LaunchAgents", "Applications",
        "Library/Logs/Acme", "Library", "",
        "Documents", "Desktop", "Downloads", "Library/Keychains",
        "Library/Mail", "Library/Caches-Other"
    ]

    private let nameParts = [
        "org.example.editor", "org.example.editor.helper", "Foo.app",
        "Vendor", "Utilities", ".hidden", "com.apple.Safari", "com.apple",
        "group.com.apple.things", "com.sollama123.banish", "Banish",
        "ByHost", "Acme", "Acme Editor", "org.example.editor.beta",
        "Documents", "Library"
    ]

    private let forbiddenLocations = [
        "Documents", "Desktop", "Downloads", "Library/Keychains",
        "Library/Mail", "Pictures", "Movies", "Music", "Library/Caches-Other"
    ]

    @Test("Authorized roots stay inside the allowlist for random paths and categories")
    func authorizedRootProperties() throws {
        var rng = FuzzRNG(seed: 0xB4A15)
        let policy = self.policy

        for _ in 0..<800 {
            let base = pathBases.randomElement(using: &rng)!
            var parts = base.isEmpty ? [] : base.split(separator: "/").map(String.init)
            for _ in 0..<Int.random(in: 0...2, using: &rng) {
                parts.append(nameParts.randomElement(using: &rng)!)
            }
            let url = home.appendingPathComponent(parts.joined(separator: "/"))
            let forbidden = forbiddenLocations.contains { location in
                let root = home.appendingPathComponent(location).path
                return url.path == root || url.path.hasPrefix(root + "/")
            }

            for category in Category.allCases {
                guard let root = try? policy.authorizedRoot(for: url, category: category) else {
                    continue
                }

                #expect(!forbidden, "authorized \(url.path) in \(location(url)) as \(category)")
                #expect(FileSafety.isCanonicalPath(url))
                #expect(!PathPolicy.isProtectedName(url.lastPathComponent))
                #expect(root.path.hasPrefix(home.path + "/"))

                if category == .application {
                    #expect(url.pathExtension.lowercased() == "app")
                    let parent = url.deletingLastPathComponent()
                    // The app is directly in an application root, or one vendor folder below it.
                    #expect(root.path == parent.path)
                    #expect(policy.applicationRoots.contains { $0.path == parent.path } ||
                            (parent.pathExtension.lowercased() != "app" &&
                             policy.applicationRoots.contains {
                                 $0.path == parent.deletingLastPathComponent().path
                             }))
                } else {
                    #expect(policy.roots.contains { $0.0 == category && $0.1.path == root.path })
                    let parent = url.deletingLastPathComponent()
                    #expect(parent.path == root.path ||
                            (category == .logs &&
                             parent.deletingLastPathComponent().path == root.path))
                }
            }
        }
    }

    private func location(_ url: URL) -> String {
        url.path.replacingOccurrences(of: home.path + "/", with: "")
    }

    @Test("Documents, Desktop, Downloads and Keychains are never authorized")
    func forbiddenLocationsNeverAuthorized() throws {
        let policy = self.policy
        for location in forbiddenLocations {
            for name in ["org.example.editor", "Foo.app", "Acme", ".hidden", "Utilities"] {
                let url = home.appendingPathComponent(location).appendingPathComponent(name)
                for category in Category.allCases {
                    #expect(throws: BanishError.self) {
                        try policy.authorizedRoot(for: url, category: category)
                    }
                }
            }
        }
    }

    @Test("Permitted identifiers always have safe identifier shape")
    func permittedIdentifierProperties() {
        let policy = self.policy
        let rejected = [
            "com.apple.Safari", "COM.APPLE.foo", "com.apple", "com.apple.Safari.helper",
            "com.sollama123.banish", "foo", ".foo.bar", "foo..bar", "foo.bar.",
            "foo/bar.baz", "foo bar.baz", "org.example.editor\n", "", "org.example.editor/../x"
        ]
        for id in rejected {
            #expect(!policy.permittedBundleID(id), "should reject \(id.debugDescription)")
        }
        for id in ["org.example.editor", "com.foo.bar", "io.github.x-y.z_1", "a.b"] {
            #expect(policy.permittedBundleID(id), "should accept \(id)")
        }

        var rng = FuzzRNG(seed: 0x1D)
        let alphabet = Array("abcXYZ0189.-_ /\\:@~!#$%^&*()[]{}|'\",<>?+=")
        for _ in 0..<800 {
            let length = Int.random(in: 0...32, using: &rng)
            let id = String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
            if policy.permittedBundleID(id) {
                #expect(PathPolicy.isIdentifierShaped(id))
                #expect(!id.lowercased().hasPrefix("com.apple."))
                #expect(id.lowercased() != "com.apple")
                #expect(id.lowercased() != "com.sollama123.banish")
                #expect(id.count <= 200)
            }
        }
    }

    @Test("Matcher never offers more than the exact identifier can prove")
    func matcherProperties() {
        let ids = [
            "org.acme.editor", "org.acme.editor.helper", "org.acme.editor.beta",
            "org.acme.paint", "net.other.tool", "com.apple.Safari",
            "com.sollama123.banish", "foo", "a.b"
        ]
        let names = [
            "org.acme.editor", "org.acme.editor.plist", "org.acme.editor.savedState",
            "org.acme.editor.binarycookies", "org.acme.editor.ShipIt",
            "org.acme.editor.helper", "org.acme.editor.helper.savedState",
            "org.acme.editor.savedState.plist", "org.acme.editor2", "org.acme.editor-extra",
            "org.acme.editor.beta", "org.acme.editor.beta.plist", "org.acme.paint",
            "Acme Editor", "Acme", "Acme Editor.plist", "Data", "Cache", "Utilities",
            "com.apple.Safari", ".hidden", "org.acme"
        ]
        let appNames = ["Acme Editor", "Editor", "Data", "App"]
        let categories = Category.allCases
        var rng = FuzzRNG(seed: 0xCAFE)
        let basePolicy = PathPolicy()

        func stem(_ filename: String, _ category: BanishCore.Category) -> String {
            for suffix in [".plist", ".savedState", ".binarycookies"] where filename.hasSuffix(suffix) {
                return String(filename.dropLast(suffix.count))
            }
            if category == .groups, filename.hasPrefix("group.") {
                return String(filename.dropFirst(6))
            }
            return filename
        }

        for _ in 0..<2000 {
            let bundleID = ids.randomElement(using: &rng)!
            let filename = names.randomElement(using: &rng)!
            let category = categories.randomElement(using: &rng)!
            let appName = appNames.randomElement(using: &rng)!
            var helperIDs = Set<String>()
            for _ in 0..<Int.random(in: 0...3, using: &rng) {
                helperIDs.insert(ids.randomElement(using: &rng)!)
            }
            let other = ids.randomElement(using: &rng)!
            let otherIDs: Set<String> = [other]
            let lowerStem = stem(filename, category).lowercased()
            let lowerBundle = bundleID.lowercased()
            let lowerOther = other.lowercased()
            let claimed = lowerOther != lowerBundle &&
                (lowerStem == lowerOther ||
                 (lowerOther.count > lowerBundle.count && lowerStem.hasPrefix(lowerOther + ".")))

            let result = Matcher.classify(
                filename: filename, bundleID: bundleID, appName: appName,
                category: category, names: [appName], helperIDs: helperIDs,
                otherIDs: otherIDs, otherNames: []
            )

            if claimed {
                #expect(result == nil, "another app's id \(other) claimed \(filename)")
                continue
            }
            guard let result else { continue }

            #expect(!PathPolicy.isProtectedName(filename))
            #expect(basePolicy.permittedBundleID(bundleID))
            #expect(result.eligibility != .blocked || category == .groups,
                    "blocked \(filename) in \(category) outside groups")
            if category == .groups {
                #expect(result.eligibility == .blocked)
            }
            if result.confidence != .high {
                #expect(result.eligibility == .manual,
                        "low confidence must be manual for \(filename) in \(category)")
            }
            if result.eligibility == .standard {
                #expect([.cache, .logs, .savedState].contains(category))
                let nameStem = stem(filename, category)
                let exact = nameStem == bundleID ||
                    nameStem == bundleID + ".ShipIt" ||
                    (helperIDs.contains(nameStem) && nameStem.hasPrefix(bundleID + "."))
                #expect(exact, "standard without an exact id: \(filename) for \(bundleID)")
            }
            #expect(!lowerStem.contains(bundleID + bundleID))
        }
    }

    @Test("Matcher name matches stay manual and never beat an exact identifier")
    func matcherNameProperties() {
        for name in ["Acme Editor", "Editor", "Data", "Cache", "Utilities", "com.apple.Safari", ".hidden"] {
            let result = Matcher.classify(
                filename: name, bundleID: "org.acme.editor", appName: "Acme Editor",
                category: .support, names: ["Acme Editor", name]
            )
            if let result {
                #expect(result.eligibility == .manual)
                #expect(result.confidence != .high)
                #expect(!["Data", "Cache", "Utilities", ".hidden", "com.apple.Safari"].contains(name))
            }
        }

        let exact = Matcher.classify(
            filename: "org.acme.editor", bundleID: "org.acme.editor", appName: "Acme Editor",
            category: .cache, otherIDs: ["org.acme.editor.beta"]
        )
        #expect(exact?.eligibility == .standard)

        let moreSpecific = Matcher.classify(
            filename: "org.acme.editor.beta", bundleID: "org.acme.editor", appName: "Acme Editor",
            category: .cache, otherIDs: ["org.acme.editor.beta"]
        )
        #expect(moreSpecific == nil)
    }
}
