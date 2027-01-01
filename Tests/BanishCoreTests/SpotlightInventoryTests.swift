import Testing
import Foundation
@testable import BanishCore

@Suite("Spotlight inventory of apps outside Applications")
struct SpotlightInventoryTests {
    private let home = URL(fileURLWithPath: "/Users/test")

    private var policy: PathPolicy {
        PathPolicy(
            home: home,
            applicationRoots: [
                URL(fileURLWithPath: "/Applications"),
                home.appendingPathComponent("Applications")
            ],
            systemApplicationRoots: [URL(fileURLWithPath: "/System/Applications")])
    }

    @Test("Apps outside the Applications folders are known, in-root and Trash apps are not")
    func externalIDs() {
        let items = [
            // Already found by the normal inventory: excluded from the external set.
            SpotlightApp(path: "/Applications/Foo.app", bundleID: "org.foo.foo"),
            SpotlightApp(path: "/Users/test/Applications/Bar.app", bundleID: "org.bar.bar"),
            SpotlightApp(path: "/Users/test/Applications/Vendor/Baz.app", bundleID: "org.baz.baz"),
            SpotlightApp(path: "/System/Applications/Mail.app", bundleID: "com.apple.mail"),
            // Installed elsewhere: their data must stay out of Leftovers.
            SpotlightApp(path: "/Users/test/Downloads/Outside.app", bundleID: "org.outside.app"),
            SpotlightApp(path: "/opt/homebrew/Caskroom/foo/1.0/Foo.app", bundleID: "org.foo.cask"),
            SpotlightApp(path: "/Users/test/Downloads/Weird.APP", bundleID: "org.outside.case"),
            SpotlightApp(path: "/Volumes/External/Tools/Tool.app", bundleID: "net.tools.tool"),
            // Not apps, not canonical, protected, or in the Trash.
            SpotlightApp(path: "/Users/test/Documents/NotApp.txt", bundleID: "org.notapp.file"),
            SpotlightApp(path: "/Users/test/Downloads/x/../Evil.app", bundleID: "org.evil.code"),
            SpotlightApp(path: "/Users/test/Downloads/Apple.app", bundleID: "com.apple.thing"),
            SpotlightApp(path: "/Users/test/Downloads/Banish.app", bundleID: "com.sollama123.banish"),
            SpotlightApp(path: "/Users/test/Downloads/Bad.app", bundleID: "singleword"),
            SpotlightApp(path: "/Users/test/.Trash/Old.app", bundleID: "org.trash.old"),
            SpotlightApp(path: "/Volumes/Backup/.Trashes/501/Gone.app", bundleID: "org.trash.gone")
        ]

        let ids = SpotlightInventory.externalBundleIDs(items, policy: policy)
        #expect(ids == [
            "org.outside.app", "org.foo.cask", "org.outside.case", "net.tools.tool"
        ])
    }

    @Test("The same app reported twice is one known identifier")
    func duplicatesCollapse() {
        let ids = SpotlightInventory.externalBundleIDs([
            SpotlightApp(path: "/Users/test/Downloads/A.app", bundleID: "ORG.OUTSIDE.APP"),
            SpotlightApp(path: "/Users/test/Desktop/A.app", bundleID: "org.outside.app")
        ], policy: policy)
        #expect(ids == ["org.outside.app"])
        #expect(ids.count == 1)
    }

    @Test("No apps means no known identifiers")
    func empty() {
        #expect(SpotlightInventory.externalBundleIDs([], policy: policy).isEmpty)
    }
}
