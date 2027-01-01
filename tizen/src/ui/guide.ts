import { fetchGuide, nowNext, programmesOf, type GuideData, type NowNext, type Programme } from "../core/xmltv.ts";
import type { PlaylistItem } from "../core/models.ts";
import { loadGuide, saveGuide, type PlaylistSource } from "../core/store.ts";
import { XtreamClient, xtreamStreamId } from "../core/xtream.ts";
import { attached, h } from "./dom.ts";
import { app } from "./state.ts";

const MINUTE = 60_000, HOUR = 60 * MINUTE;
/** An XMLTV guide is downloaded again after this time; what is kept reaches much further. */
const REFRESH = 12 * HOUR;
const RETRY = 10 * MINUTE;
/** Panel requests at the same time, so that a page of channels does not look like an attack. */
const PARALLEL = 3;

interface Job { item: PlaylistItem; limit: number; wanted: () => boolean; done: ((list: Programme[] | undefined) => void)[] }

/**
 * Programme guide of the selected playlist. Xtream panels are asked per channel, for the channels on screen only
 * (their full guide is often over 100 MB); M3U lists and guide addresses entered by hand use one XMLTV file.
 */
class Guide {
  private key = "";
  private data: GuideData | null = null;
  private loading: Promise<void> | null = null;
  private failedAt = 0;
  private panel = new Map<string, { at: number; limit: number; list: Programme[] }>();
  private jobs: Job[] = [];
  private active = 0;

  /** Address of the XMLTV file in use; undefined for an Xtream panel's own guide or when there is none. */
  get url(): string | undefined {
    const source = app.selected;
    return source?.epgUrl || (source?.location.kind === "remote" ? app.library?.epgUrl : undefined);
  }
  get available(): boolean { return !!this.url || app.selected?.location.kind === "xtream"; }
  get failed(): boolean { this.sync(); return !!this.url && !this.data && this.failedAt > 0; }

  private sync(): void {
    const key = `${app.selectedId}|${this.url ?? ""}`;
    if (key === this.key) return;
    this.key = key;
    this.data = null;
    this.loading = null;
    this.failedAt = 0;
    this.panel.clear();
    this.jobs.forEach((j) => j.done.forEach((f) => f(undefined)));
    this.jobs = [];
  }

  /** Programmes that are already here; undefined when they have to be requested. */
  known(item: PlaylistItem): Programme[] | undefined {
    this.sync();
    const list = this.url ? this.data && programmesOf(this.data, item) : this.panel.get(item.url)?.list;
    if (!list) return undefined;
    const shift = (app.selected?.epgShift ?? 0) * HOUR;
    return shift ? list.map((p) => ({ ...p, start: p.start + shift, end: p.end + shift })) : list;
  }

  /** `wanted` is asked again when the request's turn comes: the channel may have left the screen by then. */
  async load(item: PlaylistItem, limit: number, wanted: () => boolean = () => true): Promise<Programme[] | undefined> {
    this.sync();
    if (!this.available) return undefined;
    if (this.url) { await this.loadFile(); return this.known(item); }
    const cached = this.panel.get(item.url), now = Date.now();
    if (cached && cached.limit >= limit && now - cached.at < 30 * MINUTE
      && (!cached.list.length || cached.list[cached.list.length - 1].end > now)) return this.known(item);
    await new Promise<Programme[] | undefined>((resolve) => {
      const same = this.jobs.find((j) => j.item.url === item.url && j.limit >= limit);
      if (same) { same.done.push(resolve); const before = same.wanted; same.wanted = () => before() || wanted(); return; }
      this.jobs.push({ item, limit, wanted, done: [resolve] });
      this.next();
    });
    return this.known(item);
  }

  private next(): void {
    const source = app.selected;
    while (this.active < PARALLEL && this.jobs.length) {
      const job = this.jobs.pop()!;  // newest first: what came on screen last is being looked at
      const id = xtreamStreamId(job.item.url);
      if (!id || source?.location.kind !== "xtream" || !job.wanted()) { job.done.forEach((f) => f(undefined)); continue; }
      const key = this.key;
      this.active++;
      new XtreamClient(source.location.credentials).fetchShortEpg(id, job.limit).catch(() => [] as Programme[]).then((list) => {
        this.active--;
        if (key === this.key) this.panel.set(job.item.url, { at: Date.now(), limit: job.limit, list });
        job.done.forEach((f) => f(list));
        this.next();
      });
    }
  }

