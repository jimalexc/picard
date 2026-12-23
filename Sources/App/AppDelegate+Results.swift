import AppKit

/// Shows the results and opens the chosen one.
extension AppDelegate: NSTableViewDataSource, NSTableViewDelegate {
    @objc func rowClicked() {
        guard table.clickedRow >= 0 else { return }
        select(table.clickedRow)
        activateSelection(reveal: false)
    }

    func activateSelection(reveal: Bool) {
        guard rows.indices.contains(table.selectedRow) else { return }
        let item = rows[table.selectedRow]
        let url = URL(fileURLWithPath: item.path)
        hide()
        if reveal {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if NSWorkspace.shared.open(url) {
            if item.isApp {
                var counts = launchCounts
                counts[item.path, default: 0] += 1
                launchCounts = counts
            }
        } else {
            NSSound.beep()
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell: ResultCell
        if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? ResultCell {
            cell = reused
        } else {
            cell = ResultCell(width: width, height: rowHeight)
            cell.identifier = id
        }
        cell.show(rows[row])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ResultRowView()
    }
}
