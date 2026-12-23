import AppKit

/// Shows, hides and lays out the launcher panel.
extension AppDelegate: NSWindowDelegate {
    @objc func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    func show() {
        refreshApps()
        refreshFiles()
        field.stringValue = ""
        field.placeholderString = prefs.prompt
        face.isHidden = face.image == nil || !prefs.showPicture
        updateResults()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(
                x: area.midX - width / 2, y: area.maxY - area.height * 0.2))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    func hide() {
        fileTimer?.invalidate()
        searchID += 1
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if panel.isVisible { hide() }
    }

    func layoutPanel() {
        let visible = min(rows.count, prefs.visibleRows)
        let listHeight = visible == 0 ? 0 : CGFloat(visible) * rowHeight + 8
        let top = panel.frame.maxY
        let height = fieldHeight + listHeight
        panel.setFrame(
            NSRect(x: panel.frame.minX, y: top - height, width: width, height: height),
            display: true)
        let textX: CGFloat = face.isHidden ? 20 : 70
        face.frame = NSRect(x: 14, y: listHeight + 10, width: 44, height: 44)
        field.frame = NSRect(x: textX, y: listHeight + 14, width: width - textX - 58, height: 36)
        gear.frame = NSRect(x: width - 46, y: listHeight + 21, width: 22, height: 22)
        scroll.frame = NSRect(x: 0, y: 8, width: width, height: max(listHeight - 8, 0))
        scroll.isHidden = visible == 0
        panel.invalidateShadow()
    }
}
