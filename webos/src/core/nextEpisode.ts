import type { PlaylistItem, Season } from "./models.ts";

/**
 * "Next Episode" near the end of a series episode: which episode follows, and when the button shows up.
 * Same rules as the Mac app (StreamCore/NextEpisode.swift).
 */

/**
 * The episode after `item` in viewing order, with the season it belongs to: the next one of the same season,
 * or the first one of the next season. Specials (season 0) do not run on into season 1.
 */
export function nextEpisode(seasons: Season[], item: PlaylistItem): { episode: PlaylistItem; season: Season } | undefined {
  for (let s = 0; s < seasons.length; s++) {
    const episodes = seasons[s].episodes;
    for (let i = 0; i < episodes.length; i++) {
      if (episodes[i].url !== item.url) continue;
      if (i + 1 < episodes.length) return { episode: episodes[i + 1], season: seasons[s] };
      if (seasons[s].number === 0) return undefined;
      const following = seasons.slice(s + 1).find((x) => x.episodes.length > 0);
      return following && { episode: following.episodes[0], season: following };
    }
  }
  return undefined;
}

/**
 * Seconds left in the episode while it is close enough to its end to offer the next one, otherwise undefined.
 * The button never covers more than the last quarter, so a 5-minute countdown stays sensible in short episodes.
 */
export function closingSeconds(position: number, duration: number, countdown: number): number | undefined {
  if (!isFinite(duration) || duration <= 0 || !(position > 0)) return undefined;
  const left = Math.max(0, duration - position);
  return left <= Math.min(countdown, duration * 0.25) ? left : undefined;
}
