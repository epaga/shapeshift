// Draws the app icon, a soft blob with a sparkle: swift scripts/icon.swift <output.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// A smooth closed curve through uneven points around the centre (Catmull-Rom as Bézier).
func blob(scale s: CGFloat) -> NSBezierPath {
    let radii: [CGFloat] = [270, 220, 290, 230, 265, 215, 280]
    let points = radii.enumerated().map { i, r in
        let angle = CGFloat(i) / CGFloat(radii.count) * 2 * .pi
        return NSPoint(x: (512 + r * cos(angle)) * s, y: (500 + r * sin(angle)) * s)
    }
    let n = points.count
    func p(_ i: Int) -> NSPoint { points[(i % n + n) % n] }
    let path = NSBezierPath()
    path.move(to: p(0))
    for i in 0..<n {
        let p0 = p(i - 1), p1 = p(i), p2 = p(i + 1), p3 = p(i + 2)
        path.curve(to: p2,
                   controlPoint1: NSPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                   controlPoint2: NSPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
    }
    path.close()
    return path
}

func sparkle(scale s: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4 + .pi / 2
        let radius: CGFloat = i.isMultiple(of: 2) ? 150 : 34
        let point = NSPoint(x: (512 + radius * cos(angle)) * s, y: (500 + radius * sin(angle)) * s)
        i == 0 ? path.move(to: point) : path.line(to: point)
    }
    path.close()
    return path
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024
    let plate = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                             xRadius: 186 * s, yRadius: 186 * s)
    // SmoothTrack navy (#060C3F), a touch lighter at the top.
    NSGradient(colors: [color(0x16207A), color(0x060C3F)])!.draw(in: plate, angle: -90)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 40 * s
    shadow.shadowOffset = NSSize(width: 0, height: -16 * s)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.set()
    NSGradient(colors: [.white, color(0xE0F2FE)])!.draw(in: blob(scale: s), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(colors: [color(0x2563EB), color(0x7C3AED)])!.draw(in: sparkle(scale: s), angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(points).write(to: folder.appending(path: "icon_\(points)x\(points).png"))
    try draw(points * 2).write(to: folder.appending(path: "icon_\(points)x\(points)@2x.png"))
}
