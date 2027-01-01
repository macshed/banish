import Foundation

/// What a sandbox container says about itself. The folder name is not proof of
/// ownership; containermanagerd records the identifier in its metadata plist.
public enum ContainerMetadata {
    /// Newer containers carry containermanagerd's metadata; older ones used Container.plist.
    private static let files = [
        ".com.apple.containermanagerd.metadata.plist",
        "Container.plist"
    ]

    /// The bundle or group identifier the container names as its owner, if readable.
    /// Without Full Disk Access macOS refuses to read these files, so this is nil.
    public static func identifier(of container: URL) -> String? {
        for name in files {
            let url = container.appendingPathComponent(name)

            // Only a regular file directly inside the container; never a symlink.
            guard let info = try? FileSafety.identity(url), !info.directory else { continue }

            guard let data = try? Data(contentsOf: url),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let id = plist["MCMMetadataIdentifier"] as? String,
                  PathPolicy.isIdentifierShaped(id) else { continue }

            return id
        }
        return nil
    }
}
