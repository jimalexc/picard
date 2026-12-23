import AppKit
import Carbon.HIToolbox

/// Holds the launcher's state and starts everything. The rest is in the AppDelegate+ files.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate?

    let width: CGFloat = 680
    let fieldHeight: CGFloat = 64
    let rowHeight: CGFloat = 48

    var panel: LauncherPanel!
    let field = NSTextField()
    let face = NSImageView()
    let gear = NSButton()
    let scroll = NSScrollView()
    let table = NSTableView()
    var statusItem: NSStatusItem!
    let prefs = Preferences.shared
    var preferencesWindow: NSWindow?
    var hotKey: EventHotKeyRef?
    var doubleTap: DoubleTapWatcher?

    var apps: [Item] = []
    var appRows: [Item] = []
    var fileRows: [Item] = []
    var rows: [Item] = []

    var files: [IndexedFile] = []
    var isScanning = false
    var scanAgain = false
    var scanTimer: Timer?
    var lastScan = Date.distantPast
    var watcher: FolderWatcher?
    var searchID = 0
    let searchQueue = DispatchQueue(label: "picard.search", qos: .userInitiated)
    var fileTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        buildPanel()
        buildStatusItem()
        refreshApps()
        buildMainMenu()
        installHotKeyHandler()
        applyShortcut()
        prefs.onShortcutChange = { [weak self] in
            // Wait until the new choice has been stored.
            DispatchQueue.main.async { self?.applyShortcut() }
        }
        prefs.onScanOptionsChange = { [weak self] in
            self?.watchFolders()
            self?.scanSoon()
        }
        watchFolders()
        refreshFiles()
    }

    var launchCounts: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "launchCounts") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "launchCounts") }
    }

    func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
