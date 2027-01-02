import CoreGraphics
import Foundation

/// One measured folder or file that can be drawn on the Space Map.
public struct SpaceMapItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var bytes: Int64
    public var category: Category

    public init(id: String, name: String, bytes: Int64, category: Category) {
        self.id = id
        self.name = name
        self.bytes = bytes
        self.category = category
    }
}

/// A rectangle inside the map bounds, in the same coordinate space as the bounds.
public struct SpaceMapTile: Identifiable, Equatable, Sendable {
    public var id: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// Read-only layout for the Space Map. Squares are sized by bytes, using a
/// squarified treemap so no tile is a sliver when it can be avoided.
public enum SpaceMap {
    /// Deterministic: the same items and bounds always give the same tiles.
    /// Items with zero or negative bytes are dropped; every tile lies inside
    /// `bounds`, tiles do not overlap, and area is proportional to bytes.
    public static func layout(items: [SpaceMapItem], in bounds: CGRect) -> [SpaceMapTile] {
        let positive = items.filter { $0.bytes > 0 }
        guard !positive.isEmpty, bounds.width > 0, bounds.height > 0 else { return [] }

        let sorted = positive.sorted { left, right in
            if left.bytes != right.bytes { return left.bytes > right.bytes }
            let byName = left.name.localizedCaseInsensitiveCompare(right.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return left.id < right.id
        }

        let totalBytes = sorted.reduce(0.0) { $0 + Double($1.bytes) }
        let totalArea = Double(bounds.width) * Double(bounds.height)
        let scale = totalArea / totalBytes

        var freeX = Double(bounds.minX)
        var freeY = Double(bounds.minY)
        var freeWidth = Double(bounds.width)
        var freeHeight = Double(bounds.height)
        var index = 0
        var tiles: [SpaceMapTile] = []

        while index < sorted.count, freeWidth > 0, freeHeight > 0 {
            let side = min(freeWidth, freeHeight)
            var row = [sorted[index]]
            var areas = [Double(sorted[index].bytes) * scale]
            var rowArea = areas[0]
            var worstValue = worst(areas, sum: rowArea, side: side)
            index += 1

            while index < sorted.count {
                let area = Double(sorted[index].bytes) * scale
                let candidate = worst(areas + [area], sum: rowArea + area, side: side)
                guard candidate <= worstValue else { break }
                row.append(sorted[index])
                areas.append(area)
                rowArea += area
                worstValue = candidate
                index += 1
            }

            let column = freeWidth >= freeHeight
            let thickness = column ? rowArea / freeHeight : rowArea / freeWidth
            var offset = column ? freeY : freeX
            let end = column ? freeY + freeHeight : freeX + freeWidth

            for (position, item) in row.enumerated() {
                let length = position == row.count - 1 ? end - offset : areas[position] / thickness
                let (x, y, width, height): (Double, Double, Double, Double) = column
                    ? (freeX, offset, thickness, length)
                    : (offset, freeY, length, thickness)
                tiles.append(SpaceMapTile(id: item.id, x: x, y: y, width: width, height: height))
                offset += length
            }

            if column {
                freeX += thickness
                freeWidth = max(0, freeWidth - thickness)
            } else {
                freeY += thickness
                freeHeight = max(0, freeHeight - thickness)
            }
        }

        return tiles
    }

    /// Largest ratio of a row item's long side to its short side.
    private static func worst(_ areas: [Double], sum: Double, side: Double) -> Double {
        guard let largest = areas.max(), let smallest = areas.min(),
              sum > 0, side > 0, smallest > 0 else { return .infinity }
        let sideSquared = side * side
        return max(
            sideSquared * largest / (sum * sum),
            (sum * sum) / (sideSquared * smallest)
        )
    }
}
