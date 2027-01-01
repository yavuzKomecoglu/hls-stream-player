import Foundation

/// Typo-tolerant search. What contains the query as typed comes first, in list order. Only when that finds little,
/// close spellings follow, best first: "galatasray" → "Galatasaray", "haber trt" → "TRT Haber".
/// Same rules as the TV apps (`src/core/search.ts`).
extension SearchText {
    /// With this many exact results nobody needs guesses.
    private static let enough = 5
    private static let maxClose = 60

    private struct Word {
        let text: [UInt16]
        let mask: UInt32
        /// Typing errors allowed. Short words and numbers must be right: "TRT 1" is not "TRT 2".
        let edits: Int

        init(_ text: [UInt16]) {
            self.text = text
            mask = SearchText.mask(text)
            edits = text.count < 4 || text.contains { (48...57).contains($0) } ? 0 : text.count < 8 ? 1 : 2
        }
    }

    /// `key` returns an element's folded search key.
    public static func search<S: Sequence>(_ list: S, _ query: String, key: (S.Element) -> String) -> [S.Element] {
        let folded = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if folded.isEmpty { return Array(list) }
        let exact = list.filter { matches(key($0), folded) }
        let words = words(of: Array(folded.utf16)).map(Word.init)
        // A single short word or number has no other spelling.
        if exact.count >= enough || words.isEmpty || (words.count == 1 && words[0].edits == 0) { return exact }
        var close: [(element: S.Element, distance: Int, index: Int)] = []
        for (index, element) in list.enumerated() {
            let text = key(element)
            guard let distance = distance(to: text, words), !matches(text, folded) else { continue }
            close.append((element, distance, index))
        }
        close.sort { ($0.distance, $0.index) < ($1.distance, $1.index) }
        return exact + close.prefix(maxClose).map(\.element)
    }

    public static func search<S: Sequence>(_ list: S, _ query: String) -> [PlaylistItem] where S.Element == PlaylistItem {
        search(list, query, key: \.searchKey)
    }

    public static func search<S: Sequence>(_ list: S, _ query: String) -> [Series] where S.Element == Series {
        search(list, query, key: \.searchKey)
    }

    /// One bit per character (mod 32): tells cheaply that a title lacks too many letters of a word.
    private static func mask<S: Sequence>(_ text: S) -> UInt32 where S.Element == UInt16 {
        text.reduce(0) { $0 | 1 << UInt32($1 & 31) }
    }

    /// ASCII punctuation and spaces separate words; everything else (letters of any script, digits) belongs to one.
    private static func isSeparator(_ c: UInt16) -> Bool {
        c < 48 || (c > 57 && c < 97) || (c > 122 && c < 128) || c == 0xA0
    }

    private static func words(of text: [UInt16]) -> [[UInt16]] {
        text.split(whereSeparator: isSeparator).map(Array.init)
    }

    /// Total edits needed to find every query word in the title; nil when one is not there.
    private static func distance(to key: String, _ words: [Word]) -> Int? {
        let mask = mask(key.utf16)
        for word in words where (word.mask & ~mask).nonzeroBitCount > word.edits { return nil }
        let targets = self.words(of: Array(key.utf16))
        var total = 0
        for word in words {
            var best: Int?
            for target in targets {
                if let d = prefixDistance(word.text, target, max: word.edits) { best = min(best ?? d, d) }
                if best == 0 { break }
            }
            guard let best else { return nil }
            total += best
        }
        return total
    }

    /// Fewest edits (insert, delete, replace, swap two neighbours) that turn `word` into the beginning of `target`,
    /// so results already show while the word is being typed. nil when it takes more than `max`.
    private static func prefixDistance(_ word: [UInt16], _ target: [UInt16], max: Int) -> Int? {
        if target.starts(with: word) { return 0 }
        if max == 0 || target.count < word.count - max { return nil }
        // In shorter words a different first letter usually means a different word ("saber" / "haber").
        if word.count < 6 && word.first != target.first { return nil }
        let columns = min(target.count, word.count + max)
        var before: [Int] = [], above = Array(0...columns)
        for i in 1...word.count {
            var row = [i]
            for j in 1...columns {
                var d = min(above[j] + 1, row[j - 1] + 1, above[j - 1] + (word[i - 1] == target[j - 1] ? 0 : 1))
                if i > 1, j > 1, word[i - 1] == target[j - 2], word[i - 2] == target[j - 1] { d = min(d, before[j - 2] + 1) }
                row.append(d)
            }
            if row.min()! > max { return nil }
            before = above
            above = row
        }
        let distance = above.min()!
        return distance <= max ? distance : nil
    }
}
