import Foundation

/// What `barvane://…` can ask for, from Shortcuts, scripts and launchers. Any website can open
/// such a link, so nothing here deletes, imports or changes a setting for good.
package enum URLCommand: Equatable, Sendable {
    case show, toggle, showAll, hideAgain, settings, about, updates, permissions
    case profile(String)

    package init?(_ url: URL) {
        guard url.scheme?.lowercased() == "barvane",
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.path.isEmpty || parts.path == "/"
        else { return nil }
        switch parts.host?.lowercased() {
        case "show": self = .show
        case "toggle": self = .toggle
        case "show-all": self = .showAll
        case "hide-again": self = .hideAgain
        case "settings": self = .settings
        case "about": self = .about
        case "updates": self = .updates
        case "permissions": self = .permissions
        case "profile":
            guard let name = parts.queryItems?.first(where: { $0.name == "name" })?.value.flatMap(Profile.clean)
            else { return nil }
            self = .profile(name)
        default: return nil
        }
    }
}
