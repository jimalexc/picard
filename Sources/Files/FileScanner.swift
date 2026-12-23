import Foundation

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
