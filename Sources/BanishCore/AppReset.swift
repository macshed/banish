import Foundation

/// Plans “Reset App…”: move an installed app’s caches, logs, saved state and web
/// storage (plus preferences or Application Support only when the user opts in)
/// to the Trash while the app itself stays installed. Never the app bundle,
/// never launch agents, never blocked items, and never paths that look like a
/// licence or an account.
public enum AppResetPlanner {
    /// Ticked by default in the Reset sheet.
    public static let defaultCategories: Set<Category> = [.cache, .logs, .savedState, .web]
    /// Offered only when the user ticks them.
    public static let optionalCategories: Set<Category> = [.preferences, .support]
    public static var allowedCategories: Set<Category> { defaultCategories.union(optionalCategories) }

    private static let licenseWords = ["license", "licence", "account"]

    /// True when the item’s own name suggests a licence or account worth keeping.
    public static func looksLikeLicenseOrAccount(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return licenseWords.contains { name.contains($0) }
    }

    /// Everything the Reset sheet may offer, before category ticks.
    public static func available(candidates: [Candidate]) -> [Candidate] {
        candidates.filter {
            $0.source == .uninstaller &&
            $0.eligibility != .blocked &&
            allowedCategories.contains($0.category) &&
            !looksLikeLicenseOrAccount($0.url)
        }
    }

    /// The reset plan: available items in the ticked categories, no nested duplicates.
    public static func make(candidates: [Candidate], categories: Set<Category>) -> [Candidate] {
        let allowed = categories.intersection(allowedCategories)
        let chosen = available(candidates: candidates).filter { allowed.contains($0.category) }
        return RemovalPlanner.make(candidates: chosen, selection: Set(chosen.map(\.id)))
    }
}
