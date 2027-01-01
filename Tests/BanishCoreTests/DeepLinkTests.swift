import Testing
import Foundation
@testable import BanishCore

@Suite("Review links and open-with requests")
struct DeepLinkTests {

    @Test("A review link carries an app path or a bundle ID")
    func parsesReviewLinks() {
        #expect(DeepLink.parse(URL(string: "banish://review?path=/Applications/Foo.app")!) == .path("/Applications/Foo.app"))
        #expect(DeepLink.parse(URL(string: "banish://review?path=/Applications/My%20App.app")!) == .path("/Applications/My App.app"))
        #expect(DeepLink.parse(URL(string: "banish://review?bundle=com.example.foo")!) == .bundleID("com.example.foo"))
        #expect(DeepLink.parse(URL(string: "BANISH://REVIEW?bundle=com.example.foo")!) == .bundleID("com.example.foo"))
    }

    @Test("Anything other than a review link to an app is refused")
    func rejectsOtherLinks() {
        for raw in [
            "banish://review?path=/Applications/Foo.txt",
            "banish://review?path=Applications/Foo.app",
            "banish://review?path=/Applications/../etc/Foo.app",
            "banish://review?bundle=not-an-id",
            "banish://review?bundle=com.apple.Safari",
            "banish://review?bundle=com.sollama123.banish",
            "banish://review?bundle=singleword",
            "banish://other?path=/Applications/Foo.app",
            "banish://review",
            "https://example.com/review?path=/Applications/Foo.app"
        ] {
            #expect(DeepLink.parse(URL(string: raw)!) == nil, "accepted \(raw)")
        }
    }

    @Test("A generated review link parses back to the same app")
    func roundTrip() throws {
        let app = URL(fileURLWithPath: "/Applications/My App.app")
        let url = try #require(DeepLink.reviewURL(for: app))
        #expect(DeepLink.parse(url) == .path("/Applications/My App.app"))
    }
}
