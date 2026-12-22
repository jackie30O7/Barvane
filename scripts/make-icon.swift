// Draws the app icon from plain shapes: swift scripts/make-icon.swift <folder>
// then: iconutil -c icns <folder>/AppIcon.iconset -o Resources/AppIcon.icns
import AppKit

let set = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(
        starting: NSColor(srgbRed: 0.10, green: 0.62, blue: 0.62, alpha: 1),
        ending: NSColor(srgbRed: 0.05, green: 0.30, blue: 0.46, alpha: 1))!.draw(in: tile, angle: -90)
    NSColor.white.set()
    NSBezierPath(roundedRect: NSRect(x: 232, y: 672, width: 560, height: 96), xRadius: 48, yRadius: 48).fill()
    let vane = NSBezierPath()
    vane.lineJoinStyle = .round
    vane.lineWidth = 40
    vane.move(to: NSPoint(x: 512, y: 240))
    vane.line(to: NSPoint(x: 690, y: 570))
    vane.line(to: NSPoint(x: 512, y: 490))
    vane.line(to: NSPoint(x: 334, y: 570))
    vane.close()
    vane.fill()
    vane.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
