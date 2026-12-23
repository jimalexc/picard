import CoreServices
import Foundation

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
