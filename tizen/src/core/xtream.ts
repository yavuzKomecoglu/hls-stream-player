import { makeLibrary } from "./library.ts";
import { fold, UNCATEGORIZED, type Library, type MovieInfo, type PlaylistItem, type Season, type Series } from "./models.ts";
import { t } from "./i18n.ts";
import type { Programme } from "./xmltv.ts";

export interface XtreamCredentials {
  server: string;
  username: string;
  password: string;
}

export interface XtreamAccount {
  status?: string;
  expiresAt?: number;
  maxConnections?: number;
  activeConnections?: number;
  isTrial: boolean;
  allowedOutputFormats: string[];
}

/** API responses as JSON text, cached so the next launch needs no network. Lists keep only `LIST_FIELDS`. */
export type XtreamCatalog = Record<string, string>;

export const ENDPOINTS = [
  "account", "get_live_categories", "get_live_streams",
  "get_vod_categories", "get_vod_streams", "get_series_categories", "get_series",
];

/** The fields `makeLibrary` reads. Panels send many more; dropping them keeps the cache small on TVs with little storage. */
const CATEGORY_FIELDS = ["category_id", "category_name"];
const LIST_FIELDS: Record<string, string[]> = {
  get_live_categories: CATEGORY_FIELDS,
  get_vod_categories: CATEGORY_FIELDS,
  get_series_categories: CATEGORY_FIELDS,
  get_live_streams: ["stream_id", "name", "stream_icon", "category_id", "epg_channel_id", "added"],
  get_vod_streams: ["stream_id", "name", "stream_icon", "category_id", "container_extension", "added", "year", "releaseDate", "release_date", "rating"],
  get_series: ["series_id", "name", "cover", "category_id", "plot", "rating", "backdrop_path", "genre", "releaseDate", "release_date", "cast", "last_modified"],
};

/** Drops unused fields from a list response; anything that is not a JSON list is returned unchanged. */
export function slimList(action: string, raw: string): string {
  try {
    const list = JSON.parse(raw);
    return Array.isArray(list) ? JSON.stringify(list, LIST_FIELDS[action]) : raw;
  } catch { return raw; }
}

/**
 * Accepts "host:port", "http://host:port/" or a full panel link such as
 * `http://host:port/get.php?username=u&password=p&type=m3u_plus` (credentials are taken from it).
 */
export function parseCredentials(serverText: string, username = "", password = ""): XtreamCredentials | null {
  let text = serverText.trim();
  if (!text) return null;
  if (!/^https?:\/\//i.test(text)) text = "http://" + text;
  let url: URL;
  try { url = new URL(text); } catch { return null; }
  if (!url.hostname) return null;
  const user = username || url.searchParams.get("username") || "";
  const pass = password || url.searchParams.get("password") || "";
  if (!user || !pass) return null;
  return { server: `${url.protocol}//${url.host}`, username: user, password: pass };
}

// Xtream panels are loosely typed: numbers arrive as strings and vice versa.
export const str = (v: unknown): string | undefined =>
  typeof v === "string" ? (v || undefined) : typeof v === "number" || typeof v === "boolean" ? String(v) : undefined;
export const int = (v: unknown): number | undefined => {
  const n = typeof v === "number" ? v : typeof v === "string" ? parseFloat(v) : NaN;
  return isNaN(n) ? undefined : Math.trunc(n);
};
const url = (v: unknown) => { const s = str(v)?.trim(); return s && /^https?:/i.test(s) ? s : undefined; };
const firstUrl = (v: unknown) => (Array.isArray(v) ? v.map(url).find(Boolean) : url(v));
const year = (v: unknown) => { const s = str(v); return s && /^\d{4}/.test(s) ? s.substring(0, 4) : undefined; };

const TIMEOUT = 90_000;

function withTimeout<T>(p: Promise<T>, ms = TIMEOUT): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(t("Sunucu yanıt vermedi (zaman aşımı)."))), ms);
    p.then((v) => { clearTimeout(timer); resolve(v); }, (e) => { clearTimeout(timer); reject(e); });
  });
}

export class XtreamClient {
  /** Network hook: the web app routes API calls through its own proxy (CORS / mixed content). */
  static fetcher: (url: string) => Promise<Response> = (u) => fetch(u);
  /** Live container when the panel allows both: webOS plays raw MPEG-TS natively, browsers prefer HLS. */
  static preferredLiveExt: "ts" | "m3u8" = "ts";

  credentials: XtreamCredentials;

