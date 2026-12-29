import AppKit
import BarvaneCore
import SwiftUI
import os

private let logger = Log.logger("panel")

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {

    /// A click on our icon while the popover is open first closes it (transient
    /// behaviour, on mouse-down) and then reaches our action on mouse-up; clicks this
    /// soon after a close are ignored so the panel does not reopen at once.
    static let reopenGuard: TimeInterval = 0.3

    private var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private lazy var settingsWindow = SettingsWindowController(controller: controller)
    private lazy var pages = PageWindows(controller: controller)
    private var iconMoves = 0
    private var isCheckingPlace = false
    private let controller: ShelfController
    private var lastClose = Date.distantPast
    private var outsideClicks: OutsideClickWatcher?
    private var icon: VaneIcon?
    /// The app that was in front when the panel opened gets the keyboard back on close.
    private var previousApp: NSRunningApplication?
    private var awaitingActivation = false
    /// Watches key-downs while the panel is open (see `panelKey`).
    private var keyMonitor: Any?
    /// Watches ⌘ while the panel is open, for the numbers on the icons.
    private var modifierMonitor: Any?
    private let searchField = SearchTextField()
    /// The pointer rests on the icon: the bar opens in a moment.
    private var hoverOpening: Task<Void, Never>?
    /// The bar opened under the pointer: closes it once the pointer has left.
    private var hoverWatch: Task<Void, Never>?
    private var hoverOpened = Date.distantPast
    private var missedClick = MissedClick()
    /// After a click the bar opens by hovering only once the pointer has left the icon.
    private var hoverNeedsExit = false
    private var exitWatch: Task<Void, Never>?
    /// Where each icon sits in the panel, by entry ID, so a menu copy opens at its icon.
    private var cellFrames: [String: CGRect] = [:]

    init(controller: ShelfController) {
        self.controller = controller
        super.init()

        setUpIcon(named: controller.prepareIconPlace())

        let panel = NSHostingController(
            rootView: PanelView(
                controller: controller,
                open: { [weak self] entry, secondary in self?.openEntry(entry, secondary: secondary) },
                cellMoved: { [weak self] id, frame in self?.cellFrames[id] = frame },
                searchField: searchField))
        // Without this NSPopover lays itself out for its default 320×320 content and keeps
        // the bottom edge when SwiftUI shrinks it, so the panel hangs far below the icon.
        panel.sizingOptions = [.preferredContentSize]
        popover.contentViewController = panel
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        // While the user adds Barvane in System Settings, the steps stay on screen: a
        // transient popover would close the moment System Settings comes to the front.
        controller.onAddingAccessChange = { [weak self] isAdding in
            self?.popover.behavior = isAdding ? .applicationDefined : .transient
        }
        controller.onTrustGranted = { [weak self] in
            guard let self else { return }
            // An open panel now shows its notes instead of the request: they are seen.
            if popover.isShown { controller.panelOpened(fromKeyboard: false) }
            if pages.isVisible(.permissions) {
                // On to the next request by itself.
                if controller.asksForListFile { controller.chooseListFile() } else { pages.show(.permissions) }
                return
            }
            if settingsWindow.isVisible, !controller.asksForListFile {
                controller.refreshItems()
            } else {
                showPanel()
            }
        }
        controller.openSettings = { [weak self] in self?.showSettings() }
        controller.openPage = { [weak self] in $0 == .updates ? self?.showUpdates() : self?.show($0) }
        controller.onListAnswer = { [weak self] in
            guard let self else { return }
            if pages.isVisible(.permissions) { pages.show(.permissions) } else { showSettings() }
        }
        HotkeyCenter.shared.onPress = { [weak self] slot in
            switch slot {
            case .bar: self?.hotkeyPressed()
            case .showAll: self?.controller.toggleShowAll()
            }
        }
        controller.takeKeyboard = { [weak self] in self?.takeKeyboard() }
        controller.showPanel = { [weak self] in self?.showReason() }
        controller.showMenuCopy = { [weak self] entries, request, choose in
            self?.showMenuCopy(entries, request: request, choose: choose)
        }
        controller.closePanel = { [weak self] in
            guard let self, popover.isShown else { return }
            closeThen {}
        }
        controller.onHotkeyChange = { [weak self] in self?.updateToolTip() }
        controller.onIconChange = { [weak self] in self?.icon?.pick(self?.pickedIcon) }
        updateToolTip()
        connectSearchField()
        watchForMissedClicks()

        outsideClicks = OutsideClickWatcher(
            insideFrames: { [weak self] in
                guard let self else { return [] }
                // Our own windows too: an alert or sheet may reach past the panel.
                return [popover.contentViewController?.view.window?.frame, statusItem.button?.window?.frame]
                    .compactMap { $0 } + NSApp.windows.filter(\.isVisible).map(\.frame)
            },
            onOutsideClick: { [weak self] in
                guard let self else { return }
                // Clicks in System Settings are the steps being followed: keep watching.
                if controller.isAddingAccess {
                    outsideClicks?.start()
                } else {
                    popover.performClose(nil)
                }
            }
        )
    }

    private func setUpIcon(named name: String) {
        statusItem.autosaveName = name
        hoverNeedsExit = false
        guard let button = statusItem.button else { return }
        icon = VaneIcon(button: button, picked: pickedIcon)
        // Costs nothing while the pointer is elsewhere.
        button.addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        button.target = self
        button.action = #selector(clicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// Lays the bar out once before it is needed: the first time costs about 0.1 s.
    func prepare() {
        guard !popover.isShown, controller.isReady else { return }
        popover.contentViewController?.view.layoutSubtreeIfNeeded()
    }

    private var pickedIcon: NSImage? { controller.iconStyle.image(custom: controller.iconImage) }

    // MARK: - Opening by hovering

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        hoverOpening?.cancel()
        guard controller.opensOnHover, controller.isReady, controller.acceptsOpen, !popover.isShown, !hoverNeedsExit
        else { return }
        hoverOpening = Task { [weak self] in
            try? await Task.sleep(for: HoverPanel.openDelay)
            guard !Task.isCancelled else { return }
            self?.openByHover()
        }
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        hoverOpening?.cancel()
        // A menu opening over the icon counts as leaving it, too (`waitForExit`).
        if !pointerIsOnIcon { hoverNeedsExit = false }
    }

    /// AppKit says that the pointer left as the menu opens, and not again when it really does
    /// (macOS 27.0.1). So after a menu Barvane looks until it has.
    private func waitForExit() {
        exitWatch?.cancel()
        hoverNeedsExit = pointerIsOnIcon
        guard hoverNeedsExit, controller.opensOnHover else { return }
        exitWatch = Task { [weak self] in
            while true {
                try? await Task.sleep(for: HoverPanel.interval)
                guard !Task.isCancelled, let self, hoverNeedsExit else { return }
                hoverNeedsExit = pointerIsOnIcon
            }
        }
    }

    private var pointerIsOnIcon: Bool {
        statusItem.button?.window?.frame.contains(NSEvent.mouseLocation) == true
    }

    /// Like a click: macOS gives an open bar the keyboard in any case (27.0.1). It goes back to
    /// the app in use when the pointer leaves and the bar closes.
    private func openByHover() {
        guard controller.opensOnHover, controller.isReady, !popover.isShown, NSEvent.pressedMouseButtons == 0,
            statusItem.menu == nil, controller.acceptsOpen,
            Date().timeIntervalSince(lastClose) > Self.reopenGuard
        else { return }
        // A click on the icon must not close it by itself: that click means to keep it. Other
        // clicks close it through `outsideClicks`.
        popover.behavior = .applicationDefined
        showPanel()
        guard popover.isShown else { return popover.behavior = .transient }
        hoverOpened = Date()
        hoverWatch = Task { [weak self] in
            var hover = HoverPanel()
            while true {
                try? await Task.sleep(for: HoverPanel.interval)
                guard !Task.isCancelled, let self, popover.isShown else { return }
                // While a menu opens from the bar, the pointer is wherever that menu is.
                let isOpening = controller.menuCopySession != nil || controller.isBusy
                if hover.pointer(isInside: isOpening || pointerIsInside) { return popover.performClose(nil) }
            }
        }
    }

    private var pointerIsInside: Bool {
        let point = NSEvent.mouseLocation
        // The gap between the icon and the bar belongs to both.
        return [popover.contentViewController?.view.window?.frame, statusItem.button?.window?.frame]
            .compactMap { $0?.insetBy(dx: -8, dy: -8) }.contains { $0.contains(point) }
    }

    func popoverWillShow(_ notification: Notification) {
        // The panel may stay in the background, especially when it reopens after an error.
        popover.contentViewController?.view.window?.allowsToolTipsWhenApplicationIsInactive = true
        icon?.face(true)
        startKeyMonitor()
    }

    func popoverWillClose(_ notification: Notification) {
        awaitingActivation = false
        icon?.face(false)
    }

    func popoverDidClose(_ notification: Notification) {
        hoverWatch?.cancel()
        outsideClicks?.stop()
        stopKeyMonitor()
        searchField.stopEditing()
        lastClose = Date()
        controller.panelClosed()
        controller.recordingSlot = nil
        if !controller.isAddingAccess { popover.behavior = .transient }
        giveKeyboardBack()
        keepIconAtRight()
    }

    /// Hands the keyboard back to the app that had it before the panel opened, unless
    /// the user has moved to another app meanwhile (clicking it or ⌘Tab is what closed
    /// the panel then): that app keeps it.
    private func giveKeyboardBack() {
        defer { previousApp = nil }
        guard NSApp.isActive, let previousApp, !previousApp.isTerminated else { return }
        previousApp.activate()
    }

    /// The shortcut toggles the panel. Opening it takes the keyboard, so the search
    /// field can be typed into at once; closing gives the keyboard back.
    private func hotkeyPressed() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        showPanel(fromKeyboard: true)
    }

    // MARK: - Keyboard

    /// The panel's keys go through an AppKit monitor rather than SwiftUI focus, which a
    /// popover does not reliably give: every key-down Barvane receives while the panel
    /// is open is checked here first.
    private func startKeyMonitor() {
        stopKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return panelKey(event) ? nil : event
        }
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
            self?.controller.commandKey(isDown: held == .command)
            return event
        }
    }

    private func stopKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let modifierMonitor { NSEvent.removeMonitor(modifierMonitor) }
        modifierMonitor = nil
        controller.commandKey(isDown: false)
    }

    /// Returns true when the panel used the key; false lets it go on to the search field.
    private func panelKey(_ event: NSEvent) -> Bool {
        // The shortcut recorder in settings has its own monitor; alerts get their keys.
        guard popover.isShown, !controller.isRecordingHotkey,
            event.window == nil || event.window === popover.contentViewController?.view.window
        else { return false }
        // Someone types: the bar no longer closes because the pointer is elsewhere, but like any
        // other when the user goes to another app.
        hoverWatch?.cancel()
        if !controller.isAddingAccess { popover.behavior = .transient }
        // An input method in the middle of something gets every key: Return, Space and the
        // arrows choose among its candidates. What it leaves alone comes back (`fieldCommand`).
        if searchField.isComposing { return typeInField() }
        let route = PanelKeyRoute(
            keyCode: event.keyCode, characters: event.characters ?? "",
            modifiers: KeyCombo.Modifiers(event.modifierFlags))
        if controller.acceptsTyping, controller.navigator.sendsToField(route) {
            searchField.takeFocus()
            return typeInField()
        }
        return perform(controller.handlePanelKey(route, isRepeat: event.isARepeat))
    }

    /// Lets the key go on to the search field, and reads the field once it is done with it.
    private func typeInField() -> Bool {
        DispatchQueue.main.async { [weak self] in self?.searchField.report() }
        return false
    }

    /// The search field reports what it holds; keys it leaves alone come back to the panel.
    private func connectSearchField() {
        searchField.onEdit = { [weak self] text, isComposing in
            guard let self, let shown = controller.editSearch(text, isComposing: isComposing) else { return }
            searchField.show(shown)
        }
        searchField.onCommand = { [weak self] selector in self?.fieldCommand(selector) ?? false }
        controller.discardComposition = { [weak self] in self?.searchField.discardComposition() }
    }

    /// A key an input method left alone (an arrow, Return, Escape once it is done), as the
    /// command the field was asked for. True when the panel took it.
    private func fieldCommand(_ selector: Selector) -> Bool {
        let keys: [Selector: PanelNavigator.Key] = [
            #selector(NSResponder.moveUp(_:)): .up,
            #selector(NSResponder.moveDown(_:)): .down,
            #selector(NSResponder.moveLeft(_:)): .left,
            #selector(NSResponder.moveRight(_:)): .right,
            #selector(NSResponder.insertNewline(_:)): .returnKey,
            #selector(NSResponder.insertTab(_:)): .tab,
            #selector(NSResponder.insertBacktab(_:)): .backTab,
            #selector(NSResponder.cancelOperation(_:)): .escape,
        ]
        guard let key = keys[selector] else { return false }
        return perform(controller.handlePanelKey(.key(key)))
    }

    /// Does what a key asked the panel for. Returns true when the panel used the key.
    private func perform(_ effect: PanelNavigator.Effect) -> Bool {
        switch effect {
        case .ignored:
            return false
        case .handled:
            return true
        case .open(let index):
            if let entry = controller.entry(at: index) { openEntry(entry, secondary: false) }
            return true
        case .activate, .moveRow:
            return true
        case .close:
            popover.performClose(nil)
            return true
        }
    }

    /// Hovering the Barvane icon reminds of the shortcut.
    private func updateToolTip() {
        statusItem.button?.toolTip =
            controller.hotkey.map { String(localized: "Barvane (\($0.displayString))") } ?? String(localized: "Barvane")
    }

    /// Opens an entry; `secondary` for a right click (see `ShelfController.open`). The
    /// controller closes the panel, unless the menu copy opens over it.
    private func openEntry(_ entry: ShelfController.PanelEntry, secondary: Bool) {
        // A second click while a copy is coming: the panel stays as it is.
        guard controller.acceptsOpen else { return }
        controller.open(entry, secondary: secondary)
    }

    /// Closes the panel, then acts. The panel is marked closed before the action: AppKit
    /// may report the close after the action has already posted why it failed, and that
    /// reason must wait for the panel, not vanish.
    private func closeThen(_ action: () -> Void) {
        popover.performClose(nil)
        controller.panelClosed()
        action()
    }

    private var isFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
    }

    /// A status-item popover can take the keyboard while another app stays in front.
    /// Request activation before showing it, while AppKit still sees us as inactive.
    private func requestActivation() {
        guard !isFrontmost else { return }
        awaitingActivation = true
        NSApp.activate()
    }

    /// Shows the panel under the Barvane icon and starts watching for clicks outside it.
    private func present(fromKeyboard: Bool, under button: NSStatusBarButton, activate: Bool) {
        let front = NSWorkspace.shared.frontmostApplication
        // In front already: for the settings window, or because a link opened the bar.
        previousApp = front != .current ? front : settingsWindow.isVisible ? nil : controller.lastOtherApp
        if activate { requestActivation() }
        controller.panelOpened(fromKeyboard: fromKeyboard)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        outsideClicks?.start()
        if activate { focusPanel() }
    }

    /// Recording a shortcut also needs the keyboard in a panel shown after an error.
    private func takeKeyboard() {
        requestActivation()
        focusPanel()
    }

    private func focusPanel() {
        popover.contentViewController?.view.window?.makeKey()
        searchField.takeFocus()
    }

    /// Activation can finish after the first makeKey(). Retry once for this opening
    /// only, leaving an alert or a menu that opened in the meantime alone.
    func finishPanelActivation() {
        guard awaitingActivation else { return }
        awaitingActivation = false
        guard popover.isShown, let window = popover.contentViewController?.view.window,
            window.isVisible, !window.isKeyWindow, window.attachedSheet == nil,
            NSApp.modalWindow == nil, controller.menuCopySession == nil
        else { return }
        window.makeKey()
    }

    /// Opens the bar. It takes the keyboard, so typing searches however it was opened; from the shortcut
    /// the first icon is also selected.
    func showPanel(fromKeyboard: Bool = false) {
        let start = ContinuousClock.now
        defer {
            logger.info(
                "panel opened in \(start.duration(to: .now).milliseconds, format: .fixed(precision: 1), privacy: .public) ms"
            )
        }
        controller.refreshItems()
        if controller.asksForListFile { return controller.chooseListFile() }
        guard !popover.isShown, let button = statusItem.button else { return }
        present(fromKeyboard: fromKeyboard, under: button, activate: true)
    }

    /// Brings the panel back to say why a click on an icon failed. It leaves the keyboard
    /// with whatever app the user is in by now, and a click anywhere else closes it. One
    /// turn of the run loop later, so the close that the click caused has fully ended;
    /// if the panel is open again by then, the reason is already on screen.
    private func showReason() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !popover.isShown, let button = statusItem.button else { return }
            present(fromKeyboard: false, under: button, activate: false)
        }
    }

    /// See `MissedClick`. A monitor for Barvane's own events: it costs nothing between clicks.
    private func watchForMissedClicks() {
        _ = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self, let button = statusItem.button, event.window === button.window else { return event }
            if event.type == .leftMouseDown {
                missedClick.down(
                    closesBar: popover.isShown || Date().timeIntervalSince(lastClose) < Self.reopenGuard)
            } else {
                // After AppKit handled this event, too.
                nextTurn { [self] in
                    guard missedClick.isMissed() else { return }
                    logger.info("a click on the icon came without its action")
                    clicked(button)
                }
            }
            return event
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        missedClick.handled()
        hoverOpening?.cancel()
        hoverNeedsExit = pointerIsOnIcon
        // On macOS 27 a status item click can arrive without a current event; treat it as
        // a left click.
        let event = NSApp.currentEvent
        // The event macOS 27 hands on may come without its modifiers: ask the keyboard, too.
        let held = NSEvent.modifierFlags.union(event?.modifierFlags ?? [])
        let isRightClick = event?.type == .rightMouseUp || held.contains(.control)
        if !isRightClick, held.contains(.option) {
            if popover.isShown { popover.performClose(nil) }
            controller.toggleShowAll()
        } else if isRightClick {
            if popover.isShown { popover.performClose(nil) }
            showMenu(from: sender)
        } else {
            togglePopover()
        }
    }

    /// Gives the keyboard back after a link that opened no window.
    func leaveIfNothingShows() {
        guard NSApp.isActive, !popover.isShown, NSApp.modalWindow == nil, !NSApp.windows.contains(where: \.isKeyWindow)
        else { return }
        controller.lastOtherApp?.activate()
    }

    /// Opens the bar or closes it, for a link.
    func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { showPanel() }
    }

    private func togglePopover() {
        // The bar opened under the pointer just as the user clicked: the click meant to open it.
        if Date().timeIntervalSince(hoverOpened) < 1 {
            hoverOpened = .distantPast
            hoverWatch?.cancel()
            guard !popover.isShown else { return popover.behavior = .transient }
            // Something closed it just before the click arrived. The app that gets the keyboard
            // back at this moment must not close it again.
            popover.behavior = .applicationDefined
            showPanel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !controller.isAddingAccess else { return }
                popover.behavior = .transient
            }
            return
        }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard Date().timeIntervalSince(lastClose) > Self.reopenGuard else { return }
        showPanel()
    }

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        // The shortcut shows at the right of this item, grey, like every menu shortcut:
        // the quiet place where Mac users look for one.
        if !controller.isPaused, controller.canSearch || controller.hotkey != nil {
            let search = menu.addItem(
                withTitle: String(localized: "Search Hidden Icons"), action: #selector(searchChosen), keyEquivalent: "")
            search.target = self
            if let hotkey = controller.hotkey {
                search.keyEquivalent = hotkey.menuKeyEquivalent
                search.keyEquivalentModifierMask = hotkey.modifierFlags
            }
            menu.addItem(.separator())
        }
        let showAll = menu.addItem(
            withTitle: controller.isPaused
                ? String(localized: "Hide Icons Again") : String(localized: "Show All Icons"),
            action: controller.isPaused ? #selector(resume) : #selector(pause), keyEquivalent: "")
        showAll.target = self
        if let shortcut = controller.hotkeys[.showAll] {
            showAll.keyEquivalent = shortcut.menuKeyEquivalent
            showAll.keyEquivalentModifierMask = shortcut.modifierFlags
        }
        if !controller.profiles.isEmpty, controller.canSwitchLayout {
            let profiles = NSMenu()
            for profile in controller.profiles {
                let item = profiles.addItem(
                    withTitle: profile.name, action: #selector(profileChosen), keyEquivalent: "")
                item.target = self
                item.representedObject = profile.name
                item.state = controller.isInUse(profile) ? .on : .off
            }
            menu.addItem(withTitle: String(localized: "Profiles"), action: nil, keyEquivalent: "").submenu = profiles
        }
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(settingsChosen), keyEquivalent: ",")
            .target = self
        menu.addItem(.separator())
        let permissions = String(localized: "Permissions…")
        menu.addItem(
            withTitle: controller.isReady ? permissions : "⚠️ " + permissions, action: #selector(permissionsChosen),
            keyEquivalent: ""
        ).target = self
        let update = controller.updateChecker.offered.map { String(localized: "Version \($0) Is Available…") }
        menu.addItem(
            withTitle: update ?? String(localized: "Check for Updates…"), action: #selector(updatesChosen),
            keyEquivalent: ""
        ).target = self
        menu.addItem(withTitle: String(localized: "About Barvane"), action: #selector(aboutChosen), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        menu.addItem(
            withTitle: String(localized: "Uninstall Barvane…"), action: #selector(uninstallChosen), keyEquivalent: ""
        )
        .target = self
        // Apart from Quit, so a slip from the frequent item never lands on the rare one.
        menu.addItem(.separator())
        menu.addItem(
            withTitle: String(localized: "Quit Barvane"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        // Let the system place the menu under the status item. A manual popUp(at:) from
        // the button's bounds lands inside the menu bar (the button is shorter than the
        // bar), so AppKit clips the first item behind a scroll arrow.
        // performClick tracks the menu synchronously; detach it afterwards so a left
        // click opens the panel again.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
        waitForExit()
    }

    // Tracking blocks until dismissal. Let other main-queue work run meanwhile.
    private func nextTurn(_ action: @escaping @MainActor () -> Void) {
        RunLoop.main.perform { MainActor.assumeIsolated { action() } }
    }

    private func showMenuCopy(
        _ entries: [MenuCopyEntry], request: UUID, choose: @escaping @MainActor (Int) -> Void
    ) {
        nextTurn { [self] in
            guard let session = controller.menuCopySession, session.request == request else { return }
            let menu = menuCopy(entries, choose: choose)
            let interrupted = popUp(menu, at: session.itemID)
            guard interrupted, session.fromPanel else { return controller.menuCopyClosed(request) }

            // Give AppKit a turn to finish the switch, then try the same menu once.
            nextTurn { [self] in
                guard controller.menuCopySession?.request == request else { return }
                defer { controller.menuCopyClosed(request) }
                guard
                    MenuCopy.canRetry(
                        panelShown: popover.isShown, isFrontmost: isFrontmost, buttons: NSEvent.pressedMouseButtons)
                else { return }
                logger.info("Showing the menu again after activation interrupted tracking")
                _ = popUp(menu, at: session.itemID)
            }
        }
    }

    /// True if a switch to Barvane may have cut menu tracking short.
    private func popUp(_ menu: NSMenu, at itemID: String) -> Bool {
        guard popover.isShown, let view = popover.contentViewController?.view else {
            guard let button = statusItem.button else { return false }
            statusItem.menu = menu
            button.performClick(nil)
            statusItem.menu = nil
            return false
        }
        // Clicks in the copy, or the one that dismisses it, belong to the copy, not the panel.
        outsideClicks?.stop()
        // Frames are from SwiftUI, top-left origin; the menu's top-left goes at the cell's bottom-left.
        // No known cell (filtered out or moved during the read): drop in near the panel's top.
        let at = cellFrames[itemID].map { CGPoint(x: $0.minX, y: $0.maxY) } ?? CGPoint(x: view.bounds.midX, y: 40)
        let y = view.isFlipped ? at.y : view.bounds.height - at.y
        let wasFrontmost = isFrontmost
        let start = ProcessInfo.processInfo.systemUptime
        let selected = menu.popUp(positioning: nil, at: NSPoint(x: at.x, y: y), in: view)
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        // The menu took the message that ⌘ was let go.
        controller.commandKey(isDown: NSEvent.modifierFlags.contains(.command))
        guard popover.isShown else { return false }
        outsideClicks?.start()
        return MenuCopy.mayHaveLostTracking(
            wasFrontmost: wasFrontmost, selected: selected, elapsed: elapsed,
            event: NSApp.currentEvent.flatMap { $0.timestamp >= start ? $0.type : nil })
    }

    private func menuCopy(_ entries: [MenuCopyEntry], choose: @escaping @MainActor (Int) -> Void) -> NSMenu {
        let menu = NSMenu()
        // The app decides what is enabled, not Barvane's responder chain.
        menu.autoenablesItems = false
        for entry in entries {
            if entry.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let item = menu.addItem(withTitle: entry.title, action: nil, keyEquivalent: "")
            item.isEnabled = entry.isEnabled
            item.state = entry.isChecked ? .on : .off
            if entry.children.isEmpty {
                item.target = self
                item.action = #selector(copyChosen(_:))
                item.tag = entry.handle
                item.representedObject = choose
            } else {
                item.submenu = menuCopy(entry.children, choose: choose)
            }
        }
        return menu
    }

    @objc private func copyChosen(_ sender: NSMenuItem) {
        let choose = sender.representedObject as? @MainActor (Int) -> Void
        closeThen { choose?(sender.tag) }
    }

    @objc private func profileChosen(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { controller.useProfile(named: name) }
    }

    @objc private func pause() { controller.showAll() }
    @objc private func resume() { controller.isPaused = false }
    /// The menu is still closing: open the window once it is gone.
    @objc private func settingsChosen() {
        DispatchQueue.main.async { [weak self] in self?.showSettings() }
    }

    func show(_ page: PageWindows.Page) {
        previousApp = nil
        if popover.isShown { closeThen {} }
        pages.show(page)
    }

    /// Chosen by the user, so it looks at once. A link only opens the window.
    private func showUpdates() {
        show(.updates)
        controller.updateChecker.check()
    }

    /// The menu is still closing: open the window once it is gone.
    private func showLater(_ page: PageWindows.Page) { DispatchQueue.main.async { [weak self] in self?.show(page) } }
    @objc private func permissionsChosen() { showLater(.permissions) }
    @objc private func updatesChosen() { DispatchQueue.main.async { [weak self] in self?.showUpdates() } }
    @objc private func aboutChosen() { showLater(.about) }

    func showSettings() {
        // The window keeps the keyboard; the app used before doesn't get it back.
        previousApp = nil
        if popover.isShown { closeThen {} }
        if controller.asksForListFile { return controller.chooseListFile() }
        settingsWindow.show()
    }

    /// Looks whether another app's icon got right of Barvane's, and if so moves it back
    /// (`IconPlace`): a moment after launch, and whenever the bar closes.
    func keepIconAtRight() {
        guard !isCheckingPlace, iconMoves < IconPlace.maxMoves else { return }
        isCheckingPlace = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { isCheckingPlace = false }
            // Twice: icons are briefly out of place while the menu bar restarts or lays out.
            for look in 1...2 {
                if look == 2 { try? await Task.sleep(for: .seconds(1.5)) }
                let edges = await controller.iconEdges()
                guard !popover.isShown,
                    IconPlace.needsMove(own: edges.own, others: edges.others, moves: iconMoves)
                else { return }
            }
            iconMoves += 1
            // A new name on the same item doesn't move it (macOS 27.0.1): it takes a new item.
            NSStatusBar.system.removeStatusItem(statusItem)
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            setUpIcon(named: controller.prepareIconPlace(next: true))
            updateToolTip()
            logger.info("icon moved back to the right")
        }
    }
    /// Like the shortcut: the panel opens with the keyboard, ready for typing.
    @objc private func searchChosen() {
        // The menu is still closing; open once it is gone so the panel can take the keyboard.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            showPanel(fromKeyboard: true)
            // A panel that was already open skips `panelOpened`; this shows its field too.
            _ = controller.handlePanelKey(.openSearch)
        }
    }

    @objc private func uninstallChosen() {
        // An accessory app's alert would open behind the frontmost app.
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Uninstall Barvane?")
        alert.informativeText = String(
            localized: "All icons come back to the menu bar. Barvane and its settings move to the Trash.")
        // No default button, so Return can't trash the app by accident; Esc still cancels.
        let trash = alert.addButton(withTitle: String(localized: "Move to Trash"))
        trash.hasDestructiveAction = true
        trash.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            // On success Barvane has already quit.
            guard let failure = await controller.uninstall() else { return }
            NSApp.activate()
            let error = NSAlert()
            error.alertStyle = .critical
            error.messageText = failure
            error.runModal()
        }
    }
}
