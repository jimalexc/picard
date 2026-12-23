import Foundation

/// Everything in the Preferences window. Changes are saved straight away.
final class Preferences: ObservableObject {
    static let shared = Preferences()
    static let defaultSkippedNames = "node_modules, __pycache__, venv"
    static let defaultPrompt = "Make it so..."

    var onScanOptionsChange: (() -> Void)?
    var onShortcutChange: (() -> Void)?

    @Published var folders: [FolderChoice] {
        didSet {
            guard folders != oldValue else { return }
            if let data = try? JSONEncoder().encode(folders) { save(data, "folders") }
            onScanOptionsChange?()
        }
    }
    @Published var useGitignore: Bool {
        didSet { save(useGitignore, "useGitignore"); onScanOptionsChange?() }
    }
    @Published var skippedNames: String {
        didSet {
            guard skippedNames != oldValue else { return }
            save(skippedNames, "skippedNames")
            onScanOptionsChange?()
        }
    }
    @Published var shortcut: Shortcut {
        didSet {
            guard shortcut != oldValue else { return }
            save(shortcut.rawValue, "shortcut")
            onShortcutChange?()
        }
    }
    @Published var tapTime: Double { didSet { save(tapTime, "tapTime") } }
    @Published var maxApps: Int { didSet { save(maxApps, "maxApps") } }
    @Published var maxFiles: Int { didSet { save(maxFiles, "maxFiles") } }
    @Published var visibleRows: Int { didSet { save(visibleRows, "visibleRows") } }
    @Published var prompt: String { didSet { save(prompt, "prompt") } }
    @Published var showPicture: Bool { didSet { save(showPicture, "showPicture") } }

    /// Shown in the window, not saved.
    @Published var indexStatus = "Not scanned yet"

    private init() {
        let store = UserDefaults.standard
        let savedFolders = store.data(forKey: "folders")
            .flatMap { try? JSONDecoder().decode([FolderChoice].self, from: $0) }
        folders = savedFolders ?? FolderChoice.defaults
        useGitignore = store.object(forKey: "useGitignore") as? Bool ?? true
        skippedNames = store.string(forKey: "skippedNames") ?? Preferences.defaultSkippedNames
        shortcut = store.string(forKey: "shortcut").flatMap(Shortcut.init(rawValue:)) ?? .doubleCommand
        tapTime = store.object(forKey: "tapTime") as? Double ?? 0.3
        maxApps = store.object(forKey: "maxApps") as? Int ?? 5
        maxFiles = store.object(forKey: "maxFiles") as? Int ?? 20
        visibleRows = store.object(forKey: "visibleRows") as? Int ?? 8
        prompt = store.string(forKey: "prompt") ?? Preferences.defaultPrompt
        showPicture = store.object(forKey: "showPicture") as? Bool ?? true
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    func addFolders(_ paths: [String]) {
        var updated = folders
        for path in paths {
            if let index = updated.firstIndex(where: { $0.path == path }) {
                updated[index].isOn = true
            } else {
                updated.append(FolderChoice(path: path, isOn: true))
            }
        }
        folders = updated
    }

    var scanOptions: ScanOptions {
        let names = skippedNames.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return ScanOptions(
            included: folders.filter { $0.isOn }.map { $0.path },
            excluded: folders.filter { !$0.isOn }.map { $0.path },
            skippedNames: Set(names),
            useGitignore: useGitignore)
    }
}
