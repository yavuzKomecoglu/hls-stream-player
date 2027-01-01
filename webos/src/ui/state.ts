import { libraryFromPlaylist, findSeries, seriesOf } from "../core/library.ts";
import { parseM3U } from "../core/m3u.ts";
import { lastEpisodes, progressBar, seriesProgress, type SeriesProgress } from "../core/progress.ts";
import type { ContentType, Library, MovieInfo, PlaylistItem, Season, Series } from "../core/models.ts";
import * as store from "../core/store.ts";
import { t } from "../core/i18n.ts";
import type { HistoryEntry, Payload, PlaylistSource, UserState } from "../core/store.ts";
import { mergeEntries, type TransferEntry } from "../core/transfer.ts";
import { parseAccount, XtreamClient } from "../core/xtream.ts";

const DAY = 24 * 3600 * 1000;

/** App-wide state (the webOS counterpart of the macOS / Android `AppModel`). */
export class AppState {
  sources: PlaylistSource[] = store.loadSources();
  selectedId: string | null = null;
  library: Library | null = null;
  loading = false;
  error: string | null = null;
  user: UserState = store.emptyState();

  private listeners = new Set<() => void>();
  private seriesCache = new Map<number, Series>();
  private movieCache = new Map<string, MovieInfo>();
  /** Last watched episode per series, rebuilt only when the user state changes (series cards ask per card). */
  private lastEpisodeCache: { user: UserState; map: Map<string, HistoryEntry> } | null = null;
  private loadingId: string | null = null;

  constructor() {
    this.reload();
  }

  /** Re-reads persisted settings (after they were restored from DB8 on startup). */
  reload(): void {
    this.sources = store.loadSources();
    const saved = store.getPref("selected");
    this.selectedId = this.sources.find((s) => s.id === saved)?.id ?? this.sources[0]?.id ?? null;
  }

  onChange(fn: () => void): () => void {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }

  private emit(): void { this.listeners.forEach((fn) => fn()); }

  get selected(): PlaylistSource | undefined { return this.sources.find((s) => s.id === this.selectedId); }

  // Sources ---------------------------------------------------------------------------------

  select(id: string | null): void {
    this.selectedId = id;
    store.setPref("selected", id);
    void this.loadSelected();
  }

  private async download(source: PlaylistSource): Promise<Payload> {
    if (source.location.kind === "xtream") {
      return { kind: "xtream", catalog: await new XtreamClient(source.location.credentials).fetchCatalog() };
    }
    const res = await fetch(source.location.url);
    if (!res.ok) throw new Error(t("Sunucu HTTP {0} döndürdü.", String(res.status)));
    return { kind: "m3u", text: await res.text() };
  }

  private build(source: PlaylistSource, payload: Payload): Library {
    if (payload.kind === "xtream" && source.location.kind === "xtream") return new XtreamClient(source.location.credentials).makeLibrary(payload.catalog);
    if (payload.kind === "m3u") return libraryFromPlaylist(parseM3U(payload.text, source.location.kind === "remote" ? source.location.url : undefined));
    throw new Error(t("Önbellek bozuk, playlist'i yenileyin."));
  }

  /** Validates (downloads + parses) before saving so errors show up in the add form. */
  async addSource(source: PlaylistSource): Promise<void> {
    let src = source;
    if (src.location.kind === "xtream") {
      const client = await new XtreamClient(src.location.credentials).resolvingScheme();
      src = { ...src, location: { kind: "xtream", credentials: client.credentials } };
    }
    const payload = await this.download(src);
    const library = this.build(src, payload);
    src = { ...src, account: accountOf(payload) };
    this.sources = [...this.sources, src];
    store.saveSources(this.sources);
    this.selectedId = src.id;
    store.setPref("selected", src.id);
    // Show the list that was just built; waiting for the cache kept the form on "Loading…" when saving never finished.
    this.resetFor(src);
    this.library = library;
    this.loading = false;
    this.emit();
    void this.cache(src.id, payload);
  }

  private resetFor(source: PlaylistSource): void {
    this.user = store.loadState(source.id);
    this.seriesCache.clear();
    this.movieCache.clear();
    this.library = null;
    this.error = null;
  }

  /**
   * Caches a downloaded playlist in the background. `lastUpdated` is set only once it is stored, so if saving
   * fails (e.g. storage full) the playlist works for this session and is downloaded again on the next launch.
   */
  private async cache(id: string, payload: Payload): Promise<void> {
    const lastUpdated = Date.now();
    try { await store.savePayload(id, payload); } catch { return; }
    this.sources = this.sources.map((s) => (s.id === id ? { ...s, lastUpdated } : s));
    store.saveSources(this.sources);
  }

