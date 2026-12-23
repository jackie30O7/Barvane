import Foundation

/// Compares this version with the latest release. The app asks when the user clicks, or
/// once a day if they turned that on.
package enum UpdateCheck {
    private static let releases = "https://github.com/jackie30O7/Barvane/releases/"
    /// GitHub answers with a redirect to the page of the latest release. Unlike its API, that
    /// has no hourly limit shared by everyone behind one VPN address.
    package static let latest = URL(string: releases + "latest")!

    /// "v1.4.0" → [1, 4, 0]; nil for anything that isn't a plain version.
    package static func numbers(_ version: String) -> [Int]? {
        let parts = (version.hasPrefix("v") ? version.dropFirst() : version[...])
            .split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in
            (1...4).contains(part.count) && part.allSatisfy { ("0"..."9").contains($0) } ? Int(part) : nil
        }
        return numbers.count == parts.count && (2...3).contains(parts.count) ? numbers : nil
    }

    package static func isNewer(_ version: String, than own: String) -> Bool {
        guard var a = numbers(version), var b = numbers(own) else { return false }
        while a.count < 3 { a.append(0) }
        while b.count < 3 { b.append(0) }
        return b.lexicographicallyPrecedes(a)
    }

    /// The version in the address GitHub redirects to.
    package static func version(from location: String) -> String? {
        let start = releases + "tag/v"
        guard location.hasPrefix(start) else { return nil }
        let version = String(location.dropFirst(start.count))
        return numbers(version) != nil && !version.hasPrefix("v") ? version : nil
    }

    /// The app of a release, and its version history. Built from the checked version.
    package static func archive(_ version: String) -> URL? {
        numbers(version).flatMap { _ in URL(string: releases + "download/v\(version)/Barvane.zip") }
    }

    package static func changelog(_ version: String) -> URL? {
        numbers(version).flatMap { _ in
            URL(string: "https://raw.githubusercontent.com/jackie30O7/Barvane/v\(version)/CHANGELOG.md")
        }
    }

    /// Built from the checked version.
    package static func page(_ version: String) -> URL? {
        numbers(version).flatMap { _ in URL(string: releases + "tag/v\(version)") }
    }
}
