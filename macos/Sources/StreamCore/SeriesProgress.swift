import Foundation

/// Where the viewer left off in a series: the episode label and bar on its card.
public struct SeriesProgress: Equatable, Sendable {
    /// The episode in progress, or the next one when the last watched episode was finished.
    public var episode: PlaylistItem
    /// 0…1 through `episode`; nil when a position is saved but the duration is not known yet.
    public var fraction: Double?

    public init(episode: PlaylistItem, fraction: Double?) {
        self.episode = episode
        self.fraction = fraction
    }
}

extension PlaylistItem {
    /// Compact episode code such as "S02E04" ("S02" without an episode number).
    public var episodeCode: String {
        let season = "S" + Self.twoDigits(season ?? 1)
        guard let episode else { return season }
        return season + "E" + Self.twoDigits(episode)
    }

    private static func twoDigits(_ n: Int) -> String { n < 10 && n >= 0 ? "0\(n)" : "\(n)" }
}

extension UserState {
    /// Identifies a series in the history the same way the library groups episodes (group + series name).
    static func seriesKey(name: String, group: String) -> String {
        (group.isEmpty ? MediaLibrary.uncategorized : group) + "\u{1F}" + name
    }

    /// The most recently watched episode of `series`, from the watch history.
    public func lastWatchedEpisode(of series: Series) -> HistoryEntry? {
        let key = Self.seriesKey(name: series.name, group: series.group)
        return history.first { entry in
            guard entry.item.type == .series, let name = entry.item.seriesName else { return false }
            return Self.seriesKey(name: name, group: entry.item.group) == key
        }
    }

    /// The label and bar for a series card, or nil when the series was never started or is fully watched.
    ///
    /// - The last watched episode is in progress: that episode and how far into it.
    /// - It was finished: the next episode with an empty bar; nil after the final episode. When the episode
    ///   list is not known (Xtream series not opened yet) the finished episode is shown with a full bar.
    /// - Otherwise (stopped in the first 30 seconds, or watched before finished episodes were recorded):
    ///   that episode with an empty bar.
    ///
    /// - Parameter episodes: the series' episodes in viewing order; defaults to `series.allEpisodes`.
    public func seriesProgress(for series: Series, episodes: [PlaylistItem]? = nil) -> SeriesProgress? {
        guard let entry = lastWatchedEpisode(of: series) else { return nil }
        let item = entry.item
        if resumePositions[item.stateKey] != nil { return SeriesProgress(episode: item, fraction: progress(of: item)) }
        guard entry.finished == true else { return SeriesProgress(episode: item, fraction: 0) }
        let all = episodes ?? series.allEpisodes
        guard let index = all.firstIndex(where: { $0.stateKey == item.stateKey }) else {
            return SeriesProgress(episode: item, fraction: 1)
        }
        return index + 1 < all.count ? SeriesProgress(episode: all[index + 1], fraction: 0) : nil
    }
}