  private loadFile(): Promise<void> {
    if (this.loading) return this.loading;
    if (this.failedAt && Date.now() - this.failedAt < RETRY) return Promise.resolve();
    const key = this.key, url = this.url!, source = app.selected!, channels = app.library?.allLive ?? [];
    const current = () => key === this.key;
    const work = async () => {
      const cached = await loadGuide(source.id).catch(() => null);
      if (!current()) return;
      if (cached && cached.url === url) {
        this.data = cached.data;
        if (Date.now() - cached.at < REFRESH) { this.expire(cached.at, key); return; }
        this.changed();
      }
      try {
        const now = Date.now();
        const data = await fetchGuide(url, channels, { from: now - 15 * HOUR, to: now + 48 * HOUR });
        if (!current()) return;
        this.data = data;
        this.failedAt = 0;
        this.expire(now, key);
        this.changed();
        void saveGuide(source.id, { url, at: now, data }).catch(() => undefined);
      } catch {
        if (!current()) return;
        this.failedAt = Date.now();
        this.loading = null;
      }
    };
    this.loading = work();
    return this.loading;
  }

  /** Lets the file be downloaded again when it is old (the TV may stay on for days). */
  private expire(at: number, key: string): void {
    setTimeout(() => { if (key === this.key) this.loading = null; }, Math.max(MINUTE, at + REFRESH - Date.now()));
  }

  /** Called when programmes arrived that nobody is waiting for. */
  onChange: (() => void)[] = [];
  private changed(): void { this.onChange.forEach((fn) => fn()); }
}

export const guide = new Guide();

export function sourceShift(source: PlaylistSource): number { return source.epgShift ?? 0; }

/** "20:30", in the TV's time zone. */
export function clock(ms: number): string {
  const d = new Date(ms);
  return `${d.getHours() < 10 ? "0" : ""}${d.getHours()}:${d.getMinutes() < 10 ? "0" : ""}${d.getMinutes()}`;
}

export const fractionOf = (p: Programme, at = Date.now()) => Math.max(0, Math.min(1, (at - p.start) / (p.end - p.start)));

// Now / next on cards, lists and in the player ------------------------------------------------

interface Bound { el: HTMLElement; item: PlaylistItem; render: (info: NowNext) => void; seen: boolean; since: number }
let bound: Bound[] = [];
let observer: IntersectionObserver | null = null;
let timer = 0;

/**
 * Calls `render` with a channel's current and next programme once `el` is on screen, and again as time passes.
 * Nothing is requested for channels that are never scrolled to, nor for playlists without a guide.
 */
export function bindNow(el: HTMLElement, item: PlaylistItem, render: (info: NowNext) => void): void {
  if (item.type !== "live" || !guide.available || typeof IntersectionObserver === "undefined") return;
  const b: Bound = { el, item, render, seen: false, since: Date.now() };
  bound.push(b);
  if (!observer) observer = new IntersectionObserver((entries) => {
    entries.forEach((e) => {
      const hit = bound.find((x) => x.el === e.target);
      if (!hit) return;
      hit.seen = e.isIntersecting || e.intersectionRatio > 0;  // `isIntersecting` only exists from Chromium 58
      if (hit.seen) update(hit);
    });
  });
  observer.observe(el);
  const known = guide.known(item);
  if (known) render(nowNext(known));
  if (!timer) {
    timer = window.setInterval(refresh, 30_000);
    guide.onChange.push(refresh);
  }
}

function update(b: Bound): void {
  void guide.load(b.item, 4, () => b.seen && attached(b.el)).then((list) => { if (list && attached(b.el)) b.render(nowNext(list)); });
}

function refresh(): void {
  bound = bound.filter((b) => {
    // Cards are bound shortly before they are added to the page.
    const keep = attached(b.el) || Date.now() - b.since < 10_000;
    if (!keep) observer?.unobserve(b.el);
    return keep;
  });
  bound.forEach((b) => { if (b.seen) update(b); });
}

/** One line with the running programme, empty until it is known. `bar` also gets its progress. */
export function nowLine(item: PlaylistItem, bar?: HTMLElement): HTMLElement {
  const el = h("div", { class: "now-line" });
  bindNow(el, item, ({ now }) => {
    el.textContent = now ? now.title : "";
    if (!bar) return;
    bar.style.display = now ? "" : "none";
    if (now) (bar.firstElementChild as HTMLElement).style.width = `${fractionOf(now) * 100}%`;
  });
  return el;
}
