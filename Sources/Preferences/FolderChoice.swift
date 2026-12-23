import Foundation

struct FolderChoice: Codable, Identifiable, Equatable {
    var path: String
    var isOn: Bool
    var id: String { path }

    static let defaults: [FolderChoice] = [
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "code",
    ].map { FolderChoice(path: NSHomeDirectory() + "/" + $0, isOn: true) }
}
