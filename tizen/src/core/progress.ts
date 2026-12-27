import { UNCATEGORIZED, type PlaylistItem, type Series } from "./models.ts";
import type { HistoryEntry, UserState } from "./store.ts";

/** Where the viewer left off in a series: the episode label and bar on its card. */
export interface SeriesProgress {
  /** The episode in progress, or the next one when the last watched episode was finished. */
  episode: PlaylistItem;
  /** 0…1 through `episode`; undefined when a position is saved but the duration is not known yet. */
  fraction?: number;
}

// No String.prototype.padStart: it needs Chromium 57 (webOS 4.x has 53, Tizen 4.0 has 56).
const two = (n: number): string => (n >= 0 && n < 10 ? "0" : "") + n;

/** Compact episode code such as "S02E04" ("S02" without an episode number). */
export function episodeCode(item: PlaylistItem): string {
  const season = `S${two(item.season ?? 1)}`;
  return item.episode === undefined ? season : `${season}E${two(item.episode)}`;
}

/** Identifies a series in the history the same way the library groups episodes (group + series name). */
export const seriesKey = (name: string, group: string): string => `${group || UNCATEGORIZED}\u001f${name}`;

/** The most recently watched episode of every series, keyed by `seriesKey` (one pass, reused for every card). */
export function lastEpisodes(history: HistoryEntry[]): Map<string, HistoryEntry> {
  const out = new Map<string, HistoryEntry>();
  for (const h of history) {
    if (h.item.type !== "series" || !h.item.seriesName) continue;
    const key = seriesKey(h.item.seriesName, h.item.group);
    if (!out.has(key)) out.set(key, h);
  }
  return out;
}

/** 0…1 through an item with a saved position; undefined without a position or a known duration. */
export function itemFraction(s: UserState, item: PlaylistItem): number | undefined {
  const pos = s.resume[item.url];
  if (pos === undefined) return undefined;
  const duration = (s.durations && s.durations[item.url]) || (item.duration > 0 ? item.duration : 0);
  return duration > 0 ? Math.min(pos / duration, 1) : undefined;
}

/**
 * Bar fill for a movie / episode card: how far into it, full once it was watched to the end, undefined when neither.
 * Watching something again shows the new position. A nominal bar stands in until the duration is known.
 */
export function progressBar(s: UserState, item: PlaylistItem): number | undefined {
  if (s.resume[item.url] === undefined) return s.watched && s.watched[item.url] ? 1 : undefined;
  const f = itemFraction(s, item);
  return f !== undefined ? f : 0.3;
}

/**
 * The label and bar for a series card; undefined when the series was never started or is fully watched.
 *
 * - The last watched episode is in progress: that episode and how far into it.
 * - It was finished: the next episode with an empty bar; undefined after the final episode. When the episode
 *   list is not known (Xtream series not opened yet) the finished episode is shown with a full bar.
 * - Otherwise (stopped in the first 30 seconds, or watched before finished episodes were recorded):
 *   that episode with an empty bar.
 *
 * `episodes` is the series' episodes in viewing order (defaults to its seasons).
 */
export function seriesProgress(s: UserState, show: Series, episodes?: PlaylistItem[], last = lastEpisodes(s.history)): SeriesProgress | undefined {
  const entry = last.get(seriesKey(show.name, show.group));
  if (!entry) return undefined;
  const item = entry.item;
  if (s.resume[item.url] !== undefined) return { episode: item, fraction: itemFraction(s, item) };
  if (!entry.finished) return { episode: item, fraction: 0 };
  const all = episodes ?? show.seasons.reduce((acc, x) => acc.concat(x.episodes), [] as PlaylistItem[]);
  let index = -1;
  for (let i = 0; i < all.length; i++) if (all[i].url === item.url) { index = i; break; }
  if (index < 0) return { episode: item, fraction: 1 };
  return index + 1 < all.length ? { episode: all[index + 1], fraction: 0 } : undefined;
}
