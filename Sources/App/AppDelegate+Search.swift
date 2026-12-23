import AppKit

/// Searches as you type, and handles the keyboard.
extension AppDelegate: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        updateResults()
    }

    func updateResults() {
        let raw = field.stringValue
        let filesOnly = raw.hasPrefix(" ")
        let query = raw.trimmingCharacters(in: .whitespaces)

        fileTimer?.invalidate()
        searchID += 1

        if query.isEmpty {
            appRows = []
            fileRows = []
            render(resetSelection: true)
            return
        }

        appRows = filesOnly ? [] : findApps(query)

        // Keep earlier files that still match, so the list doesn't flicker while typing.
        let tokens = words(in: query).map(fold)
        fileRows = fileRows.filter { item in
            let name = fold(item.name)
            return tokens.allSatisfy { name.contains($0) }
        }
        render(resetSelection: true)

        if query.count >= 2 {
            fileTimer = Timer.scheduledTimer(
                timeInterval: 0.05, target: self, selector: #selector(startFileSearch),
                userInfo: nil, repeats: false)
        }
    }

    private func findApps(_ query: String) -> [Item] {
        let counts = launchCounts
        return apps
            .compactMap { app -> (item: Item, score: Int)? in
                guard let score = matchScore(name: app.name, query: query) else { return nil }
                return (app, score + min(counts[app.path] ?? 0, 30) * 5)
            }
            .sorted { a, b in
                a.score != b.score
                    ? a.score > b.score
                    : a.item.name.localizedCaseInsensitiveCompare(b.item.name) == .orderedAscending
            }
            .prefix(prefs.maxApps)
            .map { $0.item }
    }

    @objc func startFileSearch() {
        let query = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { return }
        searchID += 1
        let id = searchID
        let files = self.files
        let limit = prefs.maxFiles
        searchQueue.async {
            let found = searchFiles(files, for: query, limit: limit)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.searchID == id else { return } // typed more since
                self.fileRows = found
                self.render(resetSelection: false)
            }
        }
    }

    private func render(resetSelection: Bool) {
        let previous = table.selectedRow
        rows = appRows + fileRows
        table.reloadData()
        layoutPanel()
        guard !rows.isEmpty else { return }
        select(resetSelection || previous < 0 ? 0 : previous)
    }

    func select(_ row: Int) {
        guard !rows.isEmpty else { return }
        let target = max(0, min(row, rows.count - 1))
        table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
        table.scrollRowToVisible(target)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): select(table.selectedRow + 1)
        case #selector(NSResponder.moveUp(_:)): select(table.selectedRow - 1)
        case #selector(NSResponder.insertNewline(_:)): activateSelection(reveal: false)
        case #selector(NSResponder.cancelOperation(_:)): hide()
        default: return false
        }
        return true
    }
}
