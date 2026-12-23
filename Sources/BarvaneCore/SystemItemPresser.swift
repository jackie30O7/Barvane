import AppKit
import ApplicationServices

extension MenuBarScanner {
    /// The icons MenuBarAgent draws itself, by identifier. Empty when it doesn't answer.
    static func agentExtras() -> [(id: String, element: AXUIElement)] {
        guard let agent = MenuBarAgentWatch.currentPID() else { return [] }
        return children(pid: agent).flatMap { group in
            elementsAttribute(group, kAXChildrenAttribute).compactMap { element in
                AXUIElementSetMessagingTimeout(element, messagingTimeout)
                return stringAttribute(element, kAXIdentifierAttribute).map { ($0, element) }
            }
        }
    }

    /// macOS's own icons in the menu bar now. `slots`: the processes with a place in it.
    /// Nil when MenuBarAgent doesn't answer: it always draws the clock at least.
    package static func systemItems(slots: Set<pid_t>?, appPIDs: [String: pid_t]) -> Set<String>? {
        let extras = agentExtras()
        guard !extras.isEmpty else { return nil }
        var found = Set(extras.map(\.id).filter { SystemItems.item($0) != nil })
        for (id, pid) in appPIDs where slots?.contains(pid) == true { found.insert(id) }
        return found
    }
}

extension ItemPresser {
    /// Opens one of macOS's own icons right after its switch went on, and returns once what it
    /// opened has closed. `pid` is the app that shows the panel. Blocks; not for the main thread.
    package static func openSystemItem(_ item: SystemItem) -> PressOutcome {
        let deadline = Date().addingTimeInterval(drawTimeout)
        func pid(_ id: String) -> pid_t? {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier
        }
        if item.hasOwnApp {
            // Its app may only start now.
            while Date() < deadline {
                if let owner = pid(item.id), MenuBarScanner.publishesItems(pid: owner) {
                    let icon = MenuBarItem(bundleID: item.id, pid: owner, index: 0, label: nil)
                    return run(icon, preferred: .accessibility, env: SystemPressEnvironment())
                }
                Thread.sleep(forTimeInterval: drawPollInterval)
            }
            return .notDrawn
        }
        guard let owner = pid(SystemItems.windowOwner) else { return .notDrawn }
        var settle = FrameSettle()
        while Date() < deadline {
            if let element = MenuBarScanner.agentExtras().first(where: { $0.id == item.id })?.element,
                let frame = MenuBarScanner.frame(of: element), isInMenuBar(frame)
            {
                if settle.read(frame) {
                    let before = windowIDs(of: owner)
                    // Like an app's icon: a slow answer is not a refusal, and one that took long
                    // may have been open all that time.
                    AXUIElementSetMessagingTimeout(element, pressMessagingTimeout)
                    let started = Date()
                    guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
                        return .noResponse
                    }
                    let wasOpen = Date().timeIntervalSince(started) > openTimeout
                    let opened = waitForMenuWindows(of: owner, anchor: frame, excluding: before, timeout: openTimeout)
                    guard !opened.isEmpty else { return wasOpen ? .finished(.accessibility) : .noResponse }
                    waitUntilClosed(opened, pid: owner)
                    return .finished(.accessibility)
                }
            } else {
                settle.missed()
            }
            Thread.sleep(forTimeInterval: drawPollInterval)
        }
        return .notDrawn
    }
}
