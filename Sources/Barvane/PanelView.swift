import AppKit
import BarvaneCore
import SwiftUI

// Use the State property wrapper explicitly. The 27.3 Command Line Tools include
// the @State macro declaration but omit the SwiftUIMacros plugin it requires.
typealias ViewState<Value> = SwiftUI.State<Value>

/// One long bar of icons under the Barvane icon, with the gear at its end. A search field
/// shows up above the icons only while searching, and one section of rows below them
/// only while a menu bar that stopped updating needs a restart. The gear opens the
/// settings window. Keys are handled by
/// `StatusItemController` (an AppKit monitor) and `PanelNavigator`, typing by the search
/// field (`SearchTextField`); this view only draws their state.
struct PanelView: View {
    let controller: ShelfController
    /// Opens the entry's menu, or starts its app when it is not running.
    let open: (ShelfController.PanelEntry, Bool) -> Void
    /// Reports where an icon sits in the panel (`PanelView.space`), by entry ID.
    let cellMoved: (String, CGRect?) -> Void
    let searchField: SearchTextField

    var body: some View {
        // Outside the spaced stack below, so the folded row leaves no gap.
        VStack(alignment: .leading, spacing: 0) {
            if isReady {
                // Folded away until searching starts, but kept in the panel: the first letter
                // typed lands in its field.
                SearchField(controller: controller, field: searchField)
                    .padding(.bottom, isSearchFieldShown ? Self.spacing : 0)
                    .frame(height: isSearchFieldShown ? nil : 0, alignment: .top)
                    .clipped()
                    .opacity(isSearchFieldShown ? 1 : 0)
                    .accessibilityHidden(!isSearchFieldShown)
            }
            content
        }
        .padding(.horizontal, PanelMetrics.padding)
        .padding(.vertical, isBarOnly ? 6 : PanelMetrics.padding)
        .frame(width: width)
        // The click that activates the panel should also act on the control under it.
        .allowsWindowActivationEvents()
        // The panel's own space: it fills the popover, so AppKit can place a menu at an icon.
        .coordinateSpace(.named(Self.space))
    }

    /// Nothing but icons: as wide as they are. Text needs the width of a panel.
    private var isBarOnly: Bool {
        isReady && !controller.isPaused && !controller.panelEntries.isEmpty && !isSearchFieldShown && !hasRows
            && lines.isEmpty && !controller.canMoveToApplications
    }

    private var width: CGFloat {
        guard isReady, !controller.isPaused, controller.canSearch else { return PanelMetrics.width }
        // While searching, wide enough for everything a search can find: the arrow keys count on it.
        let icons = controller.panelEntries.count + (isSearchFieldShown ? controller.searchOnlyEntries.count : 0)
        let bar = PanelMetrics.barWidth(
            icons: icons, named: controller.showsNames, size: controller.barIconSize)
        return isBarOnly ? bar : max(bar, PanelMetrics.width)
    }

    /// Between the parts of the panel, top to bottom.
    private static let spacing: CGFloat = 10

    private var content: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if isReady {
                HStack(alignment: .panelFirstRow, spacing: PanelMetrics.gearSpacing) {
                    readyContent.frame(maxWidth: .infinity, alignment: .leading)
                    GearButton(controller: controller)
                }
                // One section under the icons, as in the system's Wi-Fi menu. It sits above
                // the notes, so a note coming or going never moves these rows.
                if hasRows {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        if let problem = controller.menuBarProblem {
                            MenuBarProblemRow(
                                text: problemText(problem), isRestarting: controller.isRestartingMenuBar,
                                isFocused: controller.panelFocus == .restartMenuBar, restart: controller.restartMenuBar)
                        }
                    }
                }
                // What holds right now first, then the latest news (gone once the panel closes).
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if controller.canMoveToApplications, let message = controller.installMessage {
                    // Centred, the reason above the way out, like the Accessibility notice.
                    VStack(spacing: 8) {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Move to Applications") { controller.moveToApplications() }
                            .controlSize(.small)
                            .keyboardFocus(controller.panelFocus == .moveToApplications)
                            .help("Move Barvane into the Applications folder and open it again from there")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
            } else {
                SetupContent(controller: controller)
            }
        }
    }

    nonisolated static let space = "panel"

    private var isReady: Bool { controller.isReady }

    private var hasRows: Bool {
        controller.menuBarProblem != nil
    }

    private func problemText(_ problem: ShelfController.MenuBarProblem) -> String {
        switch problem {
        case .stalled:
            return String(localized: "The menu bar stopped updating.")
        case .notShown(let ids):
            return String(
                localized: "The menu bar stopped updating, so \(ShelfController.appNames(ids)) didn’t come back.")
        case .unlisted(let ids):
            let list = ShelfController.appNames(ids)
            return ids.count == 1
                ? String(localized: "macOS hasn’t listed \(list) yet, so its icon still shows.")
                : String(localized: "macOS hasn’t listed \(list) yet, so their icons still show.")
        }
    }

    private var lines: [String] {
        // With the move on offer, its row carries the install message.
        let install = controller.canMoveToApplications ? nil : controller.installMessage
        let problems = [install, controller.hidingProblem].compactMap { $0 }
        return problems
            + controller.notes.lines.filter { !problems.contains($0) && $0 != controller.installMessage }
    }

    private var isSearchFieldShown: Bool {
        !controller.isPaused && controller.canSearch && controller.navigator.isSearchFieldOpen
    }

    @ViewBuilder private var readyContent: some View {
        if controller.isPaused {
            // The way back sits right here; the way in is a secondary switch in settings.
            // One row, as tall as a row of icons, like "Choose Apps…" in an empty shelf.
            HStack(spacing: PanelMetrics.gearSpacing) {
                Text("All icons are showing.").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Hide Again") { controller.isPaused = false }
                    .controlSize(.small)
                    .keyboardFocus(controller.panelFocus == .resume)
                    .help("Hide the icons in Barvane again")
            }
            .frame(minHeight: PanelMetrics.cell)
        } else if controller.panelEntries.isEmpty, !controller.navigator.isSearching {
            EmptyShelf(controller: controller)
        } else {
            IconGrid(controller: controller, open: open, cellMoved: cellMoved)
                // The gear stays level with the first row, whatever its size.
                .alignmentGuide(.panelFirstRow) { [middle = controller.barIconSize.cell / 2] in $0[.top] + middle }
        }
    }
}