  constructor(credentials: XtreamCredentials) {
    this.credentials = credentials;
  }

  private apiUrl(action?: string, extra: Record<string, string> = {}): string {
    // Not `new URLSearchParams({…})`: before Chromium 61 it turns the object into "[object Object]" (webOS 4.x, Tizen 4.0).
    const params: Record<string, string> = { username: this.credentials.username, password: this.credentials.password, ...extra };
    if (action) params.action = action;
    const query = Object.keys(params).map((k) => `${encodeURIComponent(k)}=${encodeURIComponent(params[k])}`).join("&");
    return `${this.credentials.server.replace(/\/+$/, "")}/player_api.php?${query}`;
  }

  async get(action?: string, extra?: Record<string, string>): Promise<string> {
    const res = await withTimeout(XtreamClient.fetcher(this.apiUrl(action, extra)));
    if (res.status === 401 || res.status === 403) throw new Error(t("Kullanıcı adı veya şifre hatalı (sunucu girişi reddetti)."));
    if (res.status === 406 || res.status === 418) throw new Error(t("Sunucu bu cihazın isteğini reddetti (HTTP {0}).", String(res.status)));
    if (!res.ok) throw new Error(t("Sunucu HTTP {0} döndürdü.", String(res.status)));
    return withTimeout(res.text());
  }

  async authenticate(): Promise<{ account: XtreamAccount; raw: string }> {
    const raw = await this.get();
    return { account: parseAccount(raw), raw };
  }

  /** Many panels give an https:// address but only speak HTTP on that port; retry over HTTP. */
  async resolvingScheme(): Promise<XtreamClient> {
    try {
      await this.authenticate();
      return this;
    } catch (e) {
      if (!this.credentials.server.startsWith("https://") || !(e instanceof TypeError)) throw e;
      const fallback = new XtreamClient({ ...this.credentials, server: "http://" + this.credentials.server.substring(8) });
      await fallback.authenticate();
      return fallback;
    }
  }

  /** Downloads every list in parallel. Series episodes are fetched later, per series. */
  async fetchCatalog(): Promise<XtreamCatalog> {
    const { raw } = await this.authenticate();
    const lists = await Promise.all(ENDPOINTS.slice(1).map((a) => this.get(a).then((raw) => slimList(a, raw))));
    const catalog: XtreamCatalog = { account: raw };
    ENDPOINTS.slice(1).forEach((a, i) => (catalog[a] = lists[i]));
    return catalog;
  }

  makeLibrary(catalog: XtreamCatalog): Library {
    const parse = (k: string): any[] => { try { const v = JSON.parse(catalog[k] || "[]"); return Array.isArray(v) ? v : []; } catch { return []; } };
    const categories = (k: string): [string, string][] =>
      parse(k).map((c): [string, string] | null => { const id = str(c.category_id); return id ? [id, str(c.category_name) ?? UNCATEGORIZED] : null; })
        .filter((x): x is [string, string] => x !== null);

    let account: XtreamAccount | undefined;
    try { account = parseAccount(catalog.account); } catch { /* cached account may be stale */ }
    const formats = account?.allowedOutputFormats ?? [];
    // Use the platform's preferred container; fall back to the other one when the panel does not allow it.
    const allows = (f: string) => !formats.length || formats.indexOf(f) >= 0;
    const preferred = XtreamClient.preferredLiveExt;
    const liveExt = allows(preferred) ? preferred : preferred === "ts" ? "m3u8" : "ts";
    const server = this.credentials.server.replace(/\/+$/, "");
    const user = encodeURIComponent(this.credentials.username);
    const pass = encodeURIComponent(this.credentials.password);
    const streamUrl = (kind: string, id: string, ext: string) => `${server}/${kind}/${user}/${pass}/${id}.${ext}`;

    const live = parse("get_live_streams").map((s): PlaylistItem | null => {
      const id = str(s.stream_id);
      if (!id) return null;
      const u = streamUrl("live", id, liveExt);
      const name = str(s.name) ?? id;
      return { id: u, name, url: u, logo: url(s.stream_icon), group: str(s.category_id) ?? "", tvgId: str(s.epg_channel_id), duration: -1, type: "live", added: int(s.added), key: fold(name) };
    }).filter((x): x is PlaylistItem => x !== null);
    const movies = parse("get_vod_streams").map((s): PlaylistItem | null => {
      const id = str(s.stream_id);
      if (!id) return null;
      const u = streamUrl("movie", id, str(s.container_extension) ?? "mp4");
      const name = str(s.name) ?? id;
      const y = year(s.year ?? s.releaseDate ?? s.release_date);
      const r = parseFloat((str(s.rating) ?? "").replace(",", "."));
      return {
        id: u, name, url: u, logo: url(s.stream_icon), group: str(s.category_id) ?? "", duration: -1, type: "movie",
        added: int(s.added), year: y ? +y : undefined, rating: isNaN(r) ? undefined : r, key: fold(name),
      };
    }).filter((x): x is PlaylistItem => x !== null);
    const series = parse("get_series").map((s): Series | null => {
      const id = int(s.series_id);
      if (id === undefined) return null;
      const name = str(s.name) ?? String(id);
      return {
        id: `xtream:${id}`, name, group: str(s.category_id) ?? "", logo: url(s.cover), seasons: [], xtreamId: id,
        plot: str(s.plot), rating: str(s.rating), backdrop: firstUrl(s.backdrop_path), genre: str(s.genre),
        year: year(s.releaseDate ?? s.release_date), cast: str(s.cast), added: int(s.last_modified), key: fold(name),
      };
    }).filter((x): x is Series => x !== null);

    return makeLibrary(
      groupBy(uniqued(live), categories("get_live_categories")),
      groupBy(uniqued(movies), categories("get_vod_categories")),
      groupBy(series, categories("get_series_categories")),
      `${server}/xmltv.php?username=${user}&password=${pass}`,
    );
  }

