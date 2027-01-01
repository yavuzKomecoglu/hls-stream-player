import Foundation
import StreamCore
import Observation

enum LibrarySection: String, Hashable, CaseIterable, Identifiable {
    case home, live, movies, series, favorites, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: String(localized: "Ana Sayfa")
        case .live: String(localized: "Canlı TV")
        case .movies: String(localized: "Filmler")
        case .series: String(localized: "Diziler")
        case .favorites: String(localized: "Favoriler")
        case .history: String(localized: "Son İzlenenler")
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .live: "dot.radiowaves.left.and.right"
        case .movies: "film"
        case .series: "tv"
        case .favorites: "star"
        case .history: "clock.arrow.circlepath"
        }
    }
}

@MainActor
@Observable
final class AppModel {
    enum LoadState: Equatable {
        case idle
        case loading
        case failed(String)
    }

    #if DEBUG
    /// `HSP_DATA_DIR` keeps test runs (mock panels) away from the real playlists.
    private let store = Store(root: ProcessInfo.processInfo.environment["HSP_DATA_DIR"].map { URL(fileURLWithPath: $0) })
    #else
    private let store = Store()
    #endif

    private(set) var sources: [PlaylistSource] = []
    var selectedSourceID: UUID? {
        didSet {
            guard selectedSourceID != oldValue else { return }
            UserDefaults.standard.set(selectedSourceID?.uuidString, forKey: "selectedSourceID")
            Task { await loadSelectedSource() }
        }
    }

    private(set) var library: MediaLibrary? { didSet { categoryGroupCache = [:] } }

