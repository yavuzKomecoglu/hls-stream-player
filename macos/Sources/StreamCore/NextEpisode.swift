import Foundation

/// "Next Episode" near the end of a series episode: which episode follows, and when the button shows up.
/// Same rules as the TV apps (`src/core/nextEpisode.ts`).
public enum NextEpisode {
    /// The episode after `item` in viewing order, with the season it belongs to: the next one of the same season,
    /// or the first one of the next season. Specials (season 0) do not run on into season 1.
    public static func following(_ item: PlaylistItem, in seasons: [Season]) -> (episode: PlaylistItem, season: Season)? {
        for (s, season) in seasons.enumerated() {
            guard let index = season.episodes.firstIndex(where: { $0.stateKey == item.stateKey }) else { continue }
            if index + 1 < season.episodes.count { return (season.episodes[index + 1], season) }
            guard season.number != 0, let next = seasons[(s + 1)...].first(where: { !$0.episodes.isEmpty }) else { return nil }
            return (next.episodes[0], next)
        }
        return nil
    }

    /// Seconds left in the episode while it is close enough to its end to offer the next one, otherwise nil.
    /// The button never covers more than the last quarter, so a 5-minute countdown stays sensible in short episodes.
    public static func closingSeconds(position: Double, duration: Double, countdown: Int) -> Double? {
        guard duration.isFinite, duration > 0, position > 0 else { return nil }
        let left = max(0, duration - position)
        return left <= min(Double(countdown), duration * 0.25) ? left : nil
    }
}
