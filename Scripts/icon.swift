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
        roundedRect: NSRect(x: 76, y: 76, width: 872, height: 872),
        xRadius: 196,
        yRadius: 196
    )
    NSGradient(starting: color(0.08, 0.23, 0.68), ending: color(0.38, 0.64, 0.96))?
        .draw(in: tile, angle: 82)
    NSGradient(starting: color(0.77, 0.91, 1, alpha: 0.55), ending: color(0.77, 0.91, 1, alpha: 0))?
        .draw(in: tile, relativeCenterPosition: NSPoint(x: -0.60, y: 0.65))
    color(0.88, 0.95, 1, alpha: 0.49).setStroke()
    tile.lineWidth = 8
    tile.stroke()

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
    returnArrow.lineWidth = 81
    returnArrow.lineCapStyle = .round
    returnArrow.lineJoinStyle = .round
    let shadow = NSShadow()
    shadow.shadowColor = color(0.04, 0.12, 0.39, alpha: 0.36)
    shadow.shadowOffset = NSSize(width: 0, height: -15)
    shadow.shadowBlurRadius = 28
    shadow.set()
    color(0.95, 0.98, 1).setStroke()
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
