import AppKit
import SwiftUI

/// Builds the launcher panel, the menus and the Preferences window.
extension AppDelegate {
    func buildPanel() {
        let frame = NSRect(x: 0, y: 0, width: width, height: fieldHeight)
        panel = LauncherPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.onReveal = { [weak self] in self?.activateSelection(reveal: true) }
        panel.onPreferences = { [weak self] in self?.openPreferences() }

        let background = NSVisualEffectView(frame: frame)
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true
        panel.contentView = background

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 26, weight: .light)
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        background.addSubview(field)

        // Cup and saucer beside the search box.
        face.image = NSImage(systemSymbolName: "cup.and.saucer", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 28, weight: .regular))
        face.contentTintColor = .secondaryLabelColor
        face.imageScaling = .scaleProportionallyUpOrDown
        background.addSubview(face)

        gear.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Preferences")
        gear.imageScaling = .scaleProportionallyUpOrDown
        gear.isBordered = false
        gear.contentTintColor = .secondaryLabelColor
        gear.refusesFirstResponder = true
        gear.toolTip = "Preferences (Cmd+comma)"
        gear.target = self
        gear.action = #selector(openPreferences)
        background.addSubview(gear)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("result"))
        column.width = width
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)

        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        background.addSubview(scroll)
        layoutPanel()
    }

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "cup.and.saucer", accessibilityDescription: "Picard")
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Picard", action: #selector(toggle), keyEquivalent: "")
        open.target = self
        let preferences = NSMenuItem(
            title: "Preferences...", action: #selector(openPreferences), keyEquivalent: ",")
        preferences.target = self
        menu.addItem(open)
        menu.addItem(preferences)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: "Quit Picard", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    /// Never visible, but it makes the usual shortcuts work in the Preferences window.
    func buildMainMenu() {
        let main = NSMenu()
        func addMenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items {
                menu.addItem(withTitle: name, action: action, keyEquivalent: key)
            }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        addMenu("Picard", [
            ("Preferences...", #selector(openPreferences), ","),
            ("Close Window", #selector(NSWindow.performClose(_:)), "w"),
            ("Quit Picard", #selector(NSApplication.terminate(_:)), "q"),
        ])
        addMenu("Edit", [
            ("Undo", Selector(("undo:")), "z"),
            ("Redo", Selector(("redo:")), "Z"),
            ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        NSApp.mainMenu = main
    }

    @objc private func openPreferences() {
        if panel.isVisible { hide() }
        if preferencesWindow == nil {
            let view = PreferencesView(
                prefs: prefs,
                rescan: { [weak self] in self?.refreshFiles(force: true) },
                resetRanking: { [weak self] in self?.launchCounts = [:] })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Picard Preferences"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            preferencesWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }
}
