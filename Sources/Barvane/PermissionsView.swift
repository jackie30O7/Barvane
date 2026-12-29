import BarvaneCore
import SwiftUI

/// Everything Barvane needs, from most to least important, each with its state and one
/// button. The first launch walks through it by itself; the menu opens it again.
struct PermissionsView: View {
    let controller: ShelfController
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Set Up Barvane").font(.system(size: 18, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text("From top to bottom. The first two are required, the last one can wait.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let problem = controller.installMessage {
                Label(problem, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
            }
            accessibility
            list
            login
            PrivacyNote().font(.system(size: 12))
            HStack(spacing: 12) {
                Text("You can open this again from the menu of the Barvane icon.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Done", action: done).keyboardShortcut(controller.isReady ? .defaultAction : nil)
            }
        }
        .padding(20)
        .frame(width: 540)
        .task {
            // Only while this window is open: macOS doesn't always say that access was given.
            var round = 0
            while !Task.isCancelled {
                controller.lookAtPermissions(thoroughly: round % 8 == 0)
                round += 1
                let isDone = controller.isReady && controller.opensAtLogin
                try? await Task.sleep(for: .seconds(isDone ? 5 : 1))
            }
        }
    }

    private var accessibility: some View {
        StepCard(
            number: 1, title: String(localized: "Accessibility"), isRequired: true, isDone: controller.isTrusted,
            detail: String(localized: "Finds menu bar icons and opens their menus. Barvane can’t work without it."),
            state: controller.isTrusted ? String(localized: "Allowed") : String(localized: "Not allowed yet"),
            action: controller.isTrusted ? nil : String(localized: "Allow…"), perform: controller.askForAccessibility
        ) {
            // The rare cases macOS makes the user settle by hand come with their steps.
            if !controller.isTrusted, controller.accessSetup.manual || controller.accessSetup.phase == .failed {
                AccessSetupView(
                    setup: controller.accessSetup, advance: controller.askForAccessibility,
                    cancel: controller.cancelAddingAccess, showsPrivacy: false)
            }
        }
    }

    private var list: some View {
        let isDone = controller.canHide && controller.listStatus == .ready
        let canAsk = controller.canHide && controller.listStatus == .needsAccess
        return StepCard(
            number: 2, title: String(localized: "Menu bar list"), isRequired: true, isDone: isDone,
            detail: String(
                localized:
                    "Switches icons off and on, as System Settings › Menu Bar does. A window opens with the file already selected: click Allow."
            ),
            state: isDone
                ? String(localized: "Allowed")
                : canAsk ? String(localized: "Not allowed yet") : String(localized: "Not available right now"),
            action: canAsk ? String(localized: "Allow…") : nil, perform: controller.chooseListFile
        ) {
            if canAsk, controller.listChoiceFailed {
                Text("Try again, and don’t select another file.").foregroundStyle(.orange)
            }
        }
    }

    private var login: some View {
        let waits = controller.loginItemNeedsApproval
        let isDone = controller.opensAtLogin && !waits
        return StepCard(
            number: 3, title: String(localized: "Open at login"), isRequired: false, isDone: isDone,
            detail: String(localized: "Start Barvane when you log in, so hidden icons stay hidden after a restart"),
            state: isDone
                ? String(localized: "On")
                : waits ? String(localized: "Allow Barvane in Login Items to finish.") : String(localized: "Off"),
            action: isDone || !controller.canHide
                ? nil : waits ? String(localized: "Open Settings…") : String(localized: "Turn On"),
            perform: { waits ? LoginItem.openSystemSettings() : controller.setOpensAtLogin(true) }
        ) {}
    }
}

private struct StepCard<Extra: View>: View {
    let number: Int
    let title: String
    let isRequired: Bool
    let isDone: Bool
    let detail: String
    let state: String
    let action: String?
    let perform: () -> Void
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .frame(width: 18, height: 18)
                        .background(.fill.secondary, in: Circle())
                    Text(title).font(.headline)
                    Text(isRequired ? String(localized: "Required") : String(localized: "Optional"))
                        .font(.caption.weight(.medium)).foregroundStyle(isRequired ? .orange : .secondary)
                }
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Label(
                    state,
                    systemImage: isDone ? "checkmark.circle.fill" : isRequired ? "exclamationmark.triangle" : "circle"
                )
                .foregroundStyle(isDone ? .green : isRequired ? .orange : .secondary)
                extra
            }
            .font(.callout)
            Spacer(minLength: 8)
            if let action {
                Button(action, action: perform).accessibilityLabel(Text(verbatim: "\(title): \(action)"))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }
}
