import Foundation

/// Which group every icon is in, and their order: what a profile and an exported file keep.
package struct IconLayout: Equatable, Sendable {
    package let bar: Set<String>
    package let never: Set<String>
    /// Every icon the layout knows, also those that are always shown. Icons that came later
    /// are not in it and stay where they are.
    package let order: [String]

    package init(order: [String], hidden: Set<String>, never: Set<String>) {
        var seen: Set<String> = []
        let all = (order + hidden.sorted()).filter { Preferences.isValidBundleID($0) && seen.insert($0).inserted }
        self.order = Array(all.prefix(Preferences.maxEntries))
        let known = Set(self.order)
        self.never = hidden.intersection(never).intersection(known)
        bar = hidden.subtracting(never).intersection(known)
    }

    package func group(of id: String) -> IconTier { never.contains(id) ? .never : bar.contains(id) ? .bar : .shown }

    /// The groups after switching to this layout.
    package func applied(hidden: Set<String>, never old: Set<String>) -> (hidden: Set<String>, never: Set<String>) {
        let known = Set(order)
        let next = hidden.subtracting(known).union(bar).union(never)
        return (next, old.subtracting(known).union(never).intersection(next))
    }

    /// Whether every icon the layout knows is in its group right now.
    package func matches(hidden: Set<String>, never old: Set<String>) -> Bool {
        applied(hidden: hidden, never: old) == (hidden, old.intersection(hidden))
    }

    package func mapped(_ row: (String) -> String) -> IconLayout {
        IconLayout(
            order: order.map(row), hidden: Set(bar.map(row)).union(never.map(row)), never: Set(never.map(row)))
    }

    /// Apps that share one switch go together: a member the layout doesn't know joins the others.
    package func expanded(groups: [Set<String>]) -> IconLayout {
        let known = Set(order)
        var next = order
        var hidden = bar.union(never)
        var never = never
        for group in groups where !group.isDisjoint(with: known) {
            next += group.subtracting(known).sorted()
            if !group.isDisjoint(with: never) { never.formUnion(group) }
            if !group.isDisjoint(with: hidden) { hidden.formUnion(group) }
        }
        return IconLayout(order: next, hidden: hidden, never: never)
    }

    init?(plist: Any?) {
        guard let lists = plist as? [String: Any] else { return nil }
        func ids(_ key: String) -> [String] { (lists[key] as? [Any] ?? []).compactMap { $0 as? String } }
        let never = Set(ids("never"))
        self.init(order: ids("order"), hidden: never.union(ids("bar")), never: never)
    }

    var plist: [String: [String]] { ["order": order, "bar": bar.sorted(), "never": never.sorted()] }
}

/// A named layout to switch to.
package struct Profile: Equatable, Sendable, Identifiable {
    package static let maxNameLength = 40
    package static let maxCount = 50

    package let name: String
    package let layout: IconLayout
    /// When Barvane switches to it by itself; nil: only when the user does.
    package var trigger: ProfileTrigger?
    /// In use while this app is open; the groups from before come back when it quits.
    package var app: String?
    package var id: String { name }

    package init?(name: String, layout: IconLayout, trigger: ProfileTrigger? = nil, app: String? = nil) {
        guard let name = Self.clean(name) else { return nil }
        self.name = name
        self.layout = layout
        self.trigger = trigger
        self.app = app.flatMap { Preferences.isValidBundleID($0) ? $0 : nil }
    }

    package static func clean(_ name: String) -> String? {
        let name = name.components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength)
        return name.isEmpty ? nil : String(name)
    }

    /// "work" and "Work" are one profile.
    package func isNamed(_ other: String) -> Bool {
        Self.clean(other).map { name.compare($0, options: .caseInsensitive) == .orderedSame } ?? false
    }

    /// Adds a profile, or replaces the one of that name in its place.
    package static func saving(_ profile: Profile, in profiles: [Profile]) -> [Profile] {
        var next = profiles
        if let index = next.firstIndex(where: { $0.isNamed(profile.name) }) {
            next[index] = profile
        } else if next.count < maxCount {
            next.append(profile)
        }
        return next
    }

    /// One profile a trigger: the others with the same one lose it.
    package static func setting(_ trigger: ProfileTrigger?, of name: String, in profiles: [Profile]) -> [Profile] {
        profiles.map { profile in
            var profile = profile
            if profile.isNamed(name) {
                profile.trigger = trigger
            } else if trigger != nil, profile.trigger == trigger {
                profile.trigger = nil
            }
            return profile
        }
    }

    /// Gives a profile another name in its place; nil when there is none, or another has it.
    package static func renaming(_ old: String, to new: String, in profiles: [Profile]) -> [Profile]? {
        guard let name = clean(new), let index = profiles.firstIndex(where: { $0.name == old }),
            !profiles.contains(where: { $0.name != old && $0.isNamed(name) }),
            let renamed = Profile(
                name: name, layout: profiles[index].layout, trigger: profiles[index].trigger, app: profiles[index].app)
        else { return nil }
        var next = profiles
        next[index] = renamed
        return next
    }

    /// The first profile, in the user's order, whose app is open.
    package static func forApps(_ running: Set<String>, in profiles: [Profile]) -> Profile? {
        profiles.first { $0.app.map(running.contains) ?? false }
    }

    static func list(plist: Any?) -> [Profile] {
        (plist as? [Any] ?? []).prefix(maxCount).reduce(into: []) { profiles, entry in
            guard let entry = entry as? [String: Any], let name = entry["name"] as? String,
                let layout = IconLayout(plist: entry["layout"]),
                let profile = Profile(
                    name: name, layout: layout,
                    trigger: (entry["when"] as? String).flatMap(ProfileTrigger.init(rawValue:)),
                    app: entry["app"] as? String)
            else { return }
            var single = profile
            // One profile a trigger, as in the settings: the first keeps it.
            if single.trigger != nil, profiles.contains(where: { $0.trigger == single.trigger && !$0.isNamed(name) }) {
                single.trigger = nil
            }
            profiles = saving(single, in: profiles)
        }
    }

    var plist: [String: Any] {
        var plist: [String: Any] = ["name": name, "layout": layout.plist]
        plist["when"] = trigger?.rawValue
        plist["app"] = app
        return plist
    }
}
