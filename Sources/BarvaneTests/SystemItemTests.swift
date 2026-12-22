import BarvaneCore
import Foundation

@MainActor
private final class FakeSystemStore: SystemSwitchStore {
    var values: [String: Int] = [:]
    var writes = 0
    func read(_ item: SystemItem) -> Int { values[item.id] ?? SwitchValue.missing }
    func write(_ value: Int, to item: SystemItem) {
        writes += 1
        values[item.id] = value == SwitchValue.missing ? nil : value
    }
}

@MainActor
func systemItemTests() {
    let wifi = "com.apple.menuextra.wifi"
    let battery = "com.apple.menuextra.battery"
    let focus = "com.apple.menuextra.focusmode"
    let spotlight = "com.apple.campo"

    section("SystemItems: the icons macOS draws")
    check(Set(SystemItems.all.map(\.id)).count == SystemItems.all.count, "every icon once")
    check(SystemItems.all.allSatisfy { Preferences.isValidBundleID($0.id) }, "every ID can be saved")
    check(
        SystemItems.item("com.apple.menuextra.clock") == nil
            && SystemItems.item("com.apple.menuextra.controlcenter") == nil, "clock and Control Center stay")

    section("SystemSwitches: hide and put back")
    withTestDefaults { defaults, prefs in
        let store = FakeSystemStore()
        store.values = [wifi: 2, focus: 2]
        let switches = SystemSwitches(store: store, prefs: prefs)
        check(switches.apply(hide: []).isEmpty && store.writes == 0, "nothing hidden: nothing is written")
        check(switches.apply(hide: [wifi, battery]).isEmpty, "hiding lets nothing go")
        check(store.values[wifi] == 8 && store.values[battery] == 8 && store.values[focus] == 2, "only those hide")
        let writes = store.writes
        switches.apply(hide: [wifi, battery])
        check(store.writes == writes, "again: nothing is written")

        // A crash: a new process reads the record.
        let next = SystemSwitches(store: store, prefs: Preferences(defaults: defaults))
        check(next.apply(hide: [wifi, battery]).isEmpty && store.writes == writes, "after a crash: still hidden")
        check(next.apply(hide: []).isEmpty, "quit")
        check(store.values[wifi] == 2 && store.values[battery] == nil, "both are as before, also a missing value")
        check(prefs.systemSwitchRecords.isEmpty, "no record is left")

        section("SystemSwitches: opening a hidden icon")
        switches.apply(hide: [focus])
        switches.apply(hide: [focus], lent: focus)
        check(store.values[focus] == 18, "shown even when it would show only while active")
        check(switches.apply(hide: [focus]).isEmpty && store.values[focus] == 8, "hidden again")
        switches.apply(hide: [focus], lent: focus)
        switches.apply(hide: [])
        check(store.values[focus] == 2, "quit while open: as before")

        section("SystemSwitches: the user's own changes")
        switches.apply(hide: [wifi])
        store.values[wifi] = 18
        check(switches.apply(hide: [wifi]) == [wifi] && store.values[wifi] == 18, "switched on elsewhere: let go")
        check(prefs.systemSwitchRecords.isEmpty, "and forgotten")
        store.values[wifi] = 8
        switches.apply(hide: [wifi])
        switches.apply(hide: [])
        check(store.values[wifi] == 8, "off before Barvane: stays off after")
        switches.apply(hide: [], turnOn: wifi)
        check(store.values[wifi] == 2 && prefs.systemSwitchRecords.isEmpty, "moved to the menu bar: shows")
        store.values[spotlight] = 2
        switches.apply(hide: [spotlight])
        switches.apply(hide: [spotlight], lent: spotlight)
        check(
            switches.apply(hide: [spotlight]).isEmpty && store.values[spotlight] == 8,
            "a Boolean switch has no 'always': opening it doesn't look like a change by the user")
    }
    withTestDefaults { defaults, prefs in
        defaults.set([wifi: [2], battery: "x", "gone": [2, 8], focus: [2, 8]], forKey: "systemSwitchRecords")
        check(prefs.systemSwitchRecords == [focus: .init(original: 2, written: 8)], "broken records are left out")
        prefs.hiddenSystemItems = [wifi, "com.example.app"]
        check(Preferences(defaults: defaults).hiddenSystemItems == [wifi], "only known icons are remembered")
    }
}

@MainActor
func showRuleTests() {
    section("ShowConditions: hidden icons that show for now")
    let rules = [
        ShowRule(item: "a", condition: .onBattery), ShowRule(item: "never", condition: .running("zoom")),
        ShowRule(item: "shown", condition: .onBattery),
    ]
    func shown(_ state: ShowConditions, display: Bool = true, rules: [ShowRule] = rules) -> Set<String> {
        state.shown(hidden: ["a", "b", "never"], never: ["never"], rules: rules, showsOnExternalDisplay: display)
    }
    check(shown(ShowConditions()).isEmpty, "nothing holds: all stay hidden")
    check(shown(.init(hasExternalDisplay: true)) == ["a", "b"], "external display: the bar's icons, not the rest")
    check(shown(.init(hasExternalDisplay: true), display: false).isEmpty, "setting off: no effect")
    check(shown(.init(isOnBattery: true)) == ["a"], "on battery: only a hidden icon with that rule")
    check(shown(.init(running: ["zoom"])) == ["never"], "app runs: also an always hidden icon")
    check(shown(.init(running: ["other"])).isEmpty, "another app: no effect")
    check(shown(.init(isOnBattery: true, running: ["zoom"]), rules: []).isEmpty, "no rules: no effect")

    withTestDefaults { defaults, prefs in
        check(!prefs.showsOnExternalDisplay && prefs.showRules.isEmpty, "both are off by default")
        prefs.showRules = rules + [rules[0]]
        prefs.showsOnExternalDisplay = true
        let read = Preferences(defaults: defaults)
        check(read.showRules == rules && read.showsOnExternalDisplay, "remembered, each rule once")
        defaults.set([["item": "a"], ["item": "a", "power": "sun"], ["app": "x"], 3], forKey: "showRules")
        check(read.showRules.isEmpty, "unknown rules are left out")
    }

    section("MenuBarSwitches: an app shown by a condition")
    withTestDefaults { _, prefs in
        let store = FakeAllowListStore(
            rawList([(bundleKey("a"), listEntry(true)), (bundleKey("b"), listEntry(true))]))
        let switches = MenuBarSwitches(store: store, prefs: prefs, ownBundleID: "own")
        var hidden: Set<String> = ["a", "b"]
        _ = switches.reconcile(hidden: &hidden, hiding: true, loan: nil, settingsActive: false)
        _ = switches.reconcile(hidden: &hidden, hiding: true, revealed: ["a"], loan: nil, settingsActive: false)
        check(switches.isAllowed("a") == true && switches.isAllowed("b") == false, "only it is switched on")
        check(hidden == ["a", "b"], "it stays a hidden app")
        _ = switches.reconcile(hidden: &hidden, hiding: true, loan: nil, settingsActive: false)
        check(switches.isAllowed("a") == false && hidden == ["a", "b"], "hidden again after")
    }
}