    // Category browser state, per playlist and section (see CategoryState.swift).
    var pinnedCategories = UserDefaults.standard.dictionary(forKey: "categories.pinned") as? [String: [String]] ?? [:] {
        didSet { UserDefaults.standard.set(pinnedCategories, forKey: "categories.pinned") }
    }
    var recentCategories = UserDefaults.standard.dictionary(forKey: "categories.recent") as? [String: [String]] ?? [:] {
        didSet { UserDefaults.standard.set(recentCategories, forKey: "categories.recent") }
    }
    var selectedCategories = UserDefaults.standard.dictionary(forKey: "categories.selected") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(selectedCategories, forKey: "categories.selected") }
    }
    var expandedCategoryGroups: [String: Set<String>] = [:]
    @ObservationIgnored var categoryGroupCache: [LibrarySection: CategoryIndex] = [:]
    /// Content search runs over every category of the section (true) or only the selected one.
    var searchAllCategories = false

    // Category sort orders, remembered per section.
    var liveSort = AppModel.storedSort("sort.live") { didSet { UserDefaults.standard.set(liveSort.rawValue, forKey: "sort.live") } }
    var movieSort = AppModel.storedSort("sort.movies") { didSet { UserDefaults.standard.set(movieSort.rawValue, forKey: "sort.movies") } }
    var seriesSort = AppModel.storedSort("sort.series") { didSet { UserDefaults.standard.set(seriesSort.rawValue, forKey: "sort.series") } }

    nonisolated private static func storedSort(_ key: String) -> ContentSort {
        UserDefaults.standard.string(forKey: key).flatMap(ContentSort.init(rawValue:)) ?? .provider
    }
    private(set) var loadState: LoadState = .idle
    private(set) var userState = UserState()

    var selectedSource: PlaylistSource? { sources.first { $0.id == selectedSourceID } }

    init() {
        sources = store.loadSources()
        let saved = UserDefaults.standard.string(forKey: "selectedSourceID").flatMap(UUID.init)
        selectedSourceID = sources.first { $0.id == saved }?.id ?? sources.first?.id
        Task { await loadSelectedSource() }
    }

    // MARK: Sources

    func addSource(_ source: PlaylistSource) async throws {
        // Validate before saving so the user gets the error in the add sheet.
        var source = source
        if case .xtream(let credentials) = source.location {
            let client = try await XtreamClient(credentials: credentials, userAgent: source.userAgent).resolvingScheme()
            source.location = .xtream(client.credentials)
        }
        let payload = try await PlaylistLoader.fetch(source)
        _ = try await Self.buildLibrary(payload, source: source)
        source.lastUpdated = Date()
        source.account = PlaylistLoader.account(in: payload)
        store.cache(payload, for: source.id)
        sources.append(source)
        store.saveSources(sources)
        selectedSourceID = source.id
    }

    func removeSource(_ source: PlaylistSource) {
        sources.removeAll { $0.id == source.id }
        store.saveSources(sources)
        store.removeAll(for: source.id)
        if selectedSourceID == source.id {
            library = nil
            selectedSourceID = sources.first?.id
        }
    }

    func renameSource(_ source: PlaylistSource, to name: String) {
        guard let index = sources.firstIndex(where: { $0.id == source.id }) else { return }
        sources[index].name = name
        store.saveSources(sources)
    }

    /// Loads the selected playlist from cache (fast), refreshing from the network when the cache is
    /// missing or older than a day.
    func loadSelectedSource() async {
        guard let source = selectedSource else {
            library = nil
            loadState = .idle
            return
        }
        guard loadingSourceID != source.id else { return }
        loadingSourceID = source.id
        defer { if loadingSourceID == source.id { loadingSourceID = nil } }

        userState = store.loadState(for: source.id)
        library = nil
        loadState = .loading

        seriesInfoCache = [:]
        if let cached = store.cachedPayload(for: source),
           let lib = try? await Self.buildLibrary(cached, source: source) {
            guard selectedSourceID == source.id else { return }
            library = lib
            loadState = .idle
        }

        let stale = source.lastUpdated.map { Date().timeIntervalSince($0) > 24 * 3600 } ?? true
        if library == nil || stale {
            await refresh(source)
        }
    }

    @ObservationIgnored private var loadingSourceID: UUID?

    func refresh(_ source: PlaylistSource? = nil) async {
        guard let source = source ?? selectedSource else { return }
        loadState = .loading
        do {
            let payload = try await PlaylistLoader.fetch(source)
            let lib = try await Self.buildLibrary(payload, source: source)
            store.cache(payload, for: source.id)
            if let index = sources.firstIndex(where: { $0.id == source.id }) {
                sources[index].lastUpdated = Date()
                sources[index].account = PlaylistLoader.account(in: payload) ?? sources[index].account
                store.saveSources(sources)
            }
            if selectedSourceID == source.id { library = lib }
            loadState = .idle
        } catch {
            // Keep showing the cached library if we have one.
            loadState = library == nil ? .failed(error.localizedDescription) : .idle
        }
    }

    nonisolated private static func buildLibrary(_ payload: SourcePayload, source: PlaylistSource) async throws -> MediaLibrary {
        try await Task.detached(priority: .userInitiated) {
            try PlaylistLoader.makeLibrary(payload, source: source)
        }.value
    }

    // MARK: Xtream series episodes

    /// Xtream series lists come without episodes; they are fetched when a series is opened.
    @ObservationIgnored private var seriesInfoCache: [Int: Series] = [:]

    func loadEpisodes(for series: Series) async throws -> Series {
        guard series.needsEpisodes, let id = series.xtreamID else { return series }
        if let cached = seriesInfoCache[id] { return cached }
        guard case .xtream(let credentials) = selectedSource?.location else { return series }
        let loaded = try await XtreamClient(credentials: credentials, userAgent: selectedSource?.userAgent).fetchSeriesInfo(series)
        seriesInfoCache[id] = loaded
        return loaded
    }

    /// The season an episode belongs to (so playback can continue with the next episode).
    func season(containing episode: PlaylistItem) -> Season? {
        seasons(of: episode).first { $0.episodes.contains { $0.stateKey == episode.stateKey } }
    }

    /// All seasons of the show an episode belongs to; empty while they are not known (see `loadSeasons`).
    func seasons(of episode: PlaylistItem) -> [Season] {
        func has(_ show: Series) -> Bool { show.seasons.contains { $0.episodes.contains { $0.stateKey == episode.stateKey } } }
        if let show = library?.series(containing: episode), has(show) { return show.seasons }
        return seriesInfoCache.values.first(where: has)?.seasons ?? []
    }

    /// Like `seasons(of:)`, fetching an Xtream show's episodes first (e.g. an episode opened from "Continue Watching").
    func loadSeasons(of episode: PlaylistItem) async -> [Season] {
        let known = seasons(of: episode)
        guard known.isEmpty, let show = library?.series(containing: episode) else { return known }
        // On failure there is no next episode; playback goes on.
        _ = try? await loadEpisodes(for: show)
        return seasons(of: episode)
    }

    // MARK: User state

    func isFavorite(_ item: PlaylistItem) -> Bool { userState.isFavorite(item) }

    func toggleFavorite(_ item: PlaylistItem) {
        userState.toggleFavorite(item)
        persistState()
    }

    func recordWatched(_ item: PlaylistItem) {
        userState.recordWatched(item)
        persistState()
    }

    func resumePosition(for item: PlaylistItem) -> Double? { userState.resumePositions[item.stateKey] }

    /// Bar fill for a movie / episode: its saved position, or full once watched.
    func progressBar(for item: PlaylistItem) -> Double? { userState.progressBar(for: item) }

    /// Where the viewer left off in a series: the episode label and bar on its card.
    func seriesProgress(for series: Series) -> SeriesProgress? {
        // Xtream series list their episodes once opened; until then the next episode is unknown.
        let episodes = series.needsEpisodes ? series.xtreamID.flatMap { seriesInfoCache[$0] }?.allEpisodes : series.allEpisodes
        return userState.seriesProgress(for: series, episodes: episodes)
    }

    func saveResumePosition(_ seconds: Double, duration: Double, for item: PlaylistItem) {
        guard item.type != .live else { return }
        userState.setResumePosition(seconds, duration: duration, for: item)
        persistState()
    }

    // Series are favorited as a whole via a synthetic item whose URL identifies the show.
    static func favoriteItem(for series: Series) -> PlaylistItem {
        var components = URLComponents()
        components.scheme = "hsp-series"
        components.host = "show"
        components.queryItems = [URLQueryItem(name: "group", value: series.group), URLQueryItem(name: "name", value: series.name)]
        let url = components.url!
        return PlaylistItem(id: url.absoluteString, name: series.name, url: url, logo: series.logo, group: series.group,
                            type: .series, seriesName: series.name)
    }

    func isFavorite(_ series: Series) -> Bool { isFavorite(Self.favoriteItem(for: series)) }
    func toggleFavorite(_ series: Series) { toggleFavorite(Self.favoriteItem(for: series)) }

    var favoriteSeries: [Series] {
        guard let library else { return [] }
        return userState.favorites.values
            .filter { $0.url.scheme == "hsp-series" }
            .compactMap { library.series(named: $0.name, group: $0.group) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func favorites(of type: ContentType) -> [PlaylistItem] {
        userState.favorites.values
            .filter { $0.type == type && $0.url.scheme != "hsp-series" }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Home rows

    /// Movies / episodes with a saved position, most recent first.
    var continueWatching: [PlaylistItem] {
        userState.history.map(\.item).filter { $0.type != .live && userState.resumePositions[$0.stateKey] != nil }
    }

    var recentChannels: [PlaylistItem] {
        userState.history.map(\.item).filter { $0.type == .live }
    }

    // MARK: Movie details

    @ObservationIgnored private var movieInfoCache: [String: MovieInfo] = [:]

    /// Plot, genre, backdrop… for Xtream movies; nil for plain M3U entries.
    func movieInfo(for item: PlaylistItem) async -> MovieInfo? {
        if let cached = movieInfoCache[item.stateKey] { return cached }
        guard case .xtream(let credentials) = selectedSource?.location else { return nil }
        let client = XtreamClient(credentials: credentials, userAgent: selectedSource?.userAgent)
        guard let info = try? await client.fetchMovieInfo(for: item) else { return nil }
        movieInfoCache[item.stateKey] = info
        return info
    }

    /// The list next / previous should walk when an item is started from outside its page (deep links,
    /// Siri, quick search): its channel category, its season, or just the item.
    func queue(for item: PlaylistItem) -> [PlaylistItem] {
        switch item.type {
        case .live:
            if let category = library?.live.first(where: { $0.items.contains { $0.id == item.id } }) { return Array(category.items) }
        case .series:
            if let season = season(containing: item) { return season.episodes }
        case .movie:
            break
        }
        return [item]
    }

    // MARK: EPG

    @ObservationIgnored private var epgCache: [String: (Date, [EPGProgramme])] = [:]

    /// Now / next programme of a live channel (Xtream accounts only), cached for 10 minutes.
    func nowNext(for item: PlaylistItem) async -> EPGNowNext? {
        guard item.type == .live, case .xtream(let credentials) = selectedSource?.location,
              let streamID = XtreamClient.streamID(from: item.url) else { return nil }
        if let (fetched, list) = epgCache[streamID], Date().timeIntervalSince(fetched) < 600,
           list.last.map({ $0.end > Date() }) ?? true {
            return XtreamClient.nowNext(list)
        }
        let client = XtreamClient(credentials: credentials, userAgent: selectedSource?.userAgent)
        guard let list = try? await client.fetchShortEPG(streamID: streamID) else { return nil }
        epgCache[streamID] = (Date(), list)
        return XtreamClient.nowNext(list)
    }

    /// Simultaneous streams the selected Xtream account allows (nil when unknown).
    var maxConnections: Int? { selectedSource?.account?.maxConnections }

    func clearHistory() {
        userState.history.removeAll()
        persistState()
    }

    // MARK: Local network sync

    /// Every playlist with its favorites / history / resume positions, as sent to the other device.
    func syncEntries() -> [SyncPayload.Entry] {
        sources.map { source in
            SyncPayload.Entry(source: source, state: source.id == selectedSourceID ? userState : store.loadState(for: source.id))
        }
    }

    /// Merges what another device sent into this one and returns the union (which goes back to it).
    func applySync(_ remote: [SyncPayload.Entry]) -> ([SyncPayload.Entry], SyncResult) {
        let merged = SyncMerge.merge(local: syncEntries(), remote: remote)
        return (merged, adopt(merged))
    }

    /// Adds a backup to this Mac's playlists; also returns the local-file playlists whose file is gone.
    func restore(_ backup: Backup) -> (SyncResult, missing: [String]) {
        let (merged, missing) = backup.merged(into: syncEntries()) { FileManager.default.fileExists(atPath: $0.path) }
        return (adopt(merged), missing)
    }

    /// Saves merged playlists and user states as this Mac's own.
    private func adopt(_ merged: [SyncPayload.Entry]) -> SyncResult {
        var added = 0
        for entry in merged {
            if !sources.contains(where: { $0.id == entry.source.id }) {
                sources.append(entry.source)
                added += 1
            }
            store.saveState(entry.state, for: entry.source.id)
            if entry.source.id == selectedSourceID { userState = entry.state }
        }
        store.saveSources(sources)
        if selectedSourceID == nil { selectedSourceID = sources.first?.id }
        return SyncResult(playlists: merged.count, added: added,
                          favorites: merged.reduce(0) { $0 + $1.state.favorites.count },
                          history: merged.reduce(0) { $0 + $1.state.history.count })
    }

    private func persistState() {
        guard let id = selectedSourceID else { return }
        store.saveState(userState, for: id)
    }
}
