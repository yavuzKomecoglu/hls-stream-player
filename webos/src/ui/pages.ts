import { UNCATEGORIZED, urlExtension, type Library, type MovieInfo, type PlaylistItem, type Series } from "../core/models.ts";
import type { PlaylistSource } from "../core/store.ts";
import { getPref, setPref } from "../core/store.ts";
import { LIVE_SORTS, SORT_TITLES, sortItems, sortSeries, VOD_SORTS, type ContentSort } from "../core/sorting.ts";
import { search } from "../core/search.ts";
import { knownUpdate, RELEASES_PAGE, setUpdateCheck, updateCheckOn } from "../core/update.ts";
import { parseCredentials } from "../core/xtream.ts";
import { episodeCode } from "../core/progress.ts";
import { DEFAULT_PLAYBACK, DELAY_CHOICES, ENGINE_HELP, ENGINE_NAMES, FREEZE_CHOICES, loadPlayback, NEXT_CHOICES, NEXT_COLOR_NAMES, NEXT_COLORS, RETRY_CHOICES, savePlayback, type PlaybackSettings } from "../core/playback.ts";
import { ENGINES, SENDS_USER_AGENT } from "../platform/media.ts";
import { applyAdaptive } from "./artwork.ts";
import { attached, clear, h, icon } from "./dom.ts";
import { filterCategories, type CategoryEntry } from "../core/categories.ts";
import {
  ALL, categoryIndex, expandedGroups, FEATURED, featuredCategoryNames, isCategory, isPinned, noteCategoryOpened,
  pinnedCategories, recentCategories, searchScope, selectCategory, selectedCategory, togglePin, type BrowseSection,
} from "./categories.ts";
import { animate, motionOn, setMotion } from "./motion.ts";
import { focus, focused, startEditing } from "./nav.ts";
import { guide, nowLine } from "./guide.ts";
import { pushGuide, pushGuideSettings } from "./guidePage.ts";
import { openPlayer } from "./player.ts";
import { app } from "./state.ts";
import { pushTransfer } from "./transferPage.ts";
import { fmtNum, getLanguage, LANGUAGE_PREFS, locale, msg, t, type LanguagePref } from "../core/i18n.ts";
import { persist } from "../core/store.ts";

declare const APP_VERSION: string;

export const ABOUT_MESSAGE = msg("Bu uygulama, herkesin kendi HLS ve M3U yayın listelerini sade ve şık bir arayüzle izleyebilmesi için açık kaynak olarak geliştirilmiştir. İyi seyirler yo :)");

// Layers & routing --------------------------------------------------------------------------

/** A screen on the navigation stack. Lower layers stay in the DOM (hidden) so Back restores them exactly. */
export interface Layer {
  el: HTMLElement;
  /** Return true when the key was handled. */
  onKey?: (e: KeyboardEvent) => boolean;
  /** Back key; return true when handled inside the layer (otherwise the layer is popped). */
  onBack?: () => boolean;
  onClose?: () => void;
  /** The layer above was closed and this one is visible again. */
  onShow?: () => void;
  lastFocus?: HTMLElement | null;
}

const root = () => document.getElementById("app")!;
export const layers: Layer[] = [];

export function pushLayer(layer: Layer): void {
  const top = layers[layers.length - 1];
  if (top) { top.lastFocus = focused(); top.el.style.display = "none"; }
  layers.push(layer);
  root().appendChild(layer.el);
  // Not the player: video must show at once, and TVs draw it on a plane that does not follow the animation.
  if (top && !layer.el.classList.contains("player")) animate(layer.el, "layer-in");
}

export function popLayer(): void {
  const layer = layers.pop();
  if (!layer) return;
  layer.onClose?.();
  layer.el.remove();
  const top = layers[layers.length - 1];
  if (top) {
    top.el.style.display = "";
    animate(top.el, "layer-back");
    top.onShow?.();
    if (top.lastFocus && document.body.contains(top.lastFocus)) focus(top.lastFocus); else focusFirst(top.el);
  }
}

export function focusFirst(container: ParentNode): void {
  const el = container.querySelector<HTMLElement>(".autofocus") ?? container.querySelector<HTMLElement>(".focusable");
  if (el) focus(el);
}

let toastTimer = 0;
export function toast(text: string, ms = 1800): void {
  let el = document.getElementById("toast");
  if (!el) { el = h("div", { id: "toast" }); document.body.appendChild(el); }
  el.textContent = text;
  el.className = "show";
  clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => (el!.className = ""), ms);
}

// Components --------------------------------------------------------------------------------

/** Frame shapes (width / height) of the fixed-size artwork boxes, for adaptive artwork. */
const POSTER = 2 / 3, EPISODE = 16 / 9;

/** `frame`: the box's aspect ratio, to switch off-shape artwork to the adaptive look (see artwork.ts). */
function img(url: string | undefined, cls: string, fallback: () => Node, frame?: number): HTMLElement {
  const box = h("div", { class: cls });
  if (!url) { box.appendChild(fallback()); return box; }
  const image = h("img", { src: url, decoding: "async", alt: "" });
  image.onerror = () => { image.remove(); box.appendChild(fallback()); };
  if (frame) image.onload = () => applyAdaptive(box, image, frame);
  box.appendChild(image);
  return box;
}

