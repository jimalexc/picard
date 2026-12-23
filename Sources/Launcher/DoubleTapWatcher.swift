import AppKit

/// Watches for one modifier key being tapped twice on its own. It only reads which modifier keys
/// are down and how many key presses and clicks there have been, never what was typed.
final class DoubleTapWatcher {
    private let key: NSEvent.ModifierFlags
    private let action: () -> Void
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    private var isDown = false
    private var isClean = false
    private var downAt: TimeInterval = 0
    private var inputsAtDown: UInt32 = 0
    private var lastTap: (time: TimeInterval, inputs: UInt32)?

    init(key: NSEvent.ModifierFlags, action: @escaping () -> Void) {
        self.key = key
        self.action = action
        // Stops macOS slowing the timer down while Picard is in the background.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching for the shortcut")
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.check() }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// Changes whenever a key is pressed or the mouse is clicked, so Cmd+C isn't a tap.
    private func inputCount() -> UInt32 {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown]
        return types.reduce(0) {
            $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)
        }
    }

    private func check() {
        let flags = NSEvent.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags.isEmpty {
            if isDown { released() }
        } else if flags == key {
            if !isDown {
                isDown = true
                isClean = true
                downAt = ProcessInfo.processInfo.systemUptime
                inputsAtDown = inputCount()
            }
        } else {
            // Another modifier is involved, so this isn't a plain tap.
            isDown = true
            isClean = false
        }
    }

    private func released() {
        isDown = false
        let now = ProcessInfo.processInfo.systemUptime
        let limit = Preferences.shared.tapTime // for each tap, and for the gap between them
        guard isClean, now - downAt <= limit, inputCount() == inputsAtDown else {
            lastTap = nil
            return
        }
        if let last = lastTap, downAt - last.time <= limit, last.inputs == inputsAtDown {
            lastTap = nil
            action()
        } else {
            lastTap = (now, inputsAtDown)
        }
    }
}
