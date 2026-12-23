import Foundation

/// What a scan needs to know, copied so it is safe to use in the background.
struct ScanOptions {
    let included: [String]
    let excluded: [String]
    let skippedNames: Set<String>
    let useGitignore: Bool
}
