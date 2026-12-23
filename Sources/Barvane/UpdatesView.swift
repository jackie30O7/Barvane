import AppKit
import BarvaneCore
import SwiftUI

/// The version history that comes with this copy.
enum VersionHistory {
    /// The history is in English and Chinese; other languages read the English one.
    static var isChinese: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true }

    static let entries: [Changelog.Entry] = {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return Changelog.entries(text, chinese: isChinese)
    }()
}

struct UpdatesView: View {
    @Bindable var checker: UpdateChecker

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if isWorking { ProgressView().controlSize(.small) }
            }
            HStack(spacing: 8) {
                if let version = checker.offered {
                    Button("Install and Relaunch") { checker.install() }
                        .keyboardShortcut(.defaultAction)
                    Button("View on GitHub") {
                        if let page = UpdateCheck.page(version) { NSWorkspace.shared.open(page) }
                    }
                } else {
                    Button("Check for Updates") { checker.check() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .fixedSize()
            .disabled(isWorking)
            Toggle("Check once a day", isOn: $checker.checksDaily)
                .help("A new version shows up in the menu of the Barvane icon. Nothing is installed by itself.")
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !checker.news.isEmpty, checker.offered != nil {
                        history(String(localized: "What’s New"), checker.news)
                        Divider()
                    }
                    history(String(localized: "Version History"), VersionHistory.entries)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(minWidth: 440, minHeight: 360)
    }

    private var isWorking: Bool {
        switch checker.state {
        case .checking, .installing: true
        default: false
        }
    }

    private var title: String {
        switch checker.state {
        case .idle: VersionLabel.text
        case .checking: String(localized: "Checking…")
        case .upToDate: String(localized: "Barvane is up to date.")
        case .failed: String(localized: "Couldn’t check for updates.")
        case .available(let version): String(localized: "Version \(version) is available.")
        case .installing(let version): String(localized: "Installing version \(version)…")
        case .notInstalled: String(localized: "Couldn’t install the update.")
        }
    }

    private var detail: String {
        switch checker.state {
        case .idle: String(localized: "Barvane connects to GitHub only to look for a new version.")
        case .failed: String(localized: "Check your internet connection and try again.")
        case .installing: String(localized: "Barvane reopens by itself. Your icons show for a moment.")
        case .notInstalled(_, let reason): reason
        case .checking, .upToDate, .available: VersionLabel.text
        }
    }

    private func history(_ title: String, _ entries: [Changelog.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.version).font(.subheadline.weight(.semibold))
                    ForEach(Array(entry.lines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: "•").foregroundStyle(.secondary).accessibilityHidden(true)
                            Text((try? AttributedString(markdown: line)) ?? AttributedString(line))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.callout)
                .textSelection(.enabled)
            }
        }
    }
}
