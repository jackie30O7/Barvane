import AppKit
import BarvaneCore
import Observation
import os

private let logger = Log.logger("controller")

/// Reacts to app launches, quits and user actions. No polling while idle.
@MainActor
@Observable
final class ShelfController {

    struct AppEntry: Identifiable, Equatable {
        let bundleID: String
        let name: String
        let icon: NSImage?
        /// False for a hidden app that is not running: it is listed so the user still
        /// sees everything in the shelf and can take it out.
        var isRunning = true
        var id: String { bundleID }
    }

    struct PanelEntry: Identifiable, Equatable {
        let bundleID: String
        /// Nil for a hidden app that is not running: it has no menu bar icon to open,
        /// so clicking it launches the app instead.
        let item: MenuBarItem?
        /// Set for a hidden app that runs but whose icons the scan did not find (see
        /// `Allowlist.needsUnscannedEntry`). Clicking it lends the app its switch first and looks
        /// for its icon then.
        var pid: pid_t? = nil
        let title: String
        let icon: NSImage?
        /// One of macOS's own icons (`SystemItems`), which are always there to open.
        var system: SystemItem? = nil
        var isRunning: Bool { item != nil || pid != nil || system != nil }
        var id: String {
            if let system { return "system:\(system.id)" }
            if let item { return item.id }
            return pid != nil ? "unscanned:\(bundleID)" : "notRunning:\(bundleID)"
        }
    }

    /// Delays of the one-shot checks for a status item after a never-seen app launches.
    static let newAppChecks: [Duration] = [.seconds(3), .seconds(10)]
    /// Candidates are dropped right after the last check.
    static let candidateLifetime: Duration = .seconds(11)
    static let launchDebounce: Duration = .milliseconds(500)
    /// How long an app lent its switch that was never laid out may take to publish its icons:
    /// MenuBarAgent applies the switched-on entry first.
    static let lendTimeout = MenuBarAgentWatch.applyTimeout
    /// A click on an icon that fails this soon brings the panel back with the reason.
    /// Later, the user has likely moved on, and the reason waits for the next opening.
    static let failureReopenWindow: Duration = .seconds(5)

    // Derived lists are rebuilt only when their inputs change, never per SwiftUI render.
    private(set) var appEntries: [AppEntry] = []
    private(set) var panelEntries: [PanelEntry] = []
    /// Always hidden icons that a search finds, after `panelEntries` in the navigator's numbering.
    private(set) var searchOnlyEntries: [PanelEntry] = []

    func entry(at index: Int) -> PanelEntry? {
        if panelEntries.indices.contains(index) { return panelEntries[index] }
        let rest = index - panelEntries.count
        return searchOnlyEntries.indices.contains(rest) ? searchOnlyEntries[rest] : nil
    }
    private(set) var hidden: Set<String>
    /// macOS's own icons the user hid (`SystemItems`).
    private(set) var hiddenSystem: Set<String> {
        didSet { if hiddenSystem != oldValue { prefs.hiddenSystemItems = hiddenSystem } }
    }
    private var allHidden: Set<String> { hidden.union(hiddenSystem) }
    private(set) var appOrder: [String]
    private(set) var isScanning = false
    private(set) var isBusy = false {
        didSet {
            if !isBusy, oldValue { checkProfiles() }
            guard !isBusy, let name = waitingProfile else { return }
            waitingProfile = nil
            // Once whatever ended the opening has finished.
            Task { [weak self] in self?.useProfile(named: name) }
        }
    }
    /// A profile asked for by a link while an icon was being opened.
    @ObservationIgnored private var waitingProfile: String?

    struct MenuCopySession {
        enum Phase { case reading, slow, open }

        // A second click on the same icon must not reuse a pending read.
        let request = UUID()
        let itemID: String
        let fromPanel: Bool
        var phase = Phase.reading
    }

    private(set) var menuCopySession: MenuCopySession?
    // Avoid flashing the spinner for fast reads.
    static let slowMenuRead: Duration = .milliseconds(300)
    @ObservationIgnored private var isPanelOpen = false
    var acceptsOpen: Bool { !isBusy && menuCopySession == nil }
    /// A move to /Applications started from the panel is under way.
    private(set) var isMoving = false
    /// The last thing that happened, until the panel has shown it (see `PanelNotes`).
    private(set) var notes = PanelNotes()
    /// Why hiding doesn't work right now. Unlike a note it stays while it holds, and
    /// goes once hiding works again or nothing needs hiding.
    private(set) var hidingProblem: String?
    private(set) var accessSetup = AccessSetup(
        manual: AccessibilityTrust.isAddedByHand, grant: AccessibilityTrust.grant
    ) {
        didSet {
            if oldValue.isPinned != accessSetup.isPinned { addingAccessChanged(accessSetup.isPinned) }
        }
    }
    var isTrusted: Bool { accessSetup.grant == .allApps }
    var isAddingAccess: Bool { accessSetup.isPinned }
    /// On while registered, also when macOS still waits for the user's approval.
    private(set) var opensAtLogin = false
    private(set) var loginItemNeedsApproval = false

    /// Nothing was remembered before this launch.
    let isFirstRun: Bool
    /// Called once Accessibility is granted while Barvane runs.
    @ObservationIgnored var onTrustGranted: (() -> Void)?
    /// Tells the status item to keep the panel open while the user adds Barvane.
    @ObservationIgnored var onAddingAccessChange: ((Bool) -> Void)?
    /// Makes the panel take keystrokes (set by the status item, which owns the panel).
    @ObservationIgnored var takeKeyboard: (() -> Void)?
    /// Opens the panel (set by the status item), to show why a click on an icon failed.
    @ObservationIgnored var showPanel: (() -> Void)?
    @ObservationIgnored var showMenuCopy:
        ((_ entries: [MenuCopyEntry], _ request: UUID, _ choose: @escaping @MainActor (Int) -> Void) -> Void)?
    @ObservationIgnored var closePanel: (() -> Void)?
    /// Called when the shortcut changes, so the status item's tooltip can show it.
    @ObservationIgnored var onHotkeyChange: (() -> Void)?

    /// Where an app's icon goes the first time it appears.
    var newAppTier: IconTier {
        didSet {
            prefs.hideNewApps = hideNewApps
            prefs.hideNewAppsAlways = newAppTier == .never
        }
    }
    private var hideNewApps: Bool { newAppTier != .shown }

    /// Searching the bar finds the always hidden icons too.
    var searchesNeverShown: Bool {
        didSet {
            guard searchesNeverShown != oldValue else { return }
            prefs.searchesNeverShown = searchesNeverShown
            rebuildEntries()
        }
    }

    /// Hidden apps that are not running also appear in the shelf, greyed out.
    var showsNotRunningApps: Bool {
        didSet {
            guard showsNotRunningApps != oldValue else { return }
            prefs.showsNotRunningApps = showsNotRunningApps
            rebuildEntries()
        }
    }

    /// The bar's icons show in the menu bar while an external display is connected.
    var showsOnExternalDisplay: Bool {
        didSet {
            guard showsOnExternalDisplay != oldValue else { return }
            prefs.showsOnExternalDisplay = showsOnExternalDisplay
            conditionsWanted()
        }
    }

    /// Hidden icons that show by themselves while a condition holds.
    private(set) var showRules: [ShowRule] {
        didSet {
            guard showRules != oldValue else { return }
            prefs.showRules = showRules
            conditionsWanted()
        }
    }

    /// Named layouts to switch between.
    private(set) var profiles: [Profile] {
        didSet {
            guard profiles != oldValue else { return }
            prefs.profiles = profiles
            if profiles.map(\.trigger) != oldValue.map(\.trigger) {
                // From now on, not for how the Mac is already.
                lastSetup = needsSetup ? readSetup() : nil
                updateConditionWatches()
            }
        }
    }

    /// The bar shows names under its icons.
    var showsNames: Bool {
        didSet {
            guard showsNames != oldValue else { return }
            prefs.showsNames = showsNames
            updateColumns()
        }
    }

    /// Icons shown with Show All Icons hide again by themselves.
    var hidesAgain: Bool {
        didSet {
            guard hidesAgain != oldValue else { return }
            prefs.hidesAgain = hidesAgain
            if !hidesAgain { hideAgain?.cancel() }
        }
    }
    static let hideAgainDelay: Duration = .seconds(30)
    @ObservationIgnored private var hideAgain: Task<Void, Never>?

    /// The pointer is in the menu bar, or a menu is open anywhere.
    private static var isMenuBarInUse: Bool {
        let point = NSEvent.mouseLocation
        if NSScreen.screens.contains(where: { $0.frame.contains(point) && point.y >= $0.visibleFrame.maxY }) {
            return true
        }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let menu = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.contains { $0[kCGWindowLayer as String] as? Int == menu }
    }

    /// Show All Icons, as the user or a link asks for it. Starting with Option held, or a menu
    /// bar that needs a restart, shows them for as long as it takes instead.
    func showAll() {
        isPaused = true
        hideAgain?.cancel()
        guard hidesAgain else { return }
        hideAgain = Task { [weak self] in
            try? await Task.sleep(for: Self.hideAgainDelay)
            // Not under the user's hands: an open menu would go with its icon.
            while !Task.isCancelled, Self.isMenuBarInUse { try? await Task.sleep(for: .seconds(3)) }
            guard !Task.isCancelled else { return }
            self?.isPaused = false
        }
    }

    /// The bar opens when the pointer rests on the Barvane icon.
    var opensOnHover: Bool {
        didSet { if opensOnHover != oldValue { prefs.opensOnHover = opensOnHover } }
    }

    let updateChecker: UpdateChecker

    private(set) var iconStyle: IconStyle
    private(set) var iconImage: Data?
    /// The Barvane icon should look different (set by the status item).
    @ObservationIgnored var onIconChange: (() -> Void)?

    /// Hidden apps the bar leaves out too (`IconTier.never`).
    private(set) var neverShown: Set<String> {
        didSet { if neverShown != oldValue { prefs.neverShown = neverShown } }
    }

    /// Opens About, Updates or Permissions (set by the status item).
    @ObservationIgnored var openPage: ((PageWindows.Page) -> Void)?
    /// The user has answered for the menu bar list (set by the status item).
    @ObservationIgnored var onListAnswer: (() -> Void)?

    /// For the Permissions window: reads again what may have changed in System Settings.
    /// - Parameter thoroughly: also asks a new process, which macOS answers without its cache.
    func lookAtPermissions(thoroughly: Bool) {
        if !isTrusted, thoroughly || AccessibilityTrust.grant != accessSetup.grant { trustMayHaveChanged() }
        refreshLoginItem()
    }

    /// Opens the settings window (set by the status item).
    @ObservationIgnored var openSettings: (() -> Void)?
    @ObservationIgnored private var isSettingsOpen = false

    func settingsOpened() {
        AppLooks.forget()
        isSettingsOpen = true
        refreshLoginItem()
        refreshItems()
    }

    func settingsClosed() {
        isSettingsOpen = false
        recordingSlot = nil
        if !isPanelOpen { shownRows.panelClosed() }
    }

    /// The zone Tab or an arrow chose, while the panel still shows it. The navigator hears of a zone
    /// going only at the next key, so the views ask here.
    var panelFocus: PanelNavigator.Zone? {
        navigator.focus.flatMap { panelZones.contains($0) ? $0 : nil }
    }

    /// Nothing is hidden yet: the panel offers Choose Apps… where the icons would be.
    var showsChooseApps: Bool {
        isReady && !isPaused && panelEntries.isEmpty && !isScanning && allHidden.isSubset(of: neverShown)
    }

    /// The panel's keyboard state: search query, matches, selection, search field.
    private(set) var navigator = PanelNavigator(columns: PanelMetrics.columns)

    /// What the panel shows: the icons that match the search, best first.
    var visibleEntries: [PanelEntry] {
        navigator.results.compactMap(entry(at:))
    }

    /// Searching and opening an icon only mean something while there are icons.
    private var hasIconKeys: Bool { isTrusted && !isPaused && canSearch }

    /// There is an icon in the bar, or one that a search would find.
    var canSearch: Bool { !panelEntries.isEmpty || !searchOnlyEntries.isEmpty }

    /// What Tab and the arrows move between, in panel order: what the panel shows and
    /// can press now.
    private var panelZones: [PanelNavigator.Zone] {
        var shown = PanelNavigator.Shown()
        shown.icons = hasIconKeys
        shown.resume = isPaused
        shown.chooseApps = showsChooseApps
        shown.restartMenuBar = menuBarProblem != nil
        shown.moveToApplications = canMoveToApplications
        return PanelNavigator.zones(for: shown)
    }

    /// A key-down while the panel is open, already translated (`PanelKeyRoute`). Returns
    /// what the panel must do; `.ignored` lets the event go on to the system. Escape
    /// always closes.
    /// `isRepeat`: the key is held down (`PanelNavigator.handle`).
    func handlePanelKey(_ route: PanelKeyRoute, isRepeat: Bool = false) -> PanelNavigator.Effect {
        guard isReady else { return route == .key(.escape) ? .close : .ignored }
        let route = NSApp.userInterfaceLayoutDirection == .rightToLeft ? route.mirrored : route
        updateNavigatorZones()
        if !hasIconKeys {
            // Without icons there is no search: only Tab, Escape, the arrows (which start
            // at the top) and the keys that work where Tab or the arrows went.
            switch route {
            case .key(.tab), .key(.backTab), .key(.escape), .key(.left), .key(.right), .key(.up), .key(.down): break
            case .key(.returnKey), .key(.space), .key(.moveItemUp), .key(.moveItemDown):
                if navigator.isOnIcons { return .ignored }
            default: return .ignored
            }
        }
        switch route {
        case .passThrough, .textInput:
            return .ignored
        case .openSearch:
            navigator.openSearch()
            return .handled
        case .number(let number):
            return navigator.open(number: number, isRepeat: isRepeat)
        case .key(let key):
            let effect = navigator.handle(key, isRepeat: isRepeat)
            switch effect {
            case .activate(.settings):
                openSettings?()
            case .activate(.resume):
                isPaused = false
            case .activate(.chooseApps):
                openSettings?()
            case .activate(.moveToApplications):
                moveToApplications()
            case .activate(.restartMenuBar):
                restartMenuBar()
            default:
                return effect
            }
            return .handled
        }
    }

