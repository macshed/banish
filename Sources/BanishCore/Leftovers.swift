import Foundation

public struct CleanupScanResult: Sendable {
    public let candidates: [Candidate]
    public let warnings: [String]

    public init(candidates: [Candidate], warnings: [String]) {
        self.candidates = candidates
        self.warnings = warnings
    }
}

/// Files in `~/Library` whose identifier matches no app on this Mac. Never preselected.
public struct OrphanScanner: Sendable {
    public let policy: PathPolicy
    private let includeHidden: Bool
    private let isKnownApp: @Sendable (String) -> Bool

    /// `isKnownApp` catches apps installed outside the Applications folders
    /// (the app passes a Launch Services lookup). `includeHidden` lists dot-named
    /// items as kept (blocked) candidates for the read-only CLI; the app never sets it.
    public init(
        policy: PathPolicy = PathPolicy(),
        includeHidden: Bool = false,
        isKnownApp: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.policy = policy
        self.includeHidden = includeHidden
        self.isKnownApp = isKnownApp
    }

    // Inventory identifiers are normalized once before checking a list of files.
    static func isClaimed(_ token: String, by installed: Set<String>) -> Bool {
        let token = token.lowercased()
        return installed.contains(token) || token.indices.contains { index in
            token[index] == "." && installed.contains(String(token[..<index]))
        }
    }

    public func scan(
        installedBundleIDs: Set<String>,
        frozenBundleIDs: [String: String],
        inventoryComplete: Bool
    ) async -> CleanupScanResult {
        let installed = Set(installedBundleIDs.map { $0.lowercased() })
        let vendors = Set(installed.map { PathPolicy.vendor(of: $0) })
        var removed: [String: String] = [:]
        for (key, value) in frozenBundleIDs { removed[key.lowercased()] = value }

        struct Picked {
            let url: URL
            let category: Category
            let token: String
            let confidence: Confidence
            let eligibility: Eligibility
            let reason: String
            let identity: FileIdentity
            let root: FileIdentity
        }

        var picked: [Picked] = []
        var warnings = Set<String>()
        var seen = Set<String>()
        let protected = ProtectedItems(paths: policy.protectedPaths)

        // Containers and group containers are left out: their names prove too little.
        scanRoots: for (category, folder) in policy.roots
        where ![.containers, .groups, .launchAgents].contains(category) {
            guard !Task.isCancelled else { break }

            let root: FileIdentity
            let urls: [URL]
            do {
                try FileSafety.verifyAncestors(of: folder)
                root = try FileSafety.identity(folder)
                guard root.directory else { continue }
                urls = try FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil,
                    options: includeHidden ? [] : [.skipsHiddenFiles]
                )
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch {
                warnings.insert("\(category.rawValue) could not be read.")
                continue
            }

            for url in urls {
                guard !Task.isCancelled else { break scanRoots }
                var token = url.lastPathComponent
                if token.hasPrefix(".") {
                    // Hidden items stay protected; --include-hidden only lists them as kept.
                    guard includeHidden, token.count > 1, token != "..",
                          let identity = try? FileSafety.identity(url),
                          identity.device == root.device,
                          seen.insert(url.path).inserted else { continue }
                    picked.append(Picked(
                        url: url, category: category, token: token,
                        confidence: .review, eligibility: .blocked,
                        reason: "Hidden item. Banish always keeps hidden files.",
                        identity: identity, root: root
                    ))
                    continue
                }
                guard !PathPolicy.isProtectedName(token) else { continue }

                if category == .preferences {
                    guard token.hasSuffix(".plist") else { continue }
                    token = String(token.dropLast(6))
                    if folder.lastPathComponent == "ByHost" {
                        var parts = token.split(separator: ".")
                        if parts.count > 1, parts.last!.count >= 8,
                           parts.last!.allSatisfy({ $0.isHexDigit || $0 == "-" }) {
                            parts.removeLast()
                        }
                        token = parts.joined(separator: ".")
                    }
                } else if category == .savedState {
                    guard token.hasSuffix(".savedState") else { continue }
                    token = String(token.dropLast(11))
                } else if category == .web, token.hasSuffix(".binarycookies") {
                    token = String(token.dropLast(14))
                } else if category == .diagnostics {
                    if token.hasSuffix(".plist") {
                        token = String(token.dropLast(6))
                    } else if let range = token.range(
                        of: #"[-_]\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
                        token = String(token[..<range.lowerBound])
                        // Name-based reports (App-2024-…) are not identifiers.
                        guard token.contains(".") else { continue }
                    } else {
                        continue
                    }
                }

                let lower = token.lowercased()
                guard PathPolicy.isIdentifierShaped(token),
                      // Installed, or a helper of something installed.
                      !Self.isClaimed(token, by: installed),
                      !isKnownApp(token),
                      seen.insert(url.path).inserted,
                      let identity = try? FileSafety.identity(url),
                      identity.device == root.device else { continue }

                let history = removed[lower] ??
                    removed.first(where: { lower.hasPrefix($0.key + ".") })?.value
                let confidence: Confidence
                var eligibility = Eligibility.manual
                let reason: String

                if let app = history {
                    confidence = .high
                    reason = "Left behind by \(app), which you removed with Banish."
                } else if category != .support, lower.split(separator: ".").count >= 3 {
                    confidence = .review
                    if vendors.contains(PathPolicy.vendor(of: token)) {
                        eligibility = .blocked
                        reason = "You still have an app from this developer that may use it, so it stays."
                    } else {
                        reason = "No installed app has this identifier. It could belong to a command-line tool or service: check first."
                    }
                } else {
                    continue
                }

                let blocked = protected.covers(url)
                picked.append(Picked(
                    url: url, category: category, token: token,
                    confidence: confidence,
                    eligibility: blocked || !inventoryComplete ? .blocked : eligibility,
                    reason: blocked
                        ? (protected.isProtected(url) ? "You protected this item." : "It contains an item you protected.")
                        : inventoryComplete ? reason :
                        "Banish needs a complete app list and readable history before moving leftovers.",
                    identity: identity, root: root
                ))
            }
        }

        let sizes = await SizeCalculator.measureAll(picked.map(\.url))

        let candidates = zip(picked, sizes).map { item, size in
            Candidate(
                url: item.url,
                category: item.category,
                confidence: item.confidence,
                eligibility: item.eligibility,
                reason: item.reason,
                bytes: size,
                identity: item.identity,
                rootIdentity: item.root,
                bundleID: item.token,
                appURL: item.url,
                source: .orphan
            )
        }

        return CleanupScanResult(candidates: candidates, warnings: warnings.sorted())
    }
}