  updateSource(id: string, change: Partial<PlaylistSource>): void {
    this.sources = this.sources.map((s) => (s.id === id ? { ...s, ...change } : s));
    store.saveSources(this.sources);
    this.emit();
  }

  removeSource(source: PlaylistSource): void {
    this.sources = this.sources.filter((s) => s.id !== source.id);
    store.saveSources(this.sources);
    void store.deletePayload(source.id);
    if (this.selectedId === source.id) { this.library = null; this.select(this.sources[0]?.id ?? null); }
    this.emit();
  }

  /** Everything a transfer to the Mac takes along. */
  transferEntries(): TransferEntry[] {
    return this.sources.map((source) => ({ source, state: source.id === this.selectedId ? this.user : store.loadState(source.id) }));
  }

  /** Merges playlists, favorites and history that came from the Mac into this TV's. */
  applyTransfer(entries: TransferEntry[]): void {
    const merged = mergeEntries(this.transferEntries(), entries);
    for (const { source, state } of merged) store.saveState(source.id, state);
    this.sources = merged.map((e) => e.source);
    store.saveSources(this.sources);
    const current = merged.filter((e) => e.source.id === this.selectedId)[0];
    if (current) this.user = current.state; else if (merged.length) this.select(merged[0].source.id);
    this.emit();
  }

  /** Loads the cached playlist (fast), refreshing from the network when missing or older than a day. */
  async loadSelected(): Promise<void> {
    const source = this.selected;
    if (!source) { this.library = null; this.emit(); return; }
    if (this.loadingId === source.id) return;
    this.loadingId = source.id;
    try {
      this.resetFor(source);
      this.loading = true;
      this.emit();
      const cached = await store.loadPayload(source.id).catch(() => null);
      if (this.selectedId !== source.id) return;
      if (cached) {
        try { this.library = this.build(source, cached); this.loading = false; this.emit(); } catch { /* fall through to refresh */ }
      }
      if (!this.library || !source.lastUpdated || Date.now() - source.lastUpdated > DAY) await this.refresh(source);
    } finally {
      if (this.loadingId === source.id) this.loadingId = null;
    }
  }

  async refresh(source: PlaylistSource | undefined = this.selected): Promise<void> {
    if (!source) return;
    this.loading = true;
    this.emit();
    try {
      const payload = await this.download(source);
      const lib = this.build(source, payload);
      this.sources = this.sources.map((s) => (s.id === source.id ? { ...s, lastUpdated: undefined, account: accountOf(payload) ?? s.account } : s));
      store.saveSources(this.sources);
      if (this.selectedId === source.id) this.library = lib;
      this.error = null;
      void this.cache(source.id, payload);
    } catch (e) {
      // Keep showing the cached library if we have one.
      if (!this.library) this.error = e instanceof Error ? e.message : String(e);
    }
    this.loading = false;
    this.emit();
  }

  // User state ------------------------------------------------------------------------------

  private update(fn: (s: UserState) => UserState): void {
    this.user = fn(this.user);
    if (this.selectedId) store.saveState(this.selectedId, this.user);
    this.emit();
  }

  isFavorite(item: PlaylistItem): boolean { return !!this.user.favorites[item.url]; }
  toggleFavorite(item: PlaylistItem): void { this.update((s) => store.toggleFavorite(s, item)); }
  recordWatched(item: PlaylistItem): void { this.update((s) => store.recordWatched(s, item)); }
  resumePosition(item: PlaylistItem): number | undefined { return this.user.resume[item.url]; }
  /** Bar fill for a movie / episode: its saved position, or full once watched. */
  progressBar(item: PlaylistItem): number | undefined { return progressBar(this.user, item); }

  /** Where the viewer left off in a series: the episode label and bar on its card. */
  seriesProgress(show: Series): SeriesProgress | undefined {
    if (!this.lastEpisodeCache || this.lastEpisodeCache.user !== this.user) {
      this.lastEpisodeCache = { user: this.user, map: lastEpisodes(this.user.history) };
    }
    // Xtream series list their episodes once opened; until then the next episode is unknown.
    const loaded = !show.seasons.length && show.xtreamId !== undefined ? this.seriesCache.get(show.xtreamId) : undefined;
    const episodes = loaded ? loaded.seasons.reduce((acc, x) => acc.concat(x.episodes), [] as PlaylistItem[]) : undefined;
    return seriesProgress(this.user, show, episodes, this.lastEpisodeCache.map);
  }

