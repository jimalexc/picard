// Picard: a small app launcher and file finder for macOS 13 or later.
// Build it with: bash build-picard.sh

import AppKit
import Carbon.HIToolbox
import CoreServices
import ServiceManagement
import SwiftUI

// MARK: - Preferences

struct FolderChoice: Codable, Identifiable, Equatable {
    var path: String
    var isOn: Bool
    var id: String { path }

    static let defaults: [FolderChoice] = [
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "code",
    ].map { FolderChoice(path: NSHomeDirectory() + "/" + $0, isOn: true) }
}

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

/// What a scan needs to know, copied so it is safe to use in the background.
struct ScanOptions {
    let included: [String]
    let excluded: [String]
    let skippedNames: Set<String>
    let useGitignore: Bool
}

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

// MARK: - Results

struct Item {
    let name: String
    let path: String
    let isApp: Bool
}

func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
}

func words(in text: String) -> [String] {
    text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
}

/// Higher is better; nil means no match.
func matchScore(name: String, query: String) -> Int? {
    let n = fold(name)
    let q = fold(query)
    if n == q { return 1000 }
    if n.hasPrefix(q) { return 900 }
    let parts = n.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
    if parts.contains(where: { $0.hasPrefix(q) }) { return 800 }
    let initials = String(parts.compactMap { $0.first })
    if initials.hasPrefix(q) { return 750 }
    if n.contains(q) { return 600 }

    // Letters in order, e.g. "sfr" finds Safari.
    var remaining = Substring(q)
    for character in n where character == remaining.first {
        remaining = remaining.dropFirst()
    }
    return remaining.isEmpty ? 300 - min(n.count, 100) : nil
}

