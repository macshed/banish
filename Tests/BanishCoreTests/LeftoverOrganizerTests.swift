import Testing
import Foundation
@testable import BanishCore

@Suite("Leftover grouping")
struct LeftoverOrganizerTests {
    private func candidate(
        _ id: String,
        bytes: Int64?,
        blocked: Bool = false,
        category: BanishCore.Category = .cache
    ) -> Candidate {
        let url = URL(fileURLWithPath: "/Users/test/Library/Caches/\(id)")
        let identity = FileIdentity(
            device: 1, inode: 1, birthSeconds: 0, birthNanos: 0,
            modifiedSeconds: 0, modifiedNanos: 0, directory: true)
        return Candidate(
            url: url, category: category, confidence: .high,
            eligibility: blocked ? .blocked : .manual, reason: "test", bytes: bytes,
            identity: identity, rootIdentity: identity, bundleID: id, appURL: url, source: .orphan)
    }

    @Test("Developer grouping merges apps from the same vendor")
    func developerGrouping() {
        let items = [
            candidate("org.acme.gone", bytes: 10),
            candidate("org.acme.old", bytes: 30),
            candidate("net.other.tool", bytes: 20),
            candidate("org.only.kept", bytes: 500, blocked: true)
        ]

        let sections = LeftoverOrganizer.sections(items, grouping: .developer, sort: .largest)

        #expect(sections.map(\.title) == ["org.acme", "net.other", "org.only"])
        #expect(sections[0].items.map(\.bundleID) == ["org.acme.old", "org.acme.gone"])
        #expect(sections[0].bytes == 40)
        #expect(sections.last?.isRemovable == false)
        // A section with a removable item stays removable even when another is kept.
        #expect(sections[0].isRemovable)
        // The kept item is still counted in its group's totals.
        let mixed = LeftoverOrganizer.sections(
            [candidate("org.acme.gone", bytes: 10), candidate("org.acme.kept", bytes: 5, blocked: true)],
            grouping: .developer, sort: .largest)
        #expect(mixed.count == 1)
        #expect(mixed[0].bytes == 15)
        #expect(mixed[0].items.count == 2)
    }

    @Test("Bundle ID grouping sorts groups and items independently")
    func bundleGroupingAndSort() {
        let items = [
            candidate("org.acme.gone", bytes: 10),
            candidate("org.acme.big", bytes: 90),
            candidate("net.other.tool", bytes: 50),
            candidate("org.acme.kept", bytes: 500, blocked: true)
        ]

        let largest = LeftoverOrganizer.sections(items, grouping: .bundleID, sort: .largest)
        #expect(largest.map(\.title)
                == ["org.acme.big", "net.other.tool", "org.acme.gone", "org.acme.kept"])
        #expect(LeftoverOrganizer.sections(items, grouping: .bundleID, sort: .name).map(\.title)
                == ["net.other.tool", "org.acme.big", "org.acme.gone", "org.acme.kept"])

        let oneSection = LeftoverOrganizer.sections(
            [candidate("org.acme.gone", bytes: nil), candidate("org.acme.big", bytes: 90)],
            grouping: .developer, sort: .largest)
        // A missing size sorts last, never as zero.
        #expect(oneSection[0].items.map(\.bundleID) == ["org.acme.big", "org.acme.gone"])

        let byDeveloperName = LeftoverOrganizer.sections(items, grouping: .developer, sort: .name)
        #expect(byDeveloperName.map(\.title) == ["net.other", "org.acme"])
        #expect(byDeveloperName.first?.items.map(\.bundleID) == ["net.other.tool"])
    }

    @Test("Sections with nothing removable come last")
    func keptSectionsLast() {
        let items = [
            candidate("org.acme.kept", bytes: 900, blocked: true),
            candidate("org.small.gone", bytes: 5)
        ]

        for sort in [LeftoverSort.largest, .name] {
            for grouping in [LeftoverGrouping.bundleID, .developer] {
                let sections = LeftoverOrganizer.sections(items, grouping: grouping, sort: sort)
                #expect(sections.last?.items.allSatisfy { $0.eligibility == .blocked } == true)
                #expect(sections.first?.isRemovable == true)
            }
        }
    }

    @Test("An empty list has no sections")
    func empty() {
        #expect(LeftoverOrganizer.sections([], grouping: .developer, sort: .largest).isEmpty)
    }
}
