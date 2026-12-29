import AppKit
import BarvaneCore
import Carbon.HIToolbox
import os

private let logger = Log.logger("hotkey")

/// The global shortcuts, through Carbon's `RegisterEventHotKey`: it needs no Input
/// Monitoring or Accessibility permission and never sees any other keystroke.
@MainActor
final class HotkeyCenter {

    static let shared = HotkeyCenter()

    /// Runs on the main thread when a shortcut is pressed.
    var onPress: ((ShortcutSlot) -> Void)?

    private var hotKeys: [ShortcutSlot: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private static let signature = OSType(0x4272_766E)  // 'Brvn'

    /// Replaces the registered shortcut of a slot; nil unregisters it. Returns false when macOS
    /// refuses the combination (the system, another app or the other slot already uses it).
    func register(_ combo: KeyCombo?, for slot: ShortcutSlot) -> Bool {
        unregister(slot)
        guard let combo else { return true }
        guard installHandler() else { return false }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(combo.keyCode), combo.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: Self.id(slot)), GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, let ref else {
            logger.error("shortcut \(combo.displayString, privacy: .public) refused: \(status, privacy: .public)")
            return false
        }
        hotKeys[slot] = ref
        logger.info("shortcut \(combo.displayString, privacy: .public) registered")
        return true
    }

    func unregister(_ slot: ShortcutSlot) {
        if let hotKey = hotKeys.removeValue(forKey: slot) { UnregisterEventHotKey(hotKey) }
    }

    func unregisterAll() { ShortcutSlot.allCases.forEach(unregister) }

    nonisolated private static func id(_ slot: ShortcutSlot) -> UInt32 {
        switch slot {
        case .bar: 1
        case .showAll: 2
        }
    }

    private func installHandler() -> Bool {
        if handler != nil { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, _ in
                var pressed = EventHotKeyID()
                let read = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                let number = pressed.id
                guard read == noErr, let slot = ShortcutSlot.allCases.first(where: { HotkeyCenter.id($0) == number })
                else { return OSStatus(eventNotHandledErr) }
                // Carbon calls this on the main thread, from the main event loop.
                Task { @MainActor in
                    logger.info("shortcut pressed: \(slot.rawValue, privacy: .public)")
                    HotkeyCenter.shared.onPress?(slot)
                }
                return noErr
            }, 1, &spec, nil, &handler)
        return status == noErr
    }
}

extension KeyCombo.Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }
}

extension KeyCombo {
    /// For `NSMenuItem.keyEquivalentModifierMask`.
    var modifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.command) { flags.insert(.command) }
        return flags
    }

    /// The combination of a key-down event, if it is allowed as a shortcut.
    init?(event: NSEvent) {
        self.init(
            keyCode: event.keyCode, modifiers: Modifiers(event.modifierFlags),
            key: Self.latinKey(event.keyCode) ?? event.charactersIgnoringModifiers ?? "")
    }

    /// The same combination named as macOS names shortcuts: "B", also where the key types "ㄖ".
    var relabeled: KeyCombo {
        Self.latinKey(keyCode).flatMap { KeyCombo(keyCode: keyCode, modifiers: modifiers, key: $0) } ?? self
    }

    /// What a key prints in the keyboard layout macOS uses for shortcuts: the user's own if it has
    /// Latin letters, else the last one that does.
    private static func latinKey(_ keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var characters = [UniChar](repeating: 0, count: 4)
        var length = 0
        var deadKeys: UInt32 = 0
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode, UInt16(kUCKeyActionDisplay), 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length,
                &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let key = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }
}
