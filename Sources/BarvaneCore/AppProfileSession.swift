import Foundation

/// A profile in use because its app is open, and the way back to the user's own groups.
package struct AppProfileSession: Equatable, Sendable {
    package var name: String
    /// The groups from before the app opened.
    package var before: IconLayout
    /// Every icon right after the profile was applied. What differs later, the user changed.
    package let applied: IconLayout

    package init(name: String, before: IconLayout, applied: IconLayout) {
        self.name = name
        self.before = before
        self.applied = applied
    }

    /// The groups to go back to: those from before, with what the user moved in the meantime
    /// where they moved it.
    package func restored(now: IconLayout) -> IconLayout {
        var hidden = before.bar.union(before.never)
        var never = before.never
        for id in now.order where now.group(of: id) != applied.group(of: id) {
            // An icon that nobody knew before is not a change to undo or keep: it stays as it is.
            guard applied.order.contains(id) || before.order.contains(id) else { continue }
            hidden.remove(id)
            never.remove(id)
            switch now.group(of: id) {
            case .bar: hidden.insert(id)
            case .never:
                hidden.insert(id)
                never.insert(id)
            case .shown: break
            }
        }
        // Also the icons only the profile knew: unless the user moved them, they go back to showing.
        return IconLayout(order: before.order + applied.order, hidden: hidden, never: never)
    }

    /// Another profile's turn came while this one is in use: its groups are the ones to go back to.
    /// Icons it doesn't know keep the group they had before.
    package mutating func goBack(to layout: IconLayout) {
        let next = layout.applied(hidden: before.bar.union(before.never), never: before.never)
        before = IconLayout(order: layout.order + before.order, hidden: next.hidden, never: next.never)
    }

    init?(plist: Any?) {
        guard let saved = plist as? [String: Any], let name = saved["name"] as? String,
            let before = IconLayout(plist: saved["before"]), let applied = IconLayout(plist: saved["applied"])
        else { return nil }
        self.init(name: name, before: before, applied: applied)
    }

    var plist: [String: Any] { ["name": name, "before": before.plist, "applied": applied.plist] }
}
