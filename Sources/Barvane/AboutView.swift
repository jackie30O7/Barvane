import AppKit
import SwiftUI

/// Who makes Barvane, and whose code is in it. The licences are in THIRD_PARTY_NOTICES.md.
enum About {
    static let author = "Jackie30O7"
    static let authorPage = URL(string: "https://github.com/jackie30O7")!
    static let repository = URL(string: "https://github.com/jackie30O7/Barvane")!
    static let bugReport = URL(string: "https://github.com/jackie30O7/Barvane/issues/new")!
    static let claudeCode = URL(string: "https://claude.com/claude-code")!
    static let credits = [
        ("CapyBar", URL(string: "https://github.com/stepn1k/CapyBar")!),
        ("Chest", URL(string: "https://github.com/boringbar/chest")!),
    ]
}

struct AboutView: View {
    let showUpdates: () -> Void
    @ViewState private var showsNotices = false

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                    .accessibilityHidden(true)
                Text(verbatim: "Barvane").font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                VersionLabel().font(.callout)
            }
            VStack(spacing: 0) {
                row(String(localized: "Author")) { Link(About.author, destination: About.authorPage) }
                Divider()
                row("GitHub") { Link(destination: About.repository) { Text(verbatim: "jackie30O7/Barvane") } }
                Divider()
                row(String(localized: "License")) { Text(verbatim: "MIT").foregroundStyle(.secondary) }
                Divider()
                row(String(localized: "Written with")) {
                    Link(destination: About.claudeCode) { Text(verbatim: "Claude Code") }
                }
                Divider()
                row(String(localized: "Includes code from")) {
                    ForEach(About.credits, id: \.0) { Link($0.0, destination: $0.1) }
                }
            }
            .padding(.horizontal, 10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 8) {
                Button("Check for Updates…", action: showUpdates)
                Button("Report a Problem…") { NSWorkspace.shared.open(About.bugReport) }
                Button("Licenses…") { showsNotices = true }
            }
            .fixedSize()
        }
        .padding(20)
        .frame(minWidth: 400)
        .fixedSize()
        .sheet(isPresented: $showsNotices) { NoticesView { showsNotices = false } }
    }

    private func row(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            value()
        }
        .frame(minHeight: 30)
    }
}

private struct NoticesView: View {
    let done: () -> Void

    private static let text = ["LICENSE", "THIRD_PARTY_NOTICES.md"]
        .compactMap { Bundle.main.url(forResource: $0, withExtension: nil) }
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n\n")

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            ScrollView {
                Text(verbatim: Self.text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The licences are in English.
            .environment(\.layoutDirection, .leftToRight)
            Button("Done", action: done).keyboardShortcut(.defaultAction)
        }
        .padding(16)
        .frame(width: 560, height: 440)
    }
}