  clearHistory(): void { this.update((s) => ({ ...s, history: [] })); }

  saveResume(seconds: number, duration: number, item: PlaylistItem, ended = false): void {
    if (item.type === "live") return;
    this.user = store.withResume(this.user, seconds, duration, item, ended);
    if (this.selectedId) store.saveState(this.selectedId, this.user);
  }

  // Series are favorited as a whole via a synthetic item whose URL identifies the show.
  private seriesItem(series: Series): PlaylistItem {
    const url = `hsp-series://show?group=${encodeURIComponent(series.group)}&name=${encodeURIComponent(series.name)}`;
    return { id: url, name: series.name, url, logo: series.logo, group: series.group, duration: -1, type: "series", seriesName: series.name };
  }

  isSeriesFavorite(series: Series): boolean { return this.isFavorite(this.seriesItem(series)); }
  toggleSeriesFavorite(series: Series): void { this.toggleFavorite(this.seriesItem(series)); }

  get favoriteSeries(): Series[] {
    const lib = this.library;
    if (!lib) return [];
    return Object.keys(this.user.favorites).map((k) => this.user.favorites[k])
      .filter((i) => i.url.startsWith("hsp-series:"))
      .map((i) => findSeries(lib, i.name, i.group)).filter((s): s is Series => !!s)
      .sort((a, b) => a.name.localeCompare(b.name, "tr"));
  }

  favorites(type: ContentType): PlaylistItem[] {
    return Object.keys(this.user.favorites).map((k) => this.user.favorites[k])
      .filter((i) => i.type === type && !i.url.startsWith("hsp-series:"))
      .sort((a, b) => a.name.localeCompare(b.name, "tr"));
  }

  get continueWatching(): PlaylistItem[] {
    return this.user.history.map((h) => h.item).filter((i) => i.type !== "live" && this.user.resume[i.url] !== undefined);
  }

  get recentChannels(): PlaylistItem[] { return this.user.history.map((h) => h.item).filter((i) => i.type === "live"); }

  // On-demand details ------------------------------------------------------------------------

  async loadEpisodes(series: Series): Promise<Series> {
    if (series.xtreamId === undefined || series.seasons.length) return series;
    const cached = this.seriesCache.get(series.xtreamId);
    if (cached) return cached;
    const loc = this.selected?.location;
    if (loc?.kind !== "xtream") return series;
    const loaded = await new XtreamClient(loc.credentials).fetchSeriesInfo(series);
    this.seriesCache.set(series.xtreamId, loaded);
    return loaded;
  }

  async movieInfo(item: PlaylistItem): Promise<MovieInfo | null> {
    const cached = this.movieCache.get(item.url);
    if (cached) return cached;
    const loc = this.selected?.location;
    if (loc?.kind !== "xtream") return null;
    try {
      const info = await new XtreamClient(loc.credentials).fetchMovieInfo(item);
      if (info) this.movieCache.set(item.url, info);
      return info;
    } catch { return null; }
  }

  seasonOf(item: PlaylistItem): Season | undefined {
    return this.seasonsOf(item).find((s) => s.episodes.some((e) => e.url === item.url));
  }

  /** All seasons of the show an episode belongs to; empty while they are not known (see `loadSeasons`). */
  seasonsOf(item: PlaylistItem): Season[] {
    const has = (show: Series) => show.seasons.some((s) => s.episodes.some((e) => e.url === item.url));
    const show = this.library ? seriesOf(this.library, item) : undefined;
    if (show && has(show)) return show.seasons;
    return Array.from(this.seriesCache.values()).find(has)?.seasons ?? [];
  }

  /** Like `seasonsOf`, fetching an Xtream show's episodes first (e.g. an episode opened from "Continue Watching"). */
  async loadSeasons(item: PlaylistItem): Promise<Season[]> {
    const known = this.seasonsOf(item);
    const show = this.library ? seriesOf(this.library, item) : undefined;
    if (known.length || !show) return known;
    try { await this.loadEpisodes(show); } catch { /* no next episode then; playback goes on */ }
    return this.seasonsOf(item);
  }
}

function accountOf(payload: Payload) {
  if (payload.kind !== "xtream") return undefined;
  try { return parseAccount(payload.catalog.account); } catch { return undefined; }
}

export const app = new AppState();
