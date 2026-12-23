import AppKit
import BarvaneCore

extension IconStyle {
    static let side: CGFloat = 18

    /// The menu bar image; nil for `.vane`, which `VaneIcon` draws, and for a missing image.
    func image(custom: Data?) -> NSImage? {
        switch self {
        case .vane: return nil
        case .custom: return custom.flatMap(Self.image(png:))
        default:
            let image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: "Barvane") }
            return image?.withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        }
    }

    /// Any image file as a PNG of 36×36 pixels, which is all the menu bar shows.
    static func png(from file: URL) -> Data? {
        guard let source = NSImage(contentsOf: file), source.size.width > 0, source.size.height > 0,
            let bitmap = bitmap()
        else { return nil }
        let scale = min(side / source.size.width, side / source.size.height)
        let size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(
            in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        return bitmap.representation(using: .png, properties: [:]).flatMap {
            $0.count <= maxImageBytes ? $0 : nil
        }
    }

    private static func bitmap() -> NSBitmapImageRep? {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(side) * 2, pixelsHigh: Int(side) * 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: Int(side) * 8, bitsPerPixel: 32)
        bitmap?.size = NSSize(width: side, height: side)
        return bitmap
    }

    private static func image(png: Data) -> NSImage? {
        // Drawn again rather than trusted: an imported file may hold an image of any size.
        guard let source = NSImage(data: png), let bitmap = bitmap() else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        source.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        image.accessibilityDescription = "Barvane"
        if let pixels = bitmap.bitmapData {
            let bytes = [UInt8](UnsafeBufferPointer(start: pixels, count: bitmap.bytesPerRow * bitmap.pixelsHigh))
            image.isTemplate = isShape(rgba: bytes)
        }
        return image
    }
}
