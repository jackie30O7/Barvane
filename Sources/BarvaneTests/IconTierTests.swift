import BarvaneCore
import CoreGraphics
import Foundation

@MainActor
func iconTierTests() {
    section("IconTier: the three rows")
    func tier(_ id: String) -> IconTier { .of(id, hidden: ["bar", "never"], never: ["never", "back"]) }
    check(tier("other") == .shown, "not hidden: in the menu bar")
    check(tier("bar") == .bar, "hidden: in Barvane's bar")
    check(tier("never") == .never, "hidden and left out of the bar")
    check(tier("back") == .shown, "switched back on in System Settings: shown, whatever the old row")

    let ids = ["a", "b", "c"]
    check(IconTier.order(ids, placing: "c", before: "a") == ["c", "a", "b"], "in front of another app")
    check(IconTier.order(ids, placing: "a", before: "c") == ["b", "a", "c"], "moving right, too")
    check(IconTier.order(ids, placing: "a", before: nil) == ["b", "c", "a"], "on the row: at the end")
    check(IconTier.order(ids, placing: "b", before: "b") == ids, "on itself: stays")
    check(
        IconTier.order(ids, placing: "a", before: "gone") == ["b", "c", "a"], "in front of an app that quit: the end")

    section("IconPlace: the icon stays at the right")
    check(!IconPlace.needsMove(own: 1211, others: [900, 1100], moves: 0), "right of the others: stays")
    check(IconPlace.needsMove(own: 210, others: [900], moves: 0), "an app right of it: moves")
    check(!IconPlace.needsMove(own: nil, others: [900], moves: 0), "position unknown: stays")
    check(!IconPlace.needsMove(own: 210, others: [900], moves: IconPlace.maxMoves), "never moves without end")

    withTestDefaults { defaults, prefs in
        defaults.set(300.0, forKey: IconPlace.positionKey("Barvane"))
        let first = prefs.prepareIconPlace()
        check(
            defaults.double(forKey: IconPlace.positionKey(first)) == 1, "the position is saved before the icon exists")
        check(defaults.object(forKey: IconPlace.positionKey("Barvane")) == nil, "the old name's position goes")
        prefs.iconGeneration += 1
        let second = prefs.prepareIconPlace()
        check(
            second != first && defaults.object(forKey: IconPlace.positionKey(first)) == nil, "a move takes a new name")
        prefs.neverShown = ["a", ""]
        check(Preferences(defaults: defaults).neverShown == ["a"], "the third row is remembered")
    }
}
