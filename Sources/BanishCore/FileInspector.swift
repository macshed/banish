import Foundation
import Darwin

/// Read-only facts about one file or folder, shown in the Explain panel.
public struct FileInfo: Equatable, Sendable {
    public let createdAt: Date?
    public let modifiedAt: Date?
    public let owner: String?
    public let group: String?
    /// Octal mode plus rwx, e.g. `755 (rwxr-xr-x)`.
    public let permissions: String?
    public let isDirectory: Bool
    public let childCount: Int?
    public let childNames: [String]
    public let truncatedChildren: Bool

    /// Never throws: `nil` when the attributes cannot be read (already gone, no access).
    public static func inspect(_ url: URL, maxChildren: Int = 5) -> FileInfo? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return nil
        }
        let isDirectory = (attributes[.type] as? FileAttributeType) == .typeDirectory
        let owner = nonEmpty(attributes[.ownerAccountName] as? String)
            ?? userName(uid: (attributes[.ownerAccountID] as? NSNumber)?.uint32Value)
        let group = nonEmpty(attributes[.groupOwnerAccountName] as? String)
            ?? groupName(gid: (attributes[.groupOwnerAccountID] as? NSNumber)?.uint32Value)
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue
        let permissions = mode.map { String(format: "%03o", $0 & 0o777) + " (" + rwx($0) + ")" }

        var childCount: Int?
        var childNames: [String] = []
        var truncated = false
        if isDirectory {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted {
                $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
            }
            childCount = names.count
            childNames = Array(names.prefix(max(0, maxChildren)))
            truncated = names.count > childNames.count
        }

        return FileInfo(
            createdAt: attributes[.creationDate] as? Date,
            modifiedAt: attributes[.modificationDate] as? Date,
            owner: owner,
            group: group,
            permissions: permissions,
            isDirectory: isDirectory,
            childCount: childCount,
            childNames: childNames,
            truncatedChildren: truncated
        )
    }

    /// `rwxr-xr-x`-style string from a POSIX mode, including setuid/setgid/sticky.
    public static func rwx(_ mode: Int) -> String {
        func bits(_ shift: Int, special: Int, specialSet: Character, specialUnset: Character) -> String {
            var out = ""
            out.append((mode & (1 << (shift + 2))) != 0 ? "r" : "-")
            out.append((mode & (1 << (shift + 1))) != 0 ? "w" : "-")
            let execute = (mode & (1 << shift)) != 0
            if (mode & special) != 0 {
                out.append(execute ? specialSet : specialUnset)
            } else {
                out.append(execute ? "x" : "-")
            }
            return out
        }
        return bits(6, special: 0o4000, specialSet: "s", specialUnset: "S")
            + bits(3, special: 0o2000, specialSet: "s", specialUnset: "S")
            + bits(0, special: 0o1000, specialSet: "t", specialUnset: "T")
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func userName(uid: UInt32?) -> String? {
        guard let uid, let entry = getpwuid(uid_t(uid)) else { return nil }
        return String(cString: entry.pointee.pw_name)
    }

    private static func groupName(gid: UInt32?) -> String? {
        guard let gid, let entry = getgrgid(gid_t(gid)) else { return nil }
        return String(cString: entry.pointee.gr_name)
    }
}
