import Testing
import Foundation
@testable import BanishCore

/// Deterministic generator: a failing case can be replayed from its seed.
private struct SplitMix64 {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func int(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }

    mutating func chance(_ probability: Double) -> Bool {
        Double(next() % 1_000_000) / 1_000_000 < probability
    }

    mutating func pick<T>(_ items: [T]) -> T { items[int(items.count)] }

    mutating func string(from alphabet: [String], upTo maxPieces: Int) -> String {
        (0..<int(maxPieces + 1)).map { _ in pick(alphabet) }.joined()
    }
}

private let fuzzHome = URL(fileURLWithPath: "/private/tmp/banish-property-home")

private func fuzzPolicy() -> PathPolicy {
    PathPolicy(
        home: fuzzHome,
        applicationRoots: [
            URL(fileURLWithPath: "/Applications"),
            fuzzHome.appendingPathComponent("Applications")
        ]
    )
}

private let identifierAlphabet = ["com", "org", "net", "example", "app", "beta", "helper", "x", "1", "-", "_", "."]
private let nameAlphabet = ["com", ".", "apple", "Banish", "example", "app", "cache", ".plist", ".savedState", "group.", " ", "ü", "\n"]

private func randomIdentifier(_ rng: inout SplitMix64) -> String {
    "\(rng.pick(["com", "org", "net"]))." + rng.pick(["example", "acme", "foo", "bar"]) + "." + rng.pick(["app", "tool", "editor", "Beta", "x1"])
}

@Suite("Property and fuzz checks")
struct PropertyTests {

    @Test("Permitted bundle IDs are always identifier-shaped and never reserved")
    func permittedBundleIDs() {
        var rng = SplitMix64(seed: 0xB0A1)
        let policy = fuzzPolicy()
        for _ in 0..<3000 {
            let id = rng.string(from: identifierAlphabet + ["apple", "sollama123", ""], upTo: 10)
            guard policy.permittedBundleID(id) else {
                // A plain-looking identifier with a dot must be accepted unless reserved.
                continue
            }
            #expect(PathPolicy.isIdentifierShaped(id))
            #expect(id.count <= 200)
            #expect(!id.lowercased().hasPrefix("com.apple."))
            #expect(id.lowercased() != "com.apple")
            #expect(id.lowercased() != "com.sollama123.banish")
            #expect(!id.contains(".."))
            #expect(!id.hasPrefix(".") && !id.hasSuffix("."))
        }
        #expect(!policy.permittedBundleID("com.apple.Safari"))
        #expect(!policy.permittedBundleID("com.apple"))
        #expect(!policy.permittedBundleID("com.sollama123.banish"))
        #expect(!policy.permittedBundleID("singleword"))
        #expect(!policy.permittedBundleID("com..double"))
        #expect(policy.permittedBundleID("org.example.app"))
    }

