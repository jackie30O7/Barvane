import AppKit
import BarvaneCore
import UniformTypeIdentifiers

/// The windows behind Export… and Import….
@MainActor
enum SettingsTransfer {
    static func export(_ controller: ShelfController) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = String(localized: "Barvane Settings")
        guard panel.runWithKeyboard() == .OK, let url = panel.url else { return }
        do {
            try controller.settingsFile.encoded().write(to: url, options: .atomic)
        } catch {
            say(String(localized: "Couldn’t save the file: \(error.localizedDescription)"))
        }
    }

    static func importFile(_ controller: ShelfController) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runWithKeyboard() == .OK, let url = panel.url else { return }
        let file: SettingsFile
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= SettingsFile.maxBytes else { throw SettingsFile.Problem.notSettings }
            file = try SettingsFile(data: Data(contentsOf: url))
        } catch SettingsFile.Problem.newerVersion {
            return say(String(localized: "This file comes from a newer version of Barvane. Update Barvane first."))
        } catch {
            return say(String(localized: "This file can’t be read as Barvane settings."))
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Replace your current settings?")
        alert.informativeText = String(
            localized: "The groups, conditions, profiles and options in the file replace the ones you have now.")
        alert.addButton(withTitle: String(localized: "Replace"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if !controller.use(file) {
            say(String(localized: "Couldn’t switch the icons, so nothing was changed. Try again."))
        }
    }

    static func chooseIcon(_ controller: ShelfController) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runWithKeyboard() == .OK, let url = panel.url else { return }
        guard let png = IconStyle.png(from: url) else {
            return say(String(localized: "Couldn’t use this image. Choose another one."))
        }
        controller.setIcon(.custom, image: png)
    }

    private static func say(_ text: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = text
        alert.runModal()
    }
}

extension NSSavePanel {
    /// Opened from the settings, the panel comes up in front but the keyboard stays with the
    /// field there (macOS 27.0.1), so Escape and typing would go to the wrong window.
    func runWithKeyboard() -> NSApplication.ModalResponse {
        DispatchQueue.main.async { [weak self] in
            NSApp.activate()
            self?.makeKey()
        }
        return runModal()
    }
}