func scanApps() -> [Item] {
    let fm = FileManager.default
    let folders = [
        "/Applications",
        "/System/Applications",
        "/System/Library/CoreServices/Applications",
        NSHomeDirectory() + "/Applications",
    ]
    var paths: [String] = ["/System/Library/CoreServices/Finder.app"]
    for folder in folders {
        guard let walker = fm.enumerator(
            at: URL(fileURLWithPath: folder),
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { continue }
        for case let url as URL in walker where url.pathExtension == "app" {
            paths.append(url.path)
        }
    }
    // Recent macOS versions keep Safari on a separate system volume.
    let safari = "/System/Cryptexes/App/System/Applications/Safari.app"
    if !paths.contains(where: { $0.hasSuffix("/Safari.app") }), fm.fileExists(atPath: safari) {
        paths.append(safari)
    }
    return paths.map { path in
        var name = fm.displayName(atPath: path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return Item(name: name, path: path, isApp: true)
    }
}

// MARK: - File index

struct IndexedFile {
    let name: String
    let path: String
    let key: [UInt8] // folded name, for fast matching
    let modified: Int
}

/// Lists the chosen folders. Runs in the background.
struct FileScanner {
    private let options: ScanOptions
    private var files: [IndexedFile] = []
    private var pending: [String]
    private var seen = Set<String>()

    private init(_ options: ScanOptions) {
        self.options = options
        pending = options.included
    }

    static func scan(_ options: ScanOptions) -> [IndexedFile] {
        var scanner = FileScanner(options)
        while let folder = scanner.pending.popLast() {
            autoreleasepool { scanner.visit(folder) }
        }
        return scanner.files
    }

    private mutating func visit(_ folder: String) {
        if options.useGitignore,
           FileManager.default.fileExists(atPath: folder + "/.git"),
           let listed = gitFiles(in: folder) {
            addRepository(folder, listed)
        } else {
            addFolder(folder)
        }
    }

    private mutating func addFolder(_ folder: String) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: folder), includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }
        for url in children {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isFolder = values?.isDirectory == true
            if isFolder && options.skippedNames.contains(url.lastPathComponent) { continue }
            let path = folder + "/" + url.lastPathComponent
            guard add(path) != nil else { continue }
            // Packages (apps, photo libraries) look like files, so don't go inside them.
            if isFolder && values?.isPackage != true { pending.append(path) }
        }
    }

    private mutating func addRepository(_ root: String, _ listed: [String]) {
        var folders = Set<String>()
        for entry in listed {
            // A trailing slash means another repository inside this one.
            let relative = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
            let path = root + "/" + relative
            if add(path) == true { pending.append(path) } // nested repository or submodule

            var parent = (relative as NSString).deletingLastPathComponent
            while !parent.isEmpty, folders.insert(parent).inserted {
                add(root + "/" + parent)
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
    }

    /// Returns whether the path is a folder, or nil if it is missing, unticked or already listed.
    @discardableResult
    private mutating func add(_ path: String) -> Bool? {
        if options.excluded.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return nil }
        guard seen.insert(path).inserted else { return nil }
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        let name = (path as NSString).lastPathComponent
        files.append(IndexedFile(
            name: name, path: path, key: Array(fold(name).utf8),
            modified: Int(info.st_mtimespec.tv_sec)))
        return (info.st_mode & S_IFMT) == S_IFDIR
    }

    /// Asks git for tracked files plus new ones that aren't ignored.
    private func gitFiles(in folder: String) -> [String]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = [
            "-c", "core.fsmonitor=false", "-C", folder,
            "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--deduplicate",
        ]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// Where `needle` starts in `haystack`, or nil.
func position(of needle: [UInt8], in haystack: [UInt8]) -> Int? {
    guard !needle.isEmpty, needle.count <= haystack.count else { return nil }
    return haystack.withUnsafeBytes { h -> Int? in
        needle.withUnsafeBytes { n -> Int? in
            guard let base = h.baseAddress,
                  let hit = memmem(base, h.count, n.baseAddress!, n.count) else { return nil }
            return UnsafeRawPointer(hit) - base
        }
    }
}

/// Every word must appear in the name. Best name match first, then most recently changed.
func searchFiles(_ files: [IndexedFile], for query: String, limit: Int) -> [Item] {
    let whole = Array(fold(query).utf8)
    let tokens = words(in: query).map { Array(fold($0).utf8) }
    var found: [(index: Int, score: Int)] = []
    for (index, file) in files.enumerated() {
        guard tokens.allSatisfy({ position(of: $0, in: file.key) != nil }) else { continue }
        var score = 500
        if let start = position(of: whole, in: file.key) {
            let end = start + whole.count
            let dot = UInt8(ascii: ".")
            if start == 0 && end == file.key.count {
                score = 1000
            } else if start == 0 && file.key[end] == dot {
                score = 950
            } else if start == 0 {
                score = 900
            } else {
                let before = file.key[start - 1]
                let startsWord = before < 128
                    && !(48...57).contains(before) && !(97...122).contains(before)
                score = startsWord ? 800 : 600
            }
        }
        found.append((index, score))
    }
    found.sort {
        $0.score != $1.score
            ? $0.score > $1.score
            : files[$0.index].modified > files[$1.index].modified
    }
    return found.prefix(limit).map {
        Item(name: files[$0.index].name, path: files[$0.index].path, isApp: false)
    }
}

// MARK: - Watching folders

/// Says when something changes in the ticked folders, using macOS's file system events,
/// so Picard only rescans when there is something new to find.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let options: ScanOptions
    private let onChange: () -> Void

    init?(_ options: ScanOptions, onChange: @escaping () -> Void) {
        guard !options.included.isEmpty else { return nil }
        self.options = options
        self.onChange = onChange
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            watcher.handle(list, Array(UnsafeBufferPointer(start: flags, count: count)))
        }
        guard let created = FSEventStreamCreate(
            nil, callback, &context, options.included as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            2.0, // seconds to gather changes before reporting them
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot))
        else { return nil }
        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return nil
        }
        stream = created
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func handle(_ paths: [String], _ flags: [FSEventStreamEventFlags]) {
        // macOS sometimes reports only that a whole folder changed, or that it dropped events.
        let unclear = FSEventStreamEventFlags(
            kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagUserDropped)
        if flags.contains(where: { $0 & unclear != 0 }) || paths.contains(where: matters) {
            onChange()
        }
    }

    /// Whether a change here could alter the file list. Changes inside hidden, unticked or
    /// skipped folders can't, so editing in .git or rebuilding node_modules starts no scan.
    private func matters(_ path: String) -> Bool {
        if options.excluded.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }
        guard let root = options.included.first(where: { path == $0 || path.hasPrefix($0 + "/") })
        else { return true }
        for part in path.dropFirst(root.count).split(separator: "/") {
            if part == ".gitignore" { continue }
            if part.hasPrefix(".") || options.skippedNames.contains(String(part)) { return false }
        }
        return true
    }
}

