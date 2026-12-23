import AppKit

/// Barvane's menu bar icon: the style the user picked, or by default a bar with a vane (an arrow) under it. The vane points down
/// while the panel is open and to the side while it is closed. A template image, so macOS
/// colours it for light and dark menu bars. No animation and no timer.
@MainActor
final class VaneIcon {
    private weak var button: NSStatusBarButton?
    private var picked: NSImage?
    private var isOpen = false

    init(button: NSStatusBarButton, picked: NSImage?) {
        self.button = button
        self.picked = picked
        face(false)
    }

    func pick(_ image: NSImage?) {
        picked = image
        face(isOpen)
    }

    func face(_ isOpen: Bool) {
        self.isOpen = isOpen
        button?.image = picked ?? (isOpen ? Self.open : Self.closed)
    }

    static let closed = image(isOpen: false)
    private static let open = image(isOpen: true)

    private static func image(isOpen: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            NSBezierPath(roundedRect: NSRect(x: 2, y: 13, width: 14, height: 2.5), xRadius: 1.25, yRadius: 1.25).fill()
            let vane = NSBezierPath()
            vane.lineJoinStyle = .round
            vane.lineWidth = 1.2
            if isOpen {
                vane.move(to: NSPoint(x: 9, y: 2.5))
                vane.line(to: NSPoint(x: 13.5, y: 10))
                vane.line(to: NSPoint(x: 9, y: 8.2))
                vane.line(to: NSPoint(x: 4.5, y: 10))
            } else {
                vane.move(to: NSPoint(x: 3, y: 6.2))
                vane.line(to: NSPoint(x: 13.5, y: 10.4))
                vane.line(to: NSPoint(x: 11, y: 6.2))
                vane.line(to: NSPoint(x: 13.5, y: 2))
            }
            vane.close()
            vane.fill()
            vane.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Barvane"
        return image
    }
}