    /// System Settings at Menu Bar, where macOS shows or hides its own items and where the
    /// apps Barvane hides are switched off. Opening it makes no request.
    func openMenuBarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func updateNavigatorZones() {
        navigator.setZones(panelZones)
    }

    var acceptsTyping: Bool { isReady && hasIconKeys }

    /// What the field should show instead of `text`, if anything (`PanelNavigator.edit`).
    func editSearch(_ text: String, isComposing: Bool) -> String? {
        guard acceptsTyping else { return nil }
        updateNavigatorZones()
        return navigator.edit(text, isComposing: isComposing)
    }

    /// Drops what an input method is composing, so it never comes back into a search
    /// that was cleared.
    @ObservationIgnored var discardComposition: (() -> Void)?

    /// The field's clear button.
    func clearSearch() {
        discardComposition?()
        navigator.clearSearch()
    }

    /// The panel opened: from the shortcut, the search field shows and the first icon is
    /// selected, so typing and Return both work at once.
    func panelOpened(fromKeyboard: Bool) {
        if fromKeyboard { navigator.openSearch() }
        isPanelOpen = true
        if isAddingAccess { watchGrantWhileAdding() }
        // Before Accessibility is granted the panel shows the request instead of notes.
        notes.panelOpened(showsNotes: isReady)
    }

    /// Which setup screen the panel shows, `.ready` once it can show the icons. A copy that
    /// can't hide (see `canHide`) never reads the list, so it needs Accessibility only.
    var setupStep: SetupStep {
        guard canHide else { return isTrusted ? .ready : .accessibility }
        return SetupStep.next(trusted: isTrusted, list: listStatus)
    }

    /// The panel can show the icons and the notes under them.
    var isReady: Bool { setupStep == .ready }

    /// The panel closed: what it showed has been seen. Safe to call more than once.
    func panelClosed() {
        isPanelOpen = false
        if !isSettingsOpen { shownRows.panelClosed() }
        // Closing the panel ends this try at adding Barvane: no spinner left waiting, and
        // the next open reads the grant afresh. A grant made later still takes effect.
        if accessSetup.phase != .idle { accessSetup.stop() }
        // A copy asked for from the panel would open over nothing, or over a panel opened since.
        if menuCopySession?.fromPanel == true { menuCopySession = nil }
        navigator.reset()
        notes.panelClosed()
        refusedHotkey = nil
        // The new order now, not under the pointer once the bar is open again.
        if sortsByUse { rebuildEntries() }
    }