  /** A channel's running and next programmes. Panels send titles and descriptions as base64. */
  async fetchShortEpg(streamId: string, limit: number): Promise<Programme[]> {
    return parseShortEpg(await this.get("get_short_epg", { stream_id: streamId, limit: String(limit) }));
  }

  async fetchSeriesInfo(series: Series): Promise<Series> {
    if (series.xtreamId === undefined) return series;
    const root = JSON.parse(await this.get("get_series_info", { series_id: String(series.xtreamId) }));
    return parseSeriesInfo(root, series, this.credentials);
  }

  /** Detail metadata for a movie item (`/movie/u/p/<id>.<ext>`). */
  async fetchMovieInfo(item: PlaylistItem): Promise<MovieInfo | null> {
    if (item.url.indexOf("/movie/") < 0) return null;
    const id = item.url.split("/").pop()!.replace(/\.[^.]*$/, "");
    const info = JSON.parse(await this.get("get_vod_info", { vod_id: id }))?.info;
    if (!info || typeof info !== "object") return null;
    let durationText = str(info.duration);
    const secs = int(info.duration_secs);
    if (secs && secs > 0) durationText = secs >= 3600 ? `${Math.floor(secs / 3600)} sa ${Math.floor(secs / 60) % 60} dk` : `${Math.floor(secs / 60)} dk`;
    return {
      plot: str(info.plot) ?? str(info.description), genre: str(info.genre), year: year(info.releasedate ?? info.release_date ?? info.year),
      durationText, rating: str(info.rating), cast: str(info.cast) ?? str(info.actors), director: str(info.director),
      backdrop: firstUrl(info.backdrop_path), poster: url(info.movie_image) ?? url(info.cover_big),
    };
  }
}

export function parseAccount(raw: string): XtreamAccount {
  let root: any;
  try { root = JSON.parse(raw); } catch { throw new Error(t("Sunucudan geçersiz yanıt alındı. Adresin bir Xtream Codes paneli olduğundan emin olun.")); }
  const info = root?.user_info;
  if (!info || int(info.auth) !== 1) throw new Error(t("Kullanıcı adı veya şifre hatalı (sunucu girişi reddetti)."));
  const status = str(info.status);
  if (status && status.toLowerCase() !== "active") throw new Error(t("Hesap aktif değil (durum: {0}).", status));
  return {
    status, expiresAt: int(info.exp_date), maxConnections: int(info.max_connections), activeConnections: int(info.active_cons),
    isTrial: int(info.is_trial) === 1,
    allowedOutputFormats: Array.isArray(info.allowed_output_formats) ? info.allowed_output_formats.map(String) : [],
  };
}

/** The panel's stream id, read from a live URL (`/live/user/pass/123.ts`). */
export function xtreamStreamId(url: string): string | undefined {
  const m = /\/(\d+)(?:\.\w+)?$/.exec(url);
  return m ? m[1] : undefined;
}

