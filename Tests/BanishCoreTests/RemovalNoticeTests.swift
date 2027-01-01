import Testing
@testable import BanishCore

@Suite("Removal notices")
struct RemovalNoticeTests {
    @Test func appWithOnlyItself() {
        let notice = RemovalNoticeBuilder.make(appName: "Sketchpad", movedCount: 1, movedBytes: 0)
        #expect(notice?.title == "Moved Sketchpad to the Trash")
        #expect(notice?.body == "")
    }

    @Test func appWithLeftovers() {
        let notice = RemovalNoticeBuilder.make(appName: "Sketchpad", movedCount: 5, movedBytes: 3_000_000)
        #expect(notice?.title == "Moved Sketchpad and 4 more items to the Trash")
        #expect(notice?.body == formattedBytes(3_000_000))
    }

    @Test func appWithOneLeftover() {
        let notice = RemovalNoticeBuilder.make(appName: "Sketchpad", movedCount: 2, movedBytes: 10)
        #expect(notice?.title == "Moved Sketchpad and 1 more item to the Trash")
    }

    @Test func leftoverCleanup() {
        let one = RemovalNoticeBuilder.make(appName: nil, movedCount: 1, movedBytes: 0)
        #expect(one?.title == "Moved 1 item to the Trash")
        let many = RemovalNoticeBuilder.make(appName: "", movedCount: 5, movedBytes: 42)
        #expect(many?.title == "Moved 5 items to the Trash")
        #expect(many?.body == formattedBytes(42))
    }

    @Test func nothingMoved() {
        #expect(RemovalNoticeBuilder.make(appName: "Sketchpad", movedCount: 0, movedBytes: 0) == nil)
    }
}
