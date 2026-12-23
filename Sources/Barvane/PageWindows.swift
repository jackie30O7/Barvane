import AppKit
import SwiftUI

/// The small windows of the Barvane icon's menu: About, Updates and Permissions.
@MainActor
final class PageWindows: NSObject, NSWindowDelegate {
    enum Page { case about, updates, permissions }

    private let controller: ShelfController
    private var windows: [Page: NSWindow] = [:]

    init(controller: ShelfController) { self.controller = controller }

    func isVisible(_ page: Page) -> Bool { windows[page]?.isVisible == true }

    func show(_ page: Page) {
        let window = windows[page] ?? makeWindow(page)
        windows[page] = window
        // An accessory app's window would open behind the frontmost app.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func close(_ page: Page) { windows[page]?.close() }

    private func makeWindow(_ page: Page) -> NSWindow {
        let content: NSViewController
        let title: String
        switch page {
        case .about:
            title = String(localized: "About Barvane")
            content = NSHostingController(rootView: AboutView { [weak self] in self?.controller.openPage?(.updates) })
        case .updates:
            title = String(localized: "Barvane Updates")
            content = NSHostingController(rootView: UpdatesView(checker: controller.updateChecker))
        case .permissions:
            title = String(localized: "Set Up Barvane")
            content = NSHostingController(
                rootView: PermissionsView(controller: controller) { [weak self] in
                    guard let self else { return }
                    close(.permissions)
                    if controller.isReady { controller.openSettings?() }
                })
        }
        let window = NSWindow(contentViewController: content)
        window.styleMask = page == .updates ? [.titled, .closable, .resizable] : [.titled, .closable]
        window.title = title
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        if page == .updates { window.setContentSize(NSSize(width: 480, height: 560)) }
        window.center()
        return window
    }

    /// Made anew the next time: nothing in a closed window keeps running.
    func windowWillClose(_ notification: Notification) {
        guard let page = windows.first(where: { $0.value === notification.object as? NSWindow })?.key else { return }
        windows[page] = nil
        if page == .updates { controller.updateChecker.reset() }
    }
}
