import type { PlaylistItem } from "./models.ts";
import { palmBridgeCall, Persist } from "./persist.ts";
import type { XtreamAccount, XtreamCatalog, XtreamCredentials } from "./xtream.ts";

export type Location = { kind: "remote"; url: string } | { kind: "xtream"; credentials: XtreamCredentials };

export interface PlaylistSource {
  id: string;
  name: string;
  location: Location;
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

/**
 * Stores a resume position, dropping it when the item is (almost) finished. The item's history entry remembers
 * whether it was finished, which a missing position alone cannot tell (it is also dropped for the first 30 s).
 */
export function withResume(s: UserState, seconds: number, duration: number, item: PlaylistItem): UserState {
  const resume = { ...s.resume };
  const durations = { ...s.durations };
  const finished = duration > 0 && seconds > duration * 0.95;
  if (seconds < 30 || finished) {
    delete resume[item.url];
    delete durations[item.url];
  } else {
    resume[item.url] = seconds;
    if (duration > 0) durations[item.url] = duration;
  }
  const history = s.history.map((h) => (h.item.url !== item.url || !!h.finished === finished ? h : { ...h, finished: finished || undefined }));
  return { ...s, resume, durations, history };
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
  try { return { ...emptyState(), ...JSON.parse(ls()?.getItem(`hsp.state.${id}`) || "{}") }; } catch { return emptyState(); }
}
export function saveState(id: string, s: UserState): void { ls()?.setItem(`hsp.state.${id}`, JSON.stringify(s)); changed(); }
export function getPref(key: string): string | null { return ls()?.getItem(`hsp.pref.${key}`) ?? null; }
export function setPref(key: string, value: string | null): void {
  if (value === null) ls()?.removeItem(`hsp.pref.${key}`); else ls()?.setItem(`hsp.pref.${key}`, value);
  changed();
}

// IndexedDB (large playlist payloads; localStorage is only a few MB on TVs) -----------------

export type Payload = { kind: "m3u"; text: string } | { kind: "xtream"; catalog: XtreamCatalog };

function db(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open("hlsstreamplayer", 1);
    req.onupgradeneeded = () => req.result.createObjectStore("payloads");
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

export async function loadPayload(id: string): Promise<Payload | null> {
  const d = await db();
  return new Promise((resolve) => {
    const req = d.transaction("payloads").objectStore("payloads").get(id);
    req.onsuccess = () => resolve((req.result as Payload) ?? null);
    req.onerror = () => resolve(null);
  });
}

export async function savePayload(id: string, payload: Payload): Promise<void> {
  const d = await db();
  return new Promise((resolve, reject) => {
    const tx = d.transaction("payloads", "readwrite");
    tx.objectStore("payloads").put(payload, id);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function deletePayload(id: string): Promise<void> {
  const d = await db();
  d.transaction("payloads", "readwrite").objectStore("payloads").delete(id);
  ls()?.removeItem(`hsp.state.${id}`);
  changed();
}
