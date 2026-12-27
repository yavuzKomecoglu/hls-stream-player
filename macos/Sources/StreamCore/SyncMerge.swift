import Foundation

/// What two HLS Stream Player installs exchange when they sync over the local network.
public struct SyncPayload: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public var source: PlaylistSource
        public var state: UserState

        public init(source: PlaylistSource, state: UserState) {
            self.source = source
            self.state = state
        }
    }

    public struct NowPlaying: Codable, Sendable {
        public var item: PlaylistItem
        public var position: Double?

        public init(item: PlaylistItem, position: Double?) {
            self.item = item
            self.position = position
        }
    }

    public var version = 1
    public var device: String
    public var entries: [Entry]
    public var nowPlaying: NowPlaying?

    public init(device: String, entries: [Entry], nowPlaying: NowPlaying? = nil) {
        self.device = device
        self.entries = entries
        self.nowPlaying = nowPlaying
    }
}

public enum SyncMerge {
    /// Identifies "the same playlist" on two devices (ids differ: each device created its own).
    /// Local files cannot be shared and return nil.
    public static func identity(of source: PlaylistSource) -> String? {
        switch source.location {
        case .xtream(let c):
            let host = c.server.host?.lowercased() ?? ""
            return "xtream:\(host):\(c.server.port ?? 80):\(c.username.lowercased())"
        case .remote(let url):
            return "m3u:\(url.absoluteString)"
        case .file:
            return nil
        }
    }

    /// Union of both sides: matching playlists keep the local id and name, playlists only the other side has
    /// are added. Favorites are united, history is merged by time, and for every item the resume position
    /// comes from whichever device watched it last (so finishing a film on one device clears it on both).
    public static func merge(local: [SyncPayload.Entry], remote: [SyncPayload.Entry]) -> [SyncPayload.Entry] {
        var result = local
        for theirs in remote {
            guard let key = identity(of: theirs.source) else { continue }
            if let index = result.firstIndex(where: { identity(of: $0.source) == key }) {
                result[index].state = merge(result[index].state, theirs.state)
            } else {
                var source = theirs.source
                source.lastUpdated = nil  // download the playlist itself on first use
                result.append(SyncPayload.Entry(source: source, state: theirs.state))
            }
        }
        return result
    }

    public static func merge(_ a: UserState, _ b: UserState, historyLimit: Int = 100) -> UserState {
        var out = UserState()
        out.favorites = a.favorites.merging(b.favorites) { first, _ in first }

        var latest: [String: HistoryEntry] = [:]
        for entry in a.history + b.history {
            let key = entry.item.stateKey
            if let existing = latest[key], existing.watchedAt >= entry.watchedAt { continue }
            latest[key] = entry
        }
        out.history = Array(latest.values.sorted { $0.watchedAt > $1.watchedAt }.prefix(historyLimit))

        func watched(_ state: UserState, _ key: String) -> Date {
            state.history.first { $0.item.stateKey == key }?.watchedAt ?? .distantPast
        }
        let keys = Set(a.resumePositions.keys).union(b.resumePositions.keys)
        var durations: [String: Double] = [:]
        for key in keys {
            let (ta, tb) = (watched(a, key), watched(b, key))
            // The device that played the item last decides; a missing position there means it was finished.
            let position = ta == tb ? (a.resumePositions[key] ?? b.resumePositions[key])
                : (tb > ta ? b : a).resumePositions[key]
            guard let position else { continue }
            out.resumePositions[key] = position
            if let d = (tb > ta ? b : a).durations?[key] ?? a.durations?[key] ?? b.durations?[key] { durations[key] = d }
        }
        out.durations = durations.isEmpty ? nil : durations

        // Watched on either device counts; the other one may run a version that only marks its history.
        for var state in [a, b] {
            state.migrateWatched()
            for (key, date) in state.watched ?? [:] { out.markWatched(key, at: date) }
        }
        return out
    }
}
