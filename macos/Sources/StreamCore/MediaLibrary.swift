import Foundation

/// A playlist organised into the three sections the UI shows: live TV, movies and series.
public struct MediaLibrary: Sendable {
    public var live: [Category]
    public var movies: [Category]
    public var series: [SeriesCategory]
    public var epgURL: URL?
    public var itemCount: Int

    // Flattened views for the "All" category, computed once.
    public var allLive: [PlaylistItem]
    public var allMovies: [PlaylistItem]
    public var allSeries: [Series]

    public static let uncategorized = String(localized: "Diğer")

    /// Builds a library from already-grouped content (used by the Xtream API path).
    public init(live: [(String, [PlaylistItem])], movies: [(String, [PlaylistItem])], series: [(String, [Series])], epgURL: URL?) {
        (allLive, self.live) = Self.flatten(live)
        (allMovies, self.movies) = Self.flatten(movies)
        self.series = series.map { SeriesCategory(name: $0.0, series: $0.1) }
        self.epgURL = epgURL
        allSeries = self.series.flatMap(\.series)
        itemCount = allLive.count + allMovies.count + allSeries.count
    }

    public init(playlist: Playlist) {
        var liveGroups = OrderedGroups<PlaylistItem>()
        var movieGroups = OrderedGroups<PlaylistItem>()
        var seriesGroups = OrderedGroups<PlaylistItem>()

        for item in playlist.items {
            let group = item.group.isEmpty ? Self.uncategorized : item.group
            switch item.type {
            case .live: liveGroups.append(item, to: group)
            case .movie: movieGroups.append(item, to: group)
            case .series: seriesGroups.append(item, to: group)
            }
        }

        (allLive, live) = Self.flatten(liveGroups.map { ($0, $1) })
        (allMovies, movies) = Self.flatten(movieGroups.map { ($0, $1) })
        series = seriesGroups.map { SeriesCategory(name: $0, series: Self.groupSeries($1, group: $0)) }
        allSeries = series.flatMap(\.series)
        epgURL = playlist.epgURL
        itemCount = playlist.items.count
    }

    /// One contiguous array per section; categories are slices of it, so "All" costs no extra copy.
    static func flatten(_ groups: [(String, [PlaylistItem])]) -> ([PlaylistItem], [Category]) {
        var all: [PlaylistItem] = []
        all.reserveCapacity(groups.reduce(0) { $0 + $1.1.count })
        var ranges: [(String, Range<Int>)] = []
        for (name, items) in groups {
            let start = all.count
            all.append(contentsOf: items)
            ranges.append((name, start..<all.count))
        }
        return (all, ranges.map { Category(name: $0.0, items: all[$0.1]) })
    }

    public func series(named name: String, group: String) -> Series? {
        series.first { $0.name == group }?.series.first { $0.name == name }
    }

    /// The show an episode belongs to (Xtream shows come without seasons until they are fetched).
    public func series(containing episode: PlaylistItem) -> Series? {
        guard episode.type == .series, let name = episode.seriesName else { return nil }
        return series(named: name, group: episode.group.isEmpty ? Self.uncategorized : episode.group)
    }

    /// The season an episode belongs to, so playback can continue with the next episode.
    public func season(containing episode: PlaylistItem) -> Season? {
        series(containing: episode)?.seasons.first { $0.episodes.contains { $0.stateKey == episode.stateKey } }
    }

    /// Groups episodes by series name (keeping playlist order), then by season, sorted by episode number.
    static func groupSeries(_ episodes: [PlaylistItem], group: String) -> [Series] {
        var bySeries = OrderedGroups<PlaylistItem>()
        for episode in episodes {
            bySeries.append(episode, to: episode.seriesName ?? episode.name)
        }
        return bySeries.map { name, items in
            var seasons: [Int: [PlaylistItem]] = [:]
            for item in items { seasons[item.season ?? 1, default: []].append(item) }
            let sortedSeasons = seasons.keys.sorted().map { number in
                Season(number: number, episodes: seasons[number]!.enumerated().sorted { a, b in
                    // Episodes without a number keep their playlist order.
                    let ea = a.element.episode ?? Int.max, eb = b.element.episode ?? Int.max
                    return ea == eb ? a.offset < b.offset : ea < eb
                }.map(\.element))
            }
            let logo = items.first { $0.logo != nil }?.logo
            return Series(name: name, group: group, logo: logo, seasons: sortedSeasons)
        }
    }
}

/// Insertion-ordered dictionary of arrays — keeps groups in the order the provider listed them.
struct OrderedGroups<Element> {
    private var keys: [String] = []
    private var values: [String: [Element]] = [:]

    mutating func append(_ element: Element, to key: String) {
        if values[key] == nil {
            keys.append(key)
            values[key] = [element]
        } else {
            values[key]!.append(element)
        }
    }

    func map<T>(_ transform: (String, [Element]) -> T) -> [T] {
        keys.map { transform($0, values[$0]!) }
    }
}
