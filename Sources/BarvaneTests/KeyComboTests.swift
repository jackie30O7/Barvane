import BarvaneCore
import Foundation

@MainActor
func keyComboTests() {
    section("KeyCombo: what may be a shortcut")
    let optionCommandB = KeyCombo(keyCode: 11, modifiers: [.option, .command], key: "b")
    check(optionCommandB != nil, "⌥⌘B is allowed")
    check(optionCommandB?.displayString == "⌥⌘B", "shown like a menu shortcut, letter upper-cased")
    check(
        KeyCombo(keyCode: 11, modifiers: [], key: "b") == nil, "a plain letter is refused: it would eat typing")
    check(KeyCombo(keyCode: 11, modifiers: [.shift], key: "B") == nil, "Shift alone is not enough")
    check(KeyCombo(keyCode: 53, modifiers: [.command], key: "") == nil, "Escape is never a shortcut")
    check(KeyCombo(keyCode: 200, modifiers: [.command], key: "x") == nil, "out-of-range key codes are refused")
    check(KeyCombo(keyCode: 11, modifiers: [.command], key: "  ") == nil, "a key without a label is refused")
    check(KeyCombo(keyCode: 96, modifiers: [], key: "")?.displayString == "F5", "an F-key works on its own")
    check(KeyCombo(keyCode: 49, modifiers: [.control], key: " ")?.displayString == "⌃Space", "Space has a name")
    check(
        KeyCombo(keyCode: 0, modifiers: [.command, .shift, .option, .control], key: "a")?.displayString
            == "⌃⌥⇧⌘A",
        "modifiers in macOS order")
    check(
        KeyCombo(keyCode: 11, modifiers: [.command, .option], key: "b")?.carbonModifiers == (1 << 8 | 1 << 11),
        "Carbon mask: cmdKey | optionKey")
    check(
        KeyCombo(keyCode: 0, modifiers: [.control, .shift], key: "a")?.carbonModifiers == (1 << 12 | 1 << 9),
        "Carbon mask: controlKey | shiftKey")

    section("KeyCombo: shown in menus")
    check(optionCommandB?.menuKeyEquivalent == "b", "a letter is lower case, as NSMenuItem wants it")
    check(
        KeyCombo(keyCode: 96, modifiers: [], key: "")?.menuKeyEquivalent == "\u{F708}", "F5 is NSF5FunctionKey")
    check(
        KeyCombo(keyCode: 90, modifiers: [], key: "")?.menuKeyEquivalent == "\u{F717}",
        "F20 is NSF20FunctionKey")
    check(KeyCombo(keyCode: 123, modifiers: [.command], key: "")?.menuKeyEquivalent == "\u{F702}", "← arrow")
    check(KeyCombo(keyCode: 49, modifiers: [.control], key: " ")?.menuKeyEquivalent == " ", "Space")
    check(KeyCombo(keyCode: 26, modifiers: [.command], key: "7")?.menuKeyEquivalent == "7", "a digit")

    section("KeyCombo: storage")
    if let combo = optionCommandB {
        check(KeyCombo(plist: combo.plist) == combo, "survives a round trip through the plist")
    }
    check(
        KeyCombo(plist: ["keyCode": 11, "modifiers": 0, "key": "B"]) == nil, "a stored plain letter is refused")
    check(KeyCombo(plist: ["keyCode": "11", "modifiers": 10, "key": "B"]) == nil, "wrong types are refused")
    check(
        KeyCombo(plist: ["keyCode": -1, "modifiers": 10, "key": "B"]) == nil, "negative key codes are refused")
    check(
        KeyCombo(plist: ["keyCode": 11, "modifiers": 10 | 1 << 20, "key": "B"])?.modifiers == [
            .option, .command,
        ],
        "unknown modifier bits are dropped")
    check(
        KeyCombo(plist: ["keyCode": 11, "modifiers": 10, "key": String(repeating: "x", count: 50)]) == nil,
        "an oversized label is refused")

    withTestDefaults { defaults, prefs in
        check(prefs.hotkey == nil, "no shortcut until the user records one")
        prefs.hotkey = optionCommandB
        check(Preferences(defaults: defaults).hotkey == optionCommandB, "the shortcut is remembered")
        prefs.hotkey = nil
        check(Preferences(defaults: defaults).hotkey == nil, "removing the shortcut is remembered")
        defaults.set("garbage", forKey: Preferences.Key.hotkey)
        check(prefs.hotkey == nil, "a damaged stored shortcut reads as none")
    }
}
