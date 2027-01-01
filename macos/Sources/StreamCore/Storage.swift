import Foundation

/// A playlist the user added — either a remote M3U URL or a local file.
public struct PlaylistSource: Identifiable, Codable, Hashable, Sendable {
    public enum Location: Codable, Hashable, Sendable {
        case remote(URL)
        case file(URL)
        case xtream(XtreamCredentials)
    }

    public var id: UUID
    public var name: String
    public var location: Location
    public var userAgent: String?
    public var lastUpdated: Date?
    /// XMLTV guide entered by hand; otherwise the list's or the panel's own guide is used.
    public var epgURL: URL?
    /// Hours added to the guide's times.
    public var epgShift: Double?
    /// Last known Xtream account details (expiry, connections), for display.
    public var account: XtreamAccount?

    public init(id: UUID = UUID(), name: String, location: Location, userAgent: String? = nil, lastUpdated: Date? = nil) {
        self.id = id
        self.name = name
        self.location = location
        self.userAgent = userAgent
        self.lastUpdated = lastUpdated
    }
}

public struct HistoryEntry: Codable, Hashable, Sendable {
    public var item: PlaylistItem
    public var watchedAt: Date
    /// True once the item was played to the end (> 95 %); nil while unfinished. Optional for old files,
    /// and older app versions simply ignore it.
    public var finished: Bool? = nil
}

/// Per-playlist user state: favorites, watch history and resume positions.
public struct UserState: Codable, Sendable {
    public var favorites: [String: PlaylistItem] = [:]  // keyed by stateKey
    public var history: [HistoryEntry] = []              // most recent first
    public var resumePositions: [String: Double] = [:]   // stateKey -> seconds
    /// Known durations of items with a resume position (progress bars in widgets); optional for old files.
    public var durations: [String: Double]? = nil
    /// When each movie / episode was last played to the end (full progress bars); optional for old files.
    public var watched: [String: Date]? = nil

    public init() {}

    public func isFavorite(_ item: PlaylistItem) -> Bool { favorites[item.stateKey] != nil }

    public mutating func toggleFavorite(_ item: PlaylistItem) {
        if favorites.removeValue(forKey: item.stateKey) == nil { favorites[item.stateKey] = item }
    }

    public mutating func recordWatched(_ item: PlaylistItem, at date: Date = Date(), limit: Int = 100) {
        history.removeAll { $0.item.stateKey == item.stateKey }
        history.insert(HistoryEntry(item: item, watchedAt: date), at: 0)
        if history.count > limit { history.removeLast(history.count - limit) }
    }

    /// Marks an item as watched to the end. Kept apart from the history, which is short and shared with live channels.
    mutating func markWatched(_ key: String, at date: Date = Date(), limit: Int = 1000) {
        var all = watched ?? [:]
        all[key] = max(date, all[key] ?? .distantPast)
        if all.count > limit {
            for (old, _) in all.sorted(by: { $0.value < $1.value }).prefix(all.count - limit) { all[old] = nil }
        }
        watched = all
    }

    /// Files from before `watched` existed: take over what the history still knows.
    mutating func migrateWatched() {
        guard watched == nil else { return }
        for entry in history where entry.finished == true { markWatched(entry.item.stateKey, at: entry.watchedAt) }
    }

    /// Stores a resume position, dropping it when the item is (almost) finished; the item is then marked as
    /// watched, which a missing position alone cannot tell (it is also dropped for the first 30 seconds).
    /// Its history entry remembers whether the last viewing was finished.
    public mutating func setResumePosition(_ seconds: Double, duration: Double, for item: PlaylistItem) {
        let finished = duration > 0 && seconds > duration * 0.95
        if let index = history.firstIndex(where: { $0.item.stateKey == item.stateKey }) {
            history[index].finished = finished ? true : nil
        }
        if finished { markWatched(item.stateKey) }
        if seconds < 30 || finished {
            resumePositions.removeValue(forKey: item.stateKey)
            durations?.removeValue(forKey: item.stateKey)
        } else {
            resumePositions[item.stateKey] = seconds
            if duration > 0 { durations = (durations ?? [:]).merging([item.stateKey: duration]) { $1 } }
        }
    }

    /// 0…1 progress of a partly watched item, when its duration is known.
    public func progress(of item: PlaylistItem) -> Double? {
        guard let position = resumePositions[item.stateKey] else { return nil }
        let duration = durations?[item.stateKey] ?? (item.duration > 0 ? Double(item.duration) : 0)
        return duration > 0 ? min(position / duration, 1) : nil
    }

    /// Bar fill for a movie / episode card: how far into it, full once it was watched to the end, nil when
    /// neither. Watching something again shows the new position. A nominal bar stands in until the duration is known.
    public func progressBar(for item: PlaylistItem) -> Double? {
        guard resumePositions[item.stateKey] != nil else { return watched?[item.stateKey] != nil ? 1 : nil }
        return progress(of: item) ?? 0.3
    }
}