export function parseShortEpg(raw: string): Programme[] {
  let list: any;
  try { list = JSON.parse(raw)?.epg_listings; } catch { return []; }
  if (!Array.isArray(list)) return [];
  return list.map((e): Programme => ({
    title: decodeBase64(str(e?.title)) ?? "", start: (int(e?.start_timestamp) ?? NaN) * 1000,
    end: (int(e?.stop_timestamp ?? e?.end_timestamp) ?? NaN) * 1000, summary: decodeBase64(str(e?.description)),
  })).filter((p) => p.title && p.end > p.start).sort((a, b) => a.start - b.start);
}

/** UTF-8 text from base64; panels that send plain text instead get it back unchanged. */
function decodeBase64(text: string | undefined): string | undefined {
  if (!text) return undefined;
  try {
    const binary = atob(text);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes).trim() || undefined;
  } catch { return text; }
}

export function parseSeriesInfo(root: any, series: Series, credentials: XtreamCredentials): Series {
  // "episodes" is usually {"1": [...], "2": [...]} but some panels return a flat array.
  const raw: any[] = [];
  const eps = root?.episodes;
  if (Array.isArray(eps)) eps.forEach((e) => (Array.isArray(e) ? raw.push(...e) : e && raw.push(e)));
  else if (eps && typeof eps === "object") Object.keys(eps).forEach((k) => Array.isArray(eps[k]) && raw.push(...eps[k]));

  const server = credentials.server.replace(/\/+$/, "");
  const bySeason = new Map<number, PlaylistItem[]>();
  for (const e of raw) {
    const id = str(e?.id);
    if (!id) continue;
    const season = int(e.season) ?? 1;
    const number = int(e.episode_num);
    const u = `${server}/series/${encodeURIComponent(credentials.username)}/${encodeURIComponent(credentials.password)}/${id}.${str(e.container_extension) ?? "mp4"}`;
    const name = str(e.title) ?? t("Bölüm {0}", number ?? 0);
    let list = bySeason.get(season);
    if (!list) bySeason.set(season, (list = []));
    list.push({
      id: u, name, url: u, logo: url(e.info?.movie_image) ?? series.logo, group: series.group,
      duration: int(e.info?.duration_secs) ?? -1, type: "series", seriesName: series.name, season, episode: number, key: fold(name),
    });
  }
  const seasons: Season[] = [...bySeason.keys()].sort((a, b) => a - b)
    .map((n) => ({ number: n, episodes: bySeason.get(n)!.sort((a, b) => (a.episode ?? 1e9) - (b.episode ?? 1e9)) }));
  const info = root?.info ?? {};
  return {
    ...series, seasons,
    plot: str(info.plot) ?? series.plot, rating: str(info.rating) ?? series.rating,
    backdrop: firstUrl(info.backdrop_path) ?? series.backdrop, genre: str(info.genre) ?? series.genre,
    cast: str(info.cast) ?? series.cast, year: year(info.releaseDate ?? info.release_date) ?? series.year,
  };
}

/** Orders elements by the panel's category order and replaces category ids with names. */
function groupBy<T extends { group: string }>(elements: T[], categories: [string, string][]): [string, T[]][] {
  const byId = new Map<string, T[]>();
  for (const e of elements) {
    let list = byId.get(e.group);
    if (!list) byId.set(e.group, (list = []));
    list.push(e);
  }
  const result: [string, T[]][] = [];
  const used = new Set<string>();
  const nameCount = new Map<string, number>();
  for (const [id, name] of categories) {
    const items = byId.get(id);
    if (!items || !items.length || used.has(id)) continue;
    used.add(id);
    // Category names are not guaranteed unique; disambiguate so they stay separate in the UI.
    const n = (nameCount.get(name) ?? 0) + 1;
    nameCount.set(name, n);
    const finalName = n > 1 ? `${name} (${n})` : name;
    items.forEach((i) => (i.group = finalName));
    result.push([finalName, items]);
  }
  const leftovers: T[] = [];
  byId.forEach((items, id) => { if (!used.has(id)) leftovers.push(...items); });
  if (leftovers.length) {
    leftovers.forEach((i) => (i.group = UNCATEGORIZED));
    result.push([UNCATEGORIZED, leftovers]);
  }
  return result;
}

/** Panels occasionally list the same stream twice; ids must stay unique. */
function uniqued(items: PlaylistItem[]): PlaylistItem[] {
  const seen = new Set<string>();
  for (const it of items) {
    if (seen.has(it.id)) it.id = `${it.id}#${seen.size}`;
    seen.add(it.id);
  }
  return items;
}