    @Test("Protected names are never classified, for any bundle ID and category")
    func protectedNamesNeverMatch() {
        var rng = SplitMix64(seed: 0xB0A2)
        let categories = Category.allCases
        for _ in 0..<1500 {
            let name = rng.string(from: nameAlphabet + ["com.apple.Safari", "group.com.apple.x", "com.sollama123.banish", "MobileSync", "CrashReporter", "DiagnosticReports", "ByHost", "Utilities"], upTo: 5)
            let id = randomIdentifier(&rng)
            let category = rng.pick(categories)
            if PathPolicy.isProtectedName(name) {
                #expect(Matcher.classify(filename: name, bundleID: id, appName: "Example", category: category) == nil,
                        "protected name \(name.debugDescription) matched for \(id)")
            }
        }
        for name in [".hidden", "com.apple.Safari", "com.apple.Safari.plist", "group.com.apple.x", "com.sollama123.banish", "com.sollama123.banish.plist", "MobileSync", "CrashReporter", "DiagnosticReports", "ByHost", "Utilities"] {
            #expect(PathPolicy.isProtectedName(name))
            for category in Category.allCases {
                #expect(Matcher.classify(filename: name, bundleID: "org.example.app", appName: "Example", category: category) == nil)
            }
        }
    }

    @Test("Invalid bundle IDs never classify anything")
    func invalidBundleIDsNeverMatch() {
        var rng = SplitMix64(seed: 0xB0A3)
        let policy = fuzzPolicy()
        for _ in 0..<1000 {
            let id = rng.string(from: identifierAlphabet + ["apple", ""], upTo: 8)
            guard !policy.permittedBundleID(id) else { continue }
            let category = rng.pick(Category.allCases)
            let filename: String
            switch category {
            case .preferences, .launchAgents: filename = id + ".plist"
            case .savedState: filename = id + ".savedState"
            default: filename = id
            }
            #expect(Matcher.classify(filename: filename, bundleID: id, appName: "Example", category: category) == nil,
                    "invalid id \(id.debugDescription) matched \(category.rawValue)")
        }
    }

    @Test("The exact identifier always matches with the documented confidence and eligibility")
    func exactIdentifierMatch() {
        var rng = SplitMix64(seed: 0xB0A4)
        let policy = fuzzPolicy()
        for _ in 0..<1000 {
            let id = randomIdentifier(&rng)
            #expect(policy.permittedBundleID(id))
            for category in Category.allCases {
                let filename: String
                switch category {
                case .preferences, .launchAgents: filename = id + ".plist"
                case .savedState: filename = id + ".savedState"
                case .groups: filename = "group." + id
                default: filename = id
                }
                let match = Matcher.classify(filename: filename, bundleID: id, appName: "Example", category: category)
                #expect(match != nil, "\(filename) should match \(id) in \(category.rawValue)")
                guard let match else { continue }
                #expect(match.confidence == .high)
                let expected: Eligibility = [.cache, .logs, .savedState, .diagnostics].contains(category) ? .standard : (category == .groups ? .blocked : .manual)
                #expect(match.eligibility == expected, "\(category.rawValue) gave \(match.eligibility)")
                if expected == .standard {
                    #expect(match.confidence == .high)
                }
            }
        }
    }

    @Test("Standard eligibility only ever comes with high confidence")
    func standardRequiresHighConfidence() {
        var rng = SplitMix64(seed: 0xB0A5)
        for _ in 0..<3000 {
            let id = randomIdentifier(&rng)
            let category = rng.pick(Category.allCases)
            let filename = rng.string(from: nameAlphabet + [id, id + ".plist", "group." + id, "Example"], upTo: 6)
            let match = Matcher.classify(
                filename: filename, bundleID: id, appName: "Example", category: category
            )
            if let match {
                if match.eligibility == .standard {
                    #expect(match.confidence == .high)
                }
                #expect(!PathPolicy.isProtectedName(filename))
                #expect(!match.reason.isEmpty)
            }
        }
    }

    @Test("Another app's more specific identifier always wins the file")
    func otherIdentifierClaims() {
        var rng = SplitMix64(seed: 0xB0A6)
        for _ in 0..<800 {
            let id = randomIdentifier(&rng)
            let other = id + rng.pick([".beta", ".helper", "2", ".pro"])
            for category in [Category.cache, .preferences, .support, .logs, .launchAgents, .savedState] {
                let filename: String
                switch category {
                case .preferences, .launchAgents: filename = other + ".plist"
                case .savedState: filename = other + ".savedState"
                default: filename = other
                }
                let match = Matcher.classify(
                    filename: filename, bundleID: id, appName: "Example", category: category,
                    otherIDs: [other]
                )
                #expect(match == nil, "\(filename) was taken by \(id) even though \(other) owns it")
            }
        }
    }

    @Test("Name-only matches reject generic, short and other-app names")
    func nameOnlyRejections() {
        var rng = SplitMix64(seed: 0xB0A7)
        let generic = ["App", "apps", "Data", "Library", "Cache", "Logs", "Apple", "Google", "Microsoft", "Banish"]
        for _ in 0..<800 {
            let id = randomIdentifier(&rng)
            for category in [Category.support, .cache, .logs] {
                let g = rng.pick(generic)
                #expect(Matcher.classify(filename: g, bundleID: id, appName: g, category: category, names: [g]) == nil,
                        "generic name \(g) matched")
                let short = String((0..<rng.int(3) + 1).map { _ in rng.pick(["a", "B", "x", "7", "-"]) }.joined())
                if !short.isEmpty {
                    #expect(Matcher.classify(filename: short, bundleID: id, appName: short, category: category, names: [short]) == nil,
                            "short name \(short) matched")
                }
                let shared = "OtherApp"
                #expect(Matcher.classify(filename: shared, bundleID: id, appName: shared, category: category, names: [shared], otherNames: [shared]) == nil)
            }
            if !generic.contains("Example") {
                #expect(Matcher.classify(filename: "Example", bundleID: id, appName: "Example", category: .support, names: ["Example"])?.eligibility == .manual)
            }
        }
    }

    @Test("Protected folders are never authorized roots, for any category or path shape")
    func protectedFoldersNeverAuthorized() {
        let policy = fuzzPolicy()
        let forbidden = ["Documents", "Desktop", "Downloads", "Library/Keychains", "Library", "Pictures", "Movies", "Music"]
        var rng = SplitMix64(seed: 0xB0A8)
        let categories = Category.allCases
        for _ in 0..<800 {
            let folder = rng.pick(forbidden)
            let tail = rng.pick(["org.example.app", "org.example.app.plist", "example", "x.app", "caches"])
            let url = fuzzHome.appendingPathComponent(folder).appendingPathComponent(tail)
            let category = rng.pick(categories)
            #expect(throws: BanishError.self) {
                _ = try policy.authorizedRoot(for: url, category: category)
            }
        }
        for category in Category.allCases {
            for folder in forbidden {
                let url = fuzzHome.appendingPathComponent(folder).appendingPathComponent("org.example.app")
                #expect(throws: BanishError.self) { _ = try policy.authorizedRoot(for: url, category: category) }
            }
        }
        // Other volumes and system locations are refused too.
        for path in ["/Volumes/Other/Applications/X.app", "/System/Applications/Calculator.app", "/Library/LaunchAgents/x.plist", "/usr/local/bin/x"] {
            for category in Category.allCases {
                #expect(throws: BanishError.self) {
                    _ = try policy.authorizedRoot(for: URL(fileURLWithPath: path), category: category)
                }
            }
        }
    }

    @Test("Every authorized root really contains the item and is a known policy root")
    func authorizedRootsAreContained() throws {
        let policy = fuzzPolicy()
        var rng = SplitMix64(seed: 0xB0A9)
        let categories = Category.allCases
        let parts = ["Applications", "Library", "Caches", "Preferences", "Logs", "Application Support",
                     "Containers", "Group Containers", "Saved Application State", "LaunchAgents",
                     "org.example.app", "vendor", "x.app", "x", "..", ".", ""]
        for _ in 0..<2500 {
            let depth = rng.int(5) + 1
            var components: [String] = []
            if rng.chance(0.5) { components.append("Applications") } else { components.append(contentsOf: ["Library", rng.pick(["Caches", "Preferences", "Logs", "Application Support", "Containers", "LaunchAgents"])]) }
            for _ in 0..<depth { components.append(rng.pick(parts)) }
            if rng.chance(0.4) { components[components.count - 1] = "org.example.app" + rng.pick(["", ".plist", ".savedState"]) }
            let raw = (rng.chance(0.5) ? "/Applications/" : fuzzHome.path + "/") + components.joined(separator: "/")
            let url = URL(fileURLWithPath: raw)
            let category = rng.pick(categories)
            guard let root = try? policy.authorizedRoot(for: url, category: category) else { continue }

            #expect(FileSafety.isCanonicalPath(url), "accepted non-canonical path \(url.path)")
            #expect(!PathPolicy.isProtectedName(url.lastPathComponent))
            let rootPath = root.path
            let parent = url.deletingLastPathComponent().path
            let grandparent = url.deletingLastPathComponent().deletingLastPathComponent().path
            if category == .application {
                #expect(url.pathExtension.lowercased() == "app")
                #expect(rootPath == parent)
                let parentIsRoot = policy.applicationRoots.contains { $0.path == parent }
                let vendorUnderRoot = policy.applicationRoots.contains { $0.path == grandparent }
                    && URL(fileURLWithPath: parent).pathExtension.lowercased() != "app"
                #expect(parentIsRoot || vendorUnderRoot)
            } else {
                let allowed = policy.roots.filter { $0.0 == category }.map(\.1.path)
                #expect(allowed.contains(rootPath))
                #expect(parent == rootPath || (category == .logs && grandparent == rootPath))
            }
        }
    }

    @Test("Canonical path check rejects every dot, dot-dot and double slash it is given")
    func canonicalPathRules() {
        var rng = SplitMix64(seed: 0xB0AA)
        let parts = ["a", "b", ".", "..", "", "Library", "org.example.app"]
        for _ in 0..<2000 {
            let raw = "/" + (0..<rng.int(5) + 1).map { _ in rng.pick(parts) }.joined(separator: "/")
            let url = URL(fileURLWithPath: raw)
            let canonical = FileSafety.isCanonicalPath(url)
            if url.path.contains("..") || url.path.contains("/./") || url.path.hasSuffix("/.") || url.path.contains("//") {
                #expect(!canonical, "accepted \(url.path)")
            }
            if !url.path.hasPrefix("/") {
                #expect(!canonical)
            }
        }
        #expect(FileSafety.isCanonicalPath(URL(fileURLWithPath: "/Applications/X.app")))
        #expect(!FileSafety.isCanonicalPath(URL(string: "relative/path")!))
    }
}
