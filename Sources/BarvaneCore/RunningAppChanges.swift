/// Collects which processes started and ended, from the changes macOS reports, so Barvane looks
/// at all running apps only when one that matters came or went. Helpers come and go all day, and
/// every look asks macOS about each of some 150 processes.
package struct RunningAppChanges {
    package struct App {
        package let object: ObjectIdentifier
        package let bundleID: String?
        /// Whether it is an app that can own a menu bar icon by now. Costs a request to macOS.
        package let canOwnIcon: () -> Bool

        package init(object: ObjectIdentifier, bundleID: String?, canOwnIcon: @escaping () -> Bool) {
            self.object = object
            self.bundleID = bundleID
            self.canOwnIcon = canOwnIcon
        }
    }

    /// Some processes become an app only after they have started; they are looked at again with
    /// later changes for this long.
    package static let settling: Duration = .seconds(300)

    private var recent: [ObjectIdentifier: (app: App, since: ContinuousClock.Instant)] = [:]
    private var knownAppEnded = false

    package init() {}

    package var isWaiting: Bool { knownAppEnded || !recent.isEmpty }

    package mutating func started(_ app: App, now: ContinuousClock.Instant = .now) {
        guard app.bundleID != nil else { return }
        recent[app.object] = (app, now)
    }

    /// - Parameter known: the bundle IDs of the last look at all apps.
    package mutating func ended(_ object: ObjectIdentifier, bundleID: String?, known: Set<String>) {
        recent[object] = nil
        if let bundleID, known.contains(bundleID) { knownAppEnded = true }
    }

    /// Whether all running apps should be looked at now.
    package mutating func needsLook(known: Set<String>, now: ContinuousClock.Instant = .now) -> Bool {
        // A known app may have ended and started again: then its new process counts too.
        let isRestart = knownAppEnded
        var needed = knownAppEnded
        knownAppEnded = false
        recent = recent.filter { _, entry in
            guard let id = entry.app.bundleID, isRestart || !known.contains(id) else { return false }
            if entry.app.canOwnIcon() {
                needed = true
                return false
            }
            return now - entry.since < Self.settling
        }
        return needed
    }
}
