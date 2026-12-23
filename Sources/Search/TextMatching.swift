import Foundation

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
