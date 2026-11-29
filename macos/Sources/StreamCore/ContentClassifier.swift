import Foundation

/// Decides whether an entry is a live channel, a movie or a series episode.
///
/// M3U has no standard field for this, so we combine the signals providers actually use:
/// Xtream Codes URL layout (`/live/`, `/movie/`, `/series/`), episode markers in the title
/// (`S01E02`, `1x02`, `Sezon 1 Bölüm 2`), group-title keywords and file extensions.
public enum ContentClassifier {
    static let vodExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "wmv", "flv", "m4v", "webm", "mpg", "mpeg", "divx", "3gp"]

    static let seriesKeywords = ["series", "serie", "séries", "dizi", "tv show", "tvshow", "shows", "season", "sezon", "temporada", "staffel"]
    static let movieKeywords = ["movie", "film", "vod", "cinema", "sinema", "pelicula", "película", "kino", "4k uhd movies", "box office"]

    /// Memoizes per-group work across a whole playlist (groups repeat thousands of times).
    public struct Context {
        var groupTypes: [String: ContentType?] = [:]
        var internedGroups: [String: String] = [:]
        public init() {}
    }

    public static func classify(_ item: inout PlaylistItem) {
        var context = Context()
        classify(&item, context: &context)
    }

    public static func classify(_ item: inout PlaylistItem, context: inout Context) {
        classify(&item, url: item.url, context: &context)
    }

    public static func classify(_ item: inout PlaylistItem, url: URL, context: inout Context) {
        // Xtream-style paths decide the type outright; only parse episode markers when they matter.
        let path = url.path.lowercased()
        let decidedByPath = path.contains("/movie/") || path.contains("/movies/") || path.contains("/live/")
        let info = decidedByPath ? nil : EpisodeInfo.parse(item.name)
        let type = detectType(name: item.name, group: item.group, url: url, duration: item.duration,
                              episode: info, context: &context)
        item.type = type
        if type == .series {
            item.seriesName = info?.seriesName ?? item.name
            item.season = info?.season ?? 1
            item.episode = info?.episode
        }
    }

    public static func detectType(name: String, group: String, url: URL, duration: Int) -> ContentType {
        var context = Context()
        return detectType(name: name, group: group, url: url, duration: duration, episode: EpisodeInfo.parse(name), context: &context)
    }

    static func detectType(name: String, group: String, url: URL, duration: Int, episode: EpisodeInfo?,
                           context: inout Context) -> ContentType {
        let path = url.path.lowercased()
        if path.contains("/series/") { return .series }
        if path.contains("/movie/") || path.contains("/movies/") { return .movie }
        if path.contains("/live/") { return .live }

        if episode != nil { return .series }

        let ext = url.pathExtension.lowercased()
        // Raw MPEG-TS is practically always a live channel, even in groups like "Sinema".
        if ext != "ts" {
            let groupType: ContentType?
            if let cached = context.groupTypes[group] {
                groupType = cached
            } else {
                let groupLower = group.lowercased()
                groupType = containsKeyword(groupLower, seriesKeywords) ? .series : containsKeyword(groupLower, movieKeywords) ? .movie : nil
                context.groupTypes[group] = groupType
            }
            if let groupType { return groupType }
        }

        if vodExtensions.contains(ext) { return .movie }
        if duration > 0 { return .movie }
        return .live
    }

    private static func containsKeyword(_ text: String, _ keywords: [String]) -> Bool {
        guard !text.isEmpty else { return false }
        return keywords.contains { keyword in
            // Word-boundary match so e.g. "Filmbox" (a live channel group) is not a movie group.
            guard let range = text.range(of: keyword) else { return false }
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            let boundaryBefore = before.map { !$0.isLetter } ?? true
            let boundaryAfter = after.map { !$0.isLetter || $0 == "s" || $0 == "l" || $0 == "e" } ?? true
            return boundaryBefore && boundaryAfter
        }
    }
}

/// Season / episode markers embedded in a title.
public struct EpisodeInfo: Equatable, Sendable {
    public var seriesName: String
    public var season: Int
    public var episode: Int

