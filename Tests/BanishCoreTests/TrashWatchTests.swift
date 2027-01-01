import Testing
import Foundation
@testable import BanishCore

@Suite("Trash watcher")
struct TrashWatchTests {
    private func makeHome() -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        let home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-trash-test-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    @Test("Only app bundles directly in the Trash are considered")
    func appNames() throws {
        let home = makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let trash = home.appendingPathComponent(".Trash")
        try FileManager.default.createDirectory(
            at: trash.appendingPathComponent("Old.app"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: trash.appendingPathComponent(".hidden.app"), withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: trash.appendingPathComponent("Notes.txt"))
        try FileManager.default.createDirectory(
            at: trash.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: trash.appendingPathComponent("Loud.APP"), withIntermediateDirectories: true)

        #expect(TrashWatch.appNames(in: trash) == ["Old.app", "Loud.APP"])
        #expect(TrashWatch.appNames(in: home.appendingPathComponent("missing")).isEmpty)
    }

    @Test("Only apps that just appeared and Banish did not put there are reported")
    func arrivals() {
        #expect(TrashWatch.arrived(
            current: ["Old.app", "New.app", "Own.app"],
            previous: ["Old.app"], own: ["Own.app"]) == ["New.app"])

        #expect(TrashWatch.arrived(current: ["A.app"], previous: [], own: ["A.app"]).isEmpty)
        #expect(TrashWatch.arrived(current: ["A.app"], previous: ["A.app"], own: []).isEmpty)
        #expect(TrashWatch.arrived(current: [], previous: [], own: []).isEmpty)
        #expect(TrashWatch.arrived(
            current: ["Z.app", "B.app"], previous: [], own: []) == ["B.app", "Z.app"])
    }
}
