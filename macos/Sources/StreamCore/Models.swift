import Foundation

public enum ContentType: String, Codable, Sendable, CaseIterable {
    case live
    case movie
    case series
}

/// A single playable entry from an M3U playlist.
///
/// Memory matters here: provider lists reach several hundred thousand entries. URLs are therefore kept
/// as strings (a Foundation `URL` costs ~300 bytes) and built on demand, and the rarely set fields live
/// in a shared side box so the struct itself stays small.
public struct PlaylistItem: Identifiable, Hashable, Codable, Sendable {
    /// Unique within a playlist. Built from the stream URL so it stays stable across refreshes.
    public var id: String
    public var name: String
    public private(set) var urlString: String
    public private(set) var logoString: String?
    public var group: String
    public var duration: Int
    public var type: ContentType

    // Filled for `.series` items.
    public var seriesName: String?
    public var season: Int?
    public var episode: Int?

    // Sorting metadata.
    /// When the provider added the entry (Unix seconds; Xtream `added`).
    public var added: Int?
    /// Release year (from the provider, else parsed from a "(2019)"-style title).
    public var year: Int?
    public var rating: Double?

    /// Normalized name for fast search (see `SearchText`); computed once, not persisted.
    public private(set) var searchKey: String

    private var extras: Extras?

    final class Extras: Hashable, Sendable {
        let tvgID: String?, tvgName: String?, userAgent: String?, referrer: String?

        init?(tvgID: String?, tvgName: String?, userAgent: String?, referrer: String?) {
            guard tvgID != nil || tvgName != nil || userAgent != nil || referrer != nil else { return nil }
            self.tvgID = tvgID
            self.tvgName = tvgName
            self.userAgent = userAgent
            self.referrer = referrer
        }

        static func == (a: Extras, b: Extras) -> Bool {
            a.tvgID == b.tvgID && a.tvgName == b.tvgName && a.userAgent == b.userAgent && a.referrer == b.referrer
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(tvgID)
            hasher.combine(userAgent)
        }
    }

    public var url: URL { URL(string: urlString) ?? URL(fileURLWithPath: urlString) }
    public var logo: URL? { logoString.flatMap { URL(string: $0) } }
    public var tvgID: String? { extras?.tvgID }
    public var tvgName: String? { extras?.tvgName }
    public var userAgent: String? { extras?.userAgent }
    public var referrer: String? { extras?.referrer }

    enum CodingKeys: String, CodingKey {
        case id, name, url, logo, group, tvgID, tvgName, duration, userAgent, referrer, type, seriesName, season, episode, added, year, rating
    }

    public init(
        id: String,
        name: String,
        url: URL,
        logo: URL? = nil,
        group: String = "",
        tvgID: String? = nil,
        tvgName: String? = nil,
        duration: Int = -1,
        userAgent: String? = nil,
        referrer: String? = nil,
        type: ContentType = .live,
        seriesName: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        added: Int? = nil,
        year: Int? = nil,
        rating: Double? = nil
    ) {
        let urlString = url.absoluteString
        // Share the id's storage with the URL string in the common case.
        self.id = id == urlString ? urlString : id
        self.name = name
        self.urlString = urlString
        self.logoString = logo?.absoluteString
        self.group = group
        self.duration = duration
        self.type = type
        self.seriesName = seriesName
        self.season = season
        self.episode = episode
        self.added = added
        self.year = year ?? releaseYear(in: name)
        self.rating = rating
        self.searchKey = SearchText.fold(name)
        self.extras = Extras(tvgID: tvgID, tvgName: tvgName, userAgent: userAgent, referrer: referrer)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            name: try c.decode(String.self, forKey: .name),
            url: try c.decode(URL.self, forKey: .url),
            logo: try c.decodeIfPresent(URL.self, forKey: .logo),
            group: try c.decodeIfPresent(String.self, forKey: .group) ?? "",
            tvgID: try c.decodeIfPresent(String.self, forKey: .tvgID),
            tvgName: try c.decodeIfPresent(String.self, forKey: .tvgName),
            duration: try c.decodeIfPresent(Int.self, forKey: .duration) ?? -1,
            userAgent: try c.decodeIfPresent(String.self, forKey: .userAgent),
            referrer: try c.decodeIfPresent(String.self, forKey: .referrer),
            type: try c.decodeIfPresent(ContentType.self, forKey: .type) ?? .live,
            seriesName: try c.decodeIfPresent(String.self, forKey: .seriesName),
            season: try c.decodeIfPresent(Int.self, forKey: .season),
            episode: try c.decodeIfPresent(Int.self, forKey: .episode),
            added: try c.decodeIfPresent(Int.self, forKey: .added),
            year: try c.decodeIfPresent(Int.self, forKey: .year),
            rating: try c.decodeIfPresent(Double.self, forKey: .rating)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(urlString, forKey: .url)
        try c.encodeIfPresent(logoString, forKey: .logo)
        try c.encode(group, forKey: .group)
        try c.encodeIfPresent(tvgID, forKey: .tvgID)
        try c.encodeIfPresent(tvgName, forKey: .tvgName)
        try c.encode(duration, forKey: .duration)
        try c.encodeIfPresent(userAgent, forKey: .userAgent)
        try c.encodeIfPresent(referrer, forKey: .referrer)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(seriesName, forKey: .seriesName)
        try c.encodeIfPresent(season, forKey: .season)
        try c.encodeIfPresent(episode, forKey: .episode)
        try c.encodeIfPresent(added, forKey: .added)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(rating, forKey: .rating)
    }

