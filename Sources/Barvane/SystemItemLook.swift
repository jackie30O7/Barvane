import AppKit
import BarvaneCore

extension SystemItem {
    /// As macOS names it in System Settings.
    var name: String {
        switch id {
        case "com.apple.menuextra.wifi": String(localized: "Wi-Fi")
        case "com.apple.menuextra.bluetooth": String(localized: "Bluetooth")
        case "com.apple.menuextra.battery": String(localized: "Battery")
        case "com.apple.menuextra.sound": String(localized: "Sound")
        case "com.apple.menuextra.focusmode": String(localized: "Focus")
        case "com.apple.menuextra.now-playing": String(localized: "Now Playing")
        case "com.apple.menuextra.airdrop": "AirDrop"
        case "com.apple.menuextra.screen-mirroring": String(localized: "Screen Mirroring")
        case "com.apple.menuextra.display": String(localized: "Display")
        case "com.apple.menuextra.user": String(localized: "Fast User Switching")
        case "com.apple.menuextra.timer": String(localized: "Timer")
        case "com.apple.menuextra.TimeMachine": "Time Machine"
        case "com.apple.menuextra.vpn": "VPN"
        case "com.apple.campo": "Spotlight"
        case "com.apple.TextInputMenuAgent": String(localized: "Text Input")
        default: id
        }
    }

    /// The symbol in white on grey, like the pages of System Settings, so it reads as an icon
    /// next to the apps' own.
    @MainActor var icon: NSImage {
        if let icon = Self.icons[id] { return icon }
        let icon = drawnIcon
        Self.icons[id] = icon
        return icon
    }

    /// The bar and the settings ask again with every change of their lists.
    @MainActor private static var icons: [String: NSImage] = [:]

    private var drawnIcon: NSImage {
        let side: CGFloat = 64
        let symbol = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(
                .init(pointSize: 30, weight: .medium).applying(.init(paletteColors: [.white])))
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            // App icons keep the same margin inside their picture.
            NSColor.systemGray.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 6), xRadius: 12, yRadius: 12).fill()
            guard let symbol else { return true }
            let scale = min(1, 38 / max(symbol.size.width, symbol.size.height))
            let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            symbol.draw(
                in: NSRect(
                    x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width,
                    height: size.height))
            return true
        }
    }
}
