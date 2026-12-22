import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private let controller = ShelfController()
    private var statusItem: StatusItemController?
    private var signalSources: [any DispatchSourceSignal] = []
    private var terminatedBySignal = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitOnSignals()
        // Opened straight from Downloads: Barvane can hide nothing from there, so it
        // moves itself into Applications and starts again from there, no questions asked.
        var moveFailure: String?
        if AppMover.isDownloadedCopy(bundleID: controller.ownID) {
            guard let failure = AppMover.moveAndRelaunch(bundleID: controller.ownID) else {
                NSApp.terminate(nil)
                return
            }
            moveFailure = failure.message
        }
        statusItem = StatusItemController(controller: controller)
        controller.start()
        // Once the menu bar has laid out the new icon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.statusItem?.keepIconAtRight() }
        if let moveFailure { controller.reportMoveFailure(moveFailure) }
        // Show where Barvane lives and what to do first, also after an update that needs
        // the menu bar list before it can hide again. A moment later, so the status item
        // has its place in the menu bar to anchor the panel to.
        if controller.isFirstRun || controller.needsListSetup || controller.resumesSetup {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.statusItem?.showPanel()
                // Straight to macOS's own request; the panel stays behind it as the guide.
                if let controller = self?.controller, controller.isFirstRun, controller.setupStep == .accessibility {
                    controller.askForAccessibility()
                }
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        statusItem?.finishPanelActivation()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Every switch Barvane turned off goes back on before it quits, also at logout,
    /// restart and shutdown. If some stay off (Barvane lost access to the list), a Quit the
    /// user chose says so; one macOS or a signal asked for is only logged. A Quit the user
    /// chose also waits about 1.5 s to see the icons come back: MenuBarAgent can stop
    /// applying the list, and then only restarting it (the user's click) brings them back.
    /// Without that check the record stays, so the next launch looks again.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let complete = controller.prepareToQuit()
        guard !controller.isPoweringOff, !terminatedBySignal else { return .terminateNow }
        guard complete else {
            NSApp.activate()
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Some icons stay hidden")
            alert.informativeText =
                String(
                    localized:
                        "Barvane couldn’t switch them back on. Switch them on in System Settings › Menu Bar, or open Barvane while holding Option."
                )
            if controller.hasOutstandingLoans {
                alert.messageText = String(localized: "Some menu bar switches couldn’t be restored")
                alert.informativeText = String(
                    localized: "An icon shown temporarily may still be on. Check System Settings › Menu Bar.")
            }
            alert.addButton(withTitle: String(localized: "Open Menu Bar Settings"))
            alert.addButton(withTitle: String(localized: "Quit"))
            if alert.runModal() == .alertFirstButtonReturn { controller.openMenuBarSettings() }
            return .terminateNow
        }
        let running = controller.iconsToCheck
        guard !running.isEmpty else { return .terminateNow }
        Task { @MainActor [controller] in
            let notBack = await controller.iconsNotBack(running)
            if !notBack.isEmpty {
                NSApp.activate()
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Some icons didn’t come back")
                let names = ShelfController.appNames(notBack)
                alert.informativeText =
                    String(
                        localized:
                            "The menu bar stopped updating, so \(names) stay hidden. Restarting the menu bar brings them back; it blinks once."
                    )
                alert.addButton(withTitle: String(localized: "Restart Menu Bar"))
                alert.addButton(withTitle: String(localized: "Quit"))
                if alert.runModal() == .alertFirstButtonReturn { controller.restartMenuBarBeforeQuitting() }
            }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    /// `killall Barvane`, `kill`, Homebrew's `uninstall quit:` and a closed Terminal end
    /// Barvane with a signal: it quits the usual way, so the switches go back on. A force
    /// quit or a crash can't be caught; the next launch puts things right.
    private func quitOnSignals() {
        signalSources = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.terminatedBySignal = true
                    NSApp.terminate(nil)
                }
            }
            source.resume()
            return source
        }
    }

    private func showSettings() {
        statusItem?.showSettings()
    }
}
