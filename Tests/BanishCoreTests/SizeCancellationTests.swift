import Testing
import Foundation
@testable import BanishCore

@Suite("Size measurement cancellation")
struct SizeCancellationTests {
    private func makeFolder() throws -> URL {
        let home = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("banish-size-cancel-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 4096)
            .write(to: home.appendingPathComponent("file"))
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("nested"), withIntermediateDirectories: true)
        try Data(repeating: 3, count: 2048)
            .write(to: home.appendingPathComponent("nested/leaf"))
        return home
    }

    @Test("A cancelled task never starts measuring")
    func cancelledTaskDoesNotMeasure() async throws {
        let folder = try makeFolder(); defer { try? FileManager.default.removeItem(at: folder) }

        let task = Task<Int64, Error> {
            // A cancelled sleep returns at once, so measure is reached already cancelled.
            try? await Task.sleep(nanoseconds: 50_000_000)
            return try SizeCalculator.measure(folder)
        }
        task.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
    }

    @Test("A cancelled pass reports no sizes and still finishes")
    func cancelledPassReportsNothing() async throws {
        let folder = try makeFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        let urls = [folder, folder.appendingPathComponent("nested"),
                    folder.appendingPathComponent("file")]

        final class Counter: @unchecked Sendable { var value = 0 }
        let counter = Counter()
        let task = Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            await SizeCalculator.measureEach(urls, limit: 2) { _, _ in
                counter.value += 1
            }
            return counter.value
        }
        task.cancel()

        #expect(await task.value == 0)
    }

    @Test("A normal pass measures every url once")
    func normalPass() async throws {
        let folder = try makeFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        let urls = [folder, folder.appendingPathComponent("file")]

        final class Collected: @unchecked Sendable { var values: [Int: Int64?] = [:] }
        let collected = Collected()
        await SizeCalculator.measureEach(urls, limit: 2) { index, size in
            collected.values[index] = size
        }

        #expect(collected.values.count == 2)
        #expect((collected.values[0] ?? nil) != nil)
        #expect((collected.values[1] ?? nil) != nil)
    }
}
