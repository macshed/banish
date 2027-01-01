import Foundation

/// Apps that appear in the user's Trash because Finder (or another program) put
/// them there, not because Banish moved them.
public enum TrashWatch {
    /// App bundles directly in the Trash folder. Hidden items and everything
    /// that is not an `.app` bundle are ignored.
    public static func appNames(in trash: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []
        return Set(names.filter { !$0.hasPrefix(".") && $0.lowercased().hasSuffix(".app") })
    }

    /// Names now in the Trash that were not there before and that Banish did
    /// not put there itself.
    public static func arrived(
        current: Set<String>,
        previous: Set<String>,
        own: Set<String>
    ) -> [String] {
        current.subtracting(previous).subtracting(own).sorted()
    }
}
