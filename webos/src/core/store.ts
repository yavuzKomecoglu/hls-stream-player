import type { PlaylistItem } from "./models.ts";
import { palmBridgeCall, Persist } from "./persist.ts";
import type { GuideData } from "./xmltv.ts";
import type { XtreamAccount, XtreamCatalog, XtreamCredentials } from "./xtream.ts";

export type Location = { kind: "remote"; url: string } | { kind: "xtream"; credentials: XtreamCredentials };

export interface PlaylistSource {
  id: string;
  name: string;
  location: Location;
  /** Sent with the streams where the TV's player can (see `SENDS_USER_AGENT` in platform/media.ts). */
  userAgent?: string;
  /** XMLTV guide entered by hand; otherwise the list's or the panel's own guide is used. */
  epgUrl?: string;
  /** Hours added to the guide's times. */
  epgShift?: number;
  lastUpdated?: number;
  account?: XtreamAccount;
}

export interface HistoryEntry {
  item: PlaylistItem;
  watchedAt: number;
  /** Set once the item was played to the end (> 95 %); absent in old saves and while unfinished. */
  finished?: boolean;
}

/** Per-playlist user state: favorites, watch history and resume positions. */
export interface UserState {
  favorites: Record<string, PlaylistItem>;
  history: HistoryEntry[];
  resume: Record<string, number>;
  /** Durations reported by the player for items with a resume position (progress bars); absent in old saves. */
  durations?: Record<string, number>;
  /** When each movie / episode was last played to the end, oldest first (full progress bars); absent in old saves. */
  watched?: Record<string, number>;
}

export const emptyState = (): UserState => ({ favorites: {}, history: [], resume: {} });

/** Strips the transient search key before persisting. */
const plain = (item: PlaylistItem): PlaylistItem => ({ ...item, key: undefined });

export function toggleFavorite(s: UserState, item: PlaylistItem): UserState {
  const favorites = { ...s.favorites };
  if (favorites[item.url]) delete favorites[item.url]; else favorites[item.url] = plain(item);
  return { ...s, favorites };
}

export function recordWatched(s: UserState, item: PlaylistItem, now = Date.now(), limit = 100): UserState {
  return { ...s, history: [{ item: plain(item), watchedAt: now }, ...s.history.filter((h) => h.item.url !== item.url)].slice(0, limit) };
}

/** Marks an item as watched to the end. Kept apart from the history, which is short and shared with live channels. */
export function markWatched(s: UserState, url: string, now = Date.now(), limit = 1000): UserState {
  const watched = { ...s.watched };
  delete watched[url];  // re-added as the newest
  watched[url] = now;
  const urls = Object.keys(watched);
  for (let i = 0; i < urls.length - limit; i++) delete watched[urls[i]];
  return { ...s, watched };
}

/** Saves from before `watched` existed: take over what the history still knows. */
export function migrateWatched(s: UserState): UserState {
  if (s.watched) return s;
  return s.history.filter((h) => h.finished).reverse().reduce<UserState>((acc, h) => markWatched(acc, h.item.url, h.watchedAt), { ...s, watched: {} });
}

/**
 * Stores a resume position, dropping it when the item is (almost) finished; the item is then marked as watched,
 * which a missing position alone cannot tell (it is also dropped for the first 30 s). Its history entry remembers
 * whether the last viewing was finished. `ended`: played to the end, even if the player reports no duration.
 */
export function withResume(s: UserState, seconds: number, duration: number, item: PlaylistItem, ended = false): UserState {
  const resume = { ...s.resume };
  const durations = { ...s.durations };
  const finished = ended || (duration > 0 && seconds > duration * 0.95);
  if (seconds < 30 || finished) {
    delete resume[item.url];
    delete durations[item.url];
  } else {
    resume[item.url] = seconds;
    if (duration > 0) durations[item.url] = duration;
  }
  const history = s.history.map((h) => (h.item.url !== item.url || !!h.finished === finished ? h : { ...h, finished: finished || undefined }));
  const next = { ...s, resume, durations, history };
  return finished ? markWatched(next, item.url) : next;
}