    /// Key used for favorites / history / resume positions.
    public var stateKey: String { urlString }
}

public struct Playlist: Sendable {
    public var items: [PlaylistItem]
    /// EPG (XMLTV) URL announced in the `#EXTM3U` header, if any.
    public var epgURL: URL?

    public init(items: [PlaylistItem], epgURL: URL? = nil) {
        self.items = items
        self.epgURL = epgURL
    }
}

public struct Category: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    /// A slice of the library's flat list (shares its storage — no per-category copy).
    public var items: ArraySlice<PlaylistItem>

    public init(name: String, items: ArraySlice<PlaylistItem>) {
        self.name = name
        self.items = items
    }
}

public struct Season: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    public var number: Int
    public var episodes: [PlaylistItem]
}

public struct Series: Identifiable, Hashable, Sendable {
    public var id: String { xtreamID.map { "xtream:\($0)" } ?? group + "\u{1F}" + name }
    public var name: String
    public var group: String
    public var logo: URL?
    /// Empty for Xtream series until their episodes are fetched (see `needsEpisodes`).
    public var seasons: [Season]
    public var xtreamID: Int?
    public var plot: String?
    public var rating: String?
    /// Wide artwork for detail pages / hero banners (Xtream `backdrop_path`).
    public var backdrop: URL?
    public var genre: String?
    public var year: String?
    public var cast: String?
    /// Last modified / added on the panel (Unix seconds), for sorting.
    public var added: Int?
    public private(set) var searchKey: String

    public init(name: String, group: String, logo: URL? = nil, seasons: [Season], xtreamID: Int? = nil,
                plot: String? = nil, rating: String? = nil, backdrop: URL? = nil, genre: String? = nil,
                year: String? = nil, cast: String? = nil, added: Int? = nil) {
        self.name = name
        self.group = group
        self.logo = logo
        self.seasons = seasons
        self.xtreamID = xtreamID
        self.plot = plot
        self.rating = rating
        self.backdrop = backdrop
        self.genre = genre
        self.year = year
        self.cast = cast
        self.added = added
        self.searchKey = SearchText.fold(name)
    }

    public var needsEpisodes: Bool { xtreamID != nil && seasons.isEmpty }

    public var episodeCount: Int { seasons.reduce(0) { $0 + $1.episodes.count } }
    public var allEpisodes: [PlaylistItem] { seasons.flatMap(\.episodes) }
}

/// Extra movie metadata fetched on demand for detail pages (Xtream `get_vod_info`).
public struct MovieInfo: Hashable, Sendable {
    public var plot: String?
    public var genre: String?
    public var year: String?
    public var durationText: String?
    public var rating: String?
    public var cast: String?
    public var director: String?
    public var backdrop: URL?
    public var poster: URL?

    public init(plot: String? = nil, genre: String? = nil, year: String? = nil, durationText: String? = nil,
                rating: String? = nil, cast: String? = nil, director: String? = nil, backdrop: URL? = nil, poster: URL? = nil) {
        self.plot = plot
        self.genre = genre
        self.year = year
        self.durationText = durationText
        self.rating = rating
        self.cast = cast
        self.director = director
        self.backdrop = backdrop
        self.poster = poster
    }
}

public struct SeriesCategory: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var series: [Series]
}

/// Case-, accent- and Turkish-dotless-i–insensitive substring search over precomputed keys.
/// Searching 150k titles per keystroke with `range(of:options:)` took ~230 ms; this takes a few ms.
public enum SearchText {
    public static func fold(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) {
            // ASCII fast path.
            return String(decoding: text.utf8.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0 }, as: UTF8.self)
        }
        // Compatibility mapping turns decorative forms providers use ("ʰᵈ", "ＨＤ", "①") into plain letters.
        return text.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "ı", with: "i")
            .replacingOccurrences(of: "İ", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// `foldedQuery` must come from `fold(_:)`.
    public static func matches(_ key: String, _ foldedQuery: String) -> Bool {
        if foldedQuery.isEmpty { return true }
        var key = key, query = foldedQuery
        return key.withUTF8 { k in
            query.withUTF8 { q in
                k.count >= q.count && memmem(k.baseAddress, k.count, q.baseAddress, q.count) != nil
            }
        }
    }
}
