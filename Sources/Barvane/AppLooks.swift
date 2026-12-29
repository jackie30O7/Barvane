import AppKit

/// Names and icons of apps, kept while they run. Reading them again asks macOS for each app,
/// and the bar did so twice with every opening.
@MainActor
enum AppLooks {
    struct Look {
        let name: String?
        let icon: NSImage?
    }

    private static var looks: [String: Look] = [:]
    private static let limit = 300

    static func look(of app: NSRunningApplication) -> Look {
        cached("\(app.bundleIdentifier ?? "")#\(app.processIdentifier)") {
            Look(name: app.localizedName, icon: app.icon.map(small))
        }
    }

    /// An app that isn't running, from its file.
    static func look(of bundleID: String, file: URL) -> Look {
        cached(bundleID) {
            let name = (FileManager.default.displayName(atPath: file.path) as NSString).deletingPathExtension
            return Look(name: name, icon: small(NSWorkspace.shared.icon(forFile: file.path)))
        }
    }

    /// Icons follow the appearance, and an app that is updated may get another one.
    static func forget() { looks = [:] }

    /// The largest an icon is drawn, in points. An app's own picture goes up to 1024 pixels in
    /// ten sizes, and all of that would stay in memory.
    private static let side: CGFloat = 32

    private static func small(_ icon: NSImage) -> NSImage {
        let pixels = Int(side) * 2
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return icon }
        let size = NSSize(width: side, height: side)
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return icon }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        // Outside a view's drawing nothing says whether the Mac is dark: some icons ask.
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            icon.draw(in: NSRect(origin: .zero, size: size))
        }
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    private static func cached(_ key: String, _ read: () -> Look) -> Look {
        if let look = looks[key] { return look }
        let look = read()
        // An app that is still starting may have neither yet.
        guard look.name != nil, look.icon != nil else { return look }
        if looks.count >= limit { looks = [:] }
        looks[key] = look
        return look
    }
}
