export type ContentType = "live" | "movie" | "series";

/** A single playable entry (same shape as the macOS / Android apps). */
export interface PlaylistItem {
  id: string;
  name: string;
  url: string;
  logo?: string;
  group: string;
  tvgId?: string;
  duration: number;
  userAgent?: string;
  referrer?: string;
  type: ContentType;
  seriesName?: string;
  season?: number;
  episode?: number;
  /** When the provider added the entry (Unix seconds; Xtream `added`). */
  added?: number;
  /** Release year from the provider (else parsed from the title when sorting). */
  year?: number;
  rating?: number;
  /** Normalized name for fast search (see `fold`). Not persisted. */
  key?: string;
}

export interface Season {
  number: number;
  episodes: PlaylistItem[];
}

export interface Series {
  id: string;
  name: string;
  group: string;
  logo?: string;
  /** Empty for Xtream series until their episodes are fetched. */
  seasons: Season[];
  xtreamId?: number;
  plot?: string;
  rating?: string;
  backdrop?: string;
  genre?: string;
  year?: string;
  cast?: string;
  /** Last modified / added on the panel (Unix seconds), for sorting. */
  added?: number;
  key: string;
}

export interface Category {
  name: string;
  items: PlaylistItem[];
}

export interface SeriesCategory {
  name: string;
  series: Series[];
}

export interface MovieInfo {
  plot?: string;
  genre?: string;
  year?: string;
  durationText?: string;
  rating?: string;
  cast?: string;
  director?: string;
  backdrop?: string;
  poster?: string;
}

export interface Library {
  live: Category[];
  movies: Category[];
  series: SeriesCategory[];
  allLive: PlaylistItem[];
  allMovies: PlaylistItem[];
  allSeries: Series[];
  epgUrl?: string;
}

export const UNCATEGORIZED = "Diğer";

/** Case-, accent- and Turkish-dotless-i–insensitive search key. */
export function fold(text: string): string {
  let ascii = true;
  for (let i = 0; i < text.length; i++) if (text.charCodeAt(i) >= 0x80) { ascii = false; break; }
  if (ascii) return text.toLowerCase();
  // NFKD also maps decorative forms providers use ("ʰᵈ", "ＨＤ") to plain letters.
  return text.replace(/ı/g, "i").replace(/İ/g, "i").normalize("NFKD").replace(/[̀-ͯ]/g, "").toLowerCase();
}

export function matches(item: { key?: string; name: string }, foldedQuery: string): boolean {
  if (!foldedQuery) return true;
  return (item.key ?? (item.key = fold(item.name))).indexOf(foldedQuery) >= 0;
}

export function urlPath(url: string): string {
  const scheme = url.indexOf("://");
  let start = 0;
  if (scheme >= 0) {
    const slash = url.indexOf("/", scheme + 3);
    start = slash < 0 ? url.length : slash;
  }
  let end = url.length;
  const q = url.indexOf("?", start);
  if (q >= 0) end = q;
  const h = url.indexOf("#", start);
  if (h >= 0 && h < end) end = h;
  return url.substring(start, end);
}

export function urlExtension(url: string): string {
  const path = urlPath(url);
  const dot = path.lastIndexOf(".");
  return dot > path.lastIndexOf("/") && dot < path.length - 1 ? path.substring(dot + 1).toLowerCase() : "";
}
