import Foundation

/// The menu bar icons macOS draws itself. The "Allow in the Menu Bar" list doesn't hold
/// them; each has a switch of its own in System Settings › Menu Bar.
///
/// The Control Center keys and their values are from Chest (MIT, © 2026 BORINGBAR, LLC; see
/// THIRD_PARTY_NOTICES.md). `Battery` was measured for Barvane on macOS 27.0.1. The clock
/// and Control Center have no switch.
package struct SystemItem: Sendable, Equatable {
    package enum Switch: Sendable, Equatable {
        /// A number in `com.apple.controlcenter`, current host.
        case controlCenter(String)
        /// A Boolean of the app that draws the icon; `hides`: true hides it.
        case flag(domain: String, key: String, hides: Bool, currentHost: Bool)
    }

    /// The icon's Accessibility identifier, or the bundle ID of the app that draws it.
    package let id: String
    package let symbol: String
    package let control: Switch

    /// The icon belongs to an app of its own, not to MenuBarAgent.
    package var hasOwnApp: Bool { if case .flag = control { true } else { false } }
    /// The value that shows the icon at once, also one that otherwise shows only when active.
    package var alwaysShown: Int { hasOwnApp ? SwitchValue.shown : SwitchValue.always }
}

/// The values of `SystemItem.Switch`, also used for the Boolean ones.
package enum SwitchValue {
    /// No value saved: the icon's default.
    package static let missing = -1
    package static let shown = 2
    package static let hidden = 8
    package static let always = 18
}

package enum SystemItems {
    /// The app whose windows the icons drawn by MenuBarAgent open.
    package static let windowOwner = "com.apple.controlcenter"

    package static let all: [SystemItem] = [
        extra("wifi", "WiFi", "wifi"),
        extra("bluetooth", "Bluetooth", "antenna.radiowaves.left.and.right"),
        extra("battery", "Battery", "battery.100percent"),
        extra("sound", "Sound", "speaker.wave.2.fill"),
        extra("focusmode", "FocusModes", "moon.fill"),
        extra("now-playing", "NowPlaying", "play.circle"),
        extra("airdrop", "AirDrop", "dot.radiowaves.up.forward"),
        extra("screen-mirroring", "ScreenMirroring", "rectangle.on.rectangle"),
        extra("display", "Display", "sun.max"),
        extra("user", "UserSwitcher", "person.crop.circle"),
        extra("timer", "Timer", "timer"),
        extra("TimeMachine", "TimeMachine", "clock.arrow.trianglehead.counterclockwise.rotate.90"),
        extra("vpn", "VPN", "network.badge.shield.half.filled"),
        SystemItem(
            id: "com.apple.campo", symbol: "magnifyingglass",
            control: .flag(domain: "com.apple.Spotlight", key: "MenuItemHidden", hides: true, currentHost: true)),
        SystemItem(
            id: "com.apple.TextInputMenuAgent", symbol: "keyboard",
            control: .flag(domain: "com.apple.TextInputMenu", key: "visible", hides: false, currentHost: false)),
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    package static func item(_ id: String) -> SystemItem? { byID[id] }

    private static func extra(_ name: String, _ key: String, _ symbol: String) -> SystemItem {
        SystemItem(id: "com.apple.menuextra.\(name)", symbol: symbol, control: .controlCenter(key))
    }
}

/// Where the switches live. Tests pass a fake, so they never touch the real ones.
@MainActor
package protocol SystemSwitchStore: AnyObject {
    func read(_ item: SystemItem) -> Int
    func write(_ value: Int, to item: SystemItem)
}

@MainActor
package final class SystemSwitchPreferences: SystemSwitchStore {
    package init() {}

    private func place(_ item: SystemItem) -> (domain: CFString, key: CFString, host: CFString) {
        switch item.control {
        case .controlCenter(let key):
            (SystemItems.windowOwner as CFString, key as CFString, kCFPreferencesCurrentHost)
        case .flag(let domain, let key, _, let currentHost):
            (domain as CFString, key as CFString, currentHost ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost)
        }
    }

    package func read(_ item: SystemItem) -> Int {
        let (domain, key, host) = place(item)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
        guard let number = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, host) as? NSNumber
        else { return SwitchValue.missing }
        guard case .flag(_, _, let hides, _) = item.control else { return number.intValue }
        return number.boolValue == hides ? SwitchValue.hidden : SwitchValue.shown
    }

    package func write(_ value: Int, to item: SystemItem) {
        let (domain, key, host) = place(item)
        let plist: CFPropertyList? =
            if value == SwitchValue.missing {
                nil
            } else if case .flag(_, _, let hides, _) = item.control {
                (value == SwitchValue.hidden) == hides ? kCFBooleanTrue : kCFBooleanFalse
            } else {
                value as CFNumber
            }
        CFPreferencesSetValue(key, plist, domain, kCFPreferencesCurrentUser, host)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
    }
}

/// One switch Barvane changed: the value to put back, and the one Barvane wrote.
package struct SystemSwitchRecord: Equatable, Sendable {
    package var original: Int
    package var written: Int

    package init(original: Int, written: Int) {
        self.original = original
        self.written = written
    }
}

/// Hides macOS's own icons with their own switches. What a switch said before is saved
/// first, so it can be put back after a quit, a crash or an uninstall.
@MainActor
package final class SystemSwitches {
    private let store: any SystemSwitchStore
    private let prefs: Preferences

    package init(store: any SystemSwitchStore, prefs: Preferences) {
        self.store = store
        self.prefs = prefs
    }

    /// Icons switched on in System Settings, so they can be listed also while not drawn.
    package func isOn(_ item: SystemItem) -> Bool {
        [SwitchValue.shown, SwitchValue.always].contains(store.read(item))
    }

    /// Brings every switch in line; calling it again changes nothing.
    /// - Parameters:
    ///   - lent: shown for a moment to open its menu.
    ///   - turnOn: moved to the menu bar by the user, so it shows even if it was off before.
    /// - Returns: icons someone else switched on since: they are the user's again.
    @discardableResult
    package func apply(hide: Set<String>, lent: String? = nil, turnOn: String? = nil) -> Set<String> {
        var records = prefs.systemSwitchRecords
        guard !records.isEmpty || !hide.isEmpty || lent != nil || turnOn != nil else { return [] }
        var letGo: Set<String> = []
        for item in SystemItems.all {
            let id = item.id
            guard records[id] != nil || hide.contains(id) || lent == id || turnOn == id else { continue }
            let current = store.read(item)
            var original = records[id]?.original ?? current
            if let record = records[id], record.written != current {
                original = current
                if current != SwitchValue.hidden, turnOn != id {
                    letGo.insert(id)
                    records[id] = nil
                    prefs.systemSwitchRecords = records
                    continue
                }
            }
            let target: Int
            if turnOn == id {
                if original == SwitchValue.hidden { original = SwitchValue.shown }
                target = original
            } else if lent == id {
                target = item.alwaysShown
            } else {
                target = hide.contains(id) ? SwitchValue.hidden : original
            }
            // The record is saved before the switch changes and goes only after it is back.
            if target != original {
                records[id] = SystemSwitchRecord(original: original, written: target)
                prefs.systemSwitchRecords = records
                _ = prefs.synchronize()
            }
            if target != current { store.write(target, to: item) }
            if target == original, records[id] != nil {
                records[id] = nil
                prefs.systemSwitchRecords = records
                _ = prefs.synchronize()
            }
        }
        return letGo
    }
}
