import AppKit
import Carbon.HIToolbox

enum Shortcut: String, CaseIterable, Identifiable {
    case doubleCommand, doubleOption, optionSpace, controlSpace, commandSpace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .doubleCommand: return "Double-tap Command"
        case .doubleOption: return "Double-tap Option"
        case .optionSpace: return "Option + Space"
        case .controlSpace: return "Control + Space"
        case .commandSpace: return "Command + Space"
        }
    }

    /// The key to tap twice, or nil for an ordinary shortcut.
    var doubleTapKey: NSEvent.ModifierFlags? {
        switch self {
        case .doubleCommand: return .command
        case .doubleOption: return .option
        default: return nil
        }
    }

    /// The modifier held with Space, for ordinary shortcuts.
    var spaceModifier: UInt32 {
        switch self {
        case .controlSpace: return UInt32(controlKey)
        case .commandSpace: return UInt32(cmdKey)
        default: return UInt32(optionKey)
        }
    }
}
