import AppKit
import Carbon.HIToolbox

/// Registers the shortcut that opens Picard.
extension AppDelegate {
    func installHotKeyHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppDelegate.shared?.toggle() }
            return noErr
        }, 1, &eventType, nil, nil)
    }

    func applyShortcut() {
        doubleTap?.stop()
        doubleTap = nil
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil

        if let key = prefs.shortcut.doubleTapKey {
            doubleTap = DoubleTapWatcher(key: key) { [weak self] in self?.toggle() }
            return
        }
        let id = EventHotKeyID(signature: OSType(0x5043_5244), id: 1) // "PCRD"
        let status = RegisterEventHotKey(
            UInt32(kVK_Space), prefs.shortcut.spaceModifier, id,
            GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr {
            showAlert("Picard couldn't use \(prefs.shortcut.title)",
                      "Another app may be using it. Choose a different shortcut in Preferences, "
                          + "which you can open from the teacup in the menu bar.")
        }
    }
}
