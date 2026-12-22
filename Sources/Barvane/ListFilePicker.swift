import AppKit
import BarvaneCore
import os

private let logger = Log.logger("list-picker")

/// Asks the user to pick the menu bar list in an Open panel that opens on its folder and
/// enables no other file. Picking it is what lets Barvane open that one file in Control
/// Center's protected container (`ListFileAccess`).
@MainActor
enum ListFilePicker {
    private static weak var current: NSOpenPanel?

    /// Puts the open panel in front of every window again. Activating Barvane isn't enough:
    /// macOS may leave its windows behind the app the user is in.
    static func bringToFront() {
        NSApp.activate()
        current?.makeKeyAndOrderFront(nil)
        current?.orderFrontRegardless()
        logger.info("panel brought to front: \(current != nil, privacy: .public)")
    }

    /// Calls `completion` with the picked file, or nil when the user cancelled or picked
    /// something else.
    static func choose(completion: @escaping @MainActor (URL?) -> Void) {
        let file = ControlCenterListStore.fileURL
        let panel = NSOpenPanel()
        let delegate = OnlyThisFile(file)
        panel.delegate = delegate
        panel.directoryURL = file
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = false
        panel.message = String(
            localized: "Click Allow to let Barvane arrange your menu bar icons. That’s all it needs.")
        panel.prompt = String(localized: "Allow")
        // Above other apps' windows: System Settings or a full-size window would hide it, and
        // Barvane would seem to do nothing.
        panel.level = .floating
        panel.hidesOnDeactivate = false
        current = panel
        NSApp.activate()
        selectIfNeeded(file, in: panel)
        panel.begin { response in
            // The delegate is held until the panel is done with it.
            withExtendedLifetime(delegate) {}
            current = nil
            guard response == .OK, let url = panel.url, ListFileAccess.isListFile(url) else {
                completion(nil)
                return
            }
            completion(url)
        }
        bringToFront()
    }

    /// Allow only works once the file is selected. macOS selects it as the panel opens;
    /// if it hasn't a moment later, ask again, so the user never has to look for it.
    private static func selectIfNeeded(_ file: URL, in panel: NSOpenPanel) {
        Task { @MainActor [weak panel] in
            for attempt in 1...3 {
                try? await Task.sleep(for: .seconds(1))
                guard let panel, panel.isVisible else { return }
                let isSelected = panel.url.map { ListFileAccess.isListFile($0) } ?? false
                logger.info("list file selected: \(isSelected, privacy: .public), look \(attempt, privacy: .public)")
                if isSelected { return }
                panel.directoryURL = file
            }
        }
    }
}

/// Enables only the one file in an Open panel, and the folders on the way to it.
private final class OnlyThisFile: NSObject, NSOpenSavePanelDelegate {
    private let path: String

    init(_ url: URL) {
        path = url.standardizedFileURL.path
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        let candidate = url.standardizedFileURL.path
        return candidate == path || path.hasPrefix(candidate + "/")
    }
}
