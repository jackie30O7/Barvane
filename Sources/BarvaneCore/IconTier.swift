import CoreGraphics

/// Where an app's menu bar icon lives, as the three rows of the settings window.
package enum IconTier: String, CaseIterable, Sendable {
    /// Always in the menu bar.
    case shown
    /// In the bar under the Barvane icon.
    case bar
    /// Neither in the menu bar nor in Barvane's bar.
    case never

    /// `hidden` holds every app switched off in the menu bar; `never` those of them the bar
    /// leaves out. An app in `never` alone is one the user switched back on: it is shown.
    package static func of(_ id: String, hidden: Set<String>, never: Set<String>) -> IconTier {
        guard hidden.contains(id) else { return .shown }
        return never.contains(id) ? .never : .bar
    }

    /// The order after dropping `id` in front of `target`, or behind the rest without one.
    package static func order(_ ids: [String], placing id: String, before target: String?) -> [String] {
        guard id != target else { return ids }
        var next = ids.filter { $0 != id }
        next.insert(id, at: target.flatMap(next.firstIndex(of:)) ?? next.endIndex)
        return next
    }
}

/// Keeps the Barvane icon right of every other app's icon, next to Control Center, where
/// macOS folds it away last.
///
/// macOS reads the saved position of an icon only the first time it meets the icon's name;
/// from then on it goes by its own record. So Barvane takes a new name when its icon is not
/// where it belongs.
package enum IconPlace {
    /// Points from the right edge. 0 counts as "not set" (macOS 27.0.1).
    package static let position: Double = 1
    package static let maxMoves = 3

    package static func name(_ generation: Int) -> String { "BarvaneRight\(generation)" }
    package static func positionKey(_ name: String) -> String { "NSStatusItem Preferred Position \(name)" }

    /// - Parameter others: the left edges of the other apps' icons in the menu bar.
    package static func needsMove(own: CGFloat?, others: [CGFloat], moves: Int) -> Bool {
        guard let own, moves < maxMoves else { return false }
        return others.contains { $0 > own }
    }
}