/// What Barvane still needs before it can hide icons; the settings window shows it too.
struct SetupContent: View {
    let controller: ShelfController

    var body: some View {
        switch controller.setupStep {
        case .unsupported:
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                Text("This version of macOS isn’t supported").font(.headline)
                if controller.hasSwitchesLeftOff {
                    // Barvane couldn't switch everything back on in a list it doesn't know.
                    Text(
                        String(
                            localized:
                                "Barvane can’t read macOS’s menu bar list, so it hides nothing. Some icons it hid may still be off: switch them on in Menu Bar settings."
                        )
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Open Menu Bar Settings", action: controller.openMenuBarSettings)
                        .controlSize(.small)
                        .padding(.top, 2)
                } else {
                    Text("Barvane can’t read macOS’s menu bar list. Every icon stays visible until Barvane is updated.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VersionLabel().padding(.top, 6)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        case .listFile:
            ListAccessView(
                failed: controller.listChoiceFailed, lost: controller.listAccessLost,
                choose: controller.chooseListFile, cancel: { controller.closePanel?() })
        case .noList:
            NoListView(openSettings: controller.openMenuBarSettings)
        case .accessibility, .ready:
            AccessSetupView(
                setup: controller.accessSetup, advance: controller.askForAccessibility,
                cancel: controller.cancelAddingAccess)
        }
    }
}

/// Opens the settings window. While an icon opens, a small spinner takes the gear's
/// place in the same frame, so the panel keeps its size.
private struct GearButton: View {
    let controller: ShelfController

    var body: some View {
        Button {
            controller.openSettings?()
        } label: {
            glyph
                .frame(width: PanelMetrics.gearWidth, height: PanelMetrics.cell)
                // As wide as an icon's plate: the gear's own 20 pt would make a sliver.
                .background {
                    if isFocused {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.accentColor.opacity(0.3))
                            .padding(.horizontal, (PanelMetrics.gearWidth - PanelMetrics.cell) / 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .focusable(false)
        .help("Settings")
        .accessibilityLabel("Settings")
    }

    /// Not for scanning: every open rescans, and a spinner that comes and goes with it
    /// would flicker. An empty shelf says "Looking for icons…" instead.
    @ViewBuilder private var glyph: some View {
        if controller.isBusy || controller.menuCopySession?.phase == .slow {
            ArcSpinner()
        } else {
            Image(systemName: "gearshape")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
    }

    /// The keyboard chose the gear: Return or Space opens or closes settings.
    private var isFocused: Bool { controller.panelFocus == .settings }
}

extension VerticalAlignment {
    private enum PanelFirstRow: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.top] + PanelMetrics.cell / 2 }
    }

    /// The middle of the panel's first row: the first row of icons, or the first line of
    /// text. The gear sits on it.
    static let panelFirstRow = VerticalAlignment(PanelFirstRow.self)
}

extension View {
    /// Puts the middle of the text's first line level with the gear, so the gear never
    /// floats between a line of text and the button under it.
    func alignedWithGear() -> some View {
        let capHeight = NSFont.preferredFont(forTextStyle: .body).capHeight
        return alignmentGuide(.panelFirstRow) { $0[.firstTextBaseline] - capHeight / 2 }
    }
}

/// The hidden icons. The keyboard selection is drawn while the keyboard is in use, and
/// the icon under the pointer gets a faint plate.
private struct IconGrid: View {
    let controller: ShelfController
    let open: (ShelfController.PanelEntry, Bool) -> Void
    let cellMoved: (String, CGRect?) -> Void
    @ViewState private var hovered: String?

    var body: some View {
        let entries = controller.visibleEntries
        if entries.isEmpty {
            Text("No matching icons")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32)
        } else {
            FlowLayout(spacing: PanelMetrics.spacing) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { position, entry in
                    Button {
                        open(entry, false)
                    } label: {
                        cell(entry)
                            .background(plate(entry, at: position), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(alignment: .bottomTrailing) {
                                if controller.showsNumbers, position < 9 { NumberBadge(number: position + 1) }
                            }
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .disabled(controller.isBusy)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(PanelView.space))
                    } action: {
                        cellMoved(entry.id, $0)
                    }
                    .onDisappear { cellMoved(entry.id, nil) }
                    .onHover { isInside in
                        if isInside {
                            hovered = entry.id
                        } else if hovered == entry.id {
                            hovered = nil
                        }
                    }
                    // A right click (or Control-click) opens the item's own right-click menu,
                    // as it would in the menu bar.
                    .overlay(SecondaryClickCatcher { open(entry, true) })
                    .help(entry.isRunning ? entry.title : String(localized: "\(entry.title). Click to open it."))
                    .accessibilityLabel(entry.title)
                    // VoiceOver's "show menu" (VO-Shift-M) is its right click.
                    .accessibilityAction(.showMenu) { open(entry, true) }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ entry: ShelfController.PanelEntry) -> some View {
        let icon = ItemIcon(icon: entry.icon, isRunning: entry.isRunning, size: controller.barIconSize.icon)
            .padding(PanelMetrics.iconPadding)
        if controller.showsNames {
            VStack(spacing: 0) {
                icon
                Text(entry.title)
                    .font(.caption2)
                    .foregroundStyle(entry.isRunning ? .primary : .secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .padding(.bottom, 4)
            }
            .frame(width: PanelMetrics.namedCell)
        } else {
            icon
        }
    }

    /// The keyboard selection (what Return opens) is accent; the pointer gets a neutral
    /// fill, so the two never look alike when they are on different icons.
    private func plate(_ entry: ShelfController.PanelEntry, at position: Int) -> Color {
        let navigator = controller.navigator
        if navigator.isOnIcons, navigator.selection == position { return .accentColor.opacity(0.3) }
        // The icon whose menu copy is coming or open stays lit, as in the menu bar: the
        // pointer may already be on the copy.
        if controller.menuCopySession?.itemID == entry.id { return .primary.opacity(0.08) }
        return hovered == entry.id && !controller.isBusy ? .primary.opacity(0.08) : .clear
    }
}

/// The number that opens an icon together with ⌘.
private struct NumberBadge: View {
    let number: Int

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: 14, height: 14)
            .background(Color.accentColor, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Takes right clicks and Control-clicks and lets every other click through to the view
/// below it. SwiftUI buttons on macOS ignore the right mouse button.
private struct SecondaryClickCatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.action = action }

    final class CatcherView: NSView {
        var action: (() -> Void)?

        // Control-clicks land on this AppKit view, outside SwiftUI's gesture handling.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, Self.isSecondary(event) else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) {}
        override func rightMouseUp(with event: NSEvent) { action?() }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { action?() }

        static func isSecondary(_ event: NSEvent) -> Bool {
            switch event.type {
            case .rightMouseDown, .rightMouseUp: true
            case .leftMouseDown, .leftMouseUp: event.modifierFlags.contains(.control)
            default: false
            }
        }
    }
}

/// MenuBarAgent stopped applying the list, or hasn't listed a hidden app: a click restarts
/// the menu bar, which blinks once. Barvane never does that by itself.
private struct MenuBarProblemRow: View {
    let text: String
    let isRestarting: Bool
    let isFocused: Bool
    let restart: () -> Void

    var body: some View {
        Button(action: restart) {
            PanelRow(
                symbol: "arrow.clockwise",
                symbolColor: .orange,
                circleColor: .orange.opacity(0.15),
                title: isRestarting ? String(localized: "Restarting Menu Bar…") : String(localized: "Restart Menu Bar"),
                subtitle: text,
                trailingSymbol: isRestarting ? nil : "arrow.clockwise",
                isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(isRestarting)
        .help("Restarts macOS’s menu bar. It blinks once.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isRestarting ? String(localized: "Restarting Menu Bar") : String(localized: "Restart Menu Bar")
        )
        .accessibilityValue(text)
        .accessibilityHint("Restarts macOS’s menu bar. It blinks once.")
        .accessibilityAddTraits(.isButton)
    }
}

/// With nothing chosen yet, the next step is right here instead of behind the gear.
private struct EmptyShelf: View {
    let controller: ShelfController

    var body: some View {
        if controller.showsChooseApps {
            // One row, as tall as a row of icons, so the gear sits level with both.
            HStack(spacing: PanelMetrics.gearSpacing) {
                Text(text).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Choose Apps…") { controller.openSettings?() }
                    .controlSize(.small)
                    .keyboardFocus(controller.panelFocus == .chooseApps)
                    .help("Choose the apps to hide")
            }
            .frame(minHeight: PanelMetrics.cell)
        } else {
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .alignedWithGear()
        }
    }

    private var text: String {
        if controller.isScanning { return String(localized: "Looking for icons…") }
        if !controller.showsChooseApps { return String(localized: "None of the hidden apps are running right now.") }
        return String(localized: "No icons in this bar yet.")
    }
}

/// A row under the icons, like a row of the system's Wi-Fi menu. The plate shows under
/// the pointer only when the row does something; Tab's focus gets the accent, like a
/// selected icon.
private struct PanelRow: View {
    let symbol: String
    let symbolColor: Color
    let circleColor: Color
    let title: String
    let subtitle: String
    let trailingSymbol: String?
    var isFocused = false
    @ViewState private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(symbolColor)
                .frame(width: 24, height: 24)
                .background(circleColor, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let trailingSymbol {
                Image(systemName: trailingSymbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: PanelMetrics.gearWidth)
            }
        }
        .padding(.vertical, 3)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(plate)
                .padding(.horizontal, -6)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private var plate: Color {
        if isFocused { return .accentColor.opacity(0.3) }
        return .primary.opacity(trailingSymbol != nil && isHovered && isEnabled ? 0.08 : 0)
    }
}

struct VersionLabel: View {
    static let text = String(
        localized: "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")

    var body: some View {
        HStack(spacing: 6) {
            Text(Self.text)
                .foregroundStyle(.tertiary)
                .textSelection(.enabled)
        }
        .font(.caption2)
    }
}

private struct SearchField: View {
    let controller: ShelfController
    let field: SearchTextField

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                ZStack(alignment: .leading) {
                    if let completion {
                        // The rest of the selected icon's name, in grey right after the caret,
                        // like Safari's address bar. What was typed stays whole; the grey rest
                        // gives way first.
                        HStack(spacing: 0) {
                            Text(query).hidden().layoutPriority(1)
                            Text(completion).foregroundStyle(.tertiary).truncationMode(.tail)
                        }
                        .lineLimit(1)
                        .accessibilityHidden(true)
                    }
                    SearchTextFieldHost(field: field, query: query)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // In the same column as the gear below it.
                Button {
                    controller.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .frame(width: PanelMetrics.gearWidth)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .focusable(false)
                .help("Clear (Esc)")
                .accessibilityLabel("Clear search")
                .opacity(isEmpty ? 0 : 1)
                .disabled(isEmpty)
            }
            .font(Font(SearchTextField.textFont))
            Divider()
        }
        .transaction { $0.animation = nil }
    }

    private var query: String { controller.navigator.query }
    private var isEmpty: Bool { query.isEmpty && !controller.navigator.isComposing }
    private var completion: String? { controller.navigator.completion }
}

struct ArcSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One turn, in seconds.
    private static let period = 0.9
    var size: CGFloat = 14
    private var lineWidth: CGFloat { size / 8 }

    var body: some View {
        Group {
            if reduceMotion {
                ring(angle: .zero)
            } else {
                TimelineView(.animation) { context in
                    let turn =
                        context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: Self.period) / Self.period
                    ring(angle: .degrees(turn * 360))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func ring(angle: Angle) -> some View {
        ZStack {
            Circle()
                .stroke(.secondary.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(.secondary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(angle)
        }
        .frame(width: size, height: size)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, point) in arrange(subviews, width: bounds.width).origins.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(
        _ subviews: Subviews,
        width: CGFloat
    ) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, widest, y + rowHeight)
    }
}

/// The app's icon stands in for its menu bar icon: macOS 27 gives no way to get the
/// real one without recording the screen.
/// An app's icon, or a dashed placeholder; dimmed while the app isn't running.
struct ItemIcon: View {
    let icon: NSImage?
    var isRunning = true
    var size = PanelMetrics.icon

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .grayscale(isRunning ? 0 : 1)
        .opacity(isRunning ? 1 : 0.5)
    }
}
