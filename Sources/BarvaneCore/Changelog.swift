import Foundation

/// The version history in CHANGELOG.md: English first, then Traditional Chinese after a line
/// of dashes.
package enum Changelog {
    package struct Entry: Equatable, Sendable, Identifiable {
        package let version: String
        /// The changes, without their bullets.
        package let lines: [String]
        package var id: String { version }
    }

    package static let maxBytes = 1_000_000

    package static func entries(_ text: String, chinese: Bool) -> [Entry] {
        let halves = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n---\n")
        var entries: [Entry] = []
        var version: String?
        var lines: [String] = []
        func close() {
            if let version { entries.append(Entry(version: version, lines: lines)) }
            lines = []
        }
        for raw in (chinese && halves.count > 1 ? halves[1] : halves[0]).components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                close()
                let title = String(line.dropFirst(3))
                version = UpdateCheck.numbers(title) == nil ? nil : title
            } else if version != nil, !line.isEmpty, !line.hasPrefix("#") {
                lines.append(line.hasPrefix("- ") ? String(line.dropFirst(2)) : line)
            }
        }
        close()
        return entries
    }

    /// What an update from `own` to `latest` brings.
    package static func news(_ entries: [Entry], since own: String, upTo latest: String) -> [Entry] {
        entries.filter {
            UpdateCheck.isNewer($0.version, than: own) && !UpdateCheck.isNewer($0.version, than: latest)
        }
    }
}
