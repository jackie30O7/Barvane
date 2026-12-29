import Foundation

/// "Show this hidden icon while …": the icon is in the menu bar as long as the condition holds.
package struct ShowRule: Hashable, Sendable, Identifiable {
    package enum Condition: Hashable, Sendable {
        case onBattery
        /// On battery with `MacState.lowBattery` or less left.
        case lowBattery
        case running(String)
    }

    package let item: String
    package let condition: Condition

    package init(item: String, condition: Condition) {
        self.item = item
        self.condition = condition
    }

    package var id: Self { self }

    /// The app the rule waits for.
    package var app: String? { if case .running(let id) = condition { id } else { nil } }

    init?(plist: [String: String]) {
        guard let item = plist["item"], Preferences.isValidBundleID(item) else { return nil }
        if let app = plist["app"] {
            guard Preferences.isValidBundleID(app) else { return nil }
            self.init(item: item, condition: .running(app))
        } else if plist["power"] == "battery" {
            self.init(item: item, condition: .onBattery)
        } else if plist["power"] == "low" {
            self.init(item: item, condition: .lowBattery)
        } else {
            // A condition of a later version: never treated as another one.
            return nil
        }
    }

    /// Rules that can't be read are left out, and each one counts once.
    static func list(plist: Any?) -> [ShowRule] {
        var seen: Set<ShowRule> = []
        return (plist as? [Any] ?? []).prefix(Preferences.maxEntries)
            .compactMap { ($0 as? [String: String]).flatMap(ShowRule.init(plist:)) }
            .filter { seen.insert($0).inserted }
    }

    var plist: [String: String] {
        switch condition {
        case .onBattery: ["item": item, "power": "battery"]
        case .lowBattery: ["item": item, "power": "low"]
        case .running(let app): ["item": item, "app": app]
        }
    }
}

/// What the rules look at. Changes arrive as events; nothing is polled.
package struct ShowConditions: Equatable, Sendable {
    package var hasExternalDisplay = false
    package var isOnBattery = false
    package var isLowBattery = false
    package var running: Set<String> = []

    package init(
        hasExternalDisplay: Bool = false, isOnBattery: Bool = false, isLowBattery: Bool = false,
        running: Set<String> = []
    ) {
        self.isLowBattery = isLowBattery
        self.hasExternalDisplay = hasExternalDisplay
        self.isOnBattery = isOnBattery
        self.running = running
    }

    /// The hidden icons that belong in the menu bar right now. A rule is about one icon, so it
    /// also shows one that is always hidden; the display setting shows only the bar's.
    package func shown(
        hidden: Set<String>, never: Set<String>, rules: [ShowRule], showsOnExternalDisplay: Bool
    ) -> Set<String> {
        var shown: Set<String> = []
        if showsOnExternalDisplay, hasExternalDisplay { shown = hidden.subtracting(never) }
        for rule in rules where hidden.contains(rule.item) && holds(rule.condition) { shown.insert(rule.item) }
        return shown
    }

    private func holds(_ condition: ShowRule.Condition) -> Bool {
        switch condition {
        case .onBattery: isOnBattery
        case .lowBattery: isLowBattery
        case .running(let app): running.contains(app)
        }
    }
}
