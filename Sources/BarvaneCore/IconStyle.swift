/// What Barvane's own menu bar icon looks like.
package enum IconStyle: String, CaseIterable, Sendable {
    case vane, chevron, dots, circle, grid, tray, star
    /// An image the user picked.
    case custom

    package static let maxImageBytes = 200_000

    /// The SF Symbol; nil for the icon Barvane draws itself and for the user's image.
    package var symbol: String? {
        switch self {
        case .vane, .custom: nil
        case .chevron: "chevron.down"
        case .dots: "ellipsis"
        case .circle: "circle.fill"
        case .grid: "square.grid.2x2.fill"
        case .tray: "tray.fill"
        case .star: "star.fill"
        }
    }

    /// Whether an image is a one-colour shape on a clear background. macOS then colours it for
    /// light and dark menu bars; anything else keeps its own colours.
    /// - Parameter rgba: 4 bytes a pixel, premultiplied.
    package static func isShape(rgba: [UInt8]) -> Bool {
        var clear = 0
        var visible = 0
        var darkest = 1.0
        var brightest = 0.0
        for i in stride(from: 0, to: rgba.count - 3, by: 4) {
            let alpha = Double(rgba[i + 3])
            if alpha < 13 { clear += 1 }
            guard alpha > 127 else { continue }
            visible += 1
            let channels = (0..<3).map { min(1, Double(rgba[i + $0]) / alpha) }
            let low = channels.min() ?? 0
            let high = channels.max() ?? 0
            if high - low > 0.12 { return false }
            darkest = min(darkest, low)
            brightest = max(brightest, high)
        }
        return visible > 0 && clear * 20 >= rgba.count / 4 && brightest - darkest < 0.25
    }
}
