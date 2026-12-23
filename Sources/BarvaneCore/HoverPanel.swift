/// When a bar that opened under the resting pointer closes again: once the pointer has been
/// away from the icon and the bar for a moment.
package struct HoverPanel: Sendable {
    /// How long the pointer rests on the icon before the bar opens.
    package static let openDelay: Duration = .milliseconds(250)
    package static let closeDelay: Duration = .milliseconds(600)
    /// How often the pointer is looked at while such a bar is open. Nothing runs otherwise.
    package static let interval: Duration = .milliseconds(150)

    private var away: Duration = .zero

    package init() {}

    /// - Returns: true when the bar should close.
    package mutating func pointer(isInside: Bool) -> Bool {
        away = isInside ? .zero : away + Self.interval
        return away >= Self.closeDelay
    }
}
