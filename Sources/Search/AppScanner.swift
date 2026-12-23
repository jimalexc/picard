import Foundation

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
