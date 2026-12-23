import Foundation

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
