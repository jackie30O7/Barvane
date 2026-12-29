import BarvaneCore
import Foundation

@MainActor
func profileTests() {
    section("IconLayout: switching groups")
    let layout = IconLayout(order: ["a", "b", "c", "b", ""], hidden: ["b", "c"], never: ["c", "a"])
    check(layout.order == ["a", "b", "c"] && layout.bar == ["b"] && layout.never == ["c"], "each icon in one group")
    let next = layout.applied(hidden: ["a", "new"], never: ["a", "new"])
    check(next.hidden == ["b", "c", "new"], "known icons move, a later one stays hidden")
    check(next.never == ["c", "new"], "and stays always hidden")
    check(layout.matches(hidden: next.hidden, never: next.never), "in use afterwards")
    check(!layout.matches(hidden: ["b", "c"], never: []), "not in use once a group differs")
    check(layout.matches(hidden: ["b", "c", "z"], never: ["c", "stale"]), "icons it doesn't know don't matter")

    let docker = IconLayout(order: ["docker", "a"], hidden: ["a"], never: [])
    let whole = docker.expanded(groups: [["docker", "helper"], ["x", "y"]])
    check(whole.order == ["docker", "a", "helper"] && whole.bar == ["a"], "a helper joins its app, others stay out")
    check(whole.applied(hidden: ["docker", "helper"], never: []).hidden == ["a"], "and comes back with it")
    check(
        docker.applied(hidden: ["docker", "helper"], never: []).hidden == ["a", "helper"], "without that it wouldn't")
    let away = IconLayout(order: ["docker"], hidden: ["docker"], never: ["docker"]).expanded(
        groups: [["docker", "helper"]])
    check(away.never == ["docker", "helper"] && away.bar.isEmpty, "always hidden together")
    let row = { (id: String) in id == "helper" ? "docker" : id }
    let hides = IconLayout(order: ["docker", "a"], hidden: ["docker"], never: [])
    check(
        hides.mapped(row).matches(hidden: Set(["docker", "helper"].map(row)), never: []), "in use with the helper, too")

    section("Profile: names")
    check(Profile(name: "  \n ", layout: layout) == nil, "a name is needed")
    check(Profile.clean(" a\nb ") == "a b", "one line")
    check(Profile.clean(String(repeating: "x", count: 99))?.count == 40, "not too long")
    guard let work = Profile(name: "Work", layout: layout),
        let again = Profile(name: "work", layout: IconLayout(order: ["a"], hidden: [], never: [])),
        let home = Profile(name: "Home", layout: layout)
    else { return check(false, "profiles") }
    let saved = Profile.saving(again, in: [work, home])
    check(saved == [again, home], "the same name replaces, in place")
    withTestDefaults { defaults, prefs in
        check(prefs.profiles.isEmpty && !prefs.opensOnHover && prefs.iconStyle == .vane, "off and empty at first")
        prefs.profiles = [work, home]
        check(Preferences(defaults: defaults).profiles == [work, home], "profiles survive a relaunch")
        defaults.set([["name": "x"], 7, work.name], forKey: Preferences.Key.profiles)
        check(prefs.profiles.isEmpty, "damaged ones are left out")
        prefs.iconImage = Data(count: IconStyle.maxImageBytes + 1)
        check(prefs.iconImage == nil, "an image that is too big isn't saved")
        defaults.set("later", forKey: Preferences.Key.iconStyle)
        check(prefs.iconStyle == .vane, "an unknown icon falls back")
    }

    section("SettingsFile: export and import")
    var file = SettingsFile(layout: layout)
    file.profiles = [work, home]
    file.showRules = [ShowRule(item: "b", condition: .onBattery), ShowRule(item: "c", condition: .running("d"))]
    file.showsOnExternalDisplay = true
    file.opensOnHover = true
    file.showsNames = true
    file.hidesAgain = true
    file.barIconSize = .large
    file.sortsByUse = true
    file.profiles[1].app = "com.example.slides"
    file.showAllHotkey = KeyCombo(keyCode: 0, modifiers: [.command, .control], key: "A")
    file.hideNewApps = true
    file.hideNewAppsAlways = true
    file.searchesNeverShown = true
    file.profiles[0].trigger = .externalDisplay
    file.iconStyle = .custom
    file.iconImage = Data([1, 2, 3])
    file.hotkey = KeyCombo(keyCode: 11, modifiers: [.command, .option], key: "B")
    let data = (try? file.encoded()) ?? Data()
    check((try? SettingsFile(data: data)) == file, "everything comes back")
    func problem(_ text: String) -> SettingsFile.Problem? {
        do throws(SettingsFile.Problem) {
            _ = try SettingsFile(data: Data(text.utf8))
            return nil
        } catch { return error }
    }
    check(problem("not json") == .notSettings && problem("[]") == .notSettings, "other files are refused")
    check(problem(#"{"app":"Other","format":1,"layout":{}}"#) == .notSettings, "another app's too")
    check(problem(#"{"app":"Barvane","format":1}"#) == .notSettings, "no groups: refused")
    check(problem(#"{"app":"Barvane","format":2,"layout":{}}"#) == .newerVersion, "a newer format says so")
    let odd =
        #"{"app":"Barvane","format":1,"layout":{"order":["a",3],"bar":"x"},"profiles":5,"showRules":[{"item":"a"}],"hotkey":{"keyCode":999},"iconStyle":"custom","hideNewApps":"yes"}"#
    let read = try? SettingsFile(data: Data(odd.utf8))
    check(read?.layout.order == ["a"] && read?.layout.bar == [], "damaged lists keep what is valid")
    check(read?.hotkey == nil && read?.showRules == [] && read?.hideNewApps == false, "damaged options stay off")
    check(read?.iconStyle == .vane, "a custom icon without its image falls back")
    let twice =
        #"{"app":"Barvane","format":1,"layout":{},"profiles":[{"name":"A","layout":{},"when":"T"},{"name":"B","layout":{},"when":"T"}]}"#
        .replacingOccurrences(of: "\"T\"", with: "\"\(ProfileTrigger.allCases[0].rawValue)\"")
    let both = (try? SettingsFile(data: Data(twice.utf8)))?.profiles ?? []
    check(both.map(\.trigger) == [ProfileTrigger.allCases[0], nil], "two profiles never share a trigger")

    section("SettingsFile and Preferences: damaged values")
    var random = SeededRandom(state: 20_261_224)
    let strange: [Any] = [
        NSNull(), -1, Int.max, Int.min, 1.5e300, true, "", "x", String(repeating: "é", count: 5000), [Any](),
        [1, "a", NSNull()], [String: Any](), ["order": 3], ["a": ["b": ["c"]]], [["name": "", "layout": 1]],
    ]
    let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    var settled = true
    for _ in 0..<1500 {
        let broken = damaged(root, strange, &random)
        guard let bytes = try? JSONSerialization.data(withJSONObject: broken),
            let first = try? SettingsFile(data: bytes)
        else { continue }
        // What was read can be written, and says the same when read again.
        let again = (try? first.encoded()).flatMap { try? SettingsFile(data: $0) }
        if again != first { settled = false }
    }
    check(settled, "1500 damaged files: refused, or read the same twice")
    for _ in 0..<300 { _ = try? SettingsFile(data: Data(data.filter { _ in random.next() % 50 != 0 })) }
    check(true, "300 files with missing bytes don't crash")
    var counts = UseCounts(["a": Int.max, "b": Int.min])
    counts.opened("a")
    check(counts["a"] > 0 && counts["b"] == 0, "a damaged count can't overflow")
    withTestDefaults { defaults, prefs in
        defaults.set(Int.max, forKey: "iconPlaceGeneration")
        prefs.iconGeneration += 1
        check(prefs.iconGeneration > 0, "nor can the icon's number")
    }
}

/// The same numbers in every run, so a failure can be repeated.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state >> 16
    }
}

/// Replaces some values, at any depth, with ones that don't belong there.
private func damaged(_ value: Any, _ odd: [Any], _ random: inout SeededRandom, depth: Int = 0) -> Any {
    if depth > 0, Int.random(in: 0..<8, using: &random) == 0 { return odd.randomElement(using: &random) ?? 0 }
    if let map = value as? [String: Any] {
        var next: [String: Any] = [:]
        for key in map.keys.sorted() {
            // These decide whether the file is read at all.
            let keep = depth == 0 && ["app", "format"].contains(key)
            next[key] = keep ? map[key] : map[key].map { damaged($0, odd, &random, depth: depth + 1) }
        }
        return next
    }
    if let list = value as? [Any] { return list.map { damaged($0, odd, &random, depth: depth + 1) } }
    return value
}

@MainActor
func layoutSwitchTests() {
    section("MenuBarSwitches: a whole new set of hidden apps")
    withTestDefaults { _, prefs in
        let store = FakeAllowListStore(
            rawList(["app.a", "app.b", "app.c"].map { (bundleKey($0), listEntry(true, items: [$0])) }))
        let switches = MenuBarSwitches(store: store, prefs: prefs, ownBundleID: "own")
        var hidden: Set<String> = []
        _ = switches.reconcile(
            hidden: &hidden, hiding: true, loan: nil, replacement: ["app.a", "app.b"], settingsActive: false)
        check(hidden == ["app.a", "app.b"] && prefs.hidden == hidden, "both hide")
        check(switches.switchedOffKeys.count == 2, "both switches are off")
        let out = switches.reconcile(
            hidden: &hidden, hiding: true, loan: nil, replacement: ["app.b", "app.c"], settingsActive: false)
        check(hidden == ["app.b", "app.c"] && prefs.hidden == hidden, "one comes back, another hides")
        check(out.switchedOn.count == 1 && out.switchedOff.count == 1, "in one go")
        _ = switches.reconcile(hidden: &hidden, hiding: true, loan: nil, replacement: [], settingsActive: false)
        check(hidden.isEmpty && prefs.hidden.isEmpty && switches.switchedOffKeys.isEmpty, "all come back")

        _ = switches.reconcile(
            hidden: &hidden, hiding: true, loan: nil, replacement: ["app.a", "own", "com.apple.finder"],
            settingsActive: false)
        check(hidden == ["app.a"], "a file can't hide Barvane or Apple's processes")
        check(switches.groups(of: ["app.a", "app.b"]).isEmpty, "apps with a switch of their own")
        store.failWrites = true
        let failed = switches.reconcile(
            hidden: &hidden, hiding: true, loan: nil, replacement: ["app.b"], settingsActive: false)
        check(failed.failed && hidden == ["app.a"] && prefs.hidden == hidden, "a failed write keeps the old set")
    }
}

@MainActor
func linkTests() {
    section("URLCommand")
    func read(_ text: String) -> URLCommand? { URL(string: text).flatMap(URLCommand.init) }
    check(read("barvane://show") == .show && read("BARVANE://Toggle/") == .toggle, "show and toggle")
    check(read("barvane://show-all") == .showAll && read("barvane://hide-again") == .hideAgain, "all icons")
    check(read("barvane://settings") == .settings, "settings")
    check(
        read("barvane://about") == .about && read("barvane://updates") == .updates
            && read("barvane://permissions") == .permissions, "the other windows")
    check(read("barvane://profile?name=At%20Work") == .profile("At Work"), "a profile by name")
    check(read("barvane://profile") == nil && read("barvane://profile?name=") == nil, "no name: nothing")
    check(read("barvane://quit") == nil && read("barvane://show/x") == nil, "unknown ones do nothing")
    check(read("https://show") == nil, "other schemes do nothing")

    section("UpdateCheck")
    check(UpdateCheck.isNewer("1.10.0", than: "1.9.9"), "numbers, not letters")
    check(!UpdateCheck.isNewer("1.4", than: "1.4.0") && !UpdateCheck.isNewer("1.3.9", than: "1.4.0"), "same or older")
    check(UpdateCheck.version(from: UpdateCheck.page("1.4.0")?.absoluteString ?? "") == "1.4.0", "GitHub's answer")
    for bad in ["v1", "1.2.3.4", "1.x", "1..2", "../evil", "1.2-beta", "١.٢", ""] {
        check(UpdateCheck.numbers(bad) == nil && UpdateCheck.page(bad) == nil, "not a version: \(bad)")
    }
    for bad in ["https://github.com/login", "https://example.com/releases/tag/v9.0.0", ""] {
        check(UpdateCheck.version(from: bad) == nil, "another answer is no version: \(bad)")
    }

    section("HoverPanel")
    var hover = HoverPanel()
    check(![false, false, false].contains { hover.pointer(isInside: $0) }, "a short way out keeps the bar")
    check(!hover.pointer(isInside: true), "back inside")
    check((1...4).map { _ in hover.pointer(isInside: false) } == [false, false, false, true], "away: it closes")

    section("IconStyle: which images macOS may colour")
    let clear: [UInt8] = [0, 0, 0, 0]
    check(IconStyle.isShape(rgba: clear + [0, 0, 0, 255]), "a black shape")
    check(IconStyle.isShape(rgba: clear + [255, 255, 255, 255] + [128, 128, 128, 128]), "a white one, soft edges")
    check(!IconStyle.isShape(rgba: clear + [200, 0, 0, 255]), "colour stays")
    check(!IconStyle.isShape(rgba: clear + [0, 0, 0, 255] + [255, 255, 255, 255]), "so do shades")
    check(!IconStyle.isShape(rgba: [0, 0, 0, 255]) && !IconStyle.isShape(rgba: clear), "a full square or nothing")
}

@MainActor
func runningAppChangesTests() {
    section("RunningAppChanges: when to look at all running apps")
    final class Thing {}
    let things = [Thing(), Thing(), Thing()]
    var asked = 0
    func app(_ index: Int, _ id: String?, _ canOwnIcon: @escaping () -> Bool) -> RunningAppChanges.App {
        .init(object: ObjectIdentifier(things[index]), bundleID: id) {
            asked += 1
            return canOwnIcon()
        }
    }
    let start = ContinuousClock.now
    var changes = RunningAppChanges()
    changes.started(app(0, nil) { true })
    check(!changes.isWaiting, "a process without a bundle ID is nothing to wait for")
    changes.started(app(0, "helper") { false })
    changes.ended(ObjectIdentifier(things[0]), bundleID: "helper", known: ["a"])
    check(!changes.isWaiting && asked == 0, "a helper that came and went costs nothing")
    changes.started(app(0, "new") { true })
    check(changes.needsLook(known: ["a"]) && !changes.isWaiting, "a new app: look once")
    changes.ended(ObjectIdentifier(things[1]), bundleID: "a", known: ["a"])
    check(changes.needsLook(known: ["a"]) && !changes.needsLook(known: ["a"]), "a known app ended: look once")
    changes.started(app(0, "a") { true })
    check(!changes.needsLook(known: ["a"]), "a second process of a known app: no look")
    changes.ended(ObjectIdentifier(things[1]), bundleID: "a", known: ["a"])
    changes.started(app(0, "a") { false }, now: start)
    check(
        changes.needsLook(known: ["a"], now: start) && changes.isWaiting, "a restart: its new process is still watched")
    changes.ended(ObjectIdentifier(things[0]), bundleID: "a", known: [])
    var isApp = false
    changes.started(app(2, "late") { isApp }, now: start)
    check(!changes.needsLook(known: [], now: start), "not an app yet")
    isApp = true
    check(changes.needsLook(known: [], now: start + .seconds(5)), "it became one: look")
    isApp = false
    changes.started(app(2, "late") { isApp }, now: start)
    check(!changes.needsLook(known: [], now: start + .seconds(301)) && !changes.isWaiting, "later it is let go")
}

@MainActor
func profileTriggerTests() {
    section("ProfileTrigger: switching by itself")
    let layout = IconLayout(order: ["a"], hidden: [], never: [])
    typealias Setup = ProfileTrigger.MacSetup
    let desk = Setup(hasExternalDisplay: true, isOnBattery: false)
    let travel = Setup(hasExternalDisplay: false, isOnBattery: true)
    let table = Setup(hasExternalDisplay: false, isOnBattery: false)
    let profiles = [
        Profile(name: "Battery", layout: layout, trigger: .battery),
        Profile(name: "Plugged", layout: layout, trigger: .powerAdapter),
        Profile(name: "Desk", layout: layout, trigger: .externalDisplay),
        Profile(name: "Notebook", layout: layout, trigger: .builtInDisplay),
        Profile(name: "Manual", layout: layout),
    ].compactMap { $0 }
    func name(_ old: Setup, _ new: Setup, _ list: [Profile]) -> String? {
        ProfileTrigger.profile(in: list, from: old, to: new)?.name
    }
    check(name(table, desk, profiles) == "Desk" && name(desk, table, profiles) == "Notebook", "displays")
    check(name(table, travel, profiles) == "Battery" && name(travel, table, profiles) == "Plugged", "power")
    check(name(travel, desk, profiles) == "Desk", "docking changes both: the display decides")
    check(name(travel, desk, Array(profiles.prefix(2))) == "Plugged", "without one for displays, power does")
    check(name(desk, desk, profiles) == nil, "nothing changed: nothing switches")
    check(name(table, desk, Array(profiles.suffix(1))) == nil, "no trigger: never")
    let set = Profile.setting(.battery, of: "manual", in: profiles)
    check(set.last?.trigger == .battery && set.first?.trigger == nil, "a trigger moves to the profile it is given")
    check(Profile.setting(nil, of: "Desk", in: profiles)[2].trigger == nil, "and can be taken away")
    withTestDefaults { defaults, prefs in
        prefs.profiles = profiles
        check(Preferences(defaults: defaults).profiles == profiles, "triggers survive a relaunch")
        check(prefs.lastSetup == nil && !prefs.showsNames && !prefs.hidesAgain, "all off at first")
        prefs.lastSetup = desk
        check(Preferences(defaults: defaults).lastSetup == desk, "so does what they saw last")
        defaults.set(["externalDisplay": "x"], forKey: Preferences.Key.lastSetup)
        check(prefs.lastSetup == nil, "damaged: read as unknown")
    }
    check(PanelMetrics.barWidth(icons: 10, named: true) == PanelMetrics.barWidth(icons: 40, named: true), "wraps")
    check(
        PanelMetrics.barWidth(icons: 40, named: true) <= PanelMetrics.barWidth(icons: 40), "names: no wider than before"
    )
}

@MainActor
func numberKeyTests() {
    section("Keyboard: ⌘1 to ⌘9")
    func route(_ code: UInt16, _ modifiers: KeyCombo.Modifiers) -> PanelKeyRoute {
        PanelKeyRoute(keyCode: code, characters: "x", modifiers: modifiers)
    }
    let codes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    check(codes.enumerated().allSatisfy { route($1, [.command]) == .number($0 + 1) }, "the number row")
    check(route(29, [.command]) == .passThrough, "⌘0 is none")
    check(route(18, []) == .textInput && route(18, [.command, .shift]) == .passThrough, "only with ⌘ alone")
    var nav = PanelNavigator(titles: ["Docker", "Maps", "Mail"], columns: 4)
    check(nav.open(number: 2) == .open(1), "the second icon")
    check(
        nav.open(number: 4) == .handled && nav.open(number: 1, isRepeat: true) == .handled, "none there, or held down")
    nav.edit("ma")
    check(nav.open(number: 1) == .open(nav.results[0]) && nav.results.count == 2, "while searching: the matches")
    nav.edit("ma", isComposing: true)
    check(nav.open(number: 1) == .handled, "not while an input method composes")

    section("Search: always hidden icons")
    var search = PanelNavigator(titles: [], columns: 4)
    search.update(titles: ["Docker", "Maps", "Mail"], searchOnly: 1)
    check(search.results == [0, 1], "not shown without a search")
    check(search.open(number: 3) == .handled, "and not behind a number")
    search.edit("mai")
    check(search.results == [2] && search.handle(.returnKey) == .open(2), "a search finds and opens it")
    search.clearSearch()
    check(search.results == [0, 1] && (search.selection ?? 0) < 2, "gone again afterwards")
    search.edit("mai")
    search.reset()
    check(search.results == [0, 1] && search.selection == nil, "also after the bar closes")
    search.edit("mai")
    search.update(titles: ["Docker", "Maps"], searchOnly: 0)
    check(search.results.isEmpty, "no longer hidden for good: the list follows")
}

@MainActor
func opensOnlyShownTests() {
    section("Apps that open only while shown")
    withTestDefaults { defaults, prefs in
        check(!prefs.opensOnlyShown("a", version: "1"), "unknown at first: tried in place")
        prefs.setOpensOnlyShown("a", version: "1")
        check(Preferences(defaults: defaults).opensOnlyShown("a", version: "1"), "remembered across launches")
        check(!prefs.opensOnlyShown("a", version: "2"), "an update is tried again")
        prefs.setOpensOnlyShown("a", version: nil)
        check(!prefs.opensOnlyShown("a", version: "1"), "and it can be forgotten")
    }
}

@MainActor
func barOptionTests() {
    section("Bar: icon sizes, low battery, the second shortcut")
    for size in BarIconSize.allCases {
        check(
            PanelMetrics.barWidth(icons: 99, size: size) <= PanelMetrics.barWidth(icons: 99) + 1,
            "\(size.rawValue): no wider than before")
    }
    check(PanelMetrics.barWidth(icons: 3, size: .large) > PanelMetrics.barWidth(icons: 3), "large icons take more room")
    let rule = ShowRule(item: "a", condition: .lowBattery)
    func shown(_ low: Bool) -> Set<String> {
        ShowConditions(isOnBattery: true, isLowBattery: low)
            .shown(hidden: ["a"], never: [], rules: [rule], showsOnExternalDisplay: false)
    }
    check(shown(true) == ["a"] && shown(false).isEmpty, "shown only while the battery is low")
    withTestDefaults { defaults, prefs in
        prefs.showRules = [rule]
        check(Preferences(defaults: defaults).showRules == [rule], "the rule survives a relaunch")
        let combo = KeyCombo(keyCode: 0, modifiers: [.command, .control], key: "A")
        prefs.setHotkey(combo, for: .showAll)
        check(prefs.hotkey == nil && prefs.hotkey(for: .showAll) == combo, "each shortcut is kept on its own")
        defaults.set("huge", forKey: Preferences.Key.barIconSize)
        check(prefs.barIconSize == .regular, "an unknown size falls back")
    }
}

@MainActor
func appProfileTests() {
    section("Profile: in use while an app is open")
    let layout = IconLayout(order: ["a", "b"], hidden: ["b"], never: [])
    let profiles = [
        Profile(name: "None", layout: layout), Profile(name: "Slides", layout: layout, app: "slides"),
        Profile(name: "Video", layout: layout, app: "video"), Profile(name: "Bad", layout: layout, app: ""),
    ].compactMap { $0 }
    check(Profile.forApps(["mail"], in: profiles) == nil, "none of the apps is open")
    check(Profile.forApps(["video", "mail"], in: profiles)?.name == "Video", "the one whose app is open")
    check(Profile.forApps(["video", "slides"], in: profiles)?.name == "Slides", "both open: the first in the list")
    check(profiles.last?.app == nil, "an app without an ID is none")
    withTestDefaults { defaults, prefs in
        prefs.profiles = profiles
        let session = AppProfileSession(name: "Slides", before: layout, applied: layout)
        prefs.appProfile = session
        prefs.leftAppProfiles = ["Video"]
        let next = Preferences(defaults: defaults)
        check(next.profiles == profiles, "apps survive a relaunch")
        check(next.appProfile == session && next.leftAppProfiles == ["Video"], "so does the way back")
        prefs.appProfile = nil
        prefs.leftAppProfiles = []
        check(next.appProfile == nil && next.leftAppProfiles.isEmpty, "until it has been taken")
        defaults.set(["name": "x"], forKey: Preferences.Key.appProfile)
        check(prefs.appProfile == nil, "damaged: none")
    }

    section("UseCounts: most used first")
    var uses = UseCounts(["a": 3, "b": -1, "": 4])
    check(uses["a"] == 3 && uses["b"] == 0 && uses.counts.count == 1, "damaged counts are left out")
    uses.opened("b")
    check(uses["b"] == 1, "counts")
    for _ in 0..<UseCounts.high { uses.opened("a") }
    check(uses["a"] <= UseCounts.high && uses["a"] > uses["b"], "stays bounded, the order holds")
}

@MainActor
func renamingTests() {
    section("Profile: another name")
    let layout = IconLayout(order: ["a"], hidden: [], never: [])
    let profiles = [
        Profile(name: "Work", layout: layout, trigger: .battery, app: "slides"), Profile(name: "Home", layout: layout),
    ].compactMap { $0 }
    let renamed = Profile.renaming("Work", to: " Office ", in: profiles)
    check(renamed?.map(\.name) == ["Office", "Home"], "in its place")
    check(renamed?.first?.trigger == .battery && renamed?.first?.app == "slides", "keeps when it is used")
    check(Profile.renaming("Work", to: "WORK", in: profiles)?.first?.name == "WORK", "only the case changes")
    check(Profile.renaming("Work", to: "home", in: profiles) == nil, "not the name of another")
    check(Profile.renaming("Work", to: "  ", in: profiles) == nil, "not an empty one")
    check(Profile.renaming("Gone", to: "x", in: profiles) == nil, "not one that is gone")

    section("PanelSearch: names in another script by their sound")
    let titles = ["聲音", "Звук", "音楽", "Sound"]
    func names(_ query: String) -> [String] { PanelSearch.matches(query, in: titles).map { titles[$0] } }
    check(names("sheng") == ["聲音"] && names("shengyin") == ["聲音"], "Chinese, with and without the space")
    check(names("sy") == ["聲音"], "its initials")
    check(
        PanelSearch.matches("yinyue", in: ["聲音", "音樂", "音乐"]) == [1, 2], "characters with several readings, by word")
    check(PanelSearch.matches("chongxin", in: ["重新整理"]) == [0], "another one")
    check(PanelSearch.matches("myujikku", in: ["ミュージック"]) == [0], "Japanese")
    check(names("zvu") == ["Звук"], "Russian")
    check(names("聲") == ["聲音"], "typed as it is written")
    check(names("so").first == "Sound", "a name written that way comes first")
}

@MainActor
func appProfileSessionTests() {
    section("AppProfileSession: the way back")
    let all = ["a", "b", "c", "d"]
    let own = IconLayout(order: all, hidden: ["b", "c"], never: ["c"])
    let meeting = IconLayout(order: all, hidden: Set(all), never: ["c"])
    let session = AppProfileSession(name: "Meeting", before: own, applied: meeting)
    check(session.restored(now: meeting) == own, "nothing moved: exactly as before")
    let shown = session.restored(now: IconLayout(order: all, hidden: ["a", "c", "d"], never: ["c"]))
    check(shown.bar.isEmpty && shown.never == ["c"], "an icon the user showed meanwhile stays shown")
    let away = session.restored(now: IconLayout(order: all, hidden: Set(all), never: ["c", "d"]))
    check(away.never == ["c", "d"] && away.bar == ["b"], "one they hid for good stays hidden")
    let late = AppProfileSession(
        name: "Meeting", before: own, applied: IconLayout(order: all + ["e"], hidden: ["a"], never: []))
    let hid = late.restored(now: IconLayout(order: all + ["e"], hidden: ["a", "e"], never: []))
    check(hid.bar == ["b", "e"] && hid.never == ["c"], "also one that the groups from before don't know")
    let new = session.restored(now: IconLayout(order: all + ["n"], hidden: Set(all + ["n"]), never: ["c"]))
    check(new == own, "a new app's icon is left alone")
    let only = AppProfileSession(
        name: "Meeting", before: own, applied: IconLayout(order: all + ["y"], hidden: ["y"], never: []))
    check(only.restored(now: only.applied).group(of: "y") == .shown, "one that only the profile hid shows again")
    check(only.restored(now: only.applied).order.contains("y"), "and is known, so it is really switched on")
    var desk = AppProfileSession(name: "Meeting", before: own, applied: meeting)
    desk.goBack(to: IconLayout(order: ["a", "b"], hidden: ["a"], never: []))
    check(
        desk.before.bar == ["a"] && desk.before.never == ["c"], "another profile's turn: its groups, the rest as before"
    )
    check(Set(desk.before.order) == Set(all), "and every icon is still known")
}