    private static let patterns: [NSRegularExpression] = [
        // "Show S01E02", "Show S01 E02", "Show - S1.E2"
        #"^(.*?)[\s._\-|:]*\bS(\d{1,3})[\s._\-]*E(\d{1,4})\b"#,
        // "Show 1x02"
        #"^(.*?)[\s._\-|:]*\b(\d{1,2})x(\d{1,3})\b"#,
        // "Show Sezon 1 Bölüm 2", "Show Season 1 Episode 2"
        #"^(.*?)[\s._\-|:]*\b(?:Sezon|Season|Temporada|Staffel)\s*(\d{1,3})[\s._\-,]*(?:Bölüm|Bolum|Episode|Ep\.?|Episodio|Folge)\s*(\d{1,4})"#,
        // "Show 1. Sezon 2. Bölüm"
        #"^(.*?)[\s._\-|:]*\b(\d{1,3})\.\s*Sezon[\s._\-,]*(\d{1,4})\.\s*Bölüm"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    public static func parse(_ title: String) -> EpisodeInfo? {
        // Every pattern needs a digit; skipping the regexes for digit-free names is a large win on big lists.
        guard title.utf8.contains(where: { $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        if let fast = parseSxxExx(title) { return fast }

        // Only run the regexes that can possibly match this title.
        let lower = title.lowercased()
        var candidates: [NSRegularExpression] = []
        if lower.contains("x") { candidates.append(patterns[1]) }
        if lower.contains("sezon") || lower.contains("season") || lower.contains("temporada") || lower.contains("staffel") {
            candidates.append(contentsOf: patterns[2...])
        }
        guard !candidates.isEmpty else { return nil }

        let range = NSRange(title.startIndex..., in: title)
        for regex in candidates {
            guard let match = regex.firstMatch(in: title, range: range),
                  let nameRange = Range(match.range(at: 1), in: title),
                  let seasonRange = Range(match.range(at: 2), in: title),
                  let episodeRange = Range(match.range(at: 3), in: title),
                  let season = Int(title[seasonRange]),
                  let episode = Int(title[episodeRange])
            else { continue }

            var name = String(title[nameRange])
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " -_.|:").union(.whitespaces))
            if name.isEmpty { name = title }
            return EpisodeInfo(seriesName: name, season: season, episode: episode)
        }
        return nil
    }

    /// Hand-rolled matcher for the dominant "S01E02" / "S1 E2" / "s01.e02" form (same rules as the first
    /// regex); several times faster than NSRegularExpression on large playlists.
    static func parseSxxExx(_ title: String) -> EpisodeInfo? {
        let u = Array(title.utf8)
        func isAlnum(_ b: UInt8) -> Bool { (b >= 0x30 && b <= 0x39) || (b | 0x20 >= 0x61 && b | 0x20 <= 0x7A) || b == 0x5F || b >= 0x80 }
        func isDigit(_ b: UInt8) -> Bool { b >= 0x30 && b <= 0x39 }
        func isSep(_ b: UInt8) -> Bool { b == 0x20 || b == 0x2E || b == 0x5F || b == 0x2D }

        var i = 0
        while i < u.count {
            defer { i += 1 }
            guard u[i] | 0x20 == 0x73, i == 0 || !isAlnum(u[i - 1]) else { continue }  // 's' at word start
            var j = i + 1, season = 0, digits = 0
            while j < u.count, isDigit(u[j]), digits < 3 { season = season * 10 + Int(u[j] - 0x30); j += 1; digits += 1 }
            guard digits > 0, j == u.count || !isDigit(u[j]) else { continue }
            while j < u.count, isSep(u[j]) { j += 1 }
            guard j < u.count, u[j] | 0x20 == 0x65 else { continue }  // 'e'
            j += 1
            var episode = 0
            digits = 0
            while j < u.count, isDigit(u[j]), digits < 4 { episode = episode * 10 + Int(u[j] - 0x30); j += 1; digits += 1 }
            guard digits > 0, j == u.count || !isAlnum(u[j]) else { continue }

            var name = String(decoding: u[0..<i], as: UTF8.self)
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " -_.|:").union(.whitespaces))
            return EpisodeInfo(seriesName: name.isEmpty ? title : name, season: season, episode: episode)
        }
        return nil
    }
}
