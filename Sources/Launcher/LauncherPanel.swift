import AppKit
import Carbon.HIToolbox

final class LauncherPanel: NSPanel {
    var onReveal: (() -> Void)?
    var onPreferences: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags == .command else { return super.performKeyEquivalent(with: event) }
        if Int(event.keyCode) == kVK_Return {
            onReveal?()
            return true
        }
        // The menus belong to the active app, so handle the usual shortcuts here.
        switch event.charactersIgnoringModifiers {
        case ",":
            onPreferences?()
            return true
        case "a": return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
        case "c": return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case "x": return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
        case "v": return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
        default: return super.performKeyEquivalent(with: event)
        }
    }
}
