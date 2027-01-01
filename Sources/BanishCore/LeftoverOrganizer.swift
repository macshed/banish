import Foundation

public enum LeftoverGrouping: String, CaseIterable, Identifiable, Sendable {
    case bundleID = "Bundle ID"
    case developer = "Developer"

    public var id: Self { self }
}

public enum LeftoverSort: String, CaseIterable, Identifiable, Sendable {
    case largest = "Largest first"
    case name = "Name"

    public var id: Self { self }
}

public struct LeftoverSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let items: [Candidate]

    public var bytes: Int64 { items.compactMap(\.bytes).reduce(0, +) }
    public var isRemovable: Bool { items.contains { $0.eligibility != .blocked } }
}

public enum LeftoverOrganizer {
    /// Groups leftovers by bundle identifier or developer. Sections with something
    /// removable come first, then the chosen sort orders sections and their items.
    public static func sections(
        _ candidates: [Candidate],
        grouping: LeftoverGrouping,
        sort: LeftoverSort
    ) -> [LeftoverSection] {
        func byName(_ left: Candidate, _ right: Candidate) -> Bool {
            left.url.lastPathComponent.localizedCaseInsensitiveCompare(right.url.lastPathComponent) == .orderedAscending
        }

        func ordered(_ items: [Candidate]) -> [Candidate] {
            items.sorted { left, right in
                switch sort {
                case .largest:
                    if (left.bytes ?? -1) != (right.bytes ?? -1) {
                        return (left.bytes ?? -1) > (right.bytes ?? -1)
                    }
                    return byName(left, right)
                case .name:
                    return byName(left, right)
                }
            }
        }

        let grouped = Dictionary(grouping: candidates) { item in
            switch grouping {
            case .bundleID: return item.bundleID
            case .developer: return PathPolicy.vendor(of: item.bundleID)
            }
        }

        return grouped
            .map { LeftoverSection(id: $0.key, title: $0.key, items: ordered($0.value)) }
            .sorted { left, right in
                if left.isRemovable != right.isRemovable { return left.isRemovable }
                switch sort {
                case .largest:
                    if left.bytes != right.bytes { return left.bytes > right.bytes }
                    return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
                case .name:
                    return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
                }
            }
    }
}
