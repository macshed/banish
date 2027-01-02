import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fatalError("Specify an iconset directory.")
}

let output = URL(
    fileURLWithPath: CommandLine.arguments[1],
    isDirectory: true
)

func generateIcon(pixels: Int, filename: String) throws {
    let s = CGFloat(pixels)

    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Unable to create icon bitmap.")
    }

    bitmap.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()

    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Unable to create icon context.")
    }

    NSGraphicsContext.current = context

    // Work in a single coordinate system so the Dock icon and favicon match.
    let scale = NSAffineTransform()
    scale.scale(by: s / 1024)
    scale.concat()

    func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    let tile = NSBezierPath(
        roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864),
        xRadius: 194,
        yRadius: 194
    )
    NSGradient(starting: color(0.06, 0.11, 0.12), ending: color(0.19, 0.29, 0.30))?
        .draw(in: tile, angle: 90)
    color(0.76, 0.90, 0.89, alpha: 0.32).setStroke()
    tile.lineWidth = 10
    tile.stroke()

    let plate = NSBezierPath(
        roundedRect: NSRect(x: 180, y: 180, width: 664, height: 664),
        xRadius: 143,
        yRadius: 143
    )
    NSGradient(starting: color(0.94, 0.42, 0.23), ending: color(1, 0.79, 0.63))?
        .draw(in: plate, angle: 90)
    color(1, 0.92, 0.84, alpha: 0.66).setStroke()
    plate.lineWidth = 9
    plate.stroke()

    let returnArrow = NSBezierPath()
    returnArrow.move(to: NSPoint(x: 330, y: 567))
    returnArrow.line(to: NSPoint(x: 562, y: 567))
    returnArrow.curve(
        to: NSPoint(x: 562, y: 350),
        controlPoint1: NSPoint(x: 712, y: 567),
        controlPoint2: NSPoint(x: 712, y: 350)
    )
    returnArrow.line(to: NSPoint(x: 494, y: 350))
    returnArrow.move(to: NSPoint(x: 425, y: 662))
    returnArrow.line(to: NSPoint(x: 330, y: 567))
    returnArrow.line(to: NSPoint(x: 425, y: 472))
    returnArrow.lineWidth = 67
    returnArrow.lineCapStyle = .round
    returnArrow.lineJoinStyle = .round
    color(0.17, 0.10, 0.08).setStroke()
    returnArrow.stroke()

    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(
        using: .png,
        properties: [:]
    ) else {
        fatalError("Unable to encode icon.")
    }

    try data.write(to: output.appendingPathComponent(filename))
}

for points in [16, 32, 128, 256, 512] {
    try generateIcon(
        pixels: points,
        filename: "icon_\(points)x\(points).png"
    )

    try generateIcon(
        pixels: points * 2,
        filename: "icon_\(points)x\(points)@2x.png"
    )
}
