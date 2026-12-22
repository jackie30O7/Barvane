import Foundation

/// macOS can keep telling a running app that it has no Accessibility access after the user
/// granted it (seen on macOS 27.0.1): the old answer stays with the process. A new process
/// gets the current answer, so Barvane asks one, and starts again when the two differ.
package enum AccessRecheck {
    /// Run with this argument, Barvane only answers through its exit code and quits.
    package static let argument = "--check-access"
    package static let grantedCode: Int32 = 0
    package static let deniedCode: Int32 = 3

    /// Starting again must not repeat in a loop if it doesn't help.
    package static let minimumInterval: TimeInterval = 60
    /// Right after such a start the panel opens, to go on with the setup.
    package static let resumeInterval: TimeInterval = 20

    package static func shouldRelaunch(own: AccessibilityTrust.Grant, exitCode: Int32, last: Date?, now: Date) -> Bool {
        guard own == .none, exitCode == grantedCode else { return false }
        return !isRecent(last, now: now, within: minimumInterval)
    }

    package static func shouldResume(last: Date?, now: Date) -> Bool {
        isRecent(last, now: now, within: resumeInterval)
    }

    /// A date in the future (the clock was set back) doesn't count.
    private static func isRecent(_ last: Date?, now: Date, within interval: TimeInterval) -> Bool {
        guard let last else { return false }
        return (0..<interval).contains(now.timeIntervalSince(last))
    }
}
