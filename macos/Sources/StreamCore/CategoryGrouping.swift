import Foundation

/// One category as the category browser lists it.
public struct CategoryEntry: Identifiable, Hashable, Sendable {
    public var id: String { name }
    /// The provider's full category name (also the selection key).
    public let name: String
    /// Display title inside its group: the name without the group's prefix.
    public let title: String
    public let count: Int
    public let searchKey: String

    public init(name: String, title: String? = nil, count: Int) {
        self.name = name
        self.title = title ?? name
        self.count = count
        searchKey = SearchText.fold(name)
    }
}

/// Categories sharing a provider prefix ("TR | Aksiyon", "TR | Komedi" → "TR"); `title == nil` is a single loose category.
public struct CategoryGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String?
    public let entries: [CategoryEntry]
    public var count: Int { entries.reduce(0) { $0 + $1.count } }
}

/// Organises hundreds of provider categories into a short, scannable list.
public enum CategoryGrouping {
    /// Separators providers put between a language/country/collection prefix and the category name.
    private static let separators = ["|", ":", " - ", " – ", "»", "➾", "►", "▶", "•"]

    /// Splits "TR | Aksiyon", "[TR] Aksiyon", "|TR| Aksiyon", "TR: Aksiyon" into ("TR", "Aksiyon").
    public static func split(_ name: String) -> (prefix: String, rest: String)? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        for (open, close) in [("[", "]"), ("|", "|"), ("(", ")")] where trimmed.hasPrefix(open) {
            let body = trimmed.dropFirst()
            if let end = body.firstIndex(of: Character(close)) {
                let prefix = body[..<end].trimmingCharacters(in: .whitespaces)
                let rest = trimmed[body.index(after: end)...].trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
                if valid(prefix, rest) { return (prefix, rest) }
            }
        }
        // The earliest separator wins, so "TR | Film: Aksiyon" groups under "TR".
        var best: Range<String.Index>?
        for separator in separators {
            if let range = trimmed.range(of: separator), range.lowerBound < (best?.lowerBound ?? trimmed.endIndex) { best = range }
        }
        guard let best else { return nil }
        let prefix = trimmed[..<best.lowerBound].trimmingCharacters(in: .whitespaces)
        let rest = trimmed[best.upperBound...].trimmingCharacters(in: .whitespaces)
        return valid(prefix, rest) ? (prefix, rest) : nil
    }

    private static func valid(_ prefix: String, _ rest: String) -> Bool {
        !prefix.isEmpty && prefix.count <= 24 && !rest.isEmpty
    }

    /// Groups categories by prefix, keeping the provider's order: a group sits where its first member was.
    /// Prefixes shared by fewer than `minGroupSize` categories stay as loose entries with their full names.
    public static func group(_ categories: [(name: String, count: Int)], minGroupSize: Int = 3) -> [CategoryGroup] {
        let splits = categories.map { split($0.name) }
        var members: [String: Int] = [:]
        for case let (prefix, _)? in splits { members[SearchText.fold(prefix), default: 0] += 1 }

        var order: [String] = []
        var groups: [String: (title: String?, entries: [CategoryEntry])] = [:]
        for (category, parts) in zip(categories, splits) {
            if let (prefix, rest) = parts, members[SearchText.fold(prefix), default: 0] >= minGroupSize {
                let id = "g." + SearchText.fold(prefix)
                if groups[id] == nil {
                    order.append(id)
                    groups[id] = (prefix, [])
                }
                groups[id]!.entries.append(CategoryEntry(name: category.name, title: rest, count: category.count))
            } else {
                let id = "c." + category.name
                guard groups[id] == nil else { continue }
                order.append(id)
                groups[id] = (nil, [CategoryEntry(name: category.name, count: category.count)])
            }
        }
        var result = order.map { CategoryGroup(id: $0, title: groups[$0]!.title, entries: groups[$0]!.entries) }
        // A prefix every category shares ("Filmler | …") only adds a level: list its members directly.
        if result.count == 1, result[0].title != nil {
            result = result[0].entries.map { CategoryGroup(id: "c." + $0.name, title: nil, entries: [$0]) }
        }
        return result
    }

    /// Categories whose full name contains the query, in list order.
    public static func filter(_ groups: [CategoryGroup], query: String) -> [CategoryEntry] {
        let folded = SearchText.fold(query.trimmingCharacters(in: .whitespaces))
        return groups.flatMap(\.entries).filter { SearchText.matches($0.searchKey, folded) }
    }
}