const initials = (name: string) =>
  name.split(/[^A-Za-z0-9ÇĞİÖŞÜçğıöşüÀ-ÿ]+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();

function onSelect(el: HTMLElement, action: () => void, longPress?: () => void): HTMLElement {
  el.addEventListener("click", action);
  if (longPress) el.addEventListener("longpress", longPress);
  return el;
}

function favoriteToggle(item: PlaylistItem): () => void {
  return () => {
    app.toggleFavorite(item);
    toast(app.isFavorite(item) ? t("Favorilere eklendi") : t("Favorilerden çıkarıldı"));
  };
}

/** djb2 hash of the UTF-16 title → hue: the same colours as the macOS / iOS / Android apps. */
function artworkHue(title: string): number {
  let h = 5381;
  for (let i = 0; i < title.length; i++) h = (h * 33 + title.charCodeAt(i)) >>> 0;
  return h % 360;
}

/**
 * Stand-in for a missing poster / thumbnail: a colour gradient derived from the title, a dashed
 * "empty slot" frame, a faded image-off glyph and the title — reads as "no cover", not as broken.
 */
export function emptyArtwork(title: string, showTitle = true): HTMLElement {
  const hue = artworkHue(title);
  return h("div", {
    class: "empty-art",
    style: { backgroundImage: `radial-gradient(circle at 0 0, rgba(255,255,255,0.10), transparent 60%), linear-gradient(135deg, hsl(${hue}, 42%, 34%), hsl(${(hue + 50) % 360}, 50%, 15%))` },
  }, icon("imageOff", 48), showTitle ? h("span", null, title) : null);
}

/** The red bar at the bottom of a card's artwork; nothing without progress. */
function progressBar(fraction: number | undefined): HTMLElement | null {
  return fraction === undefined ? null
    : h("div", { class: "progress" }, h("div", { style: { width: `${Math.max(3, Math.min(100, fraction * 100))}%` } }));
}

export function posterCard(title: string, image: string | undefined, opts: { subtitle?: string; progress?: number; badge?: string; favorite?: boolean; glyph?: string } = {}): HTMLElement {
  return h("div", { class: "card poster focusable" },
    h("div", { class: "art" },
      img(image, "img", () => emptyArtwork(title), POSTER),
      opts.badge ? h("div", { class: opts.progress !== undefined ? "episode-badge above-progress" : "episode-badge" }, opts.badge) : null,
      progressBar(opts.progress),
      opts.favorite ? h("div", { class: "fav" }, icon("star", 18)) : null,
    ),
    h("div", { class: "title" }, title),
    opts.subtitle ? h("div", { class: "subtitle" }, opts.subtitle) : null,
  );
}

function channelCard(item: PlaylistItem): HTMLElement {
  // Filled in once the card is on screen and its programme is known.
  const bar = h("div", { class: "progress", style: { display: "none" } }, h("div"));
  return h("div", { class: "card channel focusable" },
    h("div", { class: "art" },
      img(item.logo, "logo", () => h("div", { class: "initials" }, initials(item.name))),
      app.isFavorite(item) ? h("div", { class: "fav" }, icon("star", 18)) : null,
      bar,
    ),
    h("div", { class: "title" }, item.name),
    nowLine(item, bar),
  );
}

function movieCard(item: PlaylistItem): HTMLElement {
  return onSelect(
    posterCard(item.name, item.logo, { progress: app.progressBar(item), favorite: app.isFavorite(item) }),
    () => pushMovieDetail(item), favoriteToggle(item),
  );
}

function seriesCard(show: Series): HTMLElement {
  const subtitle = show.seasons.length ? `${t("{0} sezon", show.seasons.length)} · ${t("{0} bölüm", show.seasons.reduce((n, s) => n + s.episodes.length, 0))}`
    : [show.year, rating(show.rating)].filter(Boolean).join(" · ") || undefined;
  const progress = app.seriesProgress(show);
  return onSelect(
    posterCard(show.name, show.logo, {
      subtitle, favorite: app.isSeriesFavorite(show), glyph: "tv",
      progress: progress ? (progress.fraction !== undefined ? progress.fraction : 0.3) : undefined,
      badge: progress ? episodeCode(progress.episode) : undefined,
    }),
    () => pushSeriesDetail(show),
    () => { app.toggleSeriesFavorite(show); toast(app.isSeriesFavorite(show) ? t("Favorilere eklendi") : t("Favorilerden çıkarıldı")); },
  );
}

function channelButton(item: PlaylistItem, queue: PlaylistItem[]): HTMLElement {
  return onSelect(channelCard(item), () => openPlayer(item, queue), favoriteToggle(item));
}

const rating = (r?: string) => (r && r !== "0" ? `★ ${r}` : undefined);

/** How many cards are fully visible in a shelf at 1920 px (poster 220 / channel 320 wide, 34 px gaps). */
const FITS = { poster: 7, channel: 5 };

interface CategoryLink {
  /** Total entries in the category (the shelf itself shows at most 20). */
  total: number;
  open: () => void;
  wide?: boolean;
}

/**
 * Horizontal row of cards. With `link`, a "Tümünü Gör ›" button sits next to the title whenever the
 * category holds more than fits on screen (reachable with ↑ from the cards), plus a trailing card when
 * the shelf is truncated.
 */
/** Display name of a playlist group: the generated catch-all group is translated, provider names are not. */
function groupLabel(name: string): string {
  return name === UNCATEGORIZED ? t("Diğer") : name;
}

function shelf(title: string, cards: HTMLElement[], link?: CategoryLink): HTMLElement {
  const row = h("div", { class: "row", "data-row": true, "data-hscroll": true }, cards);
  const fits = link?.wide ? FITS.channel : FITS.poster;
  if (link && link.total > cards.length) {
    row.appendChild(onSelect(h("div", { class: `card see-all focusable ${link.wide ? "wide" : ""}` }, h("div", { class: "art" }, icon("arrow", 40), h("span", null, t("Tümünü Gör")))), link.open));
  }
  const headerLink = link && link.total > fits
    ? onSelect(h("div", { class: "shelf-link focusable", "data-nav-up-only": true }, h("span", null, t("Tümünü Gör ({0})", link.total)), icon("arrow", 22)), link.open)
    : null;
  return h("section", { class: "shelf", "data-reveal": true }, h("div", { class: "shelf-head" }, h("h2", null, groupLabel(title)), headerLink), row);
}

/** Renders shelves lazily: a few first, more as focus approaches the bottom (hundreds of categories). */
// Sorting ---------------------------------------------------------------------------------------

type SortSection = "live" | "movies" | "series";

function getSort(section: SortSection): ContentSort {
  const v = getPref(`sort.${section}`) as ContentSort | null;
  return v && v in SORT_TITLES ? v : "provider";
}

/** TV-friendly sort control: each OK press moves to the next order (remembered per section). */
function sortChip(section: SortSection, options: ContentSort[], onChange: () => void): HTMLElement {
  const current = getSort(section);
  const el = h("div", { class: `chip sort-chip focusable ${current !== "provider" ? "selected" : ""}` }, icon("sort", 24), h("span", null, t("Sırala: {0}", t(SORT_TITLES[current]))));
  el.addEventListener("click", () => {
    const next = options[(options.indexOf(getSort(section)) + 1) % options.length];
    setPref(`sort.${section}`, next);
    el.lastElementChild!.textContent = t("Sırala: {0}", t(SORT_TITLES[next]));
    el.classList.toggle("selected", next !== "provider");
    onChange();
  });
  return el;
}

function lazyShelves(container: HTMLElement, factories: (() => HTMLElement)[], batch = 6): void {
  let next = 0;
  let first: HTMLElement | null = null;
  const more = () => {
    const end = Math.min(factories.length, next + batch);
    for (; next < end; next++) {
      const el = container.appendChild(factories[next]());
      if (!first) first = el;
    }
  };
  more();
  const onFocus = (e: Event) => {
    // The container outlives a page (the tab screen reuses it): stop once these shelves are gone,
    // or another tab would get this page's shelves appended.
    if (!first || !container.contains(first)) { container.removeEventListener("navfocus", onFocus, true); return; }
    const shelves = container.querySelectorAll(".shelf");
    const section = (e.target as HTMLElement).closest(".shelf");
    const index = Array.prototype.indexOf.call(shelves, section);
    if (index >= shelves.length - 3 && next < factories.length) more();
  };
  container.addEventListener("navfocus", onFocus, true);
}

function backdrop(backdropUrl?: string, poster?: string): HTMLElement {
  const el = h("div", { class: "backdrop" });
  if (backdropUrl) el.appendChild(h("img", { src: backdropUrl, class: "wide", alt: "" }));
  else if (poster) el.appendChild(h("img", { src: poster, class: "blurred", alt: "" }));
  el.appendChild(h("div", { class: "fade" }));
  return el;
}

function meta(parts: (string | undefined)[]): HTMLElement | null {
  const text = parts.filter((p) => p && p.trim()).join("  ·  ");
  return text ? h("div", { class: "meta" }, text) : null;
}

export function primaryButton(text: string, glyph: string | null, action: () => void, cls = ""): HTMLElement {
  return onSelect(h("div", { class: `btn primary focusable ${cls}` }, glyph ? icon(glyph, 28) : null, h("span", null, text)), action);
}

export function glassButton(text: string | null, glyph: string | null, action: () => void, cls = ""): HTMLElement {
  return onSelect(h("div", { class: `btn glass focusable ${text ? "" : "round"} ${cls}` }, glyph ? icon(glyph, 28) : null, text ? h("span", null, text) : null), action);
}

function hero(opts: { title: string; eyebrow?: string; meta?: (string | undefined)[]; plot?: string; backdrop?: string; poster?: string; action: string; glyph: string; onAction: () => void }): HTMLElement {
  return h("div", { class: "hero", "data-reveal": true },
    backdrop(opts.backdrop, opts.poster),
    h("div", { class: "hero-content" },
      !opts.backdrop && opts.poster ? img(opts.poster, "hero-poster", () => emptyArtwork(opts.title), POSTER) : null,
      h("div", { class: "hero-text" },
        opts.eyebrow ? h("div", { class: "eyebrow" }, opts.eyebrow) : null,
        h("h1", null, opts.title),
        meta(opts.meta ?? []),
        opts.plot ? h("p", { class: "plot" }, opts.plot) : null,
        h("div", { class: "actions" }, primaryButton(opts.action, opts.glyph, opts.onAction)),
      ),
    ),
  );
}

function emptyState(title: string, message?: string): HTMLElement {
  return h("div", { class: "empty" }, h("h3", null, title), message ? h("p", null, message) : null);
}

function header(title: string, subtitle?: string): HTMLElement {
  return h("div", { class: "page-header" }, h("h1", null, title), subtitle ? h("div", { class: "subtitle" }, subtitle) : null);
}

/** Virtualised grid for very long lists (e.g. 11k channels): only rows near the viewport exist in the DOM. */
function virtualGrid(scroller: HTMLElement, items: PlaylistItem[], cell: { w: number; h: number; gap: number }, render: (item: PlaylistItem) => HTMLElement): HTMLElement {
  const grid = h("div", { class: "vgrid" });
  const rendered = new Map<number, HTMLElement>();
  // The scroller is the whole page, or the content pane beside the category rail.
  const width = (scroller.clientWidth || 1920) - 160;
  const cols = Math.max(1, Math.floor((width + cell.gap) / (cell.w + cell.gap)));
  const rowH = cell.h + cell.gap;
  grid.style.height = `${Math.ceil(items.length / cols) * rowH}px`;
  const update = () => {
    const top = grid.offsetTop;
    const firstRow = Math.max(0, Math.floor((scroller.scrollTop - top) / rowH) - 2);
    const lastRow = Math.floor((scroller.scrollTop - top + scroller.clientHeight) / rowH) + 3;
    const from = firstRow * cols, to = Math.min(items.length, (lastRow + 1) * cols);
    rendered.forEach((el, i) => {
      if ((i < from || i >= to) && el !== focused()) { el.remove(); rendered.delete(i); }
    });
    for (let i = from; i < to; i++) {
      if (rendered.has(i)) continue;
      const el = render(items[i]);
      el.style.position = "absolute";
      el.style.left = `${(i % cols) * (cell.w + cell.gap)}px`;
      el.style.top = `${Math.floor(i / cols) * rowH}px`;
      el.style.width = `${cell.w}px`;
      grid.appendChild(el);
      rendered.set(i, el);
    }
  };
  scroller.addEventListener("scroll", update);
  scroller.addEventListener("navscroll", update);
  requestAnimationFrame(update);
  return grid;
}

// Tabs --------------------------------------------------------------------------------------

type Tab = "home" | "live" | "movies" | "series" | "favorites" | "history" | "search" | "settings";
const TABS: [Tab, string][] = [
  ["home", msg("Ana Sayfa")], ["live", msg("Canlı TV")], ["movies", msg("Filmler")], ["series", msg("Diziler")],
  ["favorites", msg("Favoriler")], ["history", msg("Son İzlenenler")], ["search", msg("Ara")], ["settings", msg("Ayarlar")],
];

/** Switches the tab screen to a section with a category selected (set while the tabs screen exists). */
let openSection: ((section: BrowseSection, category: string) => void) | null = null;

export function tabsLayer(): Layer {
  let tab: Tab = "home";
  const page = h("div", { class: "page", "data-vscroll": true });
  const tabButtons = new Map<Tab, HTMLElement>();
  const bar = h("div", { class: "tabbar" },
    h("div", { class: "brand" }, h("img", { src: "icon.png", alt: "" }), h("span", { class: "brand-name" })),
    h("div", { class: "tabs", "data-row": true }, TABS.map(([id, title]) => {
      const btn = h("div", { class: "tab focusable", "aria-label": t(title) }, id === "search" ? icon("search", 30) : id === "settings" ? icon("gear", 30) : t(title));
      // Like tvOS, focusing a tab switches the page.
      btn.addEventListener("navfocus", () => { if (tab !== id) { tab = id; render(); } });
      btn.addEventListener("click", () => { tab = id; render(); focusFirst(page); });
      tabButtons.set(id, btn);
      return btn;
    })),
    h("div", { class: "status" }),
  );
  const el = h("div", { class: "layer tabs-layer" }, page, bar);

  let lastKey = "", lastView = "";
  const render = () => {
    // Another tab, or its content replacing the spinner; not a mere refresh of what is already there.
    const view = `${tab}|${!!app.library}`;
    if (lastView && view !== lastView) animate(page, "page-in");
    lastView = view;
    tabButtons.forEach((b, id) => b.classList.toggle("selected", id === tab));
    (bar.querySelector(".brand-name") as HTMLElement).textContent = app.selected?.name ?? "HLS Stream Player";
    (bar.querySelector(".status") as HTMLElement).textContent = app.loading ? t("Yükleniyor…") : "";
    clear(page);
    page.scrollTop = 0;
    const lib = app.library;
    if (!lib && tab !== "settings") {
      page.appendChild(app.error
        ? h("div", { class: "center" }, emptyState(t("Playlist yüklenemedi"), app.error), primaryButton(t("Tekrar Dene"), "refresh", () => void app.refresh()))
        : h("div", { class: "center" }, h("div", { class: "spinner" }), h("p", { class: "muted" }, t("Playlist yükleniyor…"))));
      return;
    }
    switch (tab) {
      case "home": homePage(page, lib!); break;
      case "live": livePage(page, lib!); break;
      case "movies": moviesPage(page, lib!); break;
      case "series": seriesPage(page, lib!); break;
      case "favorites": favoritesPage(page); break;
      case "history": historyPage(page); break;
      case "search": searchPage(page, lib!); break;
      case "settings": settingsPage(page); break;
    }
  };
  // Re-render only on structural changes (not on every favorite toggle), so focus and scroll survive.
  const unsubscribe = app.onChange(() => {
    const key = `${app.selectedId}|${app.library ? "L" : ""}|${app.loading}|${app.error}|${app.sources.length}`;
    if (key === lastKey) return;
    lastKey = key;
    const hadFocusInPage = page.contains(focused());
    render();
    if (hadFocusInPage || !focused()) focusFirst(page.querySelector(".focusable") ? page : bar);
  });
  render();
  requestAnimationFrame(() => focus(tabButtons.get(tab)!));
  openSection = (section, category) => {
    selectCategory(section, category);
    tab = section;
    render();
    focusFirst(page.querySelector(".content") ?? page);
  };

  return {
    el,
    // A replaced tabs screen must stop re-rendering in the background.
    onClose: unsubscribe,
    // tvOS behaviour: Back from content returns to the tab bar; Back on the tab bar leaves the app.
    onBack: () => {
      if (bar.contains(focused())) return false;
      // Category browser: Back from the content goes to the category rail first.
      const rail = page.querySelector<HTMLElement>(".rail");
      if (rail && page.querySelector(".content")?.contains(focused())) {
        focus(rail.querySelector<HTMLElement>(".rail-row.selected") ?? rail.querySelector<HTMLElement>(".focusable"));
        return true;
      }
      focus(tabButtons.get(tab)!);
      return true;
    },
  };
}

// Pages -------------------------------------------------------------------------------------

function homePage(page: HTMLElement, lib: Library): void {
  const show = lib.series[0]?.series.find((s) => s.backdrop) ?? lib.allSeries[0];
  const movie = lib.allMovies[0];
  if (show) page.appendChild(hero({ title: show.name, eyebrow: t("ÖNE ÇIKAN DİZİ"), meta: [show.year, show.genre, rating(show.rating)], plot: show.plot, backdrop: show.backdrop, poster: show.logo, action: t("Bölümleri Gör"), glyph: "play", onAction: () => pushSeriesDetail(show) }));
  else if (movie) page.appendChild(hero({ title: movie.name, eyebrow: t("ÖNE ÇIKAN FİLM"), poster: movie.logo, action: t("Detaylar"), glyph: "info", onAction: () => pushMovieDetail(movie) }));
  else if (lib.allLive.length) page.appendChild(hero({ title: t("Canlı TV"), eyebrow: t("{0} KANAL", lib.allLive.length), plot: t("Kanalları kategorilere göre keşfedin."), poster: lib.allLive[0].logo, action: t("İzle"), glyph: "play", onAction: () => openPlayer(lib.allLive[0], lib.allLive.slice(0, 500)) }));

  const shelves: (() => HTMLElement)[] = [];
  const cw = app.continueWatching;
  if (cw.length) shelves.push(() => shelf(t("İzlemeye Devam Et"), cw.map((item) => onSelect(
    posterCard(item.seriesName ?? item.name, item.logo, { subtitle: item.type === "series" ? episodeLabel(item) : undefined, progress: app.progressBar(item), glyph: item.type === "series" ? "tv" : "film" }),
    () => openPlayer(item, app.seasonOf(item)?.episodes ?? [item], app.resumePosition(item)),
  ))));
  const recent = app.recentChannels;
  if (recent.length) shelves.push(() => shelf(t("Son İzlenen Kanallar"), recent.map((i) => channelButton(i, recent))));
  const favCh = app.favorites("live");
  if (favCh.length) shelves.push(() => shelf(t("Favori Kanallar"), favCh.map((i) => channelButton(i, favCh))));
  // Interleave the provider's first categories (usually "Top"/"New" lists) for variety.
  for (let i = 0; i < 3; i++) {
    const m = lib.movies[i], s = lib.series[i];
    if (m) shelves.push(() => shelf(m.name, m.items.slice(0, 20).map(movieCard), { total: m.items.length, open: () => pushCategory("movie", m.name) }));
    if (s) shelves.push(() => shelf(s.name, s.series.slice(0, 20).map(seriesCard), { total: s.series.length, open: () => pushCategory("series", s.name) }));
    if (i === 0 && lib.live[0]) {
      const c = lib.live[0];
      shelves.push(() => shelf(c.name, c.items.slice(0, 20).map((x) => channelButton(x, c.items)), { total: c.items.length, open: () => pushCategory("live", c.name), wide: true }));
    }
  }
  lazyShelves(page, shelves);
}

function livePage(page: HTMLElement, lib: Library): void {
  categoryBrowser(page, lib, "live");
}

function moviesPage(page: HTMLElement, lib: Library): void {
  if (!lib.allMovies.length) { page.appendChild(h("div", { class: "pad-top" }, emptyState(t("Film yok"), t("Bu playlist'te film bulunmuyor.")))); return; }
  categoryBrowser(page, lib, "movies");
}

function seriesPage(page: HTMLElement, lib: Library): void {
  if (!lib.allSeries.length) { page.appendChild(h("div", { class: "pad-top" }, emptyState(t("Dizi yok"), t("Bu playlist'te dizi bulunmuyor.")))); return; }
  categoryBrowser(page, lib, "series");
}

// Category browser --------------------------------------------------------------------------

/** "{0} kanal" / "{0} film" / "{0} dizi" with the count (pluralised in English). */
const countOf = (section: BrowseSection, n: number): string =>
  section === "live" ? t("{0} kanal", n) : section === "movies" ? t("{0} film", n) : t("{0} dizi", n);

/**
 * Live TV / Movies / Series: a category rail (search, pinned, recent, prefix groups) beside the
 * selected category's content, with a search field over the content. OK on a category opens it;
 * long OK / the red key pins it. ←/→ move between the two panes (see `data-pane` in nav.ts).
 */
function categoryBrowser(page: HTMLElement, lib: Library, section: BrowseSection): void {
  let selection = selectedCategory(lib, section);
  let railQuery = "", contentQuery = "";
  const index = categoryIndex(lib, section);
  const total = section === "live" ? lib.allLive.length : section === "movies" ? lib.allMovies.length : lib.allSeries.length;

  const railInput = h("input", { class: "text-input rail-search focusable", type: "text", placeholder: t("Kategori ara") });
  const railList = h("div", { class: "rail-list", "data-list": true });
  const rail = h("div", { class: "rail", "data-pane": true, "data-vscroll": true, "data-pad-top": "170" }, railInput, railList);
  const contentInput = h("input", { class: "text-input content-search focusable", type: "text" });
  const host = h("div", { class: "content-host" });
  const content = h("div", { class: "content", "data-pane": true, "data-vscroll": true, "data-pad-top": "170" },
    h("div", { class: "content-search-row", "data-reveal": true }, contentInput), host);
  page.appendChild(h("div", { class: "browser" }, rail, content));

  const select = (id: string) => {
    selection = id;
    selectCategory(section, id);
    railList.querySelectorAll(".rail-row").forEach((r) => r.classList.toggle("selected", (r as HTMLElement).dataset.id === id));
    renderContent();
    animate(host, "page-in");
  };

  // Rail ------------------------------------------------------------------------------------
  const row = (id: string, title: string, count: number | null, glyph?: string) => {
    const el = h("div", { class: `rail-row focusable ${id === selection ? "selected" : ""}`, "data-id": id },
      glyph ? h("span", { class: "rail-glyph" }, icon(glyph, 22)) : null,
      h("span", { class: "rail-title" }, groupLabel(title)),
      count !== null ? h("span", { class: "rail-count" }, fmtNum(count)) : null);
    return onSelect(el, () => select(id), isCategory(id) ? () => {
      togglePin(section, id);
      toast(isPinned(section, id) ? t("Kategori sabitlendi") : t("Sabitleme kaldırıldı"));
      renderRail(id);
    } : undefined);
  };
  const head = (text: string) => h("div", { class: "rail-head" }, text);

  const renderRail = (keepFocus?: string) => {
    clear(railList);
    if (railQuery) {
      const matches = filterCategories(index.groups, railQuery);
      railList.appendChild(head(t("{0} kategori", matches.length)));
      if (!matches.length) railList.appendChild(h("div", { class: "rail-empty" }, t("Eşleşen kategori yok")));
      matches.slice(0, 300).forEach((e) => railList.appendChild(row(e.name, e.name, e.count)));
    } else {
      if (section !== "live") railList.appendChild(row(FEATURED, t("Öne Çıkanlar"), null, "sparkle"));
      railList.appendChild(row(ALL, t("Tümü"), total, "grid"));
      const pinned = pinnedCategories(lib, section);
      if (pinned.length) { railList.appendChild(head(t("Sabitlenenler"))); pinned.forEach((e) => railList.appendChild(row(e.name, e.name, e.count, "star"))); }
      const recent = recentCategories(lib, section);
      if (recent.length) { railList.appendChild(head(t("Son Açılanlar"))); recent.forEach((e) => railList.appendChild(row(e.name, e.name, e.count, "clock"))); }
      railList.appendChild(head(t("Kategoriler · {0}", index.byName.size)));
      const open = expandedGroups(lib, section);
      for (const g of index.groups) {
        if (g.title === null) { railList.appendChild(row(g.entries[0].name, g.entries[0].title, g.count)); continue; }
        const expanded = open.has(g.id);
        railList.appendChild(onSelect(h("div", { class: `rail-row rail-group focusable ${expanded ? "open" : ""}`, "data-group": g.id },
          h("span", { class: "rail-glyph" }, icon(expanded ? "chevronDown" : "chevronRight", 24)),
          h("span", { class: "rail-title" }, g.title),
          h("span", { class: "rail-count" }, fmtNum(g.count))), () => {
          if (open.has(g.id)) open.delete(g.id); else open.add(g.id);
          renderRail(`group:${g.id}`);
        }));
        if (expanded) g.entries.forEach((e) => railList.appendChild(row(e.name, e.title, e.count)).classList.add("nested"));
      }
    }
    if (keepFocus) {
      const target = keepFocus.startsWith("group:")
        ? railList.querySelector<HTMLElement>(`[data-group="${cssEscape(keepFocus.substring(6))}"]`)
        : Array.prototype.slice.call(railList.querySelectorAll(".rail-row")).find((r: HTMLElement) => r.dataset.id === keepFocus) as HTMLElement | undefined;
      if (target) focus(target);
    }
  };

  let railTimer = 0;
  railInput.addEventListener("input", () => {
    clearTimeout(railTimer);
    railTimer = window.setTimeout(() => { railQuery = railInput.value.trim(); renderRail(); }, 200);
  });

  // Content ---------------------------------------------------------------------------------
  let recentTimer = 0;
  const renderContent = () => {
    clear(host);
    content.scrollTop = 0;
    contentInput.placeholder = isCategory(selection) && !searchScope.all ? t("“{0}” içinde ara", selection) : section === "live" ? t("Kanallarda ara") : section === "movies" ? t("Filmlerde ara") : t("Dizilerde ara");
    if (contentQuery) searchResults();
    else if (selection === FEATURED) featured();
    else if (selection === ALL) allShelves();
    else categoryGrid(selection);
    // Counted as "opened" once the user stays on it, so stepping through the rail does not fill the recents.
    clearTimeout(recentTimer);
    const opened = selection;
    recentTimer = window.setTimeout(() => {
      if (!attached(page) || opened !== selection) return;
      noteCategoryOpened(section, opened);
      if (!rail.contains(focused()) && !railQuery) renderRail();
    }, 1200);
  };

  const sort = () => {
    const chip = sortChip(section, section === "live" ? LIVE_SORTS : VOD_SORTS, () => {
      renderContent();
      focus(host.querySelector<HTMLElement>(".sort-chip"));
    });
    if (section !== "live") return chip;
    const open = h("div", { class: "chip guide-chip focusable" }, icon("clock", 24), h("span", null, t("TV Rehberi")));
    open.addEventListener("click", () => {
      if (guide.available) pushGuide(isCategory(selection) ? selection : null, getSort("live"));
      else toast(t("Bu listede rehber yok. Ayarlar'da playlist'in saat düğmesiyle bir XMLTV adresi ekleyebilirsiniz."), 6000);
    });
    return h("div", { class: "header-chips", "data-row": true }, open, chip);
  };

  const shelfFor = (name: string): HTMLElement => {
    const open = () => { select(name); focusFirst(host); };
    if (section === "live") {
      const items = sortItems(lib.live.find((c) => c.name === name)?.items ?? [], getSort("live"));
      return shelf(name, items.slice(0, 20).map((x) => channelButton(x, items)), { total: items.length, open, wide: true });
    }
    if (section === "movies") {
      const items = lib.movies.find((c) => c.name === name)?.items ?? [];
      return shelf(name, sortItems(items, getSort("movies")).slice(0, 20).map(movieCard), { total: items.length, open });
    }
    const shows = lib.series.find((c) => c.name === name)?.series ?? [];
    return shelf(name, sortSeries(shows, getSort("series")).slice(0, 20).map(seriesCard), { total: shows.length, open });
  };

  const featured = () => {
    if (section === "movies") {
      const first = lib.allMovies[0];
      host.appendChild(hero({ title: first.name, eyebrow: lib.movies[0]?.name.toUpperCase(), poster: first.logo, action: t("Detaylar"), glyph: "info", onAction: () => pushMovieDetail(first) }));
    } else {
      const show = lib.series[0]?.series.find((x) => x.backdrop) ?? lib.allSeries[0];
      host.appendChild(hero({ title: show.name, eyebrow: lib.series[0]?.name.toUpperCase(), meta: [show.year, show.genre, rating(show.rating)], plot: show.plot, backdrop: show.backdrop, poster: show.logo, action: t("Bölümleri Gör"), glyph: "play", onAction: () => pushSeriesDetail(show) }));
    }
    host.appendChild(h("div", { class: "sort-row", "data-row": true, "data-reveal": true }, sort()));
    const names = featuredCategoryNames(lib, section);
    names.forEach((n) => host.appendChild(shelfFor(n)));
    const more = index.byName.size - names.length;
    if (more > 0) {
      host.appendChild(h("div", { class: "more-row", "data-row": true, "data-reveal": true },
        h("span", { class: "muted" }, t("{0} kategori daha var.", more)),
        glassButton(t("Kategori Ara"), "search", () => { focus(railInput); startEditing(); })));
    }
  };

  const allShelves = () => {
    const title = section === "live" ? t("Canlı TV") : section === "movies" ? t("Tüm Filmler") : t("Tüm Diziler");
    host.appendChild(h("div", { class: "page-header with-action" },
      h("div", null, h("h1", null, title), h("div", { class: "subtitle" }, `${countOf(section, total)} · ${t("{0} kategori", index.byName.size)}`)),
      sort()));
    lazyShelves(host, (section === "live" ? lib.live : section === "movies" ? lib.movies : lib.series).map((c) => () => shelfFor(c.name)));
  };

  const grid = (items: PlaylistItem[] | Series[]) => {
    if (!items.length) return emptyState(t("Sonuç yok"));
    if (section === "series") return h("div", { class: "grid" }, (items as Series[]).slice(0, 400).map(seriesCard));
    const list = items as PlaylistItem[];
    return h("div", { class: "grid-host" }, section === "live"
      ? virtualGrid(content, list, { w: 320, h: 240, gap: 36 }, (item) => channelButton(item, list))
      : virtualGrid(content, list, { w: 220, h: 400, gap: 36 }, movieCard));
  };

  const itemsOf = (name: string | null): PlaylistItem[] | Series[] => {
    if (section === "live") return sortItems(name === null ? lib.allLive : lib.live.find((c) => c.name === name)?.items ?? [], getSort("live"));
    if (section === "movies") return sortItems(name === null ? lib.allMovies : lib.movies.find((c) => c.name === name)?.items ?? [], getSort("movies"));
    return sortSeries(name === null ? lib.allSeries : lib.series.find((c) => c.name === name)?.series ?? [], getSort("series"));
  };

  const categoryGrid = (name: string) => {
    const items = itemsOf(name);
    host.appendChild(h("div", { class: "page-header with-action" },
      h("div", null, h("h1", null, groupLabel(name)), h("div", { class: "subtitle" }, countOf(section, items.length))), sort()));
    host.appendChild(grid(items));
  };

  const searchResults = () => {
    const inCategory = isCategory(selection) && !searchScope.all;
    const base = itemsOf(inCategory ? selection : null);
    const found = search(base as { key?: string; name: string }[], contentQuery) as PlaylistItem[] | Series[];
    host.appendChild(header(`“${contentQuery}”`, countOf(section, found.length)));
    if (isCategory(selection)) {
      const scope = (all: boolean, text: string) => {
        const c = h("div", { class: `chip focusable ${searchScope.all === all ? "selected" : ""}` }, text);
        c.addEventListener("click", () => { searchScope.all = all; renderContent(); focus(host.querySelector<HTMLElement>(".scope-row .chip.selected")); });
        return c;
      };
      host.appendChild(h("div", { class: "chips scope-row", "data-row": true, "data-reveal": true }, scope(false, t("“{0}” içinde", selection)), scope(true, t("Tüm kategorilerde"))));
    }
    const cats = filterCategories(index.groups, contentQuery).slice(0, 20);
    if (cats.length) {
      host.appendChild(h("div", { class: "cat-matches", "data-reveal": true },
        h("div", { class: "rail-head" }, t("Kategoriler")),
        h("div", { class: "chips", "data-row": true, "data-hscroll": true }, cats.map((e: CategoryEntry) => {
          const c = h("div", { class: "chip focusable" }, `${e.name}  ${fmtNum(e.count)}`);
          c.addEventListener("click", () => {
            contentInput.value = "";
            contentQuery = "";
            select(e.name);
            renderRail(e.name);
            focusFirst(host);
          });
          return c;
        }))));
    }
    host.appendChild(grid(found));
  };

  let contentTimer = 0;
  contentInput.addEventListener("input", () => {
    // Filter after a short pause in typing so huge lists are not scanned per keystroke.
    clearTimeout(contentTimer);
    contentTimer = window.setTimeout(() => { contentQuery = contentInput.value.trim(); renderContent(); }, 300);
  });

  // Open the selected category's group so it is visible in the rail.
  if (isCategory(selection)) {
    const g = index.groups.find((x) => x.title !== null && x.entries.some((e) => e.name === selection));
    if (g) expandedGroups(lib, section).add(g.id);
  }
  renderRail();
  renderContent();
  // Start with the selected rail row in view.
  const selectedRow = railList.querySelector<HTMLElement>(".rail-row.selected");
  if (selectedRow) requestAnimationFrame(() => { rail.scrollTop = Math.max(0, selectedRow.offsetTop - 400); });
}

/** Quotes a value for an attribute selector (CSS.escape is missing on Chromium 53). */
function cssEscape(value: string): string {
  return value.replace(/["\\]/g, "\\$&");
}

function favoritesPage(page: HTMLElement): void {
  page.appendChild(header(t("Favoriler")));
  const ch = app.favorites("live"), mv = app.favorites("movie"), sr = app.favoriteSeries;
  if (!ch.length && !mv.length && !sr.length) {
    page.appendChild(emptyState(t("Henüz favori yok"), t("Bir kanala, filme ya da diziye OK tuşuna uzun basarak (veya kırmızı tuşla) favorilere ekleyin.")));
    return;
  }
  if (ch.length) page.appendChild(shelf(t("Kanallar"), ch.map((i) => channelButton(i, ch))));
  if (mv.length) page.appendChild(shelf(t("Filmler"), mv.map(movieCard)));
  if (sr.length) page.appendChild(shelf(t("Diziler"), sr.map(seriesCard)));
}

function historyPage(page: HTMLElement): void {
  const items = app.user.history.map((x) => x.item);
  page.appendChild(h("div", { class: "page-header with-action" }, h("h1", null, t("Son İzlenenler")),
    items.length ? glassButton(t("Geçmişi Temizle"), "trash", () => { app.clearHistory(); clear(page); historyPage(page); focusFirst(page); }) : null));
  if (!items.length) { page.appendChild(emptyState(t("Henüz bir şey izlenmedi"))); return; }
  const ch = items.filter((i) => i.type === "live"), vod = items.filter((i) => i.type !== "live");
  if (ch.length) page.appendChild(shelf(t("Kanallar"), ch.map((i) => channelButton(i, ch))));
  if (vod.length) page.appendChild(shelf(t("Filmler ve Bölümler"), vod.map((item) => onSelect(
    posterCard(item.seriesName ?? item.name, item.logo, { subtitle: item.type === "series" ? episodeLabel(item) : undefined, progress: app.progressBar(item), glyph: item.type === "series" ? "tv" : "film" }),
    () => openPlayer(item, app.seasonOf(item)?.episodes ?? [item], app.resumePosition(item)),
  ))));
}

function searchPage(page: HTMLElement, lib: Library): void {
  const input = h("input", { class: "text-input focusable autofocus", type: "text", placeholder: t("Kanal, film veya dizi adı") });
  const results = h("div");
  let timer = 0;
  input.addEventListener("input", () => {
    // Filter after a short pause in typing so huge lists are not scanned per keystroke.
    clearTimeout(timer);
    timer = window.setTimeout(() => {
      clear(results);
      const q = input.value.trim();
      if (!q) return;
      const cats: [BrowseSection, string, CategoryEntry][] = [];
      for (const [section, kind] of [["movies", t("Film")], ["series", t("Dizi")], ["live", t("Canlı TV")]] as [BrowseSection, string][]) {
        filterCategories(categoryIndex(lib, section).groups, input.value).slice(0, 4).forEach((e) => cats.push([section, kind, e]));
      }
      if (cats.length) results.appendChild(h("section", { class: "shelf", "data-reveal": true }, h("div", { class: "shelf-head" }, h("h2", null, t("Kategoriler"))),
        h("div", { class: "chips", "data-row": true, "data-hscroll": true }, cats.map(([section, kind, e]) => {
          const c = h("div", { class: "chip focusable" }, `${kind} · ${e.name}  ${fmtNum(e.count)}`);
          c.addEventListener("click", () => openSection?.(section, e.name));
          return c;
        }))));
      const ch = search(lib.allLive, q).slice(0, 60);
      const mv = search(lib.allMovies, q).slice(0, 60);
      const sr = search(lib.allSeries, q).slice(0, 60);
      if (!cats.length && !ch.length && !mv.length && !sr.length) results.appendChild(emptyState(t("Sonuç yok")));
      if (ch.length) results.appendChild(shelf(t("Kanallar"), ch.map((i) => channelButton(i, ch))));
      if (mv.length) results.appendChild(shelf(t("Filmler"), mv.map(movieCard)));
      if (sr.length) results.appendChild(shelf(t("Diziler"), sr.map(seriesCard)));
    }, 300);
  });
  page.appendChild(h("div", { class: "page-header" }, h("h1", null, t("Ara")), h("div", { class: "field", "data-reveal": true }, input)));
  page.appendChild(results);
}

function settingsPage(page: HTMLElement): void {
  page.appendChild(h("div", { class: "page-header with-action" }, h("h1", null, t("Playlist'ler")), primaryButton(t("Playlist Ekle"), "add", pushAddPlaylist)));
  const list = h("div", { class: "sources" });
  for (const source of app.sources) {
    const selected = source.id === app.selectedId;
    const card = onSelect(h("div", { class: `source focusable ${selected ? "selected" : ""}` },
      h("div", { class: "source-name" }, source.name, selected ? h("span", { class: "badge" }, t("Seçili")) : null),
      h("div", { class: "source-detail" }, describe(source)),
      source.account ? h("div", { class: "source-detail" }, accountText(source)) : null,
    ), () => { if (!selected) { app.select(source.id); toast(t("{0} seçildi", source.name)); } });
    list.appendChild(h("div", { class: "source-row", "data-row": true }, card,
      glassButton(null, "refresh", () => { toast(t("Yenileniyor…")); void app.refresh(source); }),
      glassButton(null, "clock", () => pushGuideSettings(source)),
      glassButton(null, "trash", () => { app.removeSource(source); toast(t("Playlist silindi")); }),
    ));
  }
  page.appendChild(list);
  page.appendChild(h("div", { class: "chips", "data-row": true, "data-reveal": true }, glassButton(t("Mac ile Aktar"), "tv", pushTransfer)));
  page.appendChild(playbackSetting());
  page.appendChild(motionSetting());
  page.appendChild(languageSetting());
  page.appendChild(updateSetting());
  page.appendChild(h("div", { class: "about", "data-reveal": true },
    h("h2", null, t("Hakkında")),
    h("div", { class: "about-card focusable" },
      h("img", { src: "largeIcon.png", alt: "" }),
      h("div", null, h("div", { class: "about-name" }, "HLS Stream Player"), h("div", { class: "muted" }, t("Sürüm {0}", APP_VERSION)), h("p", null, t(ABOUT_MESSAGE))),
    ),
  ));
}

/** Settings section that leads to the optional Advanced Playback screen (the default UI stays as it was). */
function playbackSetting(): HTMLElement {
  return h("div", { class: "language-setting", "data-reveal": true },
    h("h2", null, t("Oynatma")),
    h("div", { class: "chips", "data-row": true }, glassButton(t("Gelişmiş Oynatma"), null, pushAdvancedPlayback)));
}

/** Next episode, reconnect, freeze detection and engine choice; saved at once, used from the next stream on. */
function pushAdvancedPlayback(): void {
  let s = loadPlayback();
  const page = h("div", { class: "page form", "data-vscroll": true, "data-pad-top": "60" });
  const render = (focusKey?: string) => {
    clear(page);
    page.appendChild(h("h1", null, t("Gelişmiş Oynatma")));
    page.appendChild(h("p", { class: "muted help" }, t("Değişiklikler bir sonraki yayında geçerli olur.")));
    const row = <T>(key: keyof PlaybackSettings, label: string, values: T[], name: (v: T) => string, help?: string, swatch?: (v: T) => string) => {
      const chips = values.map((v) => {
        const chip = h("div", { class: `chip focusable ${s[key] === v ? "selected" : ""}`, "data-key": `${key}:${String(v)}` },
          swatch ? h("span", { class: `swatch ${swatch(v)}` }) : null, name(v));
        chip.addEventListener("click", () => {
          s = { ...s, [key]: v };
          savePlayback(s);
          render(`${key}:${String(v)}`);
        });
        return chip;
      });
      return h("div", { class: "setting-row", "data-reveal": true },
        h("div", { class: "setting-label" }, label),
        h("div", { class: "chips", "data-row": true }, chips),
        help ? h("p", { class: "muted" }, help) : null);
    };
    const seconds = (n: number) => t("{0} sn", n);
    const onOff = (v: boolean) => (v ? t("Açık") : t("Kapalı"));
    page.appendChild(row("autoNext", t("Sonraki bölümü otomatik oynat"), [true, false], onOff,
      t("Bölüm bitince dizinin sonraki bölümüne, sezon bitince sonraki sezona geçer.")));
    page.appendChild(row("showNext", t("Sonraki Bölüm butonu"), [true, false], onOff));
    if (s.showNext) {
      page.appendChild(row("nextSeconds", t("Geri sayım süresi"), NEXT_CHOICES, (n) => (n % 60 ? seconds(n) : t("{0} dk", n / 60)),
        t("Buton, bölümün bitmesine bu kadar kala görünür.")));
      page.appendChild(row("nextColor", t("Buton rengi"), NEXT_COLORS, (c) => t(NEXT_COLOR_NAMES[c]),
        t("Karanlık odada beyaz parlak geliyorsa koyu bir renk seçin."), (c) => `next-color-${c}`));
    }
    page.appendChild(row("reconnect", t("Otomatik yeniden bağlan"), [true, false], onOff,
      t("Yayın kesilirse veya açılamazsa yeniden dener.")));
    if (s.reconnect) {
      page.appendChild(row("retries", t("Deneme sayısı"), RETRY_CHOICES, (n) => (n ? String(n) : t("Sınırsız"))));
      page.appendChild(row("delay", t("Denemeler arası bekleme"), DELAY_CHOICES, seconds));
      page.appendChild(row("freeze", t("Donan canlı yayını yeniden başlat"), FREEZE_CHOICES, (n) => (n ? seconds(n) : t("Kapalı")),
        t("Görüntü hata vermeden bu süre kadar donarsa yayına yeniden bağlanır.")));
    }
    page.appendChild(row("engine", t("Oynatma motoru"), ENGINES, (e) => t(ENGINE_NAMES[e]), t(ENGINE_HELP[s.engine])));
    page.appendChild(h("div", { class: "actions", "data-row": true, "data-reveal": true },
      glassButton(t("Varsayılanlara Dön"), null, () => { s = { ...DEFAULT_PLAYBACK }; savePlayback(s); render(); toast(t("Varsayılan ayarlar geri yüklendi")); })));
    const target = focusKey ? page.querySelector<HTMLElement>(`[data-key="${focusKey}"]`) : null;
    requestAnimationFrame(() => (target ? focus(target) : focusFirst(page)));
  };
  pushLayer(screenLayer(page));
  render();
}

/** "Animations": On / Off chips, applied at once. */
function motionSetting(): HTMLElement {
  const chips = [true, false].map((on) => {
    const chip = h("div", { class: `chip focusable ${on === motionOn() ? "selected" : ""}` }, on ? t("Açık") : t("Kapalı"));
    chip.addEventListener("click", () => {
      setMotion(on);
      chips.forEach((c) => c.classList.toggle("selected", c === chip));
    });
    return chip;
  });
  return h("div", { class: "language-setting", "data-reveal": true },
    h("h2", null, t("Animasyonlar")),
    h("p", { class: "muted" }, t("Ekranlar ve menüler arasındaki geçiş efektleri. TV yavaş kalıyorsa kapatın.")),
    h("div", { class: "chips", "data-row": true }, chips));
}

/** Settings section: whether to look for new releases, and the newer one when there is one. */
function updateSetting(): HTMLElement {
  const text = h("p", { class: "muted" });
  const describeUpdate = () => {
    const version = knownUpdate(APP_VERSION);
    text.textContent = version ? t("Yeni sürüm: {0}. İndirmek için: {1}", version, RELEASES_PAGE)
      : t("Günde bir kez GitHub'daki son sürüm numarasına bakar; kendiliğinden hiçbir şey indirmez.");
  };
  describeUpdate();
  const chips = [true, false].map((on) => {
    const chip = h("div", { class: `chip focusable ${on === updateCheckOn() ? "selected" : ""}` }, on ? t("Açık") : t("Kapalı"));
    chip.addEventListener("click", () => {
      setUpdateCheck(on);
      chips.forEach((c) => c.classList.toggle("selected", c === chip));
      describeUpdate();
    });
    return chip;
  });
  return h("div", { class: "language-setting", "data-reveal": true },
    h("h2", null, t("Yeni sürümleri denetle")), text, h("div", { class: "chips", "data-row": true }, chips));
}

/** Language names are shown in their own language; "System" follows the TV's UI language. */
const LANGUAGE_NAMES: Record<LanguagePref, () => string> = { system: () => t("Sistem"), tr: () => "Türkçe", en: () => "English" };

/** "Dil / Language": System / Türkçe / English chips. Applying one reloads the app in that language. */
function languageSetting(): HTMLElement {
  const stored = getPref("language");
  const current: LanguagePref = stored === "tr" || stored === "en" ? stored : "system";
  const chips = LANGUAGE_PREFS.map((value) => {
    const chip = h("div", { class: `chip focusable ${value === current ? "selected" : ""}`, lang: value === "system" ? getLanguage() : value }, LANGUAGE_NAMES[value]());
    chip.addEventListener("click", () => {
      if (value === (getPref("language") ?? "system")) return;
      setPref("language", value === "system" ? null : value);
      // Write the preference to DB8 before reloading so it survives the restart.
      const p = persist();
      void (p ? p.flush() : Promise.resolve()).then(() => location.reload(), () => location.reload());
    });
    return chip;
  });
  // The heading stays bilingual so the setting can be found whatever the current language is.
  return h("div", { class: "language-setting", "data-reveal": true },
    h("h2", null, "Dil / Language"),
    h("div", { class: "chips", "data-row": true }, chips));
}

function describe(source: PlaylistSource): string {
  return source.location.kind === "xtream"
    ? `Xtream · ${source.location.credentials.username}@${source.location.credentials.server}`
    : source.location.url;
}

function accountText(source: PlaylistSource): string {
  const a = source.account!;
  return [
    a.expiresAt ? t("Bitiş: {0}", new Date(a.expiresAt * 1000).toLocaleDateString(locale())) : t("Süresiz"),
    a.maxConnections !== undefined ? t("Bağlantı: {0}/{1}", a.activeConnections ?? 0, a.maxConnections) : undefined,
    a.isTrial ? t("Deneme") : undefined,
  ].filter(Boolean).join(" · ");
}

export function episodeLabel(item: PlaylistItem): string {
  return item.episode !== undefined ? t("S{0} · B{1}", item.season ?? 1, item.episode) : t("S{0}", item.season ?? 1);
}

// Detail & grid screens ---------------------------------------------------------------------

function screenLayer(content: HTMLElement): Layer {
  return { el: h("div", { class: "layer" }, content) };
}

function pushCategory(kind: "movie" | "series" | "live", name: string): void {
  const lib = app.library;
  if (!lib) return;
  const page = h("div", { class: "page", "data-vscroll": true, "data-pad-top": "60" });
  const render = () => {
    clear(page);
    page.scrollTop = 0;
    const section: SortSection = kind === "movie" ? "movies" : kind === "series" ? "series" : "live";
    const sort = sortChip(section, kind === "live" ? LIVE_SORTS : VOD_SORTS, () => { render(); focus(page.querySelector<HTMLElement>(".sort-chip")); });
    if (kind === "live") {
      const items = sortItems(lib.live.find((c) => c.name === name)?.items ?? [], getSort("live"));
      page.appendChild(h("div", { class: "page-header with-action" }, h("div", null, h("h1", null, groupLabel(name)), h("div", { class: "subtitle" }, t("{0} kanal", items.length))), sort));
      page.appendChild(h("div", { class: "grid-host" }, virtualGrid(page, items, { w: 320, h: 240, gap: 36 }, (item) => channelButton(item, items))));
    } else if (kind === "movie") {
      const items = sortItems(lib.movies.find((c) => c.name === name)?.items ?? [], getSort("movies"));
      page.appendChild(h("div", { class: "page-header with-action" }, h("div", null, h("h1", null, groupLabel(name)), h("div", { class: "subtitle" }, t("{0} film", items.length))), sort));
      page.appendChild(h("div", { class: "grid-host" }, virtualGrid(page, items, { w: 220, h: 400, gap: 36 }, movieCard)));
    } else {
      const series = sortSeries(lib.series.find((c) => c.name === name)?.series ?? [], getSort("series"));
      page.appendChild(h("div", { class: "page-header with-action" }, h("div", null, h("h1", null, groupLabel(name)), h("div", { class: "subtitle" }, t("{0} dizi", series.length))), sort));
      page.appendChild(h("div", { class: "grid" }, series.map(seriesCard)));
    }
  };
  render();
  pushLayer(screenLayer(page));
  requestAnimationFrame(() => focusFirst(page));
}

export function pushMovieDetail(item: PlaylistItem): void {
  const container = h("div", { class: "detail" });
  const render = (info: MovieInfo | null) => {
    clear(container);
    const pos = app.resumePosition(item);
    const actions = h("div", { class: "actions", "data-row": true },
      pos !== undefined
        ? [primaryButton(t("Devam Et · {0}", formatTime(pos)), "play", () => openPlayer(item, [item], pos), "autofocus"), glassButton(t("Baştan Başla"), "replay", () => openPlayer(item, [item]))]
        : primaryButton(t("Oynat"), "play", () => openPlayer(item, [item]), "autofocus"),
      glassButton(null, app.isFavorite(item) ? "star" : "starOutline", () => { favoriteToggle(item)(); render(info); }, "fav-btn"),
    );
    container.appendChild(backdrop(info?.backdrop, info?.poster ?? item.logo));
    container.appendChild(h("div", { class: "detail-content" },
      img(info?.poster ?? item.logo, "detail-poster", () => emptyArtwork(item.name), POSTER),
      h("div", { class: "detail-text" },
        h("div", { class: "eyebrow" }, item.group.toUpperCase()),
        h("h1", null, item.name),
        meta([info?.year, info?.durationText, info?.genre, rating(info?.rating), urlExtension(item.url).toUpperCase() || undefined]),
        info?.plot ? h("p", { class: "plot" }, info.plot) : null,
        actions,
        info?.director ? h("div", { class: "credit" }, h("span", null, t("Yönetmen ")), info.director) : null,
        info?.cast ? h("div", { class: "credit" }, h("span", null, t("Oyuncular ")), info.cast) : null,
      ),
    ));
    focusFirst(container);
  };
  pushLayer(screenLayer(container));
  render(null);
  void app.movieInfo(item).then((info) => { if (info && attached(container)) render(info); });
}

export function pushSeriesDetail(series: Series): void {
  const page = h("div", { class: "page detail-page", "data-vscroll": true, "data-pad-top": "0" });
  page.appendChild(backdrop(series.backdrop, series.logo));
  page.appendChild(h("div", { class: "center" }, h("div", { class: "spinner" }), h("p", { class: "muted" }, t("Bölümler yükleniyor…"))));
  const layer = screenLayer(page);
  pushLayer(layer);
  app.loadEpisodes(series).then((show) => { if (attached(page)) renderSeries(layer, page, show); }, (e) => {
    if (!attached(page)) return;
    clear(page);
    page.appendChild(h("div", { class: "center" }, emptyState(t("Bölümler yüklenemedi"), e instanceof Error ? e.message : String(e)),
      primaryButton(t("Tekrar Dene"), "refresh", () => { popLayer(); pushSeriesDetail(series); })));
    focusFirst(page);
  });
}

function renderSeries(layer: Layer, page: HTMLElement, show: Series): void {
  clear(page);
  const all = show.seasons.reduce((acc, s) => acc.concat(s.episodes), [] as PlaylistItem[]);
  // Where the series card says the viewer left off (the next episode after a finished one), or the first episode.
  const nextUp = () => {
    const last = app.seriesProgress(show);
    const episode = (last && all.find((e) => e.url === last.episode.url)) ?? all[0];
    return { episode, label: last && episode ? t("Devam Et · {0}", episodeLabel(episode)) : t("İzlemeye Başla") };
  };
  let next = nextUp();
  const play = (ep: PlaylistItem) => openPlayer(ep, show.seasons.find((s) => s.episodes.indexOf(ep) >= 0)?.episodes ?? [ep], app.resumePosition(ep));

  const playNext = next.episode ? primaryButton(next.label, "play", () => play(next.episode), "autofocus") : null;
  let cards: { ep: PlaylistItem; el: HTMLElement }[] = [];
  // Back from the player: update the bars and the button in place, so focus and scroll stay where they were.
  layer.onShow = () => {
    next = nextUp();
    const label = playNext?.querySelector("span");
    if (label) label.textContent = next.label;
    cards.forEach(({ ep, el }) => {
      const art = el.querySelector(".art")!, old = art.querySelector(".progress"), bar = progressBar(app.progressBar(ep));
      if (old) art.removeChild(old);
      if (bar) art.appendChild(bar);
    });
  };

  const top = h("div", { class: "series-hero", "data-reveal": true },
    backdrop(show.backdrop, show.logo),
    h("div", { class: "hero-content" },
      !show.backdrop ? img(show.logo, "hero-poster", () => emptyArtwork(show.name), POSTER) : null,
      h("div", { class: "hero-text" },
        h("div", { class: "eyebrow" }, show.group.toUpperCase()),
        h("h1", null, show.name),
        meta([show.year, show.genre, t("{0} sezon", show.seasons.length), t("{0} bölüm", all.length), rating(show.rating)]),
        show.plot ? h("p", { class: "plot" }, show.plot) : null,
        h("div", { class: "actions", "data-row": true },
          playNext,
          glassButton(null, app.isSeriesFavorite(show) ? "star" : "starOutline", () => {
            app.toggleSeriesFavorite(show);
            toast(app.isSeriesFavorite(show) ? t("Favorilere eklendi") : t("Favorilerden çıkarıldı"));
            renderSeries(layer, page, show);
          }),
        ),
        show.cast ? h("div", { class: "credit" }, h("span", null, t("Oyuncular ")), show.cast) : null,
      ),
    ),
  );
  page.appendChild(top);

  const episodesHost = h("div");
  const showSeason = (n: number) => {
    seasonChips.querySelectorAll(".chip").forEach((c) => c.classList.toggle("selected", (c as HTMLElement).dataset.n === String(n)));
    clear(episodesHost);
    cards = [];
    const season = show.seasons.find((s) => s.number === n);
    if (!season) { episodesHost.appendChild(emptyState(t("Bölüm bulunamadı"))); return; }
    cards = season.episodes.map((ep) => ({ ep, el: episodeCard(ep, show) }));
    episodesHost.appendChild(shelf(t("Sezon {0}", n), cards.map(({ ep, el }) => onSelect(el, () => play(ep)))));
  };
  const seasonChips = h("div", { class: "chips", "data-row": true, "data-hscroll": true }, show.seasons.map((s) => {
    const c = h("div", { class: "chip focusable", "data-n": String(s.number) }, t("Sezon {0}", s.number));
    c.addEventListener("click", () => showSeason(s.number));
    c.addEventListener("navfocus", () => showSeason(s.number));
    return c;
  }));
  if (show.seasons.length > 1) page.appendChild(h("div", { "data-reveal": true }, seasonChips));
  page.appendChild(episodesHost);
  if (show.seasons.length) showSeason(next.episode?.season ?? show.seasons[0].number); else episodesHost.appendChild(emptyState(t("Bölüm bulunamadı")));
  focusFirst(page);
}

function episodeCard(ep: PlaylistItem, show: Series): HTMLElement {
  let title = ep.name.startsWith(show.name) ? ep.name.substring(show.name.length) : ep.name;
  title = title.replace(/^[\s\-–|:.]+/, "").replace(/^S\d{1,3}\s*E\d{1,4}/i, "").replace(/^[\s\-–|:.]+/, "").trim() || t("Bölüm {0}", ep.episode ?? 0);
  return h("div", { class: "card episode focusable" },
    h("div", { class: "art" },
      img(ep.logo ?? show.backdrop ?? show.logo, "img", () => emptyArtwork(show.name, false), EPISODE),
      h("div", { class: "play-glyph" }, icon("play", 36)),
      progressBar(app.progressBar(ep)),
    ),
    h("div", { class: "eyebrow small" }, t("BÖLÜM {0}", ep.episode ?? "")),
    h("div", { class: "title strong" }, title),
    ep.duration > 0 ? h("div", { class: "subtitle" }, t("{0} dk", Math.round(ep.duration / 60))) : null,
  );
}

// Playlists ---------------------------------------------------------------------------------

export function welcomeLayer(): Layer {
  const el = h("div", { class: "layer welcome" },
    h("img", { src: "largeIcon.png", class: "welcome-icon", alt: "" }),
    h("h1", null, t("HLS Stream Player'a Hoş Geldiniz")),
    h("p", null, t("Başlamak için Xtream Codes hesabınızı ya da M3U playlist adresinizi ekleyin.")),
    h("p", null, t("Canlı yayınlar, filmler ve diziler otomatik olarak ayrılır.")),
    h("div", { class: "actions", "data-row": true }, primaryButton(t("Playlist Ekle"), "add", pushAddPlaylist, "autofocus"), glassButton(t("Mac ile Aktar"), "tv", pushTransfer)),
  );
  return { el };
}

export function pushAddPlaylist(): void {
  let xtream = true;
  const field = (label: string, placeholder = "", type = "text") => {
    const input = h("input", { class: "text-input focusable", type, placeholder });
    return { input, el: h("label", { class: "field", "data-reveal": true }, h("span", null, label), input) };
  };
  const name = field(t("Ad"), t("Örn. Ev Listesi"));
  const server = field(t("Sunucu"), t("http://sunucu.com:8080"));
  const user = field(t("Kullanıcı adı"));
  const pass = field(t("Şifre"), "", "password");
  const url = field(t("M3U adresi"), t("http://sunucu:8080/get.php?username=…&type=m3u_plus"));
  const agent = field("User-Agent", t("İsteğe bağlı; sağlayıcınız istiyorsa"));
  const error = h("div", { class: "error" });
  const hint = h("p", { class: "muted" }, t("İpucu: Sağlayıcınızın verdiği get.php?username=…&password=… linkini Sunucu alanına yapıştırırsanız bilgiler otomatik dolar."));
  const typingHelp = h("p", { class: "muted help" }, t("Yazmak için alanı seçip OK'a basın (veya tıklayın). Klavyede Enter ile sonraki alana geçin; Geri klavyeyi kapatır."));
  // Pasting a full panel link fills every field.
  server.input.addEventListener("input", () => {
    if (server.input.value.indexOf("username=") < 0) return;
    const c = parseCredentials(server.input.value);
    if (!c) return;
    server.input.value = c.server; user.input.value = c.username; pass.input.value = c.password;
    if (!name.input.value) name.input.value = c.server.replace(/^https?:\/\//, "").split(":")[0];
  });
  const xtreamChip = h("div", { class: "chip focusable selected autofocus" }, "Xtream Codes");
  const m3uChip = h("div", { class: "chip focusable" }, "M3U URL");
  const fields = h("div");
  const renderFields = () => {
    xtreamChip.classList.toggle("selected", xtream);
    m3uChip.classList.toggle("selected", !xtream);
    clear(fields);
    fields.appendChild(name.el);
    if (xtream) { fields.appendChild(server.el); fields.appendChild(user.el); fields.appendChild(pass.el); fields.appendChild(hint); } else fields.appendChild(url.el);
    if (SENDS_USER_AGENT) fields.appendChild(agent.el);
  };
  xtreamChip.addEventListener("click", () => { xtream = true; renderFields(); });
  m3uChip.addEventListener("click", () => { xtream = false; renderFields(); });
  renderFields();

  const layer: Layer = { el: h("div", { class: "layer" }) };
  let busy = false;
  const addBtn = primaryButton(t("Ekle"), "add", async () => {
    if (busy) return;
    error.textContent = "";
    let source: PlaylistSource;
    const id = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
    if (xtream) {
      const c = parseCredentials(server.input.value, user.input.value.trim(), pass.input.value.trim());
      if (!c) { error.textContent = t("Sunucu, kullanıcı adı ve şifre gerekli."); return; }
      source = { id, name: name.input.value.trim() || c.server.replace(/^https?:\/\//, "").split(":")[0], location: { kind: "xtream", credentials: c } };
    } else {
      const u = url.input.value.trim();
      if (!/^https?:\/\//i.test(u)) { error.textContent = t("Geçerli bir http(s) adresi girin."); return; }
      source = { id, name: name.input.value.trim() || u.replace(/^https?:\/\//, "").split("/")[0], location: { kind: "remote", url: u } };
    }
    const userAgent = agent.input.value.trim();
    if (userAgent) source = { ...source, userAgent };
    busy = true;
    (addBtn.querySelector("span") as HTMLElement).textContent = t("Yükleniyor…");
    try {
      await app.addSource(source);
      // Adding the first playlist swaps the welcome screen for the tabs (see main.ts), which already
      // removed this form. Popping again would close the new tabs screen and leave a blank page.
      if (layers[layers.length - 1] === layer) popLayer();
      toast(t("Playlist eklendi"));
    } catch (e) {
      error.textContent = e instanceof Error ? e.message : String(e);
    }
    busy = false;
    (addBtn.querySelector("span") as HTMLElement).textContent = t("Ekle");
  });

  const page = h("div", { class: "page form", "data-vscroll": true, "data-pad-top": "60" },
    h("h1", null, t("Playlist Ekle")),
    typingHelp,
    h("div", { class: "chips", "data-row": true }, xtreamChip, m3uChip),
    fields,
    error,
    h("div", { class: "actions", "data-row": true, "data-reveal": true }, addBtn, glassButton(t("Vazgeç"), null, () => popLayer())),
  );
  layer.el.appendChild(page);
  pushLayer(layer);
  requestAnimationFrame(() => focusFirst(page));
}

export function formatTime(seconds: number): string {
  if (!isFinite(seconds) || seconds < 0) return "--:--";
  const s = Math.floor(seconds);
  const pad = (n: number) => (n < 10 ? `0${n}` : String(n));
  return s >= 3600 ? `${Math.floor(s / 3600)}:${pad(Math.floor(s / 60) % 60)}:${pad(s % 60)}` : `${pad(Math.floor(s / 60))}:${pad(s % 60)}`;
}