// MARK: - Double tap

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

// MARK: - Views

final class LauncherPanel: NSPanel {
    var onReveal: (() -> Void)?
    var onPreferences: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags == .command else { return super.performKeyEquivalent(with: event) }
        if Int(event.keyCode) == kVK_Return {
            onReveal?()
            return true
        }
        // The menus belong to the active app, so handle the usual shortcuts here.
        switch event.charactersIgnoringModifiers {
        case ",":
            onPreferences?()
            return true
        case "a": return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
        case "c": return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case "x": return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
        case "v": return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
        default: return super.performKeyEquivalent(with: event)
        }
    }
}

/// Keeps the selected row in the accent colour while the search box has focus.
final class ResultRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

final class ResultCell: NSTableCellView {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    init(width: CGFloat, height: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        icon.frame = NSRect(x: 14, y: 8, width: 32, height: 32)
        title.frame = NSRect(x: 58, y: 23, width: width - 76, height: 20)
        detail.frame = NSRect(x: 58, y: 6, width: width - 76, height: 16)
        title.font = .systemFont(ofSize: 15)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingMiddle
        detail.lineBreakMode = .byTruncatingMiddle
        addSubview(icon)
        addSubview(title)
        addSubview(detail)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ item: Item) {
        icon.image = NSWorkspace.shared.icon(forFile: item.path)
        title.stringValue = item.name
        detail.stringValue = (item.path as NSString).abbreviatingWithTildeInPath
    }
}

// MARK: - Preferences window

struct PreferencesView: View {
    @ObservedObject var prefs: Preferences
    let rescan: () -> Void
    let resetRanking: () -> Void

    var body: some View {
        TabView {
            FoldersTab(prefs: prefs, rescan: rescan)
                .tabItem { Text("Folders") }
            GeneralTab(prefs: prefs, resetRanking: resetRanking)
                .tabItem { Text("General") }
        }
        .padding(16)
        .frame(width: 560, height: 540)
    }
}

// These hold each tab's own screen state. They are classes rather than @State so that the
// app builds with only the Command Line Tools: in newer SDKs @State is a macro whose
// plugin comes only with Xcode.
final class FoldersTabState: ObservableObject {
    @Published var selection = Set<String>()
}

final class GeneralTabState: ObservableObject {
    @Published var opensAtLogin = false
    @Published var loginMessage = ""
    @Published var didReset = false
}

struct FoldersTab: View {
    @ObservedObject var prefs: Preferences
    let rescan: () -> Void
    @StateObject private var state = FoldersTabState()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Picard finds files in the ticked folders. An unticked folder is left out, even inside a ticked one.")
                .fixedSize(horizontal: false, vertical: true)

            List(selection: $state.selection) {
                ForEach($prefs.folders) { $folder in
                    HStack {
                        Toggle("", isOn: $folder.isOn).labelsHidden()
                        Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if !FileManager.default.fileExists(atPath: folder.path) {
                            Text("Not found").foregroundColor(.secondary)
                        }
                    }
                }
            }
            .listStyle(.bordered)

            HStack {
                Button("Add Folder...", action: chooseFolders)
                Button("Remove") {
                    prefs.folders.removeAll { state.selection.contains($0.path) }
                    state.selection = []
                }
                .disabled(state.selection.isEmpty)
                Spacer()
                Button("Restore Default Folders") {
                    prefs.addFolders(FolderChoice.defaults.map { $0.path })
                }
                .help("Adds back and ticks the default folders. Your own folders stay.")
            }

