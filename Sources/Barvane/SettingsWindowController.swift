import AppKit
import SwiftUI

/// The settings window, opened from the Barvane icon's right-click menu or the bar's gear.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let controller: ShelfController
    private var window: NSWindow?
    private var lastOpened: ContinuousClock.Instant?

    init(controller: ShelfController) { self.controller = controller }

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        lastOpened = .now
        controller.settingsOpened()
        // An accessory app's window would open behind the frontmost app.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = String(localized: "Barvane Settings")
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        let content = NSHostingController(rootView: SettingsView(controller: controller))
        content.sizingOptions = [.minSize]
        window.contentViewController = content
        window.setContentSize(NSSize(width: 560, height: 680))
        window.center()
        return window
    }

    /// Apps may have come or gone while another app was in front.
    /// Opening has just read everything itself.
    func windowDidBecomeKey(_ notification: Notification) {
        if let lastOpened, ContinuousClock.now - lastOpened < .seconds(1) { return }
        controller.refreshLoginItem()
        controller.refreshItems()
    }

    func windowWillClose(_ notification: Notification) { controller.settingsClosed() }
}
