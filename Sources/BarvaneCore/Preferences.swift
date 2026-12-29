import Foundation

@MainActor
package final class Preferences {

    package enum Key {
        package static let hidden = "hiddenBundleIDs"
        package static let neverShown = "neverShownBundleIDs"
        package static let iconGeneration = "iconPlaceGeneration"
        package static let askedForList = "askedForMenuBarList"
        package static let known = "knownBundleIDs"
        package static let hideNewApps = "hideNewApps"
        package static let preferredMethods = "preferredPressMethods"
        package static let opensOnlyShown = "opensOnlyShown"
        package static let appOrder = "appOrder"
        package static let showsNotRunningApps = "showsNotRunningApps"
        package static let iconless = "iconlessBundleIDs"
        package static let hotkey = "hotkey"
        package static let lastAccessRelaunch = "lastAccessRelaunch"
        /// Entry key → `SwitchState` raw value: the switches Barvane turned off.
        package static let switchLedger = "switchedOffEntries"
        package static let listBookmark = "allowListBookmark"
        package static let hiddenSystemItems = "hiddenSystemItems"
        /// Icon → [value to put back, value Barvane wrote].
        package static let systemSwitchRecords = "systemSwitchRecords"
        package static let showsOnExternalDisplay = "showsOnExternalDisplay"
        package static let showRules = "showRules"
        package static let profiles = "profiles"
        package static let opensOnHover = "opensOnHover"
        package static let hideNewAppsAlways = "hideNewAppsAlways"
        package static let searchesNeverShown = "searchesNeverShown"
        package static let checksForUpdates = "checksForUpdates"
        package static let showsNames = "showsNames"
        package static let appProfile = "appProfile"
        package static let leftAppProfiles = "leftAppProfiles"
        package static let sortsByUse = "sortsByUse"
        package static let useCounts = "useCounts"
        package static let barIconSize = "barIconSize"
        package static let showAllHotkey = "showAllHotkey"
        package static let hidesAgain = "hidesAgain"
        package static let lastSetup = "lastDisplayAndPower"
        package static let iconStyle = "iconStyle"
        package static let iconImage = "iconImage"
    }

    /// Upper bounds so a corrupted or hand-edited plist cannot blow up memory or the
    /// number of switches Barvane turns off.
    package nonisolated static let maxEntries = 5_000
    nonisolated static let maxIDLength = 255

    private let defaults: UserDefaults

    /// Writes the settings to disk and reports whether that worked. The ledger is flushed
    /// before every write to the list. Tests replace it to simulate a failing disk.
    package var synchronize: @MainActor () -> Bool

    /// - Parameter domain: the defaults domain `defaults` reads, so it can be flushed; nil
    ///   for `.standard` means the app's own.
    package init(defaults: UserDefaults = .standard, domain: String? = nil) {
        self.defaults = defaults
        let domain = domain ?? (defaults === UserDefaults.standard ? Bundle.main.bundleIdentifier : nil)
        synchronize = { domain.map { CFPreferencesAppSynchronize($0 as CFString) } ?? true }
    }

    package var hidden: Set<String> {
        get { readSet(Key.hidden) }
        set { writeSet(newValue, Key.hidden) }
    }

    /// Hidden apps that Barvane's bar leaves out as well (`IconTier.never`).
    package var neverShown: Set<String> {
        get { readSet(Key.neverShown) }
        set { writeSet(newValue, Key.neverShown) }
    }

    /// macOS's own icons the user hid; kept apart from the apps, which the list switches.
    package var hiddenSystemItems: Set<String> {
        get { readSet(Key.hiddenSystemItems).filter { SystemItems.item($0) != nil } }
        set { writeSet(newValue, Key.hiddenSystemItems) }
    }

    package var systemSwitchRecords: [String: SystemSwitchRecord] {
        get {
            (defaults.dictionary(forKey: Key.systemSwitchRecords) ?? [:]).reduce(into: [:]) { records, entry in
                guard SystemItems.item(entry.key) != nil, let values = entry.value as? [Int], values.count == 2
                else { return }
                records[entry.key] = SystemSwitchRecord(original: values[0], written: values[1])
            }
        }
        set {
            guard !newValue.isEmpty else { return defaults.removeObject(forKey: Key.systemSwitchRecords) }
            defaults.set(newValue.mapValues { [$0.original, $0.written] }, forKey: Key.systemSwitchRecords)
        }
    }

    /// The bar's icons show in the menu bar while an external display is connected. Off by default.
    package var showsOnExternalDisplay: Bool {
        get { defaults.bool(forKey: Key.showsOnExternalDisplay) }
        set { defaults.set(newValue, forKey: Key.showsOnExternalDisplay) }
    }

    /// None by default. Rules that can't be read are left out.
    package var showRules: [ShowRule] {
        get { ShowRule.list(plist: defaults.array(forKey: Key.showRules)) }
        set { defaults.set(newValue.map(\.plist), forKey: Key.showRules) }
    }

    package var profiles: [Profile] {
        get { Profile.list(plist: defaults.array(forKey: Key.profiles)) }
        set { defaults.set(newValue.map(\.plist), forKey: Key.profiles) }
    }

    /// The bar opens when the pointer rests on the Barvane icon. Off by default.
    package var opensOnHover: Bool {
        get { defaults.bool(forKey: Key.opensOnHover) }
        set { defaults.set(newValue, forKey: Key.opensOnHover) }
    }

    /// Looks for a new version once a day. Off by default.
    package var checksForUpdates: Bool {
        get { defaults.bool(forKey: Key.checksForUpdates) }
        set { defaults.set(newValue, forKey: Key.checksForUpdates) }
    }

    /// With `hideNewApps`: new apps go to the always hidden ones instead of the bar.
    package var hideNewAppsAlways: Bool {
        get { defaults.bool(forKey: Key.hideNewAppsAlways) }
        set { defaults.set(newValue, forKey: Key.hideNewAppsAlways) }
    }

    /// Searching the bar finds the always hidden icons too. Off by default.
    package var searchesNeverShown: Bool {
        get { defaults.bool(forKey: Key.searchesNeverShown) }
        set { defaults.set(newValue, forKey: Key.searchesNeverShown) }
    }

    /// The profile in use because its app is open.
    package var appProfile: AppProfileSession? {
        get { AppProfileSession(plist: defaults.dictionary(forKey: Key.appProfile)) }
        set {
            guard let newValue else { return defaults.removeObject(forKey: Key.appProfile) }
            defaults.set(newValue.plist, forKey: Key.appProfile)
        }
    }

    /// Profiles whose app is still open but which the user has switched away from.
    package var leftAppProfiles: Set<String> {
        get { Set((defaults.array(forKey: Key.leftAppProfiles) ?? []).compactMap { $0 as? String }) }
        set {
            guard !newValue.isEmpty else { return defaults.removeObject(forKey: Key.leftAppProfiles) }
            defaults.set(newValue.sorted(), forKey: Key.leftAppProfiles)
        }
    }

    /// The bar starts with the icons opened most. Off by default.
    package var sortsByUse: Bool {
        get { defaults.bool(forKey: Key.sortsByUse) }
        set { defaults.set(newValue, forKey: Key.sortsByUse) }
    }

    /// How often each icon was opened from the bar. Stays on this Mac.
    package var useCounts: UseCounts {
        get { UseCounts(defaults.dictionary(forKey: Key.useCounts) as? [String: Int] ?? [:]) }
        set { defaults.set(newValue.counts, forKey: Key.useCounts) }
    }

    package var barIconSize: BarIconSize {
        get { defaults.string(forKey: Key.barIconSize).flatMap(BarIconSize.init(rawValue:)) ?? .regular }
        set { defaults.set(newValue.rawValue, forKey: Key.barIconSize) }
    }

    /// The bar shows each app's name under its icon. Off by default.
    package var showsNames: Bool {
        get { defaults.bool(forKey: Key.showsNames) }
        set { defaults.set(newValue, forKey: Key.showsNames) }
    }

    /// Showing all icons ends by itself after a while. Off by default.
    package var hidesAgain: Bool {
        get { defaults.bool(forKey: Key.hidesAgain) }
        set { defaults.set(newValue, forKey: Key.hidesAgain) }
    }

    /// What the profiles' triggers saw last; nil while no profile has one.
    package var lastSetup: ProfileTrigger.MacSetup? {
        get {
            guard let saved = defaults.dictionary(forKey: Key.lastSetup) as? [String: Bool],
                let display = saved["externalDisplay"], let battery = saved["battery"]
            else { return nil }
            return .init(hasExternalDisplay: display, isOnBattery: battery)
        }
        set {
            guard let newValue else { return defaults.removeObject(forKey: Key.lastSetup) }
            defaults.set(
                ["externalDisplay": newValue.hasExternalDisplay, "battery": newValue.isOnBattery],
                forKey: Key.lastSetup)
        }
    }

    package var iconStyle: IconStyle {
        get { defaults.string(forKey: Key.iconStyle).flatMap(IconStyle.init(rawValue:)) ?? .vane }
        set { defaults.set(newValue.rawValue, forKey: Key.iconStyle) }
    }

    /// The user's own icon, as a small PNG.
    package var iconImage: Data? {
        get { defaults.data(forKey: Key.iconImage) }
        set {
            guard let newValue, newValue.count <= IconStyle.maxImageBytes else {
                return defaults.removeObject(forKey: Key.iconImage)
            }
            defaults.set(newValue, forKey: Key.iconImage)
        }
    }

    /// Barvane has asked for the menu bar list by itself once; after that only a click does.
    package var askedForList: Bool {
        get { defaults.bool(forKey: Key.askedForList) }
        set { defaults.set(newValue, forKey: Key.askedForList) }
    }

    /// Counts the names the Barvane icon has had (`IconPlace`).
    package var iconGeneration: Int {
        get { min(max(0, defaults.integer(forKey: Key.iconGeneration)), 1_000_000_000) }
        set { defaults.set(newValue, forKey: Key.iconGeneration) }
    }

    /// Saves where a new icon goes, before it is created. Drops the position of the name
    /// it had before.
    package func prepareIconPlace() -> String {
        let name = IconPlace.name(iconGeneration)
        for old in defaults.dictionaryRepresentation().keys
        where old.hasPrefix(IconPlace.positionKey("Barvane")) && old != IconPlace.positionKey(name) {
            defaults.removeObject(forKey: old)
        }
        defaults.set(IconPlace.position, forKey: IconPlace.positionKey(name))
        return name
    }

    /// Every app Barvane has seen, so "new app" can be told apart from "known app".
    package var known: Set<String> {
        get { readSet(Key.known) }
        set { writeSet(newValue, Key.known) }
    }

    /// Hidden apps that showed no menu bar icon even while lent their switch. They are left out
    /// of the shelf until a scan finds an icon for them.
    package var iconless: Set<String> {
        get { readSet(Key.iconless) }
        set { writeSet(newValue, Key.iconless) }
    }

    /// Off by default: nothing disappears unless the user asked for it.
    package var hideNewApps: Bool {
        get { defaults.bool(forKey: Key.hideNewApps) }
        set { defaults.set(newValue, forKey: Key.hideNewApps) }
    }

    /// Hidden apps that are not running also appear in the shelf, greyed out. Off by default.
    package var showsNotRunningApps: Bool {
        get { defaults.bool(forKey: Key.showsNotRunningApps) }
        set { defaults.set(newValue, forKey: Key.showsNotRunningApps) }
    }

    /// The global shortcut that opens the panel. None until the user records one: a
    /// global shortcut wins over every app's own, so a default would silently take a
    /// combination (like ⇧⌘C, Inspect Element in browsers) away from apps people use.
    package var hotkey: KeyCombo? {
        get { hotkey(for: .bar) }
        set { setHotkey(newValue, for: .bar) }
    }

    package func hotkey(for slot: ShortcutSlot) -> KeyCombo? {
        (defaults.object(forKey: Self.key(slot)) as? [String: Any]).flatMap(KeyCombo.init(plist:))
    }

    package func setHotkey(_ combo: KeyCombo?, for slot: ShortcutSlot) {
        if let combo {
            defaults.set(combo.plist, forKey: Self.key(slot))
        } else {
            defaults.removeObject(forKey: Self.key(slot))
        }
    }

    private static func key(_ slot: ShortcutSlot) -> String {
        switch slot {
        case .bar: Key.hotkey
        case .showAll: Key.showAllHotkey
        }
    }

    /// The user's order of apps in settings and in the shelf. Apps not in it go last.
    package var appOrder: [String] {
        get { Self.uniqueValidIDs((defaults.array(forKey: Key.appOrder) ?? []).compactMap { $0 as? String }) }
        set { defaults.set(Self.uniqueValidIDs(newValue), forKey: Key.appOrder) }
    }

    /// The switches Barvane turned off in the "Allow in the Menu Bar" list, so they can be
    /// put back after a quit, a crash or an uninstall. Invalid keys are dropped; a state that
    /// can't be read counts as `.off`, so the entry is still Barvane's and is put back. Never
    /// truncated: `SwitchPlan` keeps it under `maxEntries`.
    package var switchLedger: SwitchLedger {
        get {
            let raw = defaults.dictionary(forKey: Key.switchLedger) ?? [:]
            var ledger = SwitchLedger()
            for (key, value) in raw where Self.isValidBundleID(key) {
                ledger.states[key] = (value as? String).flatMap(SwitchState.init(rawValue:)) ?? .off
            }
            return ledger
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Key.switchLedger)
            } else {
                let valid = newValue.states.filter { Self.isValidBundleID($0.key) }
                defaults.set(valid.mapValues(\.rawValue), forKey: Key.switchLedger)
            }
        }
    }

    /// When Barvane last started again to pick up its Accessibility access.
    package var lastAccessRelaunch: Date? {
        get { defaults.object(forKey: Key.lastAccessRelaunch) as? Date }
        set { defaults.set(newValue, forKey: Key.lastAccessRelaunch) }
    }

    /// A security-scoped bookmark of the list file the user picked.
    package var listBookmark: Data? {
        get { defaults.data(forKey: Key.listBookmark) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.listBookmark)
            } else {
                defaults.removeObject(forKey: Key.listBookmark)
            }
        }
    }

    package func preferredMethod(for bundleID: String) -> PressMethod {
        (defaults.dictionary(forKey: Key.preferredMethods)?[bundleID] as? String)
            .flatMap(PressMethod.init(rawValue:)) ?? .accessibility
    }

    package func setPreferredMethod(_ method: PressMethod, for bundleID: String) {
        guard Self.isValidBundleID(bundleID) else { return }
        var map = (defaults.dictionary(forKey: Key.preferredMethods) as? [String: String] ?? [:])
            .filter { Self.isValidBundleID($0.key) && PressMethod(rawValue: $0.value) != nil }
        guard map[bundleID] != method.rawValue else { return }
        map[bundleID] = method.rawValue
        if map.count > Self.maxEntries { map = [bundleID: method.rawValue] }
        defaults.set(map, forKey: Key.preferredMethods)
    }

    /// Apps whose icon opened nothing while hidden, but did once shown: from then on it is shown
    /// at once, which saves about a second. Holds for the app's version that was tried.
    package func opensOnlyShown(_ bundleID: String, version: String) -> Bool {
        (defaults.dictionary(forKey: Key.opensOnlyShown)?[bundleID] as? String) == version
    }

    /// - Parameter version: nil forgets the app.
    package func setOpensOnlyShown(_ bundleID: String, version: String?) {
        guard Self.isValidBundleID(bundleID) else { return }
        var map = defaults.dictionary(forKey: Key.opensOnlyShown) as? [String: String] ?? [:]
        guard map[bundleID] != version else { return }
        map[bundleID] = version
        if map.count > Self.maxEntries { map = [:] }
        defaults.set(map, forKey: Key.opensOnlyShown)
    }

    // MARK: - Storage

    package nonisolated static func isValidBundleID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= maxIDLength
    }

    private static func uniqueValidIDs(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for id in ids where isValidBundleID(id) && seen.insert(id).inserted {
            result.append(id)
            if result.count == maxEntries { break }
        }
        return result
    }

    private func readSet(_ key: String) -> Set<String> {
        // Keep the valid strings of a damaged list rather than dropping all of it.
        let raw = (defaults.array(forKey: key) ?? []).compactMap { $0 as? String }
        return Set(raw.lazy.filter(Self.isValidBundleID).prefix(Self.maxEntries))
    }

    private func writeSet(_ value: Set<String>, _ key: String) {
        defaults.set(Array(value.filter(Self.isValidBundleID).sorted().prefix(Self.maxEntries)), forKey: key)
    }
}
