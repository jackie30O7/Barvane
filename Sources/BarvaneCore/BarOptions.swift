import CoreGraphics

/// How large the icons in the bar are.
package enum BarIconSize: String, CaseIterable, Sendable {
    case small, regular, large

    package var icon: CGFloat {
        switch self {
        case .small: 20
        case .regular: PanelMetrics.icon
        case .large: 32
        }
    }

    /// With its padding, inside the highlight.
    package var cell: CGFloat { icon + 2 * PanelMetrics.iconPadding }

    /// Large icons wrap earlier, so the bar gets no wider than a small display holds.
    package var columns: Int { self == .large ? 19 : PanelMetrics.columns }
}

/// What a global shortcut does.
package enum ShortcutSlot: String, CaseIterable, Sendable {
    /// Opens or closes the bar.
    case bar
    /// Shows all icons, or hides them again.
    case showAll
}

/// How often icons are opened from the bar. Old habits fade: once one count gets high, all are
/// halved.
package struct UseCounts: Equatable, Sendable {
    package private(set) var counts: [String: Int]
    package static let high = 200

    package init(_ counts: [String: Int] = [:]) {
        // A damaged count is capped, so it can't overflow.
        self.counts = counts.filter { Preferences.isValidBundleID($0.key) && $0.value > 0 }
            .mapValues { min($0, Self.high) }
    }

    package mutating func opened(_ id: String) {
        guard Preferences.isValidBundleID(id) else { return }
        counts[id, default: 0] += 1
        if (counts[id] ?? 0) > Self.high { counts = counts.compactMapValues { $0 > 1 ? $0 / 2 : nil } }
    }

    package subscript(_ id: String) -> Int { counts[id] ?? 0 }
}