    /// Temporarily shows every icon. Not remembered across launches.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            hideAgain?.cancel()
            if isPaused {
                switchKeeper.cancel()
                stallChecks.cancel()
                stallWatch.reset()
                if !isNotShown { menuBarProblem = nil }
                notes.everythingShown()
            }
            apply()
            if !isPaused { checkProfiles() }
        }
    }

    /// The global shortcuts the user recorded.
    private(set) var hotkeys: [ShortcutSlot: KeyCombo] = [:]
    /// The one that opens the bar.
    var hotkey: KeyCombo? { hotkeys[.bar] }
    /// A new shortcut macOS just refused. It was an attempt, so it is said until the
    /// panel closes.
    private var refusedHotkey: (slot: ShortcutSlot, combo: KeyCombo)?
    /// Saved shortcuts that aren't registered: macOS or another app holds them. Said for as
    /// long as that holds.
    private var takenHotkeys: Set<ShortcutSlot> = []
    /// Why a shortcut doesn't work; shown under its setting.
    func hotkeyProblem(_ slot: ShortcutSlot) -> String? {
        let refused = refusedHotkey?.slot == slot ? refusedHotkey?.combo : nil
        return (refused ?? (takenHotkeys.contains(slot) ? hotkeys[slot] : nil)).map(Self.shortcutTaken)
    }

    /// Registers the saved shortcuts again and remembers which macOS took.
    private func registerSavedHotkeys() {
        takenHotkeys = Set(ShortcutSlot.allCases.filter { !HotkeyCenter.shared.register(hotkeys[$0], for: $0) })
    }
    /// While the settings record a new shortcut the current ones are off, so pressing one
    /// again records it instead of using it.
    var recordingSlot: ShortcutSlot? {
        didSet {
            guard recordingSlot != oldValue else { return }
            if recordingSlot != nil {
                refusedHotkey = nil
                takenHotkeys = []
                HotkeyCenter.shared.unregisterAll()
            } else {
                registerSavedHotkeys()
            }
        }
    }
    var isRecordingHotkey: Bool { recordingSlot != nil }

    /// Show All Icons as a switch, for its shortcut.
    func toggleShowAll() {
        guard isReady else { return }
        if isPaused { isPaused = false } else { showAll() }
    }

    /// ⌘ is held while the bar has the keyboard: the icons show the numbers that open them.
    private(set) var showsNumbers = false
    func commandKey(isDown: Bool) {
        if isDown != showsNumbers { showsNumbers = isDown }
    }

    /// The bar starts with the icons opened most, instead of the order in the settings.
    var sortsByUse: Bool {
        didSet {
            guard sortsByUse != oldValue else { return }
            prefs.sortsByUse = sortsByUse
            rebuildEntries()
        }
    }
    @ObservationIgnored private var useCounts = UseCounts()

    /// How large the icons in the bar are.
    var barIconSize: BarIconSize {
        didSet {
            guard barIconSize != oldValue else { return }
            prefs.barIconSize = barIconSize
            updateColumns()
        }
    }

    private func updateColumns() {
        navigator.columns = PanelMetrics.columns(named: showsNames, size: barIconSize)
    }

    let ownID: String
    /// Why this copy cannot hide, if it cannot (see `InstallLocation`).
    let installProblem: InstallLocation.Problem?
    /// Only the copy in /Applications that LaunchServices knows hides icons: one copy owns
    /// the switches and their record (a second one sharing the settings would fight it),
    /// and a copy run from elsewhere may lose its grants.
    var canHide: Bool { installProblem == nil }

    @ObservationIgnored private let prefs: Preferences
    @ObservationIgnored private let presser = ItemPresser()
    @ObservationIgnored private let scanQueue = DispatchQueue(label: "app.barvane.scan", qos: .userInitiated)
    @ObservationIgnored private var items: [MenuBarItem] = []
    /// Apps with an icon in the bar that the item scan did not find, typically folded
    /// behind macOS's overflow arrow.
    @ObservationIgnored private var unscannedOwners: Set<String> = []
    /// Settings rows stay under the pointer until this panel closes.
    @ObservationIgnored private var shownRows = ShownRows()
    /// Pause hiding for the group, but only the clicked app can borrow a user's switch.
    @ObservationIgnored private var loan: (target: String, group: Set<String>)?
    private var lentGroup: Set<String> { loan?.group ?? [] }
    /// Hidden apps MenuBarAgent hasn't listed yet: their icons still show until it does.
    @ObservationIgnored private var unlisted: Set<String> = []
    @ObservationIgnored private var runningObservation: NSKeyValueObservation?
    @ObservationIgnored private var lastRunning: Set<String> = []
    @ObservationIgnored private var appChanges = RunningAppChanges()
    @ObservationIgnored private var hasAgentChanged = false
    /// Never-seen apps waiting for their status-item check, with the time after which
    /// they are dropped.
    @ObservationIgnored private var autoHideCandidates: [String: ContinuousClock.Instant] = [:]
    /// In-memory copy of `prefs.known`, for telling new apps apart (`considerNewApps`).
    @ObservationIgnored private var known: Set<String> = []
    /// In-memory copy of `prefs.iconless`.
    @ObservationIgnored private var iconless: Set<String>
    /// Waits for a lent app's icons; separate from `scanQueue` so a scan opened
    /// meanwhile does not queue behind it.
    @ObservationIgnored private let lendQueue = DispatchQueue(label: "app.barvane.lend", qos: .userInitiated)
    @ObservationIgnored private var runningCheckScheduled = false
    /// When the user last clicked an icon in the panel.
    @ObservationIgnored private var lastClick = ContinuousClock.Instant.now
    @ObservationIgnored private var trustObserver: NSObjectProtocol?
    @ObservationIgnored private var grantWatch: Task<Void, Never>?
    @ObservationIgnored private var addingObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var agentWatch = MenuBarAgentWatch(currentPID: nil)
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    /// Switches Barvane's apps in macOS's "Allow in the Menu Bar" list and keeps the record
    /// of what it switched off (see `MenuBarSwitches`).
    @ObservationIgnored private lazy var switches = MenuBarSwitches(
        store: ControlCenterListStore(), prefs: prefs, ownBundleID: ownID)
    @ObservationIgnored private lazy var systemSwitches = SystemSwitches(
        store: SystemSwitchPreferences(), prefs: prefs)
    /// macOS's own icons the last scan found in the menu bar.
    @ObservationIgnored private var systemItemsShown: Set<String> = []
    /// The app whose icon opened nothing while hidden, during this opening.
    @ObservationIgnored private var failedInPlace: String?
    /// The one of them whose menu is being opened.
    @ObservationIgnored private var systemLoan: String?
    @ObservationIgnored private var conditions = ShowConditions()
    @ObservationIgnored private lazy var powerWatch = PowerWatch { [weak self] in self?.setupMayHaveChanged() }
    @ObservationIgnored private var displayObserver: NSObjectProtocol?
    @ObservationIgnored private var triggerCheck: Task<Void, Never>?
    @ObservationIgnored private var appProfileRetry: Task<Void, Never>?
    @ObservationIgnored private var appProfileTries = 0
    /// The list's state as last read: whether Barvane can hide, or which setup step is next.
    private(set) var listStatus: MenuBarSwitches.Status = .noList {
        // Apps sharing a switch fold into one row only while the list can be read.
        didSet {
            guard (oldValue == .ready) != (listStatus == .ready) else { return }
            rebuildEntries()
            if listStatus == .ready { checkProfiles() }
        }
    }
    /// The user picked a file in the Open panel, and Barvane still can't open the list.
    private(set) var listChoiceFailed = false
    /// The panel steps aside while the Open panel for the list is on screen.
    private(set) var isChoosingListFile = false
    /// Barvane had switched apps off when it lost access to the list: the setup step says so.
    var listAccessLost: Bool { listStatus == .needsAccess && !switches.ledger.isEmpty }
    /// Checks the list again after MenuBarAgent restarts, the Mac wakes, the session comes
    /// back, the list file changes or a hidden app waits for its entry (see `SwitchKeeper`).
    @ObservationIgnored private lazy var switchKeeper = SwitchKeeper(
        isWanted: { [weak self] in self?.wantsReconcile ?? false },
        hasUnlisted: { [weak self] in !(self?.unlistedRunning.isEmpty ?? true) },
        reconcile: { [weak self] trigger, isLast in self?.reconcile(trigger, isLast: isLast) })
    @ObservationIgnored private lazy var listWatch = ListFileWatch { [weak self] in
        self?.switchKeeper.trigger(.listChanged)
    }

    /// Why the menu bar doesn't follow the switches, with the "Restart Menu Bar" row.
    enum MenuBarProblem: Equatable {
        /// Switched-off items stayed: MenuBarAgent stopped applying changes.
        case stalled
        /// Hidden apps still drawn that MenuBarAgent hasn't listed, by bundle ID.
        case unlisted(Set<String>)
        /// Entries whose icons didn't come back, by switch key:
        /// MenuBarAgent stopped applying changes. Said also while nothing is hidden.
        case notShown(Set<String>)
    }

    private(set) var menuBarProblem: MenuBarProblem? {
        didSet { if oldValue == .stalled, menuBarProblem != .stalled { stallWatch.reset() } }
    }
    /// The user's restart of the menu bar is under way: the row's button waits.
    private(set) var isRestartingMenuBar = false
    /// Checks about 1.5 s after a switch-off that the items left the menu bar.
    @ObservationIgnored private lazy var stallChecks = StallCheckSchedule { [weak self] keys, generation in
        self?.runStallCheck(keys, generation: generation)
    }
    @ObservationIgnored private var stallWatch = StallWatch()
    /// About 1.5 s after switching entries back on: did their items come back?
    @ObservationIgnored private lazy var shownChecks = StallCheckSchedule { [weak self] keys, generation in
        self?.runShownCheck(keys, generation: generation)
    }
    @ObservationIgnored private var secondShownLook: Int?
    /// The next stall check also looks for hidden apps still waiting for their entry.
    @ObservationIgnored private var checksUnlisted = false
    /// Quit, logout or Uninstall is under way: nothing hides any more, only the restore runs.
    @ObservationIgnored private(set) var isShuttingDown = false
    /// macOS logs out, restarts or shuts down: a failed restore is logged, not asked about.
    @ObservationIgnored private(set) var isPoweringOff = false
    init(prefs: Preferences = Preferences()) {
        self.prefs = prefs
        updateChecker = UpdateChecker(prefs: prefs)
        isFirstRun = prefs.known.isEmpty
        hidden = prefs.hidden
        hiddenSystem = prefs.hiddenSystemItems
        showsOnExternalDisplay = prefs.showsOnExternalDisplay
        showRules = prefs.showRules
        profiles = prefs.profiles
        opensOnHover = prefs.opensOnHover
        showsNames = prefs.showsNames
        hidesAgain = prefs.hidesAgain
        iconStyle = prefs.iconStyle
        iconImage = prefs.iconImage
        neverShown = prefs.neverShown
        iconless = prefs.iconless
        appOrder = prefs.appOrder
        newAppTier = prefs.hideNewApps ? (prefs.hideNewAppsAlways ? .never : .bar) : .shown
        searchesNeverShown = prefs.searchesNeverShown
        showsNotRunningApps = prefs.showsNotRunningApps
        barIconSize = prefs.barIconSize
        sortsByUse = prefs.sortsByUse
        useCounts = prefs.useCounts
        hotkeys = ShortcutSlot.allCases.reduce(into: [:]) { $0[$1] = prefs.hotkey(for: $1)?.relabeled }
        ownID = Bundle.main.bundleIdentifier ?? ""
        installProblem = Self.findInstallProblem(bundleID: ownID)
    }

    private static func findInstallProblem(bundleID: String) -> InstallLocation.Problem? {
        let own = Bundle.main.bundleURL
        func resolved() -> String? {
            guard !bundleID.isEmpty else { return nil }
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(AppIdentity.canonicalPath)
        }
        var problem = InstallLocation.problem(bundlePath: AppIdentity.canonicalPath(own), resolvedPath: resolved())
        // Right after a move, LaunchServices may still point at the download's
        // translocated view or at the trashed copy: register this copy and look again.
        if case .otherCopy(let path) = problem, path.map(InstallLocation.isLeftover) ?? true {
            LSRegisterURL(own as CFURL, true)
            problem = InstallLocation.problem(bundlePath: AppIdentity.canonicalPath(own), resolvedPath: resolved())
        }
        return problem
    }

    /// Why hiding is off because of where Barvane runs. Kept apart from `notes`, which
    /// go once seen, so it never goes away while it holds.
    var installMessage: String? {
        switch installProblem {
        case .outsideApplications:
            return String(localized: "To hide icons, Barvane must run from the Applications folder.")
        case .otherCopy(let path?):
            let folder = FileManager.default.displayName(atPath: (path as NSString).deletingLastPathComponent)
            return String(
                localized:
                    "Another copy of Barvane, in \(folder), stops this one from hiding icons. Move it to the Trash and open Barvane again."
            )
        case .otherCopy(nil):
            return String(localized: "macOS doesn’t know this copy of Barvane yet. Quit it and open it again.")
        case nil:
            return nil
        }
    }

    /// The panel offers the move a downloaded copy makes by itself at launch.
    var canMoveToApplications: Bool {
        installProblem == .outsideApplications && AppMover.canMove(bundleID: ownID) && !isMoving
    }

    // MARK: - Lifecycle

    func start() {
        // First: the Option check below already reads and writes the list.
        renewListAccess()
        // Safe mode: hold Option while launching to start with everything visible. Every
        // switch Barvane turned off goes back on.
        if NSEvent.modifierFlags.contains(.option) { isPaused = true }
        refreshLoginItem()
        // Also while trusted: hiding must stop the moment the grant goes.
        watchForTrust()

        let running = runningBundleIDs
        // First launch: everything that runs now is "known" and stays visible.
        if prefs.known.isEmpty { prefs.known = running }
        known = prefs.known
        lastRunning = running
        agentWatch = MenuBarAgentWatch(currentPID: MenuBarAgentWatch.currentPID())

        // KVO on runningApplications, not didLaunchApplicationNotification: the
        // notification is not posted for LSUIElement apps, which most menu bar apps are.
        runningObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new, .old]) {
            @Sendable [weak self] _, change in
            let started = change.newValue ?? []
            let ended = change.oldValue ?? []
            DispatchQueue.main.async { self?.runningAppsChanged(started: started, ended: ended) }
        }
        watchSleepAndSessions()
        // A shortcut another app took meanwhile is kept, so it works again once freed.
        if !hotkeys.isEmpty { registerSavedHotkeys() }
        // Apps launched at login before Barvane and never seen: check them like new ones.
        considerNewApps(running.subtracting(known))
        updateConditionWatches()
        conditions = readConditions()
        // The launch reconcile: after a crash this is what puts the switches right again.
        switchKeeper.reconcileNow(.launch)
        updateColumns()
        checkProfiles()
        updateChecker.schedule()
        scanItems()
    }

    /// Renews access to the list file from the bookmark saved when the user picked it. Also
    /// in a copy that can't hide: it still switches back on what Barvane switched off.
    private func renewListAccess() {
        guard let bookmark = prefs.listBookmark else { return }
        switch ListFileAccess.renew(from: bookmark) {
        case .ok, .failed: break
        case .refreshed(let fresh): prefs.listBookmark = fresh
        }
    }

    /// The switches live in a file and outlast sleep and a switch to another user, but the
    /// user or MenuBarAgent may have changed the list meanwhile, so it is checked again.
    private func watchSleepAndSessions() {
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, SwitchKeeper.Trigger)] = [
            (NSWorkspace.didWakeNotification, .woke),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionActivated),
        ]
        workspaceObservers = events.map { name, trigger in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.switchKeeper.trigger(trigger)
                    AppLooks.forget()
                    // A display or the power adapter may have changed during sleep.
                    self?.setupMayHaveChanged()
                }
            }
        }
        let front = NSWorkspace.shared.frontmostApplication
        lastFrontmostID = front?.bundleIdentifier
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { AppLooks.forget() } }
        if front != .current { lastOtherApp = front }
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    if let app, app != .current { self?.lastOtherApp = app }
                    self?.frontmostChanged(to: app?.bundleIdentifier)
                }
            })
        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.isPoweringOff = true }
            })
    }

    // MARK: - Who flipped a switch

    nonisolated private static let systemSettingsID = "com.apple.systempreferences"
    /// How long after System Settings leaves the front a switched-on entry still counts as
    /// the user's.
    private static let settingsGrace: Duration = .seconds(5)
    @ObservationIgnored private var lastFrontmostID: String?
    /// The app used last besides Barvane; gets the keyboard back after a link.
    @ObservationIgnored private(set) var lastOtherApp: NSRunningApplication?
    @ObservationIgnored private var settingsLeftAt: ContinuousClock.Instant?

    private func frontmostChanged(to id: String?) {
        if lastFrontmostID == Self.systemSettingsID, id != Self.systemSettingsID {
            settingsLeftAt = .now
            // macOS may not say that access was granted there.
            if !isTrusted { recheckTrust() }
        }
        lastFrontmostID = id
    }

    /// A delayed write can arrive just after the user leaves System Settings.
    private var settingsActive: Bool {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.systemSettingsID { return true }
        guard let left = settingsLeftAt else { return false }
        return ContinuousClock.now - left < Self.settingsGrace
    }

    /// The panel's button for a copy outside /Applications that did not move itself at
    /// launch. On success Barvane quits and the moved copy starts.
    func moveToApplications() {
        guard canMoveToApplications else { return }
        isMoving = true
        if let failure = AppMover.moveAndRelaunch(bundleID: ownID) {
            isMoving = false
            notes.post(.general(failure.message))
        } else {
            NSApp.terminate(nil)
        }
    }

    /// Shown when the automatic move at launch did not work.
    func reportMoveFailure(_ text: String) {
        notes.post(.general(text))
    }

    /// Quitting: every switch Barvane turned off goes back on. Returns false when some
    /// stay off (no access to the list any more); then the next launch, an Option-held
    /// launch or System Settings brings them back. Safe to call more than once.
    @discardableResult
    func prepareToQuit() -> Bool {
        beginShutdown()
        return restoreSwitches()
    }

    func stop() {
        prepareToQuit()
        runningObservation?.invalidate()
        runningObservation = nil
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        powerWatch.stop()
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        displayObserver = nil
        HotkeyCenter.shared.unregisterAll()
        ListFileAccess.stopAccessing()
    }

    /// Prepare one snapshot for the termination decision and the asynchronous check.
    var iconsToCheck: [String: Set<pid_t>] {
        isTrusted ? runningProcesses(ofKeys: switches.releasedKeys) : [:]
    }

    /// Wait for MenuBarAgent after Quit or Uninstall. Only confirmed missing icons
    /// warrant a warning. A silent agent leaves the record for the next launch.
    func iconsNotBack(_ running: [String: Set<pid_t>]) async -> Set<String> {
        guard !running.isEmpty else { return [] }
        try? await Task.sleep(for: MenuBarStall.checkDelay)
        guard case .checked(let shown, let missing) = await checkShownOffMain(running) else { return [] }
        switches.confirmShown(shown)
        guard !missing.isEmpty else { return [] }
        // Many icons coming back at once can take longer: a second look before saying so.
        try? await Task.sleep(for: MenuBarStall.checkDelay)
        guard
            case .checked(let late, let gone) = await checkShownOffMain(running.filter { missing.contains($0.key) })
        else { return [] }
        switches.confirmShown(late)
        guard !gone.isEmpty else { return [] }
        logIconsNotBack(gone.count)
        return gone
    }

    /// At Quit, from the alert's button: the user chose to restart the menu bar.
    func restartMenuBarBeforeQuitting() {
        let ok = MenuBarAgentWatch.restart() != nil
        logger.info("menu bar restarted at quit \(LogEvent.menuBarRestart.tag("ok=\(ok)"), privacy: .public)")
    }

    /// From here on nothing hides any more: no rechecks, no stall checks, no file watch, and
    /// `apply` does nothing. Only `restoreSwitches` still writes.
    private func beginShutdown() {
        isShuttingDown = true
        switchKeeper.cancel()
        stallChecks.cancel()
        shownChecks.cancel()
        listWatch.stop()
    }

    // MARK: - Shortcut

    /// Saves and registers a new shortcut; nil removes it. A combination macOS refuses
    /// is not saved, and the previous one stays.
    /// All at once, so two that trade places don't stand in each other's way. One that is taken
    /// is kept and said so in the settings.
    private func setHotkeys(_ next: [ShortcutSlot: KeyCombo]) {
        recordingSlot = nil
        HotkeyCenter.shared.unregisterAll()
        refusedHotkey = nil
        hotkeys = next
        for slot in ShortcutSlot.allCases { prefs.setHotkey(next[slot], for: slot) }
        registerSavedHotkeys()
        onHotkeyChange?()
    }

    func setHotkey(_ combo: KeyCombo?, for slot: ShortcutSlot = .bar) {
        recordingSlot = nil
        guard combo != hotkeys[slot] else { return }
        if let combo, !HotkeyCenter.shared.register(combo, for: slot) {
            refusedHotkey = (slot, combo)
            registerSavedHotkeys()
            return
        }
        if combo == nil { HotkeyCenter.shared.unregister(slot) }
        refusedHotkey = nil
        takenHotkeys.remove(slot)
        hotkeys[slot] = combo
        prefs.setHotkey(combo, for: slot)
        onHotkeyChange?()
    }

    // MARK: - Running apps

    /// Launches come in bursts (a login, System Settings starting its helpers), so
    /// changes are coalesced before acting on them. Exception: a hidden app that just
    /// launched is handled at once, so the wait for its entry starts right away.
    private func runningAppsChanged(started: [NSRunningApplication], ended: [NSRunningApplication]) {
        let agent = MenuBarAgentWatch.bundleID
        if (started + ended).contains(where: { $0.bundleIdentifier == agent }) { hasAgentChanged = true }
        if hasAgentChanged { noticeAgentRestart() }
        // Another copy has quit: this one takes over at once.
        if ended.contains(where: { $0.bundleIdentifier == ownID }) {
            apply()
            checkProfiles()
        }
        for app in started {
            appChanges.started(
                .init(object: ObjectIdentifier(app), bundleID: app.bundleIdentifier) {
                    app.activationPolicy != .prohibited
                })
        }
        for app in ended {
            appChanges.ended(ObjectIdentifier(app), bundleID: app.bundleIdentifier, known: lastRunning)
        }
        let hasHiddenAppStarted = started.contains { app in
            guard let id = app.bundleIdentifier, hidden.contains(id), !lastRunning.contains(id) else { return false }
            return app.activationPolicy != .prohibited
        }
        if hasHiddenAppStarted {
            runningAppsChanged()
            return
        }
        guard !runningCheckScheduled, appChanges.isWaiting || hasAgentChanged else { return }
        runningCheckScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.launchDebounce)
            guard let self else { return }
            runningCheckScheduled = false
            if hasAgentChanged {
                // Its old process may have been listed still at the first look.
                hasAgentChanged = false
                noticeAgentRestart()
            }
            if appChanges.needsLook(known: lastRunning) { runningAppsChanged() }
        }
    }

    private func runningAppsChanged() {
        let running = runningBundleIDs
        let launched = running.subtracting(lastRunning)
        let quit = lastRunning.subtracting(running)
        lastRunning = running
        if !quit.isEmpty { notes.appsQuit(quit) }
        conditionsMayHaveChanged()
        checkAppProfile()
        guard !launched.isEmpty else { return }
        considerNewApps(launched)
        apply()
        // A previously quiet app or helper may now have an icon we can verify.
        let released = switches.releasedKeys
        if !released.isEmpty, !switches.itemBundleIDs(ofKeys: released).isDisjoint(with: launched) {
            shownChecks.schedule(released)
        }
        // A hidden app MenuBarAgent hasn't listed yet: its entry comes once its item shows.
        if !launched.isDisjoint(with: unlisted) { switchKeeper.trigger(.appLaunched) }
    }

    /// A new MenuBarAgent lists its entries again as it starts: check the list after it.
    private func noticeAgentRestart() {
        guard agentWatch.observe(MenuBarAgentWatch.currentPID()) else { return }
        logger.info("MenuBarAgent restarted \(LogEvent.agentRestarted.tag(), privacy: .public)")
        stallWatch.reset()
        if menuBarProblem == .stalled { menuBarProblem = nil }
        switchKeeper.trigger(.agentRestarted)
    }

    // MARK: - Permissions

    func askForAccessibility() {
        // Done can be followed by Set Up Again before the next notification or poll.
        trustMayHaveChanged()
        // Advancing pins the manual steps before System Settings can take focus.
        switch accessSetup.advance() {
        case .none:
            return
        case .prompt:
            AccessibilityTrust.request()
            return
        case .registerAndOpenSettings:
            AccessibilityTrust.request()
        case .openSettings:
            break
        }

        guard AccessibilityTrust.openSettings() else {
            accessSetup.openingFailed()
            let pane =
                accessSetup.manual
                ? String(localized: "System & App Protection Override")
                : String(localized: "Device Control and Data Access")
            Self.announce(String(localized: "Couldn’t open System Settings. Go to Privacy & Security, then \(pane)."))
            return
        }
        if isAddingAccess {
            Self.announce(
                accessSetup.showsCleanup
                    ? String(localized: "Clear the list of apps under Barvane.")
                    : String(localized: "Waiting for access"))
            watchGrantWhileAdding()
        }
    }

    /// Listen even when the panel is closed. Some changes arrive just before AX updates.
    private func watchForTrust() {
        guard trustObserver == nil else { return }
        trustObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recheckTrust()
            }
        }
    }

    /// Settings can quit before the next poll and AX can lag behind the event.
    private func recheckTrust() {
        trustMayHaveChanged()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.trustMayHaveChanged()
        }
    }

    /// Apps that may come to the front while the user adds Barvane, without ending it:
    /// System Settings and the password or Touch ID prompts it brings up.
    nonisolated private static let addingAccessApps: Set<String> = [
        systemSettingsID, "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent",
        "com.apple.accessibility.universalAccessAuthWarn",
    ]

    /// The panel stays pinned only while the user is plausibly still on the steps: going to
    /// any other app, or quitting System Settings, ends it, so it can never be left open.
    private func addingAccessChanged(_ isOn: Bool) {
        onAddingAccessChange?(isOn)
        for observer in addingObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        addingObservers = []
        guard isOn else {
            grantWatch?.cancel()
            grantWatch = nil
            return
        }
        let center = NSWorkspace.shared.notificationCenter
        let own = ownID
        addingObservers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier, id != own, !Self.addingAccessApps.contains(id) else { return }
                Task { @MainActor [weak self] in self?.cancelAddingAccess() }
            },
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.systemSettingsID else { return }
                // Back to the button: the steps stay, nothing waits any more.
                Task { @MainActor [weak self] in
                    guard let self, isAddingAccess else { return }
                    accessSetup.stop()
                    recheckTrust()
                }
            },
        ]
    }

    /// The user gave up adding Barvane (Cancel, or went to another app): stop waiting and
    /// close the panel. A grant made later still takes effect.
    func cancelAddingAccess() {
        guard isAddingAccess else { return }
        accessSetup.stop()
        closePanel?()
        recheckTrust()
    }

    /// Spoken by VoiceOver, which would otherwise miss a change the user didn't cause here.
    private static func announce(_ text: String) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// The one poll, and short: macOS may post nothing when the list in System Settings
    /// changes, and the steps are on screen meanwhile. It runs only while the panel shows
    /// them, and stops once access arrives or the panel closes.
    private func watchGrantWhileAdding() {
        grantWatch?.cancel()
        grantWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, isAddingAccess, isPanelOpen else { return }
                trustMayHaveChanged()
            }
        }
    }

    private func trustMayHaveChanged() {
        let grant = AccessibilityTrust.grant
        guard grant != accessSetup.grant else {
            if grant == .none { askNewProcessForAccess() }
            return
        }
        let wasTrusted = isTrusted
        accessSetup.update(grant)
        guard isTrusted != wasTrusted else {
            if accessSetup.phase == .clearing && grant == .someApps {
                Self.announce(String(localized: "Clear the list of apps under Barvane."))
            }
            return
        }
        if isTrusted { Self.announce(String(localized: "Barvane can hide icons now")) }
        // Hiding follows access both ways: icons come back the moment it goes.
        apply()
        if isTrusted {
            onTrustGranted?()
            checkProfiles()
        }
    }

    @ObservationIgnored private var isAskingNewProcess = false

    /// See `AccessRecheck`. Off the main thread, one at a time.
    private func askNewProcessForAccess() {
        guard !isAskingNewProcess, !isShuttingDown, let executable = Bundle.main.executableURL else { return }
        isAskingNewProcess = true
        let process = Process()
        process.executableURL = executable
        process.arguments = [AccessRecheck.argument]
        process.terminationHandler = { [weak self] process in
            let code = process.terminationReason == .exit ? process.terminationStatus : -1
            Task { @MainActor [weak self] in self?.newProcessAnswered(code) }
        }
        do { try process.run() } catch { isAskingNewProcess = false }
    }

    private func newProcessAnswered(_ code: Int32) {
        isAskingNewProcess = false
        let own = AccessibilityTrust.grant
        logger.info("access: own \(own == .allApps), new process \(code == AccessRecheck.grantedCode)")
        guard !isShuttingDown,
            AccessRecheck.shouldRelaunch(own: own, exitCode: code, last: prefs.lastAccessRelaunch, now: Date())
        else { return }
        prefs.lastAccessRelaunch = Date()
        logger.info("access granted, but this process doesn't see it: starting again")
        if AppMover.relaunch(Bundle.main.bundleURL) { NSApp.terminateFromTask() }
    }

    /// Barvane has just started again to pick up its access: the panel goes on with the setup.
    var resumesSetup: Bool { AccessRecheck.shouldResume(last: prefs.lastAccessRelaunch, now: Date()) }

    // MARK: - Open at Login

    func setOpensAtLogin(_ isOn: Bool) {
        if let error = LoginItem.set(isOn) {
            notes.post(.general(String(localized: "Couldn’t change Open at Login: \(error)")))
        }
        refreshLoginItem()
    }

    /// The user can change it in System Settings too, so it is re-read when the panel opens.
    func refreshLoginItem() {
        let status = LoginItem.status
        let isOn = status == .enabled || status == .requiresApproval
        if opensAtLogin != isOn { opensAtLogin = isOn }
        if loginItemNeedsApproval != (status == .requiresApproval) {
            loginItemNeedsApproval = status == .requiresApproval
        }
    }

    /// Every switch Barvane turned off goes back on first: removing the settings drops
    /// Barvane's record of them, and resetting permissions may drop the list's grant.
    /// Returns why it failed; on success Barvane quits.
    func uninstall() async -> String? {
        // The other copy shares the settings, the record of switches and the permissions
        // that Uninstall removes.
        guard !otherCopyRunning else {
            return String(localized: "Another copy of Barvane is running. Quit it first, then uninstall.")
        }
        beginShutdown()
        guard restoreSwitches() else {
            isShuttingDown = false
            apply()
            if hasOutstandingLoans {
                return String(localized: "Couldn’t put the menu bar switches back. Try uninstalling again.")
            }
            return String(
                localized:
                    "Couldn’t turn your icons back on. Choose the menu bar list again, or switch them on in System Settings › Menu Bar, then uninstall."
            )
        }
        let notBack = await iconsNotBack(iconsToCheck)
        guard notBack.isEmpty else {
            // Uninstall would drop the record of them: everything stays shown until the
            // user restarts the menu bar from the panel and uninstalls again.
            isShuttingDown = false
            isPaused = true
            hideAgain?.cancel()
            menuBarProblem = .notShown(notBack)
            return String(
                localized:
                    "Your icons didn’t come back: the menu bar stopped updating. Restart it from the panel, then uninstall."
            )
        }
        if let failure = await Uninstaller.uninstall(bundleID: ownID, bundleURL: Bundle.main.bundleURL) {
            isShuttingDown = false
            refreshLoginItem()
            apply()
            return failure.message
        }
        NSApp.terminateFromTask()
        return nil
    }

    // MARK: - Hiding

    /// Running apps that can own a status item. Background-only (`.prohibited`) apps
    /// cannot, and they come and go constantly, so they are left out entirely.
    var runningBundleIDs: Set<String> {
        Set(Self.statusCapableApps().compactMap(\.bundleIdentifier))
    }

    static func statusCapableApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }
    }

    /// Those whose bundle ID is wanted. The policy comes last: it costs a request to macOS for
    /// each app, and only a few of some 150 are wanted.
    private static func statusCapableApps(where isWanted: (String) -> Bool) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            app.bundleIdentifier.map(isWanted) == true && app.activationPolicy != .prohibited
        }
    }

    /// Other Barvane processes running now (a second copy, a build being tried out).
    private var otherCopies: [NSRunningApplication] {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: ownID).filter {
            $0.processIdentifier != own && !$0.isTerminated
        }
    }

    /// While another copy runs, this one neither hides nor restores during work: the two
    /// would fight over the list and the record.
    private var otherCopyRunning: Bool { !otherCopies.isEmpty }

    /// Whether another running copy is the one that can hide (in /Applications, where
    /// LaunchServices finds Barvane): it keeps the record and restores it itself.
    private var otherOwnerRunning: Bool {
        guard
            let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ownID)
                .map(AppIdentity.canonicalPath)
        else { return false }
        return otherCopies.contains { copy in
            guard let url = copy.bundleURL else { return false }
            let path = AppIdentity.canonicalPath(url)
            return path == resolved && InstallLocation.problem(bundlePath: path, resolvedPath: resolved) == nil
        }
    }

    /// Only with full access: without it a hidden icon couldn't be opened from the panel,
    /// so after a revoke, or a grant for some apps only, every icon shows again.
    private var wantsHiding: Bool { canHide && isTrusted && !isPaused && !isShuttingDown }

    /// Whether a recheck could change anything: something is to be hidden, or Barvane has
    /// switches to put back (also in a copy that can't hide).
    private var wantsReconcile: Bool {
        guard !isShuttingDown else { return false }
        return (wantsHiding && !allHidden.isEmpty) || !switches.ledger.isEmpty || !switches.lentKeys.isEmpty
    }

    /// An update from a version that hid icons another way: the list isn't open yet and
    /// the user has hidden apps, so the panel opens at launch to ask for it.
    var needsListSetup: Bool { canHide && listStatus == .needsAccess && (!hidden.isEmpty || !prefs.askedForList) }

    /// Only the list file is missing: ask for it at once instead of showing a page about it.
    /// After a choice that didn't work the page comes first, to say so.
    var asksForListFile: Bool { canHide && setupStep == .listFile && !listChoiceFailed }

    /// Barvane has switches off it couldn't turn back on (the list's format changed).
    var hasSwitchesLeftOff: Bool { switches.hasSwitchesOff }

    /// Hidden, running apps still waiting for MenuBarAgent to list them.
    private var unlistedRunning: Set<String> {
        guard !unlisted.isEmpty else { return [] }
        return Set(Self.statusCapableApps(where: unlisted.contains).compactMap(\.bundleIdentifier))
    }

    /// Brings the list in line with what Barvane wants now, with at most one
    /// write (see `MenuBarSwitches.apply`). Level-triggered: it works from the current
    /// state (hidden, lent, paused, trust), so calling it again is always safe.
    /// Returns false when the change didn't go through.
    @discardableResult
    private func apply(toggle: (id: String, hide: Bool)? = nil, replacement: Set<String>? = nil) -> Bool {
        guard !isShuttingDown else { return false }
        guard !otherCopyRunning else {
            // Read only, so the panel shows the real reason, not a setup step.
            listStatus = switches.refreshStatus()
            if canHide {
                hidingProblem = String(localized: "Another copy of Barvane is running, so this one doesn’t hide icons.")
            }
            return false
        }
        applySystem()
        var next = hidden
        let outcome = switches.reconcile(
            hidden: &next, hiding: wantsHiding, revealed: revealedApps, loan: loan, toggle: toggle,
            replacement: replacement, settingsActive: settingsActive)
        // A newly listed app or a fresh hide gets another chance after a missed icon.
        let recovered = clearIconless(outcome.covered.union(next.subtracting(hidden)))
        if hidden != next || recovered {
            if isPanelOpen || isSettingsOpen { shownRows.update(from: hidden, to: next) }
            reportManualShow(hidden.intersection(outcome.letGo))
            hidden = next
            // An app switched back on forgets that the bar left it out.
            neverShown.formIntersection(next.union(hiddenSystem))
            rebuildEntries()
        }
        listStatus = switches.status
        if listStatus != .needsAccess { listChoiceFailed = false }
        let newlyUnlisted = outcome.unlisted.subtracting(unlisted)
        unlisted = outcome.unlisted
        hidingProblem = describe(outcome)
        if case .unlisted(let ids) = menuBarProblem {
            let still = ids.intersection(unlistedRunning)
            menuBarProblem = still.isEmpty ? nil : .unlisted(still)
        }
        if isNotShown { updateMissingIcons() }
        if listStatus != .ready {
            menuBarProblem = nil
        } else if !wantsHiding, !isNotShown {
            menuBarProblem = nil
        }
        if !outcome.switchedOff.isEmpty { stallChecks.schedule(outcome.switchedOff) }
        if !outcome.released.isEmpty {
            shownChecks.schedule(switches.releasedKeys)
        }
        updateListWatch()
        // A hidden app that runs but isn't listed (at launch, or just hidden) gets the same
        // rechecks as one that just started, so a long wait is reported too.
        if wantsHiding, !newlyUnlisted.isEmpty, !Self.statusCapableApps(where: newlyUnlisted.contains).isEmpty {
            switchKeeper.trigger(.appLaunched)
        }
        return !outcome.failed
    }

    /// Switches back on everything Barvane turned off: Quit, Uninstall. Apps the user
    /// switched back on in System Settings meanwhile leave the shelf, or the next launch
    /// would hide them again. True when nothing Barvane turned off is left off.
    /// Runs in any copy, also one that can't hide: restoring never fights another copy,
    /// except the one that can hide, which keeps the record and restores it itself.
    @discardableResult
    private func restoreSwitches() -> Bool {
        guard !otherOwnerRunning else { return true }
        // Quitting keeps them hidden for the next launch, except those the user switched on.
        letGoSystem(systemSwitches.apply(hide: []))
        let (complete, letGo) = switches.restoreAll(intent: hidden, settingsActive: settingsActive)
        let shown = hidden.intersection(letGo)
        if !shown.isEmpty {
            hidden.subtract(shown)
            reportManualShow(shown)
            rebuildEntries()
        }
        listStatus = switches.status
        return complete
    }

    // MARK: - macOS's own icons and conditions

    /// The hidden icons that show for now because a condition holds.
    private var revealed: Set<String> {
        conditions.shown(
            hidden: allHidden, never: neverShown, rules: showRules, showsOnExternalDisplay: showsOnExternalDisplay)
    }

    /// With every app that shares a switch with one of them.
    private var revealedApps: Set<String> {
        let apps = revealed.subtracting(hiddenSystem)
        return apps.isEmpty ? [] : apps.union(apps.flatMap { switches.group($0) })
    }

    private func applySystem(turnOn: String? = nil) {
        // The copies share the record; the one that hides keeps it.
        guard !otherCopyRunning else { return }
        // The last scan didn't see it, and with its default setting nothing else says it's on.
        if let turnOn { systemItemsShown.insert(turnOn) }
        let hide = wantsHiding ? hiddenSystem.subtracting(revealed) : []
        letGoSystem(systemSwitches.apply(hide: hide, lent: systemLoan, turnOn: turnOn))
    }

    private func letGoSystem(_ ids: Set<String>) {
        let shown = hiddenSystem.intersection(ids)
        guard !shown.isEmpty else { return }
        hiddenSystem.subtract(shown)
        neverShown.subtract(shown)
        reportManualShow(shown)
        rebuildEntries()
    }

    private func readConditions() -> ShowConditions {
        ShowConditions(
            hasExternalDisplay: showsOnExternalDisplay && MacState.hasExternalDisplay,
            isOnBattery: showRules.contains { $0.condition == .onBattery } && MacState.isOnBattery,
            isLowBattery: showRules.contains { $0.condition == .lowBattery } && MacState.isLowBattery,
            running: lastRunning.intersection(showRules.compactMap(\.app)))
    }

    /// A display, the power or the wake of the Mac; not apps, which come and go all the time and
    /// would keep the profiles waiting.
    private func setupMayHaveChanged() {
        conditionsMayHaveChanged()
        if !isShuttingDown { checkProfiles() }
    }

    private func conditionsMayHaveChanged() {
        guard !isShuttingDown else { return }
        let now = readConditions()
        guard now != conditions else { return }
        conditions = now
        logger.info(
            "conditions: external display \(now.hasExternalDisplay), battery \(now.isOnBattery), apps \(now.running.count)"
        )
        apply()
    }

    /// Watches only what a setting or rule needs: without any, nothing extra runs.
    private func updateConditionWatches() {
        let triggers = profiles.compactMap(\.trigger)
        let watchesCharge = showRules.contains { $0.condition == .lowBattery }
        let watchesPower =
            watchesCharge || showRules.contains { $0.condition == .onBattery }
            || triggers.contains { !$0.isAboutDisplay }
        let watchesDisplay = showsOnExternalDisplay || triggers.contains(where: \.isAboutDisplay)
        if watchesPower { powerWatch.start(charge: watchesCharge) } else { powerWatch.stop() }
        if watchesDisplay, displayObserver == nil {
            displayObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.setupMayHaveChanged() }
            }
        } else if !watchesDisplay, let observer = displayObserver {
            NotificationCenter.default.removeObserver(observer)
            displayObserver = nil
        }
    }

    private var needsSetup: Bool { profiles.contains { $0.trigger != nil } }

    private func readSetup() -> ProfileTrigger.MacSetup {
        .init(hasExternalDisplay: MacState.hasExternalDisplay, isOnBattery: MacState.isOnBattery)
    }

    private var lastSetup: ProfileTrigger.MacSetup? {
        get { prefs.lastSetup }
        set { prefs.lastSetup = newValue }
    }

    /// Everything that may switch a profile without the user.
    private func checkProfiles() {
        checkAppProfile()
        checkProfileTriggers()
    }

    /// A profile that belongs to an app is in use while the app is open. What the user moves
    /// meanwhile is kept, and if they switch to another profile, that one stays.
    private func checkAppProfile() {
        appProfileRetry?.cancel()
        let session = prefs.appProfile
        let left = prefs.leftAppProfiles
        let open = openAppProfiles
        if !left.isSubset(of: open) { prefs.leftAppProfiles = left.intersection(open) }
        guard session != nil || !open.isEmpty, canSwitchLayout, !isPaused else { return }
        let wanted = Profile.forApps(lastRunning, in: profiles.filter { !left.contains($0.name) })
        guard wanted?.name != session?.name else {
            appProfileTries = 0
            return
        }
        // From one app's profile to another's, the way back stays the first one.
        let back = session?.restored(now: layout) ?? layout
        guard use(wanted?.layout ?? back) else { return retryAppProfile() }
        appProfileTries = 0
        prefs.appProfile = wanted.map { AppProfileSession(name: $0.name, before: back, applied: layout) }
        logger.info("profile for an app: \(wanted == nil ? "ended" : "in use", privacy: .public)")
    }

    /// The names of the profiles whose app is open.
    private var openAppProfiles: Set<String> {
        Set(profiles.filter { $0.app.map(lastRunning.contains) ?? false }.map(\.name))
    }

    /// A write can fail because macOS writes the list at the same moment, as apps start.
    private func retryAppProfile() {
        guard appProfileTries < 3 else {
            appProfileTries = 0
            return
        }
        appProfileTries += 1
        appProfileRetry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.checkAppProfile()
        }
    }

    /// The user picks the groups: the profiles of apps that are open now have had their turn.
    /// Returns what to call if that fails.
    private func endAppProfile(for name: String?) -> () -> Void {
        let old = (prefs.appProfile, prefs.leftAppProfiles)
        guard name == nil || name != old.0?.name else { return {} }
        prefs.appProfile = nil
        prefs.leftAppProfiles = openAppProfiles
        return { [prefs] in (prefs.appProfile, prefs.leftAppProfiles) = old }
    }

    /// Returns false when the name can't be used.
    func rename(_ profile: Profile, to name: String) -> Bool {
        guard let next = Profile.renaming(profile.name, to: name, in: profiles) else { return false }
        // The profile in use for an app is remembered by its name.
        if let clean = Profile.clean(name) {
            if prefs.appProfile?.name == profile.name { prefs.appProfile?.name = clean }
            if prefs.leftAppProfiles.contains(profile.name) {
                prefs.leftAppProfiles = prefs.leftAppProfiles.subtracting([profile.name]).union([clean])
            }
        }
        profiles = next
        return true
    }

    func setApp(_ app: String?, of profile: Profile) {
        profiles = profiles.map {
            var next = $0
            if next.name == profile.name { next.app = app }
            return next
        }
        prefs.leftAppProfiles.remove(profile.name)
        checkAppProfile()
    }

    /// Displays come and go several times while a Mac is docked or wakes: looks once it is calm,
    /// and longer for one that is gone, which may only be slow to wake.
    ///
    /// While Barvane can't switch or shows all icons, nothing is decided. The end of that calls
    /// this again, and then the Mac counts as it is by then.
    private func checkProfileTriggers() {
        guard needsSetup else { return }
        triggerCheck?.cancel()
        triggerCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled else { return }
            if lastSetup?.hasExternalDisplay == true, !MacState.hasExternalDisplay {
                try? await Task.sleep(for: .seconds(6))
            }
            // A write can fail because macOS writes the list at the same moment.
            for _ in 0..<3 {
                guard !Task.isCancelled, needsSetup, canSwitchLayout, !isPaused else { return }
                let now = readSetup()
                guard let last = lastSetup else { return lastSetup = now }
                guard now != last else { return }
                let profile = ProfileTrigger.profile(in: profiles, from: last, to: now)
                guard let profile else { return lastSetup = now }
                // An app's profile is in use: this one's turn comes when the app quits.
                if prefs.appProfile != nil {
                    prefs.appProfile?.goBack(
                        to: profile.layout.expanded(groups: switches.groups(of: Set(profile.layout.order))))
                    return lastSetup = now
                }
                guard !isInUse(profile) else { return lastSetup = now }
                if use(profile.layout) {
                    logger.info("profile switched by \(profile.trigger?.rawValue ?? "", privacy: .public)")
                    return lastSetup = now
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func conditionsWanted() {
        updateConditionWatches()
        conditions = readConditions()
        apply()
    }

    func addRule(_ rule: ShowRule) {
        guard Preferences.isValidBundleID(rule.item), !showRules.contains(rule) else { return }
        showRules.append(rule)
    }

    /// Name and icon of an icon or app in a rule, running or not.
    func look(of id: String) -> AppEntry {
        if let item = SystemItems.item(id) { return AppEntry(bundleID: id, name: item.name, icon: item.icon) }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            return AppEntry(app, bundleID: id)
        }
        return Self.notRunningEntry(id)
    }

    /// Apps with windows that run now, to choose one for a rule.
    var openApps: [AppEntry] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .map { AppEntry($0, bundleID: $0.bundleIdentifier ?? "") }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func removeRule(_ rule: ShowRule) { showRules.removeAll { $0 == rule } }

    /// Its switch goes on until what it opened has closed.
    private func openSystem(_ item: SystemItem) {
        guard !otherCopyRunning, canLend() else { return }
        isBusy = true
        notes.clearReport()
        systemLoan = item.id
        applySystem()
        presser.open(item) { [weak self] outcome in
            guard let self else { return }
            systemLoan = nil
            applySystem()
            isBusy = false
            logger.info("menu of \(item.id, privacy: .public): \(String(describing: outcome), privacy: .public)")
            let name = item.name
            switch outcome {
            case .finished, .responded: break
            case .notDrawn: reportFailure(.noRoom(bundleID: item.id, name: name))
            case .covered: reportFailure(.covered(bundleID: item.id, name: name))
            case .noResponse: reportFailure(.notResponding(bundleID: item.id, name: name))
            }
        }
    }

    var hasOutstandingLoans: Bool { !switches.lentKeys.isEmpty }

    private func reportManualShow(_ shown: Set<String>) {
        guard !shown.isEmpty else { return }
        let names = Self.appNames(shown)
        let pronoun = shown.count == 1 ? "it" : "them"
        notes.post(
            .general(String(localized: "\(names) turned on in System Settings, so Barvane shows \(pronoun) again.")))
    }

    /// The list file is watched while Barvane can read it. A moment without the file (an
    /// atomic replace) leaves the watch, and its reopen attempts, as they are.
    private func updateListWatch() {
        guard canHide, !isShuttingDown else { return listWatch.stop() }
        switch listStatus {
        case .ready: listWatch.ensureAttached()
        case .noList: break
        case .needsAccess, .unsupported: listWatch.stop()
        }
    }

    /// A recheck by `switchKeeper`. After MenuBarAgent restarts, the last recheck also looks
    /// at every app Barvane switched off; after a hidden app launched, at whether it is still
    /// waiting for its entry.
    private func reconcile(_ trigger: SwitchKeeper.Trigger, isLast: Bool) {
        apply()
        // Entries switched back on before this launch or this MenuBarAgent: did they come back?
        if isLast, trigger == .launch || trigger == .agentRestarted, listStatus == .ready {
            let released = switches.releasedKeys
            if !released.isEmpty { shownChecks.schedule(released) }
        }
        guard isLast, wantsHiding, listStatus == .ready else { return }
        switch trigger {
        case .agentRestarted:
            stallChecks.schedule(switches.switchedOffKeys)
        case .appLaunched where !unlistedRunning.isEmpty:
            checksUnlisted = true
            stallChecks.schedule([])
        default:
            break
        }
    }

    private func describe(_ outcome: MenuBarSwitches.Outcome) -> String? {
        if !outcome.overflow.isEmpty {
            return String(localized: "Barvane can’t switch off any more apps, so some icons still show.")
        }
        if !outcome.unswitchable.isEmpty, listStatus == .ready {
            let names = Self.appNames(outcome.unswitchable)
            let still =
                outcome.unswitchable.count == 1
                ? String(localized: "its icon still shows") : String(localized: "their icons still show")
            return String(localized: "macOS doesn’t let Barvane switch off \(names), so \(still).")
        }
        // Not ready: the setup step says why.
        guard outcome.failed, listStatus == .ready else { return nil }
        return String(localized: "Couldn’t change macOS’s menu bar list. Some icons may still show.")
    }

    func setHidden(_ isHidden: Bool, for bundleID: String) {
        guard bundleID != ownID, Preferences.isValidBundleID(bundleID) else { return }
        notes.appToggled(bundleID)
        apply(toggle: (bundleID, isHidden))
    }

    func tier(of bundleID: String) -> IconTier {
        IconTier.of(bundleID, hidden: allHidden, never: neverShown)
    }

    func apps(in tier: IconTier) -> [AppEntry] {
        appEntries.filter { self.tier(of: $0.bundleID) == tier }
    }

    /// Puts an app in a row of the settings window, in front of another app or at the end.
    func place(_ bundleID: String, in tier: IconTier, before target: String? = nil) {
        guard isReady, !otherCopyRunning, appEntries.contains(where: { $0.bundleID == bundleID }) else { return }
        let listed = IconTier.order(appEntries.map(\.bundleID), placing: bundleID, before: target)
        let listedSet = Set(listed)
        appOrder = listed + appOrder.filter { !listedSet.contains($0) }
        prefs.appOrder = appOrder
        if SystemItems.item(bundleID) != nil {
            if tier == .never { neverShown.insert(bundleID) } else { neverShown.remove(bundleID) }
            if tier == .shown {
                hiddenSystem.remove(bundleID)
                applySystem(turnOn: bundleID)
            } else {
                hiddenSystem.insert(bundleID)
                applySystem()
            }
            rebuildEntries()
            return
        }
        // Apps sharing one switch move together.
        let group = switches.group(bundleID)
        if tier == .never { neverShown.formUnion(group) } else { neverShown.subtract(group) }
        let before = hidden
        if hidden.contains(bundleID) != (tier != .shown) { setHidden(tier != .shown, for: bundleID) }
        neverShown.formIntersection(allHidden)
        // A change of `hidden` has rebuilt the rows already.
        if hidden == before { rebuildEntries() }
    }

    // MARK: - Profiles and the settings file

    /// Where every icon is right now.
    private var layout: IconLayout {
        let listed = appEntries.map(\.bundleID)
        return IconLayout(
            order: listed + appOrder.filter { !listed.contains($0) }, hidden: allHidden, never: neverShown)
    }

    func isInUse(_ profile: Profile) -> Bool {
        // A helper that shares its app's switch (Docker) counts as the app.
        let row = { [switchRows] (id: String) in switchRows[id] ?? id }
        return profile.layout.mapped(row).matches(hidden: Set(allHidden.map(row)), never: Set(neverShown.map(row)))
    }
    /// The app each helper goes under, from the last look at the list.
    @ObservationIgnored private var switchRows: [String: String] = [:]

    /// Saves the current groups under a name; a profile of that name is replaced.
    func saveProfile(_ name: String) {
        let old = profiles.first { $0.isNamed(name) }
        guard isReady, let profile = Profile(name: name, layout: layout, trigger: old?.trigger, app: old?.app)
        else { return }
        profiles = Profile.saving(profile, in: profiles)
        // What was moved is part of the app's profile now, not of the user's own groups.
        if let session = prefs.appProfile, session.name == profile.name {
            prefs.appProfile = AppProfileSession(name: session.name, before: session.before, applied: layout)
        }
    }

    func setTrigger(_ trigger: ProfileTrigger?, of profile: Profile) {
        profiles = Profile.setting(trigger, of: profile.name, in: profiles)
    }

    func removeProfile(_ profile: Profile) {
        profiles.removeAll { $0 == profile }
        // If it was in use for an app, the groups from before come back.
        checkAppProfile()
    }

    func useProfile(named name: String) {
        guard let profile = profiles.first(where: { $0.isNamed(name) }) else { return }
        guard !isBusy else { return waitingProfile = name }
        // The user's pick stands for how the Mac is now, also after a change nothing was done about.
        let undo = endAppProfile(for: profile.name)
        guard use(profile.layout) else { return undo() }
        if needsSetup { lastSetup = readSetup() }
    }

    /// While an icon is being opened its switch is on loan: not now.
    var canSwitchLayout: Bool { isReady && canHide && !isBusy && !isShuttingDown && !otherCopyRunning }

    /// Switches every icon to its group in `layout`, with one write to the list. Returns false
    /// when that failed: then every icon is still in its old group.
    @discardableResult
    private func use(_ saved: IconLayout) -> Bool {
        guard canSwitchLayout else { return false }
        let layout = saved.expanded(groups: switches.groups(of: Set(saved.order)))
        var next = layout.applied(hidden: allHidden, never: neverShown)
        // Whatever a file says: Barvane's own icon is never hidden.
        next.hidden.remove(ownID)
        next.never.remove(ownID)
        let known = Set(layout.order)
        let nextSystem = next.hidden.filter { SystemItems.item($0) != nil }
        let oldNever = neverShown
        neverShown = next.never
        guard apply(replacement: next.hidden.subtracting(nextSystem)) else {
            neverShown = oldNever
            rebuildEntries()
            return false
        }
        appOrder = layout.order + appOrder.filter { !known.contains($0) }
        prefs.appOrder = appOrder
        // An app the layout keeps in the menu bar is not a new app on this Mac.
        self.known.formUnion(known)
        prefs.known = self.known
        let shownSystem = hiddenSystem.subtracting(nextSystem)
        hiddenSystem = nextSystem
        neverShown = next.never.intersection(allHidden)
        applySystem()
        // As when dragged to the top row: it shows even if it was off before Barvane hid it.
        for id in shownSystem { applySystem(turnOn: id) }
        if isPaused { isPaused = false }
        rebuildEntries()
        return true
    }

    var settingsFile: SettingsFile {
        // An app's profile is only for now: the file keeps the user's own groups.
        var file = SettingsFile(layout: prefs.appProfile?.restored(now: layout) ?? layout)
        file.profiles = profiles
        file.showRules = showRules
        file.showsOnExternalDisplay = showsOnExternalDisplay
        file.hideNewApps = hideNewApps
        file.hideNewAppsAlways = newAppTier == .never
        file.searchesNeverShown = searchesNeverShown
        file.showsNotRunningApps = showsNotRunningApps
        file.opensOnHover = opensOnHover
        file.showsNames = showsNames
        file.hidesAgain = hidesAgain
        file.iconStyle = iconStyle
        file.iconImage = iconImage
        file.hotkey = hotkey
        file.showAllHotkey = hotkeys[.showAll]
        file.barIconSize = barIconSize
        file.sortsByUse = sortsByUse
        return file
    }

    /// Returns false when nothing was changed.
    func use(_ file: SettingsFile) -> Bool {
        let undo = endAppProfile(for: nil)
        guard use(file.layout) else {
            undo()
            return false
        }
        profiles = file.profiles
        prefs.leftAppProfiles = openAppProfiles
        showRules = file.showRules
        showsOnExternalDisplay = file.showsOnExternalDisplay
        newAppTier = file.hideNewApps ? (file.hideNewAppsAlways ? .never : .bar) : .shown
        searchesNeverShown = file.searchesNeverShown
        showsNotRunningApps = file.showsNotRunningApps
        opensOnHover = file.opensOnHover
        showsNames = file.showsNames
        hidesAgain = file.hidesAgain
        setIcon(file.iconStyle, image: file.iconImage)
        setHotkeys([.bar: file.hotkey, .showAll: file.showAllHotkey].compactMapValues { $0?.relabeled })
        barIconSize = file.barIconSize
        sortsByUse = file.sortsByUse
        return true
    }

    // MARK: - The Barvane icon

    /// - Parameter image: a new picture for `.custom`; nil keeps the one there is.
    func setIcon(_ style: IconStyle, image: Data? = nil) {
        // A picture that can't be drawn doesn't replace the one there is.
        if let image, IconStyle.custom.image(custom: image) != nil {
            iconImage = image
            prefs.iconImage = image
        }
        // Without a picture that can be drawn there would be no icon to click.
        let style = style == .custom && style.image(custom: iconImage) == nil ? .vane : style
        iconStyle = style
        prefs.iconStyle = style
        onIconChange?()
    }

    /// The left edges of Barvane's icon and of the other apps' icons that show in the menu
    /// bar; Apple's own stay out, since some of them can't be passed.
    func iconEdges() async -> (own: CGFloat?, others: [CGFloat]) {
        guard isTrusted else { return (nil, []) }
        let own = ProcessInfo.processInfo.processIdentifier
        let others = Self.statusCapableApps { id in
            id != ownID && !Allowlist.isAppleProcess(id) && !hidden.contains(id)
        }.map(\.processIdentifier)
        return await withCheckedContinuation { done in
            scanQueue.async {
                let ownEdge = MenuBarScanner.leftEdges(pid: own).first
                done.resume(returning: (ownEdge, others.flatMap(MenuBarScanner.leftEdges(pid:))))
            }
        }
    }

    func prepareIconPlace(next: Bool = false) -> String {
        if next { prefs.iconGeneration += 1 }
        return prefs.prepareIconPlace()
    }

    /// Records never-seen apps as known and, if the setting is on, schedules two one-shot
    /// checks: only an app that actually owns a status item goes into the shelf. A
    /// browser or editor without a menu bar icon is never hidden.
    private func considerNewApps(_ bundleIDs: Set<String>) {
        let fresh = bundleIDs.subtracting(known)
        guard !fresh.isEmpty else { return }
        let candidates = fresh.filter {
            Allowlist.shouldAutoHide(bundleID: $0, known: known, hideNewApps: hideNewApps, ownBundleID: ownID)
        }
        known.formUnion(fresh)
        prefs.known = known
        guard isTrusted || AccessibilityTrust.isTrusted, !candidates.isEmpty else { return }
        let expiry = ContinuousClock.now + Self.candidateLifetime
        for id in candidates { autoHideCandidates[id] = expiry }
        for delay in Self.newAppChecks {
            Task { [weak self] in
                try? await Task.sleep(for: delay)
                self?.checkAutoHideCandidates()
            }
        }
    }

    private func checkAutoHideCandidates() {
        let now = ContinuousClock.now
        autoHideCandidates = autoHideCandidates.filter { $0.value > now && !hidden.contains($0.key) }
        let candidates = Set(autoHideCandidates.keys)
        guard hideNewApps, !candidates.isEmpty else {
            autoHideCandidates.removeAll()
            return
        }
        let apps = Self.statusCapableApps(where: candidates.contains).compactMap { app in
            app.bundleIdentifier.map { (pid: app.processIdentifier, bundleID: $0) }
        }
        scanQueue.async { [weak self] in
            let scan = MenuBarScanner.scan(apps)
            let owners = Set((scan?.items ?? []).map(\.bundleID)).union(scan?.folded ?? [])
            Task { @MainActor in self?.autoHide(owners) }
        }
    }

    private func autoHide(_ owners: Set<String>) {
        let toHide = owners.intersection(autoHideCandidates.keys).subtracting(hidden)
        for id in owners { autoHideCandidates[id] = nil }
        guard hideNewApps, !toHide.isEmpty else { return }
        let groups = toHide.reduce(into: Set<String>()) { $0.formUnion(switches.group($1)) }
        hidden.formUnion(groups)
        prefs.hidden = hidden
        if newAppTier == .never { neverShown.formUnion(groups) }
        notes.postNewlyHidden(Dictionary(uniqueKeysWithValues: toHide.map { ($0, Self.appName($0)) }))
        rebuildEntries()
        apply()
    }

    // MARK: - The menu bar list

    /// The setup step's button: the user picks the list file in an Open panel, which lets
    /// Barvane open that one file. The panel steps aside meanwhile and comes back after.
    ///
    /// Opened by itself whenever this is the step that is missing, with the file already
    /// selected: the user only clicks Allow. Cancelling asks nothing more until the next click.
    func chooseListFile() {
        guard canHide else { return }
        guard !isChoosingListFile else {
            ListFilePicker.bringToFront()
            return
        }
        isChoosingListFile = true
        closePanel?()
        ListFilePicker.choose { [weak self] url in
            guard let self else { return }
            isChoosingListFile = false
            // Only an answer counts: a panel lost to a restart is asked again.
            prefs.askedForList = true
            guard let url else {
                logger.info("list access not given")
                return
            }
            if let bookmark = ListFileAccess.bookmark(for: url) { prefs.listBookmark = bookmark }
            apply()
            listChoiceFailed = listStatus == .needsAccess
            logger.info("list access given, works: \(!self.listChoiceFailed, privacy: .public)")
            onListAnswer?()
        }
    }

    /// About 1.5 s after a switch-off: did the items leave the menu bar? Asks MenuBarAgent
    /// which processes still have a place in it, off the main thread.
    private func runStallCheck(_ keys: Set<String>, generation: Int) {
        let reportsUnlisted = checksUnlisted
        checksUnlisted = false
        guard isTrusted, wantsHiding, listStatus == .ready else { return }
        // Only what is still switched off: an app shown again meanwhile isn't a stall.
        let keys = keys.intersection(switches.switchedOffKeys)
        let expectedIDs = switches.itemBundleIDs(ofKeys: keys).subtracting(lentGroup)
        let unlistedIDs = reportsUnlisted ? unlistedRunning : []
        var expectedGone: [pid_t: String] = [:]
        var unlistedPIDs: [pid_t: String] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let id = app.bundleIdentifier else { continue }
            if expectedIDs.contains(id) {
                expectedGone[app.processIdentifier] = id
            } else if unlistedIDs.contains(id) {
                unlistedPIDs[app.processIdentifier] = id
            }
        }
        guard !expectedGone.isEmpty || !unlistedPIDs.isEmpty else {
            return stallChecked(.fine, generation: generation, reportsUnlisted: reportsUnlisted)
        }
        scanQueue.async { [weak self, expectedGone, unlistedPIDs] in
            let verdict = MenuBarStall.evaluate(
                expectedGone: expectedGone, unlistedRunning: unlistedPIDs, slots: MenuBarScanner.agentSlotPIDs())
            Task { @MainActor [weak self] in
                self?.stallChecked(verdict, generation: generation, reportsUnlisted: reportsUnlisted)
            }
        }
    }

    private func stallChecked(
        _ verdict: MenuBarStall.Verdict, generation: Int, reportsUnlisted: Bool
    ) {
        // A newer switch-off scheduled another check, or hiding stopped meanwhile.
        guard stallChecks.isCurrent(generation), wantsHiding, listStatus == .ready else { return }
        switch verdict {
        case .fine:
            // An absent icon may never have appeared during a failed loan.
            // This says nothing about a pending return or a stall found while opening an icon.
            if reportsUnlisted, case .unlisted = menuBarProblem { menuBarProblem = nil }
            // Two looks in a row must see an icon stay. A warning on screen ends with a scan.
            if !stallWatch.isReported { stallWatch.reset() }
        case .stalled(let ids):
            if stallWatch.stayed(ids) {
                menuBarStalled()
            } else {
                // The second look also takes over what this one was asked about unlisted apps.
                if reportsUnlisted { checksUnlisted = true }
                stallChecks.schedule(switches.switchedOffKeys)
            }
        case .unlisted(let ids):
            guard menuBarProblem != .stalled else { return }
            menuBarProblem = .unlisted(ids)
            logger.info("still not listed: \(ids.sorted(), privacy: .public)")
        case .unknown:
            break
        }
    }

    /// A scan with the panel or settings open: the stall is over once no switched-off app has
    /// a place in the menu bar any more, so the warning goes without a restart.
    private func endStallIfGone(slots: Set<pid_t>?) {
        guard menuBarProblem == .stalled, stallWatch.isReported, let slots else { return }
        let ids = switches.itemBundleIDs(ofKeys: switches.switchedOffKeys)
        let stays = NSWorkspace.shared.runningApplications.contains { app in
            slots.contains(app.processIdentifier) && app.bundleIdentifier.map(ids.contains) == true
        }
        guard !stays, stallWatch.allGone() else { return }
        menuBarProblem = nil
        logger.info("switched-off icons left the menu bar after all")
    }

    private var isNotShown: Bool {
        if case .notShown = menuBarProblem { return true }
        return false
    }

    private func runningProcesses(ofKeys keys: Set<String>) -> [String: Set<pid_t>] {
        guard !keys.isEmpty else { return [:] }
        var byID: [String: Set<pid_t>] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let id = app.bundleIdentifier else { continue }
            byID[id, default: []].insert(app.processIdentifier)
        }
        return switches.runningProcesses(ofKeys: keys, byID: byID)
    }

    /// Did the switched-on items come back? Read on `scanQueue`, off the main thread.
    private func checkShownOffMain(_ running: [String: Set<pid_t>]) async -> MenuBarStall.ShownVerdict {
        let queue = scanQueue
        return await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(
                    returning: MenuBarStall.evaluateShown(
                        expected: running, slots: MenuBarScanner.agentSlotPIDs(),
                        publishes: MenuBarScanner.publishesItems(pid:)))
            }
        }
    }

    private func logIconsNotBack(_ count: Int) {
        logger.error(
            "switched-on icons didn’t come back \(LogEvent.menuBarNotShown.tag("n=\(count)"), privacy: .public)")
    }

    /// About 1.5 s after switching entries back on: did their items come back? MenuBarAgent
    /// can stop applying the list while the file says "on" (and later write its stale
    /// "off" back), so until their items are seen drawn Barvane keeps watching them.
    private func runShownCheck(_ keys: Set<String>, generation: Int) {
        guard isTrusted, listStatus == .ready, !isShuttingDown else { return }
        let running = runningProcesses(ofKeys: keys.intersection(switches.releasedKeys))
        guard !running.isEmpty else { return }
        Task { [weak self] in
            guard let verdict = await self?.checkShownOffMain(running) else { return }
            self?.shownChecked(verdict, generation: generation)
        }
    }

    private func shownChecked(_ verdict: MenuBarStall.ShownVerdict, generation: Int) {
        guard shownChecks.isCurrent(generation), listStatus == .ready, !isShuttingDown,
            case .checked(let shown, let absent) = verdict
        else { return }
        switches.confirmShown(shown)
        // Many icons coming back at once can take longer: a second look before saying so.
        if !absent.isEmpty, generation != secondShownLook {
            shownChecks.schedule(absent)
            secondShownLook = shownChecks.generation
            return updateMissingIcons()
        }
        updateMissingIcons(adding: absent)
    }

    /// Keep a warning until that entry comes back or stops being wanted on.
    private func updateMissingIcons(adding missing: Set<String> = []) {
        var pending = missing
        if case .notShown(let earlier) = menuBarProblem { pending.formUnion(earlier) }
        pending.formIntersection(switches.releasedKeys)
        if !pending.isEmpty {
            menuBarProblem = .notShown(pending)
            if !missing.isEmpty { logIconsNotBack(pending.count) }
        } else if isNotShown {
            menuBarProblem = nil
        }
    }

    private func menuBarStalled() {
        guard menuBarProblem != .stalled else { return }
        menuBarProblem = .stalled
        logger.error("switched-off icons stayed in the menu bar \(LogEvent.menuBarStalled.tag(), privacy: .public)")
    }

    /// The panel row's button, and only that: restarting MenuBarAgent makes the whole menu
    /// bar blink, so Barvane never does it by itself. launchd starts it again; the new one
    /// is noticed like any MenuBarAgent restart, which checks the list and the stall again.
    func restartMenuBar() {
        guard menuBarProblem != nil, !isRestartingMenuBar else { return }
        guard let pid = MenuBarAgentWatch.restart() else {
            logger.error("couldn’t restart the menu bar \(LogEvent.menuBarRestart.tag("ok=false"), privacy: .public)")
            return
        }
        isRestartingMenuBar = true
        // Looked for on the schedule of the list rechecks after a MenuBarAgent restart.
        let checks = SwitchKeeper.delays[.agentRestarted] ?? [.seconds(1), .seconds(3)]
        for (index, delay) in checks.enumerated() {
            Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard let self, isRestartingMenuBar else { return }
                let current = MenuBarAgentWatch.currentPID()
                if let current, current != pid {
                    isRestartingMenuBar = false
                    logger.info("menu bar restarted \(LogEvent.menuBarRestart.tag("ok=true"), privacy: .public)")
                    noticeAgentRestart()
                } else if index == checks.count - 1 {
                    isRestartingMenuBar = false
                    logger.error(
                        "the menu bar didn’t come back yet \(LogEvent.menuBarRestart.tag("ok=false"), privacy: .public)"
                    )
                }
            }
        }
    }

    // MARK: - Scanning

    /// Reads every app's status items through Accessibility, off the main thread.
    func refreshItems() {
        // Also the way a grant is noticed if macOS posts nothing for it.
        trustMayHaveChanged()
        apply()
        scanItems()
    }

    /// The scan alone, also at launch: the first opening of the panel then already has
    /// the icons, rather than swapping its cells for them as the scan comes in.
    private func scanItems() {
        guard isTrusted, !isScanning else { return }
        isScanning = true
        let generation = shownChecks.generation
        let pending = iconsToCheck
        let own = ownID
        let running = NSWorkspace.shared.runningApplications
        scanQueue.async { [weak self] in
            // Here and not on the main thread: every app is a request to macOS, 12 ms in all, and
            // the bar would open that much later.
            let apps = running.compactMap { app -> (pid: pid_t, bundleID: String)? in
                guard let id = app.bundleIdentifier, id != own, !Allowlist.isAppleProcess(id),
                    app.activationPolicy != .prohibited
                else { return nil }
                return (app.processIdentifier, id)
            }
            let systemApps = SystemItems.all.filter(\.hasOwnApp).reduce(into: [String: pid_t]()) { pids, item in
                pids[item.id] =
                    NSRunningApplication.runningApplications(withBundleIdentifier: item.id).first?.processIdentifier
            }
            let scan = MenuBarScanner.scan(apps, systemApps: systemApps)
            let found = scan?.items ?? []
            let folded = scan?.folded
            Task { @MainActor [weak self] in
                guard let self else { return }
                items = found
                systemItemsShown = scan?.systemItems ?? systemItemsShown
                let swept = Set(found.map(\.bundleID))
                // MenuBarAgent busy (laying out the bar): keep the last answer rather than
                // dropping folded apps from the list until the next scan.
                unscannedOwners = (folded ?? unscannedOwners).subtracting(swept)
                isScanning = false
                let owners = swept.union(unscannedOwners)
                if !pending.isEmpty {
                    // A scan can prove presence. Only the delayed check can report absence.
                    let verdict = MenuBarStall.evaluateShown(
                        expected: pending, slots: scan?.slotPIDs, publishes: { _ in false })
                    shownChecked(verdict, generation: generation)
                }
                endStallIfGone(slots: scan?.slotPIDs)
                clearIconless(owners)
                rebuildEntries()
            }
        }
    }

    @discardableResult
    private func clearIconless(_ apps: Set<String>) -> Bool {
        guard !iconless.isDisjoint(with: apps) else { return false }
        iconless.subtract(apps)
        prefs.iconless = iconless
        return true
    }

    private func rebuildEntries() {
        var info: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications { info[app.processIdentifier] = app }

        // Apps with status items (also those folded behind macOS's overflow arrow), plus
        // hidden running apps whose items we cannot see right now, plus hidden apps that
        // are not running: anything in the shelf can always be seen and taken out again.
        // Rows the user just toggled stay put for this opening of the panel.
        var entries: [String: AppEntry] = [:]
        let folded = info.values.compactMap { app in
            app.bundleIdentifier.flatMap { unscannedOwners.contains($0) ? ($0, app.processIdentifier) : nil }
        }
        let owners = items.map { ($0.bundleID, $0.pid) } + folded
        let hiddenRunning = info.values.compactMap { app in
            app.bundleIdentifier.flatMap {
                hidden.contains($0) || shownRows.contains($0) ? ($0, app.processIdentifier) : nil
            }
        }
        for (bundleID, pid) in owners + hiddenRunning where entries[bundleID] == nil && bundleID != ownID {
            entries[bundleID] = AppEntry(info[pid], bundleID: bundleID)
        }
        for bundleID in hidden where entries[bundleID] == nil && bundleID != ownID {
            entries[bundleID] = Self.notRunningEntry(bundleID)
        }
        let rows = rowsOfSharedSwitches(Set(entries.keys).union(appOrder))
        switchRows = rows
        let isLeftOut = { [neverShown] (id: String) in
            neverShown.contains(id) || rows[id].map(neverShown.contains) == true
        }
        // What the bar leaves out, a search may still find.
        let isWanted = { [searchesNeverShown] (id: String) in searchesNeverShown || !isLeftOut(id) }
        let ranks = Allowlist.appRanks(order: appOrder, rows: rows)
        let unranked = appOrder.count
        let rank = { (bundleID: String) in ranks[bundleID] ?? unranked }
        // In the bar, what is opened most may come first; equal counts keep the user's order.
        let barRank = { [sortsByUse, useCounts] (bundleID: String) in
            rank(bundleID) - (sortsByUse ? useCounts[bundleID] * (Preferences.maxEntries + 1) : 0)
        }
        foldSharedSwitches(&entries, rows: rows, running: info.values)
        for item in SystemItems.all
        where hiddenSystem.contains(item.id) || systemItemsShown.contains(item.id) || systemSwitches.isOn(item) {
            entries[item.id] = AppEntry(bundleID: item.id, name: item.name, icon: item.icon)
        }
        let nextApps = entries.values.sorted { lhs, rhs in
            let left = rank(lhs.bundleID)
            let right = rank(rhs.bundleID)
            if left != right { return left < right }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        // The views draw again with every assignment, also of the same.
        if nextApps != appEntries { appEntries = nextApps }

        // The offset keeps the sort stable, so several icons of one app stay in their
        // menu bar order; apps that are not running follow their settings order.
        var ranked: [(key: (Int, Int), entry: PanelEntry)] = items.enumerated()
            .filter { hidden.contains($0.element.bundleID) && isWanted($0.element.bundleID) }
            .map { offset, item in
                let app = AppEntry(info[item.pid], bundleID: item.bundleID)
                let title = item.label.map { $0 == app.name ? app.name : "\(app.name) — \($0)" } ?? app.name
                let entry = PanelEntry(bundleID: item.bundleID, item: item, title: title, icon: app.icon)
                return ((barRank(item.bundleID), offset), entry)
            }
        for item in SystemItems.all where hiddenSystem.contains(item.id) && isWanted(item.id) {
            let entry = PanelEntry(bundleID: item.id, item: nil, title: item.name, icon: item.icon, system: item)
            ranked.append(((barRank(item.id), items.count), entry))
        }
        var listed = Set(items.map(\.bundleID))
        let scanned = listed
        let unscanned = Self.statusCapableApps { id in
            isWanted(id)
                && Allowlist.needsUnscannedEntry(
                    bundleID: id, scanned: scanned, hidden: hidden, iconless: iconless, ownBundleID: ownID,
                    rows: rows)
        }.sorted { $0.processIdentifier < $1.processIdentifier }
        for (offset, app) in unscanned.enumerated() {
            guard let bundleID = app.bundleIdentifier, listed.insert(bundleID).inserted else { continue }
            let named = AppEntry(app, bundleID: bundleID)
            let entry = PanelEntry(
                bundleID: bundleID, item: nil, pid: app.processIdentifier, title: named.name, icon: named.icon)
            ranked.append(((barRank(bundleID), items.count + offset), entry))
        }
        if showsNotRunningApps {
            for (offset, app) in appEntries.enumerated() where !app.isRunning && isWanted(app.bundleID) {
                let entry = PanelEntry(
                    bundleID: app.bundleID, item: nil, title: String(localized: "\(app.name) — not running"),
                    icon: app.icon)
                ranked.append(((barRank(app.bundleID), items.count + offset), entry))
            }
        }
        let listedEntries = ranked.sorted { $0.key < $1.key }.map(\.entry)
        let nextPanel = listedEntries.filter { !isLeftOut($0.bundleID) }
        let nextSearch = listedEntries.filter { isLeftOut($0.bundleID) }
        guard nextPanel != panelEntries || nextSearch != searchOnlyEntries else { return }
        panelEntries = nextPanel
        searchOnlyEntries = nextSearch
        navigator.update(
            titles: (panelEntries + searchOnlyEntries).map(\.title), searchOnly: searchOnlyEntries.count)
    }

    /// Apps that share one switch get one row, named after the app whose entry it is: its
    /// switch hides and shows them all anyway (`group`). Running if any of them runs.
    private func foldSharedSwitches(
        _ entries: inout [String: AppEntry], rows: [String: String],
        running: Dictionary<pid_t, NSRunningApplication>.Values
    ) {
        for (bundleID, row) in rows where row != bundleID && row != ownID {
            guard let entry = entries.removeValue(forKey: bundleID) else { continue }
            if let existing = entries[row] {
                entries[row]?.isRunning = existing.isRunning || entry.isRunning
            } else if let app = running.first(where: { $0.bundleIdentifier == row }) {
                entries[row] = AppEntry(app, bundleID: row)
            } else {
                var outer = Self.notRunningEntry(row)
                outer.isRunning = entry.isRunning
                entries[row] = outer
            }
        }
    }

    /// The row each app goes under (`MenuBarSwitches.rows`); each its own while the list
    /// can't be read.
    private func rowsOfSharedSwitches(_ bundleIDs: Set<String>) -> [String: String] {
        guard canHide, listStatus == .ready else { return [:] }
        return switches.rows(of: bundleIDs)
    }

    /// Starts a hidden app that is not running; its icon then waits in the shelf.
    func launch(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            // Not brought back at once: the panel has only just closed and Barvane may still
            // be active, which could close a panel shown now before it is seen.
            notes.post(.app(bundleID: bundleID, text: String(localized: "Couldn’t find \(bundleID).")))
            return
        }
        notes.clearReport()
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) {
            [self] _, error in
            guard let error else { return }
            let text = error.localizedDescription
            Task { @MainActor [weak self] in
                self?.reportFailure(.app(bundleID: bundleID, text: String(localized: "Couldn’t open the app: \(text)")))
            }
        }
    }

    // MARK: - Opening a hidden item

    /// What a click on a panel entry does. `secondary` (a right click) asks for the
    /// item's right-click menu; an app not running just launches either way. The panel
    /// closes first, unless the item's menu copy opens over it.
    func open(_ entry: PanelEntry, secondary: Bool = false) {
        lastClick = .now
        useCounts.opened(entry.bundleID)
        prefs.useCounts = useCounts
        if let item = entry.item {
            open(item, secondary: secondary)
            return
        }
        closePanel?()
        if let system = entry.system {
            openSystem(system)
        } else if let pid = entry.pid {
            openUnscanned(bundleID: entry.bundleID, pid: pid, secondary: secondary)
        } else {
            launch(entry.bundleID)
        }
    }

    /// A hidden app whose icon was never laid out: lend it its switch, wait until its status
    /// items show up in Accessibility, then open the first one like any other item.
    private func openUnscanned(bundleID: String, pid: pid_t, secondary: Bool) {
        guard canLend() else { return }
        // The entry may be older than the last quit; never read another process's items
        // under this app's name.
        guard AppIdentity.isRunning(bundleID, pid: pid) else {
            rebuildEntries()
            return
        }
        beginLoan(bundleID)
        apply()
        waitForUnscanned(bundleID: bundleID, pid: pid, secondary: secondary)
    }

    /// Waits until the lent app's status items show up, then opens the first one.
    private func waitForUnscanned(bundleID: String, pid: pid_t, secondary: Bool) {
        let timeout = Self.lendTimeout
        lendQueue.async { [weak self] in
            let found = MenuBarScanner.waitForItems(pid: pid, bundleID: bundleID, timeout: timeout)
            // Read while still lent: a hidden app has no place in the bar.
            let hasSlot = found.isEmpty ? MenuBarScanner.agentSlotPIDs()?.contains(pid) : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let first = found.first, AppIdentity.isRunning(bundleID, pid: pid) else {
                    missedIcon(bundleID: bundleID, pid: pid, hasSlot: hasSlot, secondary: secondary)
                    return
                }
                // Now that the icons exist, the shelf lists them one by one.
                items.removeAll { $0.pid == pid }
                items.append(contentsOf: found)
                rebuildEntries()
                press(first, secondary: secondary)
            }
        }
    }

    /// A lent app showed no status item. A Dock app (a browser, an editor) often has
    /// none at all, so it leaves the shelf. A menu-bar-only app exists for its icon, so it
    /// stays: this was more likely a slow app. A folded icon stays too, and is opened from
    /// behind the overflow arrow while still lent.
    private func missedIcon(bundleID: String, pid: pid_t, hasSlot: Bool?, secondary: Bool) {
        guard let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier == bundleID else {
            endLoan()
            rebuildEntries()
            return
        }
        let missing = Allowlist.missingIcon(
            isDockApp: app.activationPolicy == .regular, hasSlot: hasSlot, unlisted: unlisted.contains(bundleID))
        if missing == .folded {
            return openFolded(FoldedTarget(bundleID: bundleID, pid: pid, item: nil), secondary: secondary)
        }
        endLoan()
        let name = Self.appName(bundleID)
        switch missing {
        case .folded:
            break
        case .none:
            iconless.insert(bundleID)
            prefs.iconless = iconless
            reportFailure(.app(bundleID: bundleID, text: String(localized: "\(name) has no menu bar icon.")))
        case .notFound:
            reportFailure(.iconNotFound(bundleID: bundleID, name: name))
        }
        rebuildEntries()
    }

    /// Switches the app off again. One loan runs at a time, so this ends it.
    private func endLoan() {
        loan = nil
        apply()
        isBusy = false
    }

    /// Keep the panel open while trying a copy. The real menu needs the panel closed.
    private func open(_ item: MenuBarItem, secondary: Bool = false) {
        guard !secondary,
            MenuCopy.isOffered(
                isPaused: isPaused, isHidden: hidden.contains(item.bundleID) && !revealedApps.contains(item.bundleID))
        else {
            closePanel?()
            return lendAndClick(item, secondary: secondary)
        }
        guard canLend() else { return }
        // Keep the panel's height and highlights stable under the menu.
        let session = MenuCopySession(itemID: item.id, fromPanel: isPanelOpen)
        menuCopySession = session
        Task { [weak self] in
            try? await Task.sleep(for: Self.slowMenuRead)
            guard let self, menuCopySession?.request == session.request, menuCopySession?.phase == .reading else {
                return
            }
            menuCopySession?.phase = .slow
        }
        lendQueue.async { [weak self] in
            let read = MenuCopy.read(item)
            Task { @MainActor [weak self] in
                guard let self, menuCopySession?.request == session.request else { return }
                switch read {
                case .success(let copy):
                    let took = lastClick.duration(to: .now).milliseconds
                    logger.info(
                        "menu of \(item.bundleID, privacy: .public): copy in \(took, format: .fixed(precision: 1), privacy: .public) ms, \(copy.entries.count) entries, truncated \(copy.truncated)"
                    )
                    menuCopySession?.phase = .open
                    showMenuCopy?(copy.entries, session.request) { [weak self] handle in
                        self?.press(handle, of: copy, item: item)
                    }
                case .failure(let miss):
                    logger.info(
                        "menu of \(item.bundleID, privacy: .public): no copy, \(miss.rawValue, privacy: .public)")
                    menuCopySession = nil
                    closePanel?()
                    openWithoutCopy(item)
                }
            }
        }
    }

    private func press(_ handle: Int, of copy: MenuCopy, item: MenuBarItem) {
        // The copy can stay open for minutes: the app may be gone, or its pid reused.
        guard AppIdentity.isRunning(item.bundleID, pid: item.pid) else { return rebuildEntries() }
        lendQueue.async { [weak self] in
            let error = copy.press(handle)
            guard error != .success else { return }
            Task { @MainActor [weak self] in
                // A timeout counts as done: the app may be showing a dialog, and a second
                // press could do the entry twice.
                let done = error == .cannotComplete
                logger.info(
                    "menu of \(item.bundleID, privacy: .public): press \(error.rawValue), \(done ? "counted as done" : "lend", privacy: .public)"
                )
                if !done { self?.openWithoutCopy(item) }
            }
        }
    }

    /// Without a copy of its menu: the item is pressed where it is, which opens most
    /// menus and popovers without drawing the icon. One that showed nothing is lent its switch.
    private func openWithoutCopy(_ item: MenuBarItem) {
        guard canLend() else { return }
        if prefs.opensOnlyShown(item.bundleID, version: AppIdentity.version(pid: item.pid)) {
            logger.info("menu of \(item.bundleID, privacy: .public): opens only while shown, lending")
            return lendAndClick(item, secondary: false)
        }
        isBusy = true
        notes.clearReport()
        presser.pressInPlace(item) { [weak self] outcome in
            guard let self else { return }
            isBusy = false
            switch outcome {
            case .opened:
                let took = lastClick.duration(to: .now).milliseconds
                logger.info(
                    "menu of \(item.bundleID, privacy: .public): opened in place in \(took, format: .fixed(precision: 1), privacy: .public) ms"
                )
            case .nothingShown(let snapshot):
                logger.info("menu of \(item.bundleID, privacy: .public): nothing shown in place, lending")
                failedInPlace = item.bundleID
                lendAndClick(item, secondary: false, after: snapshot)
            case .gone:
                rebuildEntries()
            case .noResponse:
                reportFailure(.notResponding(bundleID: item.bundleID, name: Self.appName(item.bundleID)))
            }
        }
    }

    /// Switches the item's app on for a moment, opens its menu, switches it off again once
    /// closed. MenuBarAgent draws it within about a second, which the press waits for.
    private func lendAndClick(_ item: MenuBarItem, secondary: Bool, after previous: PressSnapshot? = nil) {
        guard canLend() else { return }
        beginLoan(item.bundleID)
        apply()
        press(item, secondary: secondary, after: previous)
    }

    func menuCopyClosed(_ request: UUID) {
        guard menuCopySession?.request == request else { return }
        menuCopySession = nil
    }

    /// Not while another loan runs, and only with Accessibility.
    private func canLend() -> Bool {
        guard acceptsOpen, !isShuttingDown else { return false }
        guard isTrusted else {
            notes.post(.general(String(localized: "Barvane needs Accessibility permission.")))
            return false
        }
        return true
    }

    /// Every app that shares the item's switch is lent with it, so the switch goes on.
    private func beginLoan(_ bundleID: String) {
        isBusy = true
        notes.clearReport()
        loan = (bundleID, switches.group(bundleID))
    }

    private func press(_ item: MenuBarItem, secondary: Bool, after previous: PressSnapshot? = nil) {
        presser.press(item, preferred: prefs.preferredMethod(for: item.bundleID), secondary: secondary, after: previous)
        {
            [weak self] outcome in
            self?.finishOpen(item, outcome, secondary: secondary)
        }
    }

    private func finishOpen(_ item: MenuBarItem, _ outcome: PressOutcome, secondary: Bool) {
        guard outcome == .notDrawn, AppIdentity.isRunning(item.bundleID, pid: item.pid) else {
            endLoan()
            let hadFailedInPlace = failedInPlace == item.bundleID
            failedInPlace = nil
            switch outcome {
            case .finished where hadFailedInPlace && !secondary:
                prefs.setOpensOnlyShown(item.bundleID, version: AppIdentity.version(pid: item.pid))
            case .noResponse where !secondary:
                prefs.setOpensOnlyShown(item.bundleID, version: nil)
            default: break
            }
            switch outcome {
            case .finished(let method):
                // A right click says nothing about how a left click opens this app.
                if !secondary { prefs.setPreferredMethod(method, for: item.bundleID) }
            case .notDrawn:
                rebuildEntries()
            case .responded:
                // The press before the loan opened it: nothing to learn about the icon.
                break
            case .covered:
                reportFailure(.covered(bundleID: item.bundleID, name: Self.appName(item.bundleID)))
            case .noResponse:
                reportFailure(.notResponding(bundleID: item.bundleID, name: Self.appName(item.bundleID)))
            }
            return
        }
        // Switched on and still not drawn: folded behind the overflow arrow (it has a slot),
        // or MenuBarAgent stopped applying the list (no slot at all). Asked while still on.
        let isOn = switches.isAllowed(item.bundleID) == true
        let pid = item.pid
        scanQueue.async { [weak self] in
            let slots = isOn ? MenuBarScanner.agentSlotPIDs() : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let slots, slots.contains(pid) {
                    return openFolded(FoldedTarget(bundleID: item.bundleID, pid: pid, item: item), secondary: secondary)
                }
                endLoan()
                let name = Self.appName(item.bundleID)
                guard slots != nil else {
                    reportFailure(.iconNotFound(bundleID: item.bundleID, name: name))
                    return
                }
                menuBarStalled()
                reportFailure(
                    .app(
                        bundleID: item.bundleID,
                        text: String(localized: "Couldn’t open the menu of \(name): the menu bar stopped updating.")))
            }
        }
    }

    /// Still lent, the icon folded behind the overflow arrow: open its menu from there
    /// (`FoldedOpener`), then switch the app off again. The loan lasts until the menu closes.
    private func openFolded(_ target: FoldedTarget, secondary: Bool) {
        presser.openFolded(target, preferred: prefs.preferredMethod(for: target.bundleID), secondary: secondary) {
            [weak self] result in
            guard let self else { return }
            endLoan()
            logger.info(
                "menu of \(target.bundleID, privacy: .public): folded \(LogEvent.openFolded.tag("route=\(result.route.rawValue) ok=\(result.ok)"), privacy: .public)"
            )
            if !result.ok {
                let name = Self.appName(target.bundleID)
                switch result.press {
                case .covered: reportFailure(.covered(bundleID: target.bundleID, name: name))
                case .noResponse: reportFailure(.notResponding(bundleID: target.bundleID, name: name))
                default: reportFailure(.noRoom(bundleID: target.bundleID, name: name))
                }
            }
            // An app opened without a scanned item may have published its icons by now.
            if target.item == nil { rebuildEntries() }
        }
    }

    /// Why a click in the panel failed. The click closed the panel, so soon after it the
    /// panel comes back to say why; later, the reason waits for the next opening.
    private func reportFailure(_ report: PanelNotes.Report) {
        notes.post(report)
        if ContinuousClock.now - lastClick < Self.failureReopenWindow { showPanel?() }
    }

    /// Name and icon from the app's bundle on disk; a deleted app shows its bundle ID.
    private static func notRunningEntry(_ bundleID: String) -> AppEntry {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return AppEntry(bundleID: bundleID, name: bundleID, icon: nil, isRunning: false)
        }
        let look = AppLooks.look(of: bundleID, file: url)
        return AppEntry(bundleID: bundleID, name: look.name ?? bundleID, icon: look.icon, isRunning: false)
    }

    static func appName(_ bundleID: String) -> String {
        if let item = SystemItems.item(bundleID) { return item.name }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName ?? bundleID
    }

    /// The apps' names, sorted and joined for a sentence ("A, B and C").
    static func appNames(_ bundleIDs: some Collection<String>) -> String {
        ListFormatter.localizedString(byJoining: bundleIDs.map(appName).sorted())
    }

    private static func shortcutTaken(_ combo: KeyCombo) -> String {
        String(localized: "\(combo.displayString) is taken by macOS or another app. Choose another shortcut.")
    }
}

extension ShelfController.AppEntry {
    /// Named as the app names itself, or by its bundle ID if it has no name.
    @MainActor
    init(_ app: NSRunningApplication?, bundleID: String) {
        let look = app.map(AppLooks.look(of:))
        self.init(bundleID: bundleID, name: look?.name ?? bundleID, icon: look?.icon)
    }
}
