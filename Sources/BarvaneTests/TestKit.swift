import BarvaneCore
import Foundation

// Minimal test kit: Command Line Tools ship without XCTest or swift-testing. Everything
// runs on the main actor, in order, from `main.swift`.

@MainActor var failures = 0
@MainActor var passed = 0

@MainActor
func check(_ condition: @autoclosure () -> Bool, _ name: String, file: String = #fileID, line: Int = #line) {
    if condition() {
        passed += 1
        print("ok   \(name)")
    } else {
        failures += 1
        print("FAIL \(name) (\(file):\(line))")
    }
}

func section(_ title: String) {
    print("\n— \(title)")
}

/// Gone with the temporary files of macOS if a run is cut short.
let testDefaultsFolder: URL = {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("barvane-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}()

/// Runs `body` with a throwaway defaults domain, removed afterwards, so tests never read
/// or write the real settings.
@MainActor
func withTestDefaults(_ body: (UserDefaults, Preferences) -> Void) {
    // A path instead of a name: the file is there and not in ~/Library/Preferences, where macOS
    // leaves an empty one behind even after its domain is removed.
    let suite = testDefaultsFolder.appendingPathComponent(UUID().uuidString).path
    guard let defaults = UserDefaults(suiteName: suite) else { return check(false, "test defaults suite") }
    defer { defaults.removePersistentDomain(forName: suite) }
    body(defaults, Preferences(defaults: defaults, domain: suite))
}

/// A `OneShotScheduler` whose time moves only when the test says so.
@MainActor
final class ManualClock: OneShotScheduler {
    private struct Entry {
        let id: Int
        let due: Duration
        let action: @MainActor () -> Void
    }

    private(set) var now: Duration = .zero
    private var entries: [Entry] = []
    private var nextID = 0

    func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledAction {
        let id = nextID
        nextID += 1
        entries.append(Entry(id: id, due: now + delay, action: action))
        return ScheduledAction { [weak self] in self?.entries.removeAll { $0.id == id } }
    }

    /// Moves time forward and runs what comes due, earliest first (equal times in the
    /// order scheduled), including actions scheduled by those it runs.
    func advance(by duration: Duration) {
        let target = now + duration
        while let next = entries.filter({ $0.due <= target }).min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) {
            entries.removeAll { $0.id == next.id }
            now = next.due
            next.action()
        }
        now = target
    }
}

/// A file of this repository, read from its path relative to the root ("" if missing).
func repoFile(_ path: String) -> String {
    // This file is Sources/BarvaneTests/TestKit.swift.
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    return (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
}