            Divider()

            Toggle("In git repositories, skip files that .gitignore ignores", isOn: $prefs.useGitignore)
            HStack {
                Text("Always skip folders named")
                TextField("Names separated by commas", text: $prefs.skippedNames)
            }
            Text("This list doesn't apply in git repositories while .gitignore is being used.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                Text(prefs.indexStatus).foregroundColor(.secondary)
                Spacer()
                Button("Rescan Now", action: rescan)
            }
        }
        .padding(16)
    }

    private func chooseFolders() {
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = true
        chooser.canChooseFiles = false
        chooser.allowsMultipleSelection = true
        chooser.prompt = "Add"
        chooser.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        if chooser.runModal() == .OK {
            prefs.addFolders(chooser.urls.map { $0.path })
        }
    }
}

struct GeneralTab: View {
    @ObservedObject var prefs: Preferences
    let resetRanking: () -> Void
    @StateObject private var state = GeneralTabState()

    var body: some View {
        Form {
            Section("Shortcut") {
                Picker("Open Picard with", selection: $prefs.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.title).tag($0) }
                }
                if prefs.shortcut.doubleTapKey != nil {
                    Slider(value: $prefs.tapTime, in: 0.15...0.6) {
                        Text("Double-tap speed")
                    } minimumValueLabel: {
                        Text("Fast")
                    } maximumValueLabel: {
                        Text("Slow")
                    }
                }
                if prefs.shortcut == .commandSpace {
                    Text("Turn off Spotlight's shortcut first, in System Settings > Keyboard > Keyboard Shortcuts.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Section("Results") {
                Stepper("Most apps to show: \(prefs.maxApps)", value: $prefs.maxApps, in: 1...20)
                Stepper("Most files to show: \(prefs.maxFiles)", value: $prefs.maxFiles, in: 5...100, step: 5)
                Stepper("Rows before scrolling: \(prefs.visibleRows)", value: $prefs.visibleRows, in: 3...12)
                HStack {
                    Text("Apps you open often move up")
                    Spacer()
                    Button(state.didReset ? "Ranking Reset" : "Reset Ranking") {
                        resetRanking()
                        state.didReset = true
                    }
                    .disabled(state.didReset)
                }
            }
            Section("Search box") {
                TextField("Prompt", text: $prefs.prompt)
                Toggle("Show the cup and saucer", isOn: $prefs.showPicture)
            }
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(
                    get: { state.opensAtLogin },
                    set: { setLogin($0) }))
                if !state.loginMessage.isEmpty {
                    Text(state.loginMessage).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            state.opensAtLogin = SMAppService.mainApp.status == .enabled
            state.didReset = false
        }
    }

