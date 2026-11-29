import { urlExtension, urlPath, type ContentType } from "./models.ts";

export interface EpisodeInfo {
  seriesName: string;
  season: number;
  episode: number;
}

const PATTERNS = [
  /^(.*?)[\s._\-|:]*\bS(\d{1,3})[\s._\-]*E(\d{1,4})\b/i,
  /^(.*?)[\s._\-|:]*\b(\d{1,2})x(\d{1,3})\b/i,
  /^(.*?)[\s._\-|:]*(?:Sezon|Season|Temporada|Staffel)\s*(\d{1,3})[\s._\-,]*(?:Bölüm|Bolum|Episode|Ep\.?|Episodio|Folge)\s*(\d{1,4})/i,
  /^(.*?)[\s._\-|:]*\b(\d{1,3})\.\s*Sezon[\s._\-,]*(\d{1,4})\.\s*Bölüm/i,
];
const TRIM = /^[\s\-_.|:]+|[\s\-_.|:]+$/g;

/** Season / episode markers in a title ("S01E02", "1x02", "Sezon 1 Bölüm 2", "1. Sezon 2. Bölüm"). */
export function parseEpisode(title: string): EpisodeInfo | null {
  if (!/\d/.test(title)) return null;
  const fast = parseSxxExx(title);
  if (fast) return fast;
  const lower = title.toLowerCase();
  const candidates: RegExp[] = [];
  if (lower.indexOf("x") >= 0) candidates.push(PATTERNS[1]);
  if (/sezon|season|temporada|staffel/.test(lower)) candidates.push(PATTERNS[2], PATTERNS[3]);
  for (const re of candidates) {
    const m = re.exec(title);
    if (!m) continue;
    const name = m[1].replace(TRIM, "");
    return { seriesName: name || title, season: parseInt(m[2], 10), episode: parseInt(m[3], 10) };
  }
  return null;
}

/** Hand-rolled matcher for the dominant "S01E02" / "S1 E2" / "s01.e02" form. */
function parseSxxExx(title: string): EpisodeInfo | null {
  const isDigit = (c: string) => c >= "0" && c <= "9";
  const isAlnum = (c: string) => isLetter(c) || isDigit(c) || c === "_";
  const isSep = (c: string) => c === " " || c === "." || c === "_" || c === "-";
  const n = title.length;
  for (let i = 0; i < n; i++) {
    const c = title[i];
    if ((c !== "s" && c !== "S") || (i > 0 && isAlnum(title[i - 1]))) continue;
    let j = i + 1, season = 0, digits = 0;
    while (j < n && isDigit(title[j]) && digits < 3) { season = season * 10 + +title[j]; j++; digits++; }
    if (digits === 0 || (j < n && isDigit(title[j]))) continue;
    while (j < n && isSep(title[j])) j++;
    if (j >= n || (title[j] !== "e" && title[j] !== "E")) continue;
    j++;
    let episode = 0;
    digits = 0;
    while (j < n && isDigit(title[j]) && digits < 4) { episode = episode * 10 + +title[j]; j++; digits++; }
    if (digits === 0 || (j < n && isAlnum(title[j]))) continue;
    const name = title.substring(0, i).replace(TRIM, "");
    return { seriesName: name || title, season, episode };
  }
  return null;
}

/** Letter test without Unicode property escapes (unsupported by webOS 4's Chromium 53). */
function isLetter(c: string): boolean {
  return c.toLowerCase() !== c.toUpperCase();
}

const VOD_EXT = new Set(["mp4", "mkv", "avi", "mov", "wmv", "flv", "m4v", "webm", "mpg", "mpeg", "divx", "3gp"]);
const SERIES_KW = ["series", "serie", "séries", "dizi", "tv show", "tvshow", "shows", "season", "sezon", "temporada", "staffel"];
const MOVIE_KW = ["movie", "film", "vod", "cinema", "sinema", "pelicula", "película", "kino", "4k uhd movies", "box office"];

function hasKeyword(text: string, keywords: string[]): boolean {
  if (!text) return false;
  for (const k of keywords) {
    const i = text.indexOf(k);
    if (i < 0) continue;
    const before = i === 0 ? "" : text[i - 1];
    const after = text[i + k.length] ?? "";
    // Word-boundary match so e.g. "Filmbox" (a live channel group) is not a movie group.
    const okBefore = !before || !isLetter(before);
    const okAfter = !after || !isLetter(after) || after === "s" || after === "l" || after === "e";
    if (okBefore && okAfter) return true;
  }
  return false;
}

export interface Classification {
  type: ContentType;
  seriesName?: string;
  season?: number;
  episode?: number;
}

/** Memoizes per-group keyword checks across a playlist. */
export type ClassifierCache = Map<string, ContentType | null>;

export function classify(name: string, group: string, url: string, duration: number, cache: ClassifierCache = new Map()): Classification {
  const path = urlPath(url).toLowerCase();
  const byPath = path.indexOf("/movie/") >= 0 || path.indexOf("/movies/") >= 0 || path.indexOf("/live/") >= 0;
  const info = byPath ? null : parseEpisode(name);
  const type = detect(group, path, urlExtension(url), duration, info, cache);
  if (type !== "series") return { type };
  return { type, seriesName: info?.seriesName ?? name, season: info?.season ?? 1, episode: info?.episode };
}

export function detectType(name: string, group: string, url: string, duration: number): ContentType {
  return detect(group, urlPath(url).toLowerCase(), urlExtension(url), duration, parseEpisode(name), new Map());
}

function detect(group: string, path: string, ext: string, duration: number, episode: EpisodeInfo | null, cache: ClassifierCache): ContentType {
  if (path.indexOf("/series/") >= 0) return "series";
  if (path.indexOf("/movie/") >= 0 || path.indexOf("/movies/") >= 0) return "movie";
  if (path.indexOf("/live/") >= 0) return "live";
  if (episode) return "series";
  // Raw MPEG-TS is practically always a live channel, even in groups like "Sinema".
  if (ext !== "ts") {
    let groupType = cache.get(group);
    if (groupType === undefined) {
      const lower = group.toLowerCase();
      groupType = hasKeyword(lower, SERIES_KW) ? "series" : hasKeyword(lower, MOVIE_KW) ? "movie" : null;
      cache.set(group, groupType);
    }
    if (groupType) return groupType;
  }
  if (VOD_EXT.has(ext)) return "movie";
  if (duration > 0) return "movie";
  return "live";
}
