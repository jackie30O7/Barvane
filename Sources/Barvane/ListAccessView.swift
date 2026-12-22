import BarvaneCore
import SwiftUI

/// Barvane hides icons with macOS's own "Allow in the Menu Bar" switches, which live in one
/// protected file. The Open panel that asks for it opens by itself (`chooseListFile`); this
/// shows only in a window already open, or when the user's choice didn't work.
struct ListAccessView: View {
    /// The user picked a file and Barvane still can't open the list.
    let failed: Bool
    /// Barvane had switched apps off when it lost access: they stay off until it has it back.
    let lost: Bool
    let choose: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            footer
        }
        .font(.system(size: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    private var title: String {
        if failed { return String(localized: "Barvane still can’t open the list") }
        return lost
            ? String(localized: "Barvane lost access to the menu bar list")
            : String(localized: "Allow access to the menu bar list")
    }

    private var detail: String {
        if lost {
            return String(
                localized:
                    "Click Allow again to hide or show icons. Until then, apps Barvane switched off stay off in System Settings › Menu Bar."
            )
        }
        if failed { return String(localized: "Try again, and don’t select another file.") }
        return String(localized: "macOS needs your OK once. In the window that opens, click Allow.")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if failed || lost {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            Text(detail).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: cancel) { Text("Cancel").frame(maxWidth: .infinity, minHeight: 18) }
                .controlSize(.large)
                .frame(minWidth: 80)
                .fixedSize()
                .help("Close the panel")
            Button(action: choose) {
                Text("Continue").font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 18)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("macOS asks for your OK")
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
    }
}

/// MenuBarAgent hasn't written its list yet: opening Menu Bar settings once makes it.
struct NoListView: View {
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "menubar.rectangle")
                .font(.system(size: 26))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("macOS hasn’t made its menu bar list yet").font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text("Open Menu Bar settings once so macOS creates it, then open this panel again.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Menu Bar Settings", action: openSettings)
                .controlSize(.small)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }
}
