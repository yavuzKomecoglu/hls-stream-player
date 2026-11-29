import Foundation

/// How a category's contents are ordered (the same options on every HLS Stream Player platform).
public enum ContentSort: String, CaseIterable, Codable, Sendable, Identifiable {
    case provider, added, nameAscending, nameDescending, year, rating

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .provider: String(localized: "Varsayılan")
        case .added: String(localized: "Eklenme tarihi")
        case .nameAscending: "A → Z"
        case .nameDescending: "Z → A"
        case .year: String(localized: "Yıl")
        case .rating: String(localized: "Puan")
        }
    }

    /// Year / rating mean nothing for live channels.
    public static let liveOptions: [ContentSort] = [.provider, .added, .nameAscending, .nameDescending]
    public static let vodOptions: [ContentSort] = allCases
}

/// Release year in a title such as "Inception (2010)" or "Dune - 2021"; nil when there is none.
public func releaseYear(in title: String) -> Int? {
    let u = Array(title.utf8)
    func year(at i: Int) -> Int? {
        guard i >= 0, i + 4 <= u.count else { return nil }
        var v = 0
        for j in i..<i + 4 {
            guard u[j] >= 0x30, u[j] <= 0x39 else { return nil }
            v = v * 10 + Int(u[j] - 0x30)
        }
        return (1900...2100).contains(v) ? v : nil
    }
    // Prefer the last "(YYYY)".
    var i = u.count - 6
    while i >= 0 {
        if u[i] == 0x28, u[i + 5] == 0x29, let y = year(at: i + 1) { return y }
        i -= 1
    }
    // Else a trailing "YYYY" separated by a space or dash.
    let n = u.count
    if n >= 5, let y = year(at: n - 4), u[n - 5] == 0x20 || u[n - 5] == 0x2D { return y }
    return nil
}

/// Key for A→Z: the folded title without leading punctuation, "[4K]"-style tags and quality / language
/// prefixes ("4K", "UHD", "FHD", "HD", "TR:", "EN |"…), so "[4K] Çelik Adam" files under Ç.
public func titleSortKey(_ folded: String) -> String {
    let tags = ["4k", "uhd", "fhd", "hd", "sd", "tr", "en", "de", "vip"]
    var k = Substring(folded)
    for _ in 0..<4 {
        if k.first == "[" || k.first == "(", let close = k.firstIndex(of: k.first == "[" ? "]" : ")") {
            k = k[k.index(after: close)...]
        }
        k = k.drop { !$0.isLetter && !$0.isNumber }
        guard let tag = tags.first(where: { k.hasPrefix($0) }) else { break }
        let rest = k.dropFirst(tag.count)
        guard let next = rest.first, " :|-]".contains(next) else { break }
        k = rest
    }
    k = k.drop { !$0.isLetter && !$0.isNumber }
    return k.isEmpty ? folded : String(k)
}

extension ContentSort {
    /// Stable sort: equal keys (and entries missing the field) keep the provider's order.
    func sorted<T>(_ elements: [T], name: (T) -> String, added: (T) -> Int?, year: (T) -> Int?, rating: (T) -> Double?) -> [T] {
        let indexed = Array(elements.enumerated())
        func by<K: Comparable>(_ key: (T) -> K?, descending: Bool) -> [T] {
            indexed.sorted { a, b in
                switch (key(a.element), key(b.element)) {
                case let (x?, y?) where x != y: return descending ? x > y : x < y
                case (.some, .none): return true      // entries with the field first
                case (.none, .some): return false
                default: return a.offset < b.offset
                }
            }.map(\.element)
        }
        switch self {
        case .provider: return elements
        case .added: return by(added, descending: true)
        case .nameAscending: return by(name, descending: false)
        case .nameDescending: return by(name, descending: true)
        case .year: return by(year, descending: true)
        case .rating: return by(rating, descending: true)
        }
    }
}

public extension Sequence where Element == PlaylistItem {
    func sorted(by order: ContentSort) -> [PlaylistItem] {
        order.sorted(Array(self), name: { titleSortKey($0.searchKey) }, added: \.added, year: \.year, rating: \.rating)
    }
}

public extension Sequence where Element == Series {
    func sorted(by order: ContentSort) -> [Series] {
        order.sorted(Array(self), name: { titleSortKey($0.searchKey) }, added: \.added,
                     year: { $0.year.flatMap { Int($0) } ?? releaseYear(in: $0.name) },
                     rating: { $0.rating.flatMap { Double($0) } })
    }
}
