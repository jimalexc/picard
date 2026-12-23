// Picard: a small app launcher and file finder for macOS 13 or later.
// Build it with: bash build-picard.sh

import AppKit

// The build script runs "Picard --make-icon <file>" to draw the app icon.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--make-icon" {
    exit(makeIconPNG(at: CommandLine.arguments[2]) ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