    private func setLogin(_ on: Bool) {
        state.loginMessage = ""
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            state.loginMessage = error.localizedDescription
        }
        let status = SMAppService.mainApp.status
        state.opensAtLogin = status == .enabled
        if on && status == .requiresApproval {
            state.loginMessage = "Allow Picard in System Settings > General > Login Items."
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
    NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate
{
    static var shared: AppDelegate?

    private let width: CGFloat = 680
    private let fieldHeight: CGFloat = 64
    private let rowHeight: CGFloat = 48

    private var panel: LauncherPanel!
    private let field = NSTextField()
    private let face = NSImageView()
    private let gear = NSButton()
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private var statusItem: NSStatusItem!
    private let prefs = Preferences.shared
    private var preferencesWindow: NSWindow?
    private var hotKey: EventHotKeyRef?
    private var doubleTap: DoubleTapWatcher?

    private var apps: [Item] = []
    private var appRows: [Item] = []
    private var fileRows: [Item] = []
    private var rows: [Item] = []

    private var files: [IndexedFile] = []
    private var isScanning = false
    private var scanAgain = false
    private var scanTimer: Timer?
    private var lastScan = Date.distantPast
    private var watcher: FolderWatcher?
    private var searchID = 0
    private let searchQueue = DispatchQueue(label: "picard.search", qos: .userInitiated)
    private var fileTimer: Timer?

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

    // MARK: Setup

    private func buildPanel() {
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

    private func buildStatusItem() {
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
    private func buildMainMenu() {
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

    private func installHotKeyHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppDelegate.shared?.toggle() }
            return noErr
        }, 1, &eventType, nil, nil)
    }

    private func applyShortcut() {
        doubleTap?.stop()
        doubleTap = nil
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil

        if let key = prefs.shortcut.doubleTapKey {
            doubleTap = DoubleTapWatcher(key: key) { [weak self] in self?.toggle() }
            return
        }
        let id = EventHotKeyID(signature: OSType(0x5043_5244), id: 1) // "PCRD"
        let status = RegisterEventHotKey(
            UInt32(kVK_Space), prefs.shortcut.spaceModifier, id,
            GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr {
            showAlert("Picard couldn't use \(prefs.shortcut.title)",
                      "Another app may be using it. Choose a different shortcut in Preferences, "
                          + "which you can open from the teacup in the menu bar.")
        }
    }

    private func refreshApps() {
        DispatchQueue.global(qos: .userInitiated).async {
            let found = scanApps()
            DispatchQueue.main.async { [weak self] in self?.apps = found }
        }
    }

    /// Rescans when files change in the ticked folders.
    private func watchFolders() {
        watcher = nil // stops the old stream before starting one for the new folders
        watcher = FolderWatcher(prefs.scanOptions) { [weak self] in self?.scanSoon() }
    }

    /// Waits for a pause in changes, so typing in Preferences doesn't start a scan per letter.
    private func scanSoon() {
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(
            timeInterval: 0.8, target: self, selector: #selector(rescan), userInfo: nil, repeats: false)
    }

    @objc private func rescan() {
        refreshFiles(force: true)
    }

    /// Unless forced, only scans if nothing is watching the folders and the last scan
    /// finished more than 10 seconds ago.
    private func refreshFiles(force: Bool = false) {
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

    // MARK: Showing and hiding

    @objc func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    private func show() {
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

    private func hide() {
        fileTimer?.invalidate()
        searchID += 1
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if panel.isVisible { hide() }
    }

    private func layoutPanel() {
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

    // MARK: Searching

    func controlTextDidChange(_ notification: Notification) {
        updateResults()
    }

    private func updateResults() {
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

    @objc private func startFileSearch() {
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

    private func select(_ row: Int) {
        guard !rows.isEmpty else { return }
        let target = max(0, min(row, rows.count - 1))
        table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
        table.scrollRowToVisible(target)
    }

    // MARK: Keyboard and mouse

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

    @objc private func rowClicked() {
        guard table.clickedRow >= 0 else { return }
        select(table.clickedRow)
        activateSelection(reveal: false)
    }

    private func activateSelection(reveal: Bool) {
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

    private var launchCounts: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "launchCounts") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "launchCounts") }
    }

    // MARK: Table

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

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

// MARK: - App icon

/// Draws the app icon: a white cup and saucer on a warm rounded square, 1024 pixels wide.
func makeIconPNG(at path: String) -> Bool {
    let side = 1024
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: rep)
    else { return false }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    // macOS icon grid: an 824-point square with rounded corners, centred, leaving room for a shadow.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.shadowBlurRadius = 24
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(
        starting: NSColor(calibratedRed: 0.86, green: 0.55, blue: 0.27, alpha: 1),
        ending: NSColor(calibratedRed: 0.55, green: 0.27, blue: 0.13, alpha: 1)
    )?.draw(in: shape, angle: -90)

    let config = NSImage.SymbolConfiguration(pointSize: 440, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "cup.and.saucer", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let size = symbol.size
        symbol.draw(in: NSRect(
            x: tile.midX - size.width / 2, y: tile.midY - size.height / 2,
            width: size.width, height: size.height))
    }

    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? png.write(to: URL(fileURLWithPath: path))) != nil
}

// MARK: - Start

// The build script runs "Picard --make-icon <file>" to draw the app icon.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--make-icon" {
    exit(makeIconPNG(at: CommandLine.arguments[2]) ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
