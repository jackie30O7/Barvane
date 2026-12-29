import AppKit
import BarvaneCore
import SwiftUI
import UniformTypeIdentifiers

/// The settings window: three rows an app's icon can live in, moved by dragging, then the
/// options.
struct SettingsView: View {
    @Bindable var controller: ShelfController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsMetrics.sectionSpacing) {
                if controller.isReady {
                    if let problem = controller.hidingProblem ?? controller.installMessage {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if controller.isPaused {
                        HStack {
                            Text("All icons are showing.").foregroundStyle(.secondary)
                            Spacer()
                            Button("Hide Again") { controller.isPaused = false }
                        }
                    }
                    ForEach(IconTier.allCases, id: \.self) { TierRow(controller: controller, tier: $0) }
                } else {
                    Card { SetupContent(controller: controller).padding(.vertical, 12) }
                }
                if controller.isReady {
                    ShowRulesSection(controller: controller)
                    ProfilesSection(controller: controller)
                }
                moreOptions
                systemSettings
                HStack {
                    VersionLabel()
                    Group {
                        Button("Check for Updates…") { controller.openPage?(.updates) }
                        Button("Permissions…") { controller.openPage?(.permissions) }
                        Button("About Barvane") { controller.openPage?(.about) }
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                    Spacer()
                    TipsButton(hotkey: controller.hotkey)
                }
                .padding(.horizontal, SettingsMetrics.inset)
            }
            .padding(20)
        }
        .frame(minWidth: 460, minHeight: 360)
    }

    private var systemSettings: some View {
        HStack(spacing: SettingsMetrics.tileSpacing) {
            SystemSettingsButton(String(localized: "Menu Bar"), symbol: "switch.2") {
                controller.openMenuBarSettings()
            }
            .help("Open Menu Bar settings. Apps Barvane hides are switched off there while it runs.")
            SystemSettingsButton(String(localized: "Login Items"), symbol: "list.bullet") {
                LoginItem.openSystemSettings()
            }
            .help("Open Login Items settings, where macOS lists what starts at login")
        }
    }

    private var moreOptions: some View {
        Card {
            HStack(spacing: 8) {
                Text("New apps")
                Spacer(minLength: 8)
                Picker("New apps", selection: $controller.newAppTier) {
                    ForEach(IconTier.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
            .frame(minHeight: SettingsMetrics.rowHeight)
            .help("Where a newly installed app’s icon goes the first time it appears")
            CardDivider()
            ShortcutRow(
                controller: controller, slot: .bar, name: String(localized: "Keyboard shortcut"),
                help: String(localized: "Opens Barvane from any app. Click the box, then press the keys."))
            CardDivider()
            ShortcutRow(
                controller: controller, slot: .showAll,
                name: String(localized: "Shortcut to show or hide all icons"),
                help: String(localized: "Works in any app. Click the box, then press the keys."))
            CardDivider()
            SwitchRow(
                String(localized: "Open the bar when the pointer rests on the Barvane icon"),
                isOn: $controller.opensOnHover)
            CardDivider()
            HStack(spacing: 8) {
                Text("Icon size in the bar")
                Spacer(minLength: 8)
                Picker("Icon size in the bar", selection: $controller.barIconSize) {
                    ForEach(BarIconSize.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
            .frame(minHeight: SettingsMetrics.rowHeight)
            CardDivider()
            SwitchRow(String(localized: "Show names in the bar"), isOn: $controller.showsNames)
            CardDivider()
            SwitchRow(String(localized: "Show the most used icons first in the bar"), isOn: $controller.sortsByUse)
            CardDivider()
            SwitchRow(
                String(localized: "Find always hidden icons when searching"), isOn: $controller.searchesNeverShown)
            CardDivider()
            SwitchRow(
                String(localized: "Hide icons again 30 seconds after Show All Icons"), isOn: $controller.hidesAgain)
            CardDivider()
            IconRow(controller: controller)
            CardDivider()
            SwitchRow(String(localized: "Keep apps that aren’t running"), isOn: $controller.showsNotRunningApps)
                .help("Keep hidden apps that aren’t running in this panel, greyed out; click one to open it")
            CardDivider()
            SwitchRow(String(localized: "Open at login"), isOn: openAtLogin)
                .disabled(!controller.canHide)
                .help(
                    controller.canHide
                        ? String(
                            localized: "Start Barvane when you log in, so hidden icons stay hidden after a restart")
                        : String(localized: "Available once Barvane is in the Applications folder"))
            if controller.loginItemNeedsApproval {
                HStack(spacing: 4) {
                    Text("Allow Barvane in Login Items to finish.")
                        .foregroundStyle(.secondary)
                    Button("Open Settings…") { LoginItem.openSystemSettings() }
                        .buttonStyle(.link)
                }
                .font(.caption)
                .padding(.vertical, 4)
            }
            if controller.isReady {
                CardDivider()
                HStack(spacing: 8) {
                    Text("Settings file")
                    Spacer(minLength: 8)
                    Group {
                        Button("Export…") { SettingsTransfer.export(controller) }
                        Button("Import…") { SettingsTransfer.importFile(controller) }
                    }
                    .controlSize(.small)
                }
                .frame(minHeight: SettingsMetrics.rowHeight)
                .help("Move your groups and options to another Mac, or keep a copy")
            }
        }
    }

    private var openAtLogin: Binding<Bool> {
        Binding(
            get: { controller.opensAtLogin },
            set: { controller.setOpensAtLogin($0) }
        )
    }
}

extension BarIconSize {
    var title: String {
        switch self {
        case .small: String(localized: "Small")
        case .regular: String(localized: "Medium")
        case .large: String(localized: "Large")
        }
    }
}

extension IconTier {
    var title: String {
        switch self {
        case .shown: String(localized: "Always shown")
        case .bar: String(localized: "Barvane’s bar")
        case .never: String(localized: "Always hidden")
        }
    }

    var detail: String {
        switch self {
        case .shown: String(localized: "Stays in the menu bar.")
        case .bar: String(localized: "Click the Barvane icon to see these in a bar below it.")
        case .never: String(localized: "Shows neither in the menu bar nor in the bar.")
        }
    }
}

/// One of the three rows. An app dropped on it moves there; dropped on another app, it goes
/// in front of that app.
private struct TierRow: View {
    let controller: ShelfController
    let tier: IconTier
    @ViewState private var isTargeted = false

    var body: some View {
        let apps = controller.apps(in: tier)
        VStack(alignment: .leading, spacing: SettingsMetrics.headerSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(tier.title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(tier.detail).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.leading, SettingsMetrics.inset)
            Group {
                if apps.isEmpty {
                    Text(
                        controller.isScanning && controller.appEntries.isEmpty
                            ? String(localized: "Looking for icons…") : String(localized: "Drag apps here")
                    )
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                } else {
                    FlowLayout(spacing: 4) {
                        ForEach(apps) { AppTile(controller: controller, entry: $0, tier: tier) }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: AppTile.height + 16, alignment: .leading)
            .background(
                isTargeted ? Color.accentColor.opacity(0.15) : Color.primary.opacity(SettingsMetrics.cardFill),
                in: RoundedRectangle(cornerRadius: SettingsMetrics.cornerRadius)
            )
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first else { return false }
                controller.place(id, in: tier)
                return true
            } isTargeted: {
                isTargeted = $0
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tier.title)
    }
}

private struct AppTile: View {
    let controller: ShelfController
    let entry: ShelfController.AppEntry
    let tier: IconTier
    @ViewState private var isTargeted = false

    static let width: CGFloat = 76
    static let height: CGFloat = 58

    var body: some View {
        VStack(spacing: 4) {
            ItemIcon(icon: entry.icon, isRunning: entry.isRunning, size: 32)
            Text(entry.name)
                .font(.caption)
                .foregroundStyle(entry.isRunning ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 2)
        .frame(width: Self.width, height: Self.height)
        .contentShape(Rectangle())
        .overlay(alignment: .leading) {
            if isTargeted { Capsule().fill(Color.accentColor).frame(width: 3) }
        }
        .help(entry.isRunning ? entry.name : String(localized: "\(entry.name) — not running"))
        .draggable(entry.bundleID)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            controller.place(id, in: tier, before: entry.bundleID)
            return true
        } isTargeted: {
            isTargeted = $0
        }
        // The same moves without dragging, also for VoiceOver.
        .contextMenu {
            ForEach(IconTier.allCases.filter { $0 != tier }, id: \.self) { other in
                Button("Move to \(other.title)") { controller.place(entry.bundleID, in: other) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.name)
        .accessibilityActions {
            ForEach(IconTier.allCases.filter { $0 != tier }, id: \.self) { other in
                Button("Move to \(other.title)") { controller.place(entry.bundleID, in: other) }
            }
        }
    }
}

/// When hidden icons show by themselves: with an external display, or by a rule for one icon.
private struct ShowRulesSection: View {
    @Bindable var controller: ShelfController

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.headerSpacing) {
            Text("Show automatically").font(.headline).accessibilityAddTraits(.isHeader)
                .padding(.leading, SettingsMetrics.inset)
            Card {
                SwitchRow(
                    String(localized: "Show the bar’s icons while an external display is connected"),
                    isOn: $controller.showsOnExternalDisplay
                )
                .help("Icons that are always hidden stay hidden.")
                ForEach(controller.showRules) { rule in
                    CardDivider()
                    ruleRow(rule)
                }
                CardDivider()
                HStack {
                    Text("Show an icon under a condition").foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    addMenu
                }
                .frame(minHeight: SettingsMetrics.rowHeight)
            }
        }
    }

    private func ruleRow(_ rule: ShowRule) -> some View {
        let item = controller.look(of: rule.item)
        return HStack(spacing: 8) {
            ItemIcon(icon: item.icon, size: 16)
            Text(item.name).lineLimit(1)
            Spacer(minLength: 8)
            Text(title(of: rule.condition)).foregroundStyle(.secondary).lineLimit(1)
            Button {
                controller.removeRule(rule)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
            }
            .buttonStyle(.borderless)
            .help("Remove condition")
            .accessibilityLabel("Remove condition")
        }
        .frame(minHeight: SettingsMetrics.rowHeight)
    }

    private func title(of condition: ShowRule.Condition) -> String {
        switch condition {
        case .onBattery: String(localized: "On battery power")
        case .lowBattery: String(localized: "With 20% battery or less")
        case .running(let app): String(localized: "While \(controller.look(of: app).name) is open")
        }
    }

    private var addMenu: some View {
        let icons = controller.appEntries.filter { controller.tier(of: $0.bundleID) != .shown }
        return Menu("Add…") {
            ForEach(icons) { icon in
                Menu(icon.name) {
                    Button("On battery power") {
                        controller.addRule(ShowRule(item: icon.bundleID, condition: .onBattery))
                    }
                    Button("With 20% battery or less") {
                        controller.addRule(ShowRule(item: icon.bundleID, condition: .lowBattery))
                    }
                    Menu("While an app is open") {
                        ForEach(controller.openApps) { app in
                            Button(app.name) {
                                controller.addRule(ShowRule(item: icon.bundleID, condition: .running(app.bundleID)))
                            }
                        }
                        Divider()
                        Button("Choose App…") { chooseApp(for: icon.bundleID) }
                    }
                }
            }
        }
        .fixedSize()
        .controlSize(.small)
        .disabled(icons.isEmpty)
        .help("Pick a hidden icon and when it shows")
    }

    private func chooseApp(for item: String) {
        if let id = AppChooser.choose() { controller.addRule(ShowRule(item: item, condition: .running(id))) }
    }
}

/// Asks for a profile's new name.
@MainActor
private enum ProfileNamer {
    static func rename(_ profile: Profile, _ controller: ShelfController) {
        let alert = NSAlert()
        alert.messageText = String(localized: "New name for “\(profile.name)”")
        let field = NSTextField(string: profile.name)
        field.frame = NSRect(x: 0, y: 0, width: 230, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, field.stringValue != profile.name else { return }
        guard !controller.rename(profile, to: field.stringValue) else { return }
        let problem = NSAlert()
        problem.alertStyle = .warning
        problem.messageText = String(localized: "This name is empty or belongs to another profile.")
        problem.runModal()
    }
}

/// Asks for an app in a file window.
@MainActor
private enum AppChooser {
    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runWithKeyboard() == .OK else { return nil }
        return panel.url.flatMap(Bundle.init(url:))?.bundleIdentifier
    }
}

extension ProfileTrigger {
    var title: String {
        switch self {
        case .externalDisplay: String(localized: "When an external display is connected")
        case .builtInDisplay: String(localized: "When only the built-in display is left")
        case .battery: String(localized: "When on battery power")
        case .powerAdapter: String(localized: "When the power adapter is connected")
        }
    }
}

/// Named arrangements of all icons, to switch between.
private struct ProfilesSection: View {
    let controller: ShelfController
    @ViewState private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.headerSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Profiles").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Each one remembers the group of every icon.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.leading, SettingsMetrics.inset)
            Card {
                ForEach(controller.profiles) { profile in
                    row(profile)
                    CardDivider()
                }
                HStack(spacing: 8) {
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                    Button("Save Current Groups", action: save)
                        .disabled(Profile.clean(name) == nil)
                }
                .controlSize(.small)
                .frame(minHeight: SettingsMetrics.rowHeight + 4)
            }
        }
    }

    private func row(_ profile: Profile) -> some View {
        let isInUse = controller.isInUse(profile)
        return HStack(spacing: 8) {
            Text(profile.name).lineLimit(1)
            if let trigger = profile.trigger {
                Text(trigger.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let app = profile.app {
                Text("While \(controller.look(of: app).name) is open")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isInUse {
                Label("In use", systemImage: "checkmark").foregroundStyle(.secondary)
            } else {
                Button("Switch") { controller.useProfile(named: profile.name) }
                    .controlSize(.small)
                    .disabled(controller.isBusy)
            }
            Menu {
                Button("Rename…") { ProfileNamer.rename(profile, controller) }
                Button("Replace with Current Groups") { controller.saveProfile(profile.name) }.disabled(isInUse)
                Picker("Switch Automatically", selection: trigger(of: profile)) {
                    Text("Never").tag(ProfileTrigger?.none)
                    ForEach(ProfileTrigger.allCases, id: \.self) { Text($0.title).tag(ProfileTrigger?.some($0)) }
                }
                Menu("While an app is open") {
                    Button("Never") { controller.setApp(nil, of: profile) }.disabled(profile.app == nil)
                    Divider()
                    ForEach(controller.openApps) { app in
                        Button(app.name) { controller.setApp(app.bundleID, of: profile) }
                    }
                    Divider()
                    Button("Choose App…") {
                        if let id = AppChooser.choose() { controller.setApp(id, of: profile) }
                    }
                }
                Divider()
                Button("Delete", role: .destructive) { controller.removeProfile(profile) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Options for \(profile.name)")
        }
        .frame(minHeight: SettingsMetrics.rowHeight)
    }

    private func trigger(of profile: Profile) -> Binding<ProfileTrigger?> {
        Binding(get: { profile.trigger }, set: { controller.setTrigger($0, of: profile) })
    }

    private func save() {
        guard Profile.clean(name) != nil else { return }
        controller.saveProfile(name)
        name = ""
    }
}

/// What the Barvane icon looks like: a few built-in ones, and an image of the user's.
private struct IconRow: View {
    let controller: ShelfController

    var body: some View {
        HStack(spacing: 2) {
            Text("Barvane’s icon")
            Spacer(minLength: 8)
            ForEach(Array(IconStyle.allCases.enumerated()), id: \.element) { index, style in
                if let image = style == .vane ? VaneIcon.closed : style.image(custom: controller.iconImage) {
                    choice(style, image, number: index + 1)
                }
            }
            Button("Choose Image…") { SettingsTransfer.chooseIcon(controller) }
                .controlSize(.small)
                .padding(.leading, 6)
        }
        .frame(minHeight: SettingsMetrics.rowHeight)
    }

    private func choice(_ style: IconStyle, _ image: NSImage, number: Int) -> some View {
        let isPicked = controller.iconStyle == style
        return Button {
            controller.setIcon(style)
        } label: {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
                .frame(width: 22, height: 22)
                .background(
                    isPicked ? Color.accentColor.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 5)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Icon \(number)")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// A "?" that lists what the keyboard and the right-click menu can do. Help lives here,
/// out of the way, instead of hints in the panel itself.
private struct TipsButton: View {
    let hotkey: KeyCombo?
    @ViewState private var isShown = false

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .focusable(false)
        .help("Help")
        .accessibilityLabel("Help")
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                group(String(localized: "Keys")) {
                    if let hotkey { tip(hotkey.displayString, String(localized: "Open Barvane")) }
                    tip(String(localized: "Type or ⌘F"), String(localized: "Search"))
                    tip("⌘1 – ⌘9", String(localized: "Open one of the first nine icons"))
                    tip("← → ↑ ↓", String(localized: "Move around the panel"))
                    tip(String(localized: "Return"), String(localized: "Open an icon’s menu"))
                    tip(String(localized: "Esc"), String(localized: "Clear search / Close"))
                }
                group(String(localized: "Right-click")) {
                    tip(String(localized: "An app icon"), String(localized: "Same as in the menu bar"))
                    tip(String(localized: "The Barvane icon"), String(localized: "Show All Icons and more"))
                }
                group(String(localized: "Option-click")) {
                    tip(String(localized: "The Barvane icon"), String(localized: "Show all icons, or hide them again"))
                }
                VStack(alignment: .leading, spacing: 4) {
                    note(
                        String(
                            localized:
                                "Return or Space presses. Tab finishes the name you’re typing, then jumps to the next part."
                        ))
                    if hotkey == nil {
                        note(String(localized: "Set a keyboard shortcut in settings to open Barvane from any app."))
                    }
                }
            }
            .font(.callout)
            .padding(12)
            .frame(width: 300, alignment: .leading)
        }
    }

    /// A heading and its own grid, so each group sizes its key column to its own keys
    /// and everything starts at the same left edge.
    private func group(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                rows()
            }
        }
    }

    private func tip(_ keys: String, _ text: String) -> some View {
        GridRow {
            Text(keys)
                .foregroundStyle(.secondary)
            Text(text)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The global shortcut, recorded in place like in System Settings: click the key box,
/// press the keys. Escape cancels, Delete removes it.
private struct ShortcutRow: View {
    let controller: ShelfController
    let slot: ShortcutSlot
    let name: String
    let help: String
    @ViewState private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(name)
                Spacer(minLength: 8)
                keyBox
            }
            .frame(minHeight: SettingsMetrics.rowHeight)
            if let problem = controller.hotkeyProblem(slot) {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .help(help)
        .onChange(of: isRecording) { _, isRecording in
            isRecording ? startRecording() : stopRecording()
        }
        .onDisappear {
            // Settings close together with the panel, possibly before onChange runs:
            // never leave the monitor swallowing keys.
            stopRecording()
            controller.recordingSlot = nil
        }
    }

    private var isRecording: Bool { controller.recordingSlot == slot }
    private var combo: KeyCombo? { controller.hotkeys[slot] }

    private var keyBox: some View {
        HStack(spacing: 2) {
            Text(title)
                .foregroundStyle(combo == nil || isRecording ? .secondary : .primary)
                .lineLimit(1)
            if combo != nil, !isRecording {
                Button {
                    controller.setHotkey(nil, for: slot)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
                .help("Remove shortcut")
                .accessibilityLabel("Remove shortcut")
            }
        }
        .padding(.horizontal, 6)
        .frame(minWidth: 64, minHeight: 18)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15))
        )
        .contentShape(Rectangle())
        .onTapGesture { controller.recordingSlot = isRecording ? nil : slot }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityValue(title)
        .accessibilityAddTraits(.isButton)
    }

    private var title: String {
        if isRecording { return String(localized: "Press keys…") }
        return combo?.displayString ?? String(localized: "Record")
    }

    private func startRecording() {
        controller.takeKeyboard?()
        stopRecording()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            switch event.keyCode {
            case KeyCombo.KeyCode.escape where flags.isEmpty:
                controller.recordingSlot = nil
            case KeyCombo.KeyCode.delete where flags.isEmpty, KeyCombo.KeyCode.forwardDelete where flags.isEmpty:
                controller.setHotkey(nil, for: slot)
            default:
                // A plain letter would fire while typing anywhere: wait for a real shortcut.
                guard let combo = KeyCombo(event: event) else {
                    NSSound.beep()
                    return nil
                }
                controller.setHotkey(combo, for: slot)
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// A rounded box like the grouped forms in System Settings.
private struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, SettingsMetrics.inset)
        .background(
            Color.primary.opacity(SettingsMetrics.cardFill),
            in: RoundedRectangle(cornerRadius: SettingsMetrics.cornerRadius))
    }
}

/// The look of a tile: its label on a grey rounded shape as wide as it may grow, a shade
/// darker under the pointer so it reads as something to click, and dimmed while the
/// mouse is down on it, as a system button does.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration)
    }

    private struct Tile: View {
        let configuration: Configuration
        @ViewState private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: SettingsMetrics.cornerRadius)
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(SettingsMetrics.cardFill + (isHovered ? 0.04 : 0)), in: shape)
                .contentShape(shape)
                .onHover { isHovered = $0 }
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

/// Spacing on a 4 pt grid, after the panels Apple opens from the menu bar (Wi-Fi,
/// Bluetooth): titles, card content and the footer all start at the same inset.
private enum SettingsMetrics {
    /// From a card's edge to its content; titles and the footer line up with it.
    static let inset: CGFloat = 8
    static let rowHeight: CGFloat = 28
    /// A mini switch's frame, measured on macOS 27.
    static let switchWidth: CGFloat = 36
    /// Between a section title and its card.
    static let headerSpacing: CGFloat = 6
    /// Between sections, and above the footer.
    static let sectionSpacing: CGFloat = 14
    /// Between the System Settings buttons.
    static let tileSpacing: CGFloat = 6
    /// Cards and tiles alike, so the two shapes side by side line up.
    static let cornerRadius: CGFloat = 8
    /// The grey of cards and tiles, as an opacity of the text colour.
    static let cardFill = 0.05
}

/// A button that opens a page of System Settings, shaped like the option tiles: the
/// page's own icon from the Settings sidebar (a white symbol on grey, as both pages draw
/// it there; never the accent colour, which on a tile means "on"), its name, and an arrow
/// that says it leaves Barvane. Opening System Settings makes no request.
private struct SystemSettingsButton: View {
    let name: String
    let symbol: String
    let action: () -> Void

    private static let iconSize: CGFloat = 16

    init(_ name: String, symbol: String, action: @escaping () -> Void) {
        self.name = name
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .background(Color(nsColor: .systemGray), in: RoundedRectangle(cornerRadius: 4))
                Text(name)
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.vertical, 6)
        }
        .buttonStyle(TileButtonStyle())
        .focusable(false)
        .accessibilityLabel("\(name) settings")
        .accessibilityAddTraits(.isLink)
    }
}

extension View {
    /// The settings row the keyboard chose: the accent plate of a selected icon,
    /// 2 pt inside the card on every side, its corners following the card's.
    func keyboardFocus(_ isFocused: Bool) -> some View {
        background {
            if isFocused {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.3))
                    .padding(.horizontal, 2 - SettingsMetrics.inset)
                    .padding(.vertical, 2)
            }
        }
    }
}

/// Hairline between rows of one card.
private struct CardDivider: View {
    var body: some View { Divider() }
}

/// Label on the left, switch pinned to the right edge, so every switch lines up.
/// `name` is what VoiceOver reads for the switch; the label beside it is only drawn.
private struct SwitchRow: View {
    let name: String
    @Binding var isOn: Bool

    init(_ name: String, isOn: Binding<Bool>) {
        self.name = name
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(name).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4).accessibilityHidden(true)
            Spacer(minLength: 8)
            // The section's controlSize does not reach a switch, and a full-size one is
            // taller than the 20 pt app icon beside it.
            Toggle(name, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
        }
        .frame(minHeight: SettingsMetrics.rowHeight)
    }
}
