import Foundation

/// Apps from the same vendor family, by the first two components of the bundle ID.
public struct VendorFamily: Identifiable, Sendable {
    public var id: String { vendor }
    public let vendor: String
    public let apps: [InstalledApp]
    public var dependency: SharedDependency {
        .vendorFamily(vendor: vendor, appNames: apps.map(\.name))
    }
}

/// One app's helper bundle ID that is (or has the same vendor prefix as) another
/// installed app's bundle ID. A relationship Banish can see in the data; it is
/// not a claim that removing one breaks the other.
public struct CrossOwnedHelper: Identifiable, Sendable {
    public var id: String { "\(helperID.lowercased())|\(ownerPath)|\(otherPath)" }
    public let helperID: String
    public let ownerName: String
    public let ownerPath: String
    public let otherName: String
    public let otherPath: String
    public var dependency: SharedDependency {
        .crossOwnedHelper(helperID: helperID, owner: ownerName, other: otherName)
    }
}

/// Two or more installed copies with the same bundle identifier.
public struct DuplicateInstalledApp: Identifiable, Sendable {
    public var id: String { bundleID.lowercased() }
    public let bundleID: String
    public let appNames: [String]
    public let paths: [String]
    public var dependency: SharedDependency {
        .duplicateBundle(bundleID: bundleID, appNames: appNames)
    }
}

public enum SharedDependency: Hashable, Sendable {
    case vendorFamily(vendor: String, appNames: [String])
    case crossOwnedHelper(helperID: String, owner: String, other: String)
    case duplicateBundle(bundleID: String, appNames: [String])
}

/// Read-only relationship facts derived only from what `AppDiscovery` records on
/// each installed app (bundle ID, name, helper IDs). No filesystem access, no claims
/// beyond the data.
public struct SharedDependencies: Sendable {
    public let families: [VendorFamily]
    public let crossOwnedHelpers: [CrossOwnedHelper]
    public let duplicates: [DuplicateInstalledApp]

    public var isEmpty: Bool {
        families.isEmpty && crossOwnedHelpers.isEmpty && duplicates.isEmpty
    }

    public static func from(apps: [InstalledApp]) -> SharedDependencies {
        let sorted = apps.sorted {
            let byName = $0.name.localizedCaseInsensitiveCompare($1.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return $0.url.path < $1.url.path
        }

        // Vendor families: 2+ apps sharing the first two bundle ID components.
        var byVendor: [String: [InstalledApp]] = [:]
        for app in sorted {
            let vendor = PathPolicy.vendor(of: app.bundleID)
            byVendor[vendor, default: []].append(app)
        }
        let families = byVendor.compactMap { vendor, members -> VendorFamily? in
            guard members.count > 1, vendor.contains(".") else { return nil }
            return VendorFamily(vendor: vendor, apps: members)
        }.sorted { $0.vendor < $1.vendor }

        // Cross-owned helpers: app A lists helper H; another app B has bundle ID H
        // or a bundle ID whose vendor prefix is exactly H.
        var helpers: [CrossOwnedHelper] = []
        var seen = Set<String>()
        for owner in sorted {
            for raw in owner.helperIDs.sorted() {
                let helper = raw.lowercased()
                for other in sorted where other.url.path != owner.url.path {
                    let otherID = other.bundleID.lowercased()
                    let vendor = PathPolicy.vendor(of: otherID)
                    guard helper == otherID || helper == vendor else { continue }
                    let record = CrossOwnedHelper(
                        helperID: raw, ownerName: owner.name, ownerPath: owner.url.path,
                        otherName: other.name, otherPath: other.url.path)
                    if seen.insert(record.id).inserted { helpers.append(record) }
                }
            }
        }
        helpers.sort {
            if $0.helperID.lowercased() != $1.helperID.lowercased() {
                return $0.helperID.lowercased() < $1.helperID.lowercased()
            }
            if $0.ownerName != $1.ownerName { return $0.ownerName < $1.ownerName }
            return $0.otherPath < $1.otherPath
        }

        // Duplicate bundle IDs.
        var byBundle: [String: [InstalledApp]] = [:]
        for app in sorted {
            byBundle[app.bundleID.lowercased(), default: []].append(app)
        }
        let duplicates = byBundle.compactMap { key, members -> DuplicateInstalledApp? in
            guard members.count > 1 else { return nil }
            let ordered = members.sorted { $0.url.path < $1.url.path }
            return DuplicateInstalledApp(
                bundleID: ordered[0].bundleID,
                appNames: ordered.map(\.name),
                paths: ordered.map(\.url.path))
        }.sorted { $0.id < $1.id }

        return SharedDependencies(families: families, crossOwnedHelpers: helpers, duplicates: duplicates)
    }

    /// Plain-English, honest explanation of one relationship: what the data shows,
    /// and what it does not claim.
    public static func explain(_ dependency: SharedDependency) -> String {
        switch dependency {
        case .vendorFamily(let vendor, let appNames):
            let list = ListFormatter.localizedString(byJoining: appNames)
            return String(
                format: String(localized: "%1$@ share the vendor prefix “%2$@”, so they are probably made by the same developer. Banish does not treat them as depending on each other; removing one only removes files that belong to it."),
                list, vendor)
        case .crossOwnedHelper(let helperID, let owner, let other):
            return String(
                format: String(localized: "%1$@ ships a helper bundle with the identifier “%2$@”, which is also how %3$@ is identified. Removing one may affect the other, so check what the scan lists before removing either."),
                owner, helperID, other)
        case .duplicateBundle(let bundleID, let appNames):
            let list = ListFormatter.localizedString(byJoining: appNames)
            return String(
                format: String(localized: "These copies share the bundle identifier “%1$@”: %2$@. They use the same preferences and data folders, so removing one app’s data can affect the other copy."),
                bundleID, list)
        }
    }
}
