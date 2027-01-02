import Testing
import Foundation
@testable import BanishCore

@Suite("Space map treemap")
struct SpaceMapTests {
    private func item(_ name: String, _ bytes: Int64, category: BanishCore.Category = .cache) -> SpaceMapItem {
        SpaceMapItem(id: name, name: name, bytes: bytes, category: category)
    }

    private func area(_ rect: CGRect) -> Double { Double(rect.width * rect.height) }

    @Test("Tiles cover the bounds in proportion to bytes without overlapping")
    func proportional() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 500)
        let items = [item("a", 500), item("b", 250), item("c", 150), item("d", 100)]
        let tiles = SpaceMap.layout(items: items, in: bounds)

        #expect(tiles.count == 4)
        #expect(Set(tiles.map(\.id)) == ["a", "b", "c", "d"])
        let whole = area(bounds)
        let total = 1000.0
        for tile in tiles {
            #expect(tile.rect.minX >= -1e-6 && tile.rect.minY >= -1e-6)
            #expect(tile.rect.maxX <= bounds.maxX + 1e-6 && tile.rect.maxY <= bounds.maxY + 1e-6)
            let bytes = Double(items.first { $0.id == tile.id }!.bytes)
            let expected = bytes / total * whole
            #expect(abs(area(tile.rect) - expected) / expected < 1e-6)
        }
        let sum = tiles.reduce(0.0) { $0 + area($1.rect) }
        #expect(abs(sum - whole) < 1e-6)
        for i in tiles.indices {
            for j in tiles.indices where j > i {
                let overlap = tiles[i].rect.intersection(tiles[j].rect)
                #expect(overlap.isNull || area(overlap) < 1e-6)
            }
        }
    }

    @Test("Largest item is placed first and takes its full proportional area")
    func firstIsLargest() {
        let bounds = CGRect(x: 10, y: 20, width: 300, height: 200)
        let tiles = SpaceMap.layout(items: [item("small", 10), item("big", 90)], in: bounds)
        #expect(tiles.first?.id == "big")
        let expected = area(bounds) * 0.9
        #expect(abs(area(tiles[0].rect) - expected) < 1e-6)
    }

    @Test("Zero and negative weights are ignored; empty input and empty bounds give no tiles")
    func edgeCases() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(SpaceMap.layout(items: [], in: bounds).isEmpty)
        #expect(SpaceMap.layout(items: [item("zero", 0), item("neg", -5)], in: bounds).isEmpty)
        #expect(SpaceMap.layout(items: [item("a", 10)], in: .zero).isEmpty)
        let single = SpaceMap.layout(items: [item("only", 42)], in: bounds)
        #expect(single.count == 1)
        #expect(abs(area(single[0].rect) - 10_000) < 1e-6)
    }

    @Test("Layout is deterministic and breaks ties by name")
    func deterministic() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let items = [
            SpaceMapItem(id: "2", name: "beta", bytes: 50, category: .cache),
            SpaceMapItem(id: "1", name: "alpha", bytes: 50, category: .logs),
            SpaceMapItem(id: "3", name: "gamma", bytes: 100, category: .support)
        ]
        let first = SpaceMap.layout(items: items, in: bounds)
        let second = SpaceMap.layout(items: items.reversed(), in: bounds)
        #expect(first == second)
        #expect(first.map(\.id) == ["3", "1", "2"])
    }
}
