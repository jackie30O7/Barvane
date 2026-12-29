import Foundation

/// The settings as an exported file. It leaves out what belongs to one Mac: permissions, the
/// record of switches, and opening at login.
package struct SettingsFile: Equatable, Sendable {
    package enum Problem: Error, Equatable { case notSettings, newerVersion }

    package static let format = 1
    package static let maxBytes = 4_000_000

    package var layout: IconLayout
    package var profiles: [Profile] = []
    package var showRules: [ShowRule] = []
    package var showsOnExternalDisplay = false
    package var hideNewApps = false
    package var showsNotRunningApps = false
    package var opensOnHover = false
    package var showsNames = false
    package var hideNewAppsAlways = false
    package var searchesNeverShown = false
    package var hidesAgain = false
    package var iconStyle = IconStyle.vane
    package var iconImage: Data?
    package var hotkey: KeyCombo?
    package var showAllHotkey: KeyCombo?
    package var barIconSize = BarIconSize.regular
    package var sortsByUse = false

    package init(layout: IconLayout) { self.layout = layout }

    package func encoded() throws -> Data {
        var root: [String: Any] = [
            "app": "Barvane", "format": Self.format, "layout": layout.plist,
            "profiles": profiles.map(\.plist), "showRules": showRules.map(\.plist),
            "showsOnExternalDisplay": showsOnExternalDisplay, "hideNewApps": hideNewApps,
            "showsNotRunningApps": showsNotRunningApps, "opensOnHover": opensOnHover,
            "showsNames": showsNames, "hideNewAppsAlways": hideNewAppsAlways,
            "searchesNeverShown": searchesNeverShown, "hidesAgain": hidesAgain,
            "iconStyle": iconStyle.rawValue, "barIconSize": barIconSize.rawValue,
            "sortsByUse": sortsByUse,
        ]
        root["iconImage"] = iconImage?.base64EncodedString()
        root["hotkey"] = hotkey?.plist
        root["showAllHotkey"] = showAllHotkey?.plist
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    package init(data: Data) throws(Problem) {
        guard data.count <= Self.maxBytes,
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            root["app"] as? String == "Barvane", let format = root["format"] as? Int, format > 0
        else { throw .notSettings }
        guard format <= Self.format else { throw .newerVersion }
        guard let layout = IconLayout(plist: root["layout"]) else { throw .notSettings }
        func flag(_ key: String) -> Bool { root[key] as? Bool ?? false }
        self.layout = layout
        profiles = Profile.list(plist: root["profiles"])
        showRules = ShowRule.list(plist: root["showRules"])
        showsOnExternalDisplay = flag("showsOnExternalDisplay")
        hideNewApps = flag("hideNewApps")
        showsNotRunningApps = flag("showsNotRunningApps")
        opensOnHover = flag("opensOnHover")
        showsNames = flag("showsNames")
        sortsByUse = flag("sortsByUse")
        hideNewAppsAlways = flag("hideNewAppsAlways")
        searchesNeverShown = flag("searchesNeverShown")
        hidesAgain = flag("hidesAgain")
        iconImage = (root["iconImage"] as? String).flatMap { Data(base64Encoded: $0) }
            .flatMap { $0.count <= IconStyle.maxImageBytes ? $0 : nil }
        let style = (root["iconStyle"] as? String).flatMap(IconStyle.init(rawValue:)) ?? .vane
        iconStyle = style == .custom && iconImage == nil ? .vane : style
        hotkey = (root["hotkey"] as? [String: Any]).flatMap(KeyCombo.init(plist:))
        showAllHotkey = (root["showAllHotkey"] as? [String: Any]).flatMap(KeyCombo.init(plist:))
        barIconSize = (root["barIconSize"] as? String).flatMap(BarIconSize.init(rawValue:)) ?? .regular
    }
}
