/// When a profile is switched to by itself. It happens as the Mac changes, not while it stays
/// that way, so the user can pick another profile meanwhile.
package enum ProfileTrigger: String, CaseIterable, Sendable {
    case externalDisplay, builtInDisplay, battery, powerAdapter

    package var isAboutDisplay: Bool { self == .externalDisplay || self == .builtInDisplay }

    /// What the triggers look at; kept across launches, so a change while Barvane wasn't running
    /// counts too.
    package struct MacSetup: Equatable, Sendable {
        package var hasExternalDisplay: Bool
        package var isOnBattery: Bool

        package init(hasExternalDisplay: Bool, isOnBattery: Bool) {
            self.hasExternalDisplay = hasExternalDisplay
            self.isOnBattery = isOnBattery
        }
    }

    /// The first profile, in the user's order, whose trigger the change from `old` to `new` sets off.
    package static func profile(in profiles: [Profile], from old: MacSetup, to new: MacSetup) -> Profile? {
        var fired: Set<ProfileTrigger> = []
        if new.hasExternalDisplay != old.hasExternalDisplay {
            fired.insert(new.hasExternalDisplay ? .externalDisplay : .builtInDisplay)
        }
        if new.isOnBattery != old.isOnBattery { fired.insert(new.isOnBattery ? .battery : .powerAdapter) }
        // Docking changes both: the display says more about where the Mac is.
        return profiles.first { $0.trigger.map { $0.isAboutDisplay && fired.contains($0) } ?? false }
            ?? profiles.first { $0.trigger.map(fired.contains) ?? false }
    }
}
