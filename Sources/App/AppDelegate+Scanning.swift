import Foundation

/// Keeps the lists of apps and files up to date.
extension AppDelegate {
    func refreshApps() {
        DispatchQueue.global(qos: .userInitiated).async {
            let found = scanApps()
            DispatchQueue.main.async { [weak self] in self?.apps = found }
        }
    }

    /// Rescans when files change in the ticked folders.
    func watchFolders() {
        watcher = nil // stops the old stream before starting one for the new folders
        watcher = FolderWatcher(prefs.scanOptions) { [weak self] in self?.scanSoon() }
    }

    /// Waits for a pause in changes, so typing in Preferences doesn't start a scan per letter.
    func scanSoon() {
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(
            timeInterval: 0.8, target: self, selector: #selector(rescan), userInfo: nil, repeats: false)
    }

    @objc func rescan() {
        refreshFiles(force: true)
    }

    /// Unless forced, only scans if nothing is watching the folders and the last scan
    /// finished more than 10 seconds ago.
    func refreshFiles(force: Bool = false) {
        if isScanning {
            if force { scanAgain = true }
            return
        }
        guard force || (watcher == nil && Date().timeIntervalSince(lastScan) > 10) else { return }
        isScanning = true
        prefs.indexStatus = "Scanning..."
        let options = prefs.scanOptions
        DispatchQueue.global(qos: .userInitiated).async {
            let found = FileScanner.scan(options)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.files = found
                self.isScanning = false
                self.lastScan = Date()
                self.prefs.indexStatus = "\(found.count.formatted()) files and folders found"
                // Show new files straight away if a search is already on screen.
                if self.panel.isVisible { self.startFileSearch() }
                if self.scanAgain {
                    self.scanAgain = false
                    self.refreshFiles(force: true)
                }
            }
        }
    }
}
