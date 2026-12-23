import AppKit

/// Which copy of an app, and which process, a bundle ID stands for. Barvane keeps
/// checking that a pid or a bundle on disk is still the one it means.
package enum AppIdentity {
    /// The pid still belongs to `bundleID` (pids get reused).
    package static func isRunning(_ bundleID: String, pid: pid_t) -> Bool {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == bundleID
    }

    /// The app's build, to tell whether it has been updated; empty if it has none.
    package static func version(pid: pid_t) -> String {
        let info = NSRunningApplication(processIdentifier: pid)?.bundleURL.flatMap(Bundle.init(url:))?.infoDictionary
        return [info?["CFBundleShortVersionString"], info?["CFBundleVersion"]].compactMap { $0 as? String }
            .joined(separator: " ")
    }

    /// The bundle's path with `..`, `.` and symbolic links resolved, so two spellings of
    /// one copy compare equal.
    package static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