// localStorage (small JSON) ---------------------------------------------------------------

const ls = (): Storage | null => { try { return window.localStorage; } catch { return null; } };

let persistInstance: Persist | null = null;
/** DB8 mirror of the settings below, so they survive app updates (see persist.ts). */
export function persist(): Persist | null {
  if (!persistInstance) {
    const storage = ls();
    if (storage) persistInstance = new Persist(palmBridgeCall(), storage);
  }
  return persistInstance;
}
const changed = () => persist()?.schedule();

export function loadSources(): PlaylistSource[] {
  try { return JSON.parse(ls()?.getItem("hsp.sources") || "[]"); } catch { return []; }
}
export function saveSources(sources: PlaylistSource[]): void { ls()?.setItem("hsp.sources", JSON.stringify(sources)); changed(); }
export function loadState(id: string): UserState {
  try { return migrateWatched({ ...emptyState(), ...JSON.parse(ls()?.getItem(`hsp.state.${id}`) || "{}") }); } catch { return emptyState(); }
}
export function saveState(id: string, s: UserState): void { ls()?.setItem(`hsp.state.${id}`, JSON.stringify(s)); changed(); }
export function getPref(key: string): string | null { return ls()?.getItem(`hsp.pref.${key}`) ?? null; }
export function setPref(key: string, value: string | null): void {
  if (value === null) ls()?.removeItem(`hsp.pref.${key}`); else ls()?.setItem(`hsp.pref.${key}`, value);
  changed();
}

// IndexedDB (large playlist payloads; localStorage is only a few MB on TVs) -----------------

export type Payload = { kind: "m3u"; text: string } | { kind: "xtream"; catalog: XtreamCatalog };

/** A database that never answers must not keep the app on the loading screen; the playlist is downloaded again instead. */
const LOAD_TIMEOUT = 12_000;

function db(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open("hlsstreamplayer", 1);
    req.onupgradeneeded = () => req.result.createObjectStore("payloads");
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

/** The guide is kept next to the playlist it belongs to. */
export interface CachedGuide { url: string; at: number; data: GuideData }
const guideKey = (id: string) => `guide:${id}`;

export async function loadGuide(id: string): Promise<CachedGuide | null> {
  return (await run<CachedGuide | undefined>("readonly", (payloads) => payloads.get(guideKey(id)))) ?? null;
}
export async function saveGuide(id: string, guide: CachedGuide): Promise<void> {
  await run("readwrite", (payloads) => payloads.put(guide, guideKey(id)));
}

/** Runs one request in its own transaction and settles when the transaction does. */
async function run<T>(mode: IDBTransactionMode, request: (payloads: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const d = await db();
  try {
    return await new Promise<T>((resolve, reject) => {
      const tx = d.transaction("payloads", mode);
      const req = request(tx.objectStore("payloads"));
      tx.oncomplete = () => resolve(req.result);
      // Running out of storage while committing only fires `abort`, not `error`.
      tx.onabort = tx.onerror = () => reject(tx.error ?? req.error ?? new Error("IndexedDB transaction aborted"));
    });
  } finally {
    d.close();
  }
}

/** The cached playlist; null when there is none. Rejects when the database fails or does not answer in time. */
export function loadPayload(id: string, timeout = LOAD_TIMEOUT): Promise<Payload | null> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error("IndexedDB timeout")), timeout);
    run<Payload | undefined>("readonly", (payloads) => payloads.get(id))
      .then((v) => { clearTimeout(timer); resolve(v ?? null); }, (e) => { clearTimeout(timer); reject(e); });
  });
}

/** May take long or never settle on a TV with a broken database: do not make the user wait for it. */
export async function savePayload(id: string, payload: Payload): Promise<void> {
  await run("readwrite", (payloads) => payloads.put(payload, id));
}

export async function deletePayload(id: string): Promise<void> {
  ls()?.removeItem(`hsp.state.${id}`);
  changed();
  try { await run("readwrite", (payloads) => payloads.delete(id)); } catch { /* only a leftover cache entry */ }
  try { await run("readwrite", (payloads) => payloads.delete(guideKey(id))); } catch { /* same */ }
}
