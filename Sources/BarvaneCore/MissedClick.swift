/// macOS 27.3.1 drops one click on the icon: the next one after a menu copied over the bar was
/// dismissed by clicking the icon. The button gets the mouse button going down and up, but sends
/// no action. This notices it, so the click can be acted on after all.
package struct MissedClick: Sendable {
    private var isWaiting = false

    package init() {}

    /// The mouse button went down on the icon.
    /// - Parameter closesBar: the bar is open, or this very click just closed it.
    package mutating func down(closesBar: Bool) { isWaiting = !closesBar }

    /// The button sent its action: nothing was missed.
    package mutating func handled() { isWaiting = false }

    /// The mouse button is up and the button had its chance. True, once, for a missed click.
    package mutating func isMissed() -> Bool {
        defer { isWaiting = false }
        return isWaiting
    }
}