/// JSON / file persistence under `~/Library/Application Support/HLS Stream Player`.
public final class Store: @unchecked Sendable {
    public let root: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(root: URL? = nil) {
        if let root {
            self.root = root
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.root = support.appendingPathComponent("HLS Stream Player", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.root.appendingPathComponent("playlists"), withIntermediateDirectories: true)
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    private var sourcesURL: URL { root.appendingPathComponent("sources.json") }
    private func cacheURL(_ id: UUID) -> URL { root.appendingPathComponent("playlists/\(id.uuidString).m3u") }
    private func stateURL(_ id: UUID) -> URL { root.appendingPathComponent("playlists/\(id.uuidString).state.json") }

    public func loadSources() -> [PlaylistSource] {
        guard let data = try? Data(contentsOf: sourcesURL) else { return [] }
        return (try? decoder.decode([PlaylistSource].self, from: data)) ?? []
    }

    public func saveSources(_ sources: [PlaylistSource]) {
        guard let data = try? encoder.encode(sources) else { return }
        try? data.write(to: sourcesURL, options: .atomic)
    }

    public func loadState(for id: UUID) -> UserState {
        guard let data = try? Data(contentsOf: stateURL(id)) else { return UserState() }
        var state = (try? decoder.decode(UserState.self, from: data)) ?? UserState()
        state.migrateWatched()
        return state
    }

    public func saveState(_ state: UserState, for id: UUID) {
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: stateURL(id), options: .atomic)
    }

    private func xtreamDir(_ id: UUID) -> URL { root.appendingPathComponent("playlists/\(id.uuidString).xtream", isDirectory: true) }

    public func cachedPayload(for source: PlaylistSource) -> SourcePayload? {
        switch source.location {
        case .remote, .file:
            return (try? Data(contentsOf: cacheURL(source.id))).map(SourcePayload.m3u)
        case .xtream:
            var responses: [String: Data] = [:]
            for name in XtreamCatalog.endpoints {
                guard let data = try? Data(contentsOf: xtreamDir(source.id).appendingPathComponent("\(name).json")) else { return nil }
                responses[name] = data
            }
            return .xtream(XtreamCatalog(responses: responses))
        }
    }

    public func cache(_ payload: SourcePayload, for id: UUID) {
        switch payload {
        case .m3u(let data):
            try? data.write(to: cacheURL(id), options: .atomic)
        case .xtream(let catalog):
            let dir = xtreamDir(id)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for (name, data) in catalog.responses {
                try? data.write(to: dir.appendingPathComponent("\(name).json"), options: .atomic)
            }
        }
    }

    public func removeAll(for id: UUID) {
        try? FileManager.default.removeItem(at: cacheURL(id))
        try? FileManager.default.removeItem(at: stateURL(id))
        try? FileManager.default.removeItem(at: xtreamDir(id))
        try? FileManager.default.removeItem(at: guideURL(id))
    }

    private func guideURL(_ id: UUID) -> URL { root.appendingPathComponent("playlists/\(id.uuidString).guide") }

    public func loadGuide(for id: UUID) -> CachedGuide? {
        (try? Data(contentsOf: guideURL(id))).flatMap { try? PropertyListDecoder().decode(CachedGuide.self, from: $0) }
    }

    public func saveGuide(_ guide: CachedGuide, for id: UUID) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? encoder.encode(guide).write(to: guideURL(id), options: .atomic)
    }
}

/// A downloaded XMLTV guide, kept next to the playlist it belongs to.
public struct CachedGuide: Codable, Sendable {
    public var url: URL
    public var at: Date
    public var data: GuideData

    public init(url: URL, at: Date, data: GuideData) {
        self.url = url
        self.at = at
        self.data = data
    }
}

/// Downloaded content of a source, in the form it is cached on disk.
public enum SourcePayload: Sendable {
    case m3u(Data)
    case xtream(XtreamCatalog)
}

public enum PlaylistLoader {
    /// Many panels reject requests without a player-like user agent.
    public static let defaultUserAgent = "VLC/3.0.20 LibVLC/3.0.20"

    public static func fetch(_ source: PlaylistSource) async throws -> SourcePayload {
        switch source.location {
        case .file(let url):
            return .m3u(try Data(contentsOf: url))
        case .remote(let url):
            var request = URLRequest(url: url, timeoutInterval: 120)
            request.setValue(source.userAgent ?? defaultUserAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: String(localized: "Sunucu HTTP \(http.statusCode) döndürdü.")])
            }
            return .m3u(data)
        case .xtream(let credentials):
            return .xtream(try await XtreamClient(credentials: credentials, userAgent: source.userAgent).fetchCatalog())
        }
    }

    /// Parses a payload into a library. CPU heavy for large lists — call off the main thread.
    public static func makeLibrary(_ payload: SourcePayload, source: PlaylistSource) throws -> MediaLibrary {
        switch (payload, source.location) {
        case (.xtream(let catalog), .xtream(let credentials)):
            return try XtreamClient(credentials: credentials, userAgent: source.userAgent).makeLibrary(from: catalog)
        case (.m3u(let data), _):
            return MediaLibrary(playlist: try M3UParser.parse(data: data, baseURL: baseURL(for: source)))
        default:
            throw M3UParserError.unreadable
        }
    }

    public static func account(in payload: SourcePayload) -> XtreamAccount? {
        guard case .xtream(let catalog) = payload, let data = catalog.responses["account"] else { return nil }
        return try? XtreamClient.parseAccount(data)
    }

    static func baseURL(for source: PlaylistSource) -> URL? {
        switch source.location {
        case .file(let url): url.deletingLastPathComponent()
        case .remote(let url): url
        case .xtream(let credentials): credentials.server
        }
    }
}
