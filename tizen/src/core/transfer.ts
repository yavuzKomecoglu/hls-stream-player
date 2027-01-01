import type { PlaylistItem } from "./models.ts";
import { emptyState, markWatched, migrateWatched, type HistoryEntry, type PlaylistSource, type UserState } from "./store.ts";

/**
 * Mac ↔ TV transfer over the local network: the TV side of `StreamCore/TVTransfer.swift`, which describes the
 * protocol. Everything sent is encrypted with a key made from a fresh key agreement and the code shown on the Mac.
 */

export interface TransferEntry { source: PlaylistSource; state: UserState }

/** Optional playlist fields that only some versions know; passed on as they are. */
type Extras = { userAgent?: string; epgUrl?: string; epgShift?: number };

const PORT = 48620;

export type TransferFailure = "unsupported" | "unreachable" | "code" | "failed";

export class TransferError extends Error {
  reason: TransferFailure;
  constructor(reason: TransferFailure) {
    super(reason);
    this.reason = reason;
  }
}

/** "192.168.1.20", "http://192.168.1.20:48620/" → base URL; null when it is no address. */
export function transferAddress(text: string): string | null {
  const m = /^(?:http:\/\/)?([a-z0-9][a-z0-9.-]*)(?::(\d{1,5}))?\/?$/i.exec(text.trim().replace(/,/g, "."));
  return m ? `http://${m[1]}:${m[2] || PORT}` : null;
}

// Encryption ------------------------------------------------------------------------------

const utf8 = (text: string) => new TextEncoder().encode(text);

export function toBase64(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += 8192) s += String.fromCharCode.apply(null, Array.from(bytes.subarray(i, i + 8192)));
  return btoa(s);
}

export function fromBase64(text: string): Uint8Array<ArrayBuffer> {
  const s = atob(text.trim());
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}

const toUrl = (b: string) => b.replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const fromUrl = (b: string) => b.replace(/-/g, "+").replace(/_/g, "/");

function concat(...parts: Uint8Array[]): Uint8Array<ArrayBuffer> {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
}

const CURVE = { name: "ECDH", namedCurve: "P-256" };

/** Keys travel as x ‖ y and are imported as JWK, which every TV browser understands. */
const jwk = (raw: Uint8Array): JsonWebKey => ({ kty: "EC", crv: "P-256", x: toUrl(toBase64(raw.subarray(0, 32))), y: toUrl(toBase64(raw.subarray(32, 64))), ext: true });

export async function newKeyPair(): Promise<{ privateKey: CryptoKey; raw: Uint8Array }> {
  const pair = await crypto.subtle.generateKey(CURVE, true, ["deriveBits"]) as CryptoKeyPair;
  const key = await crypto.subtle.exportKey("jwk", pair.publicKey);
  return { privateKey: pair.privateKey, raw: concat(fromBase64(fromUrl(key.x!)), fromBase64(fromUrl(key.y!))) };
}

export async function deriveKeys(privateKey: CryptoKey, server: Uint8Array, client: Uint8Array, code: string): Promise<{ request: CryptoKey; reply: CryptoKey }> {
  const peer = await crypto.subtle.importKey("jwk", jwk(server), CURVE, false, []);
  const secret = await crypto.subtle.deriveBits({ name: "ECDH", public: peer }, privateKey, 256);
  const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveBits"]);
  const key = async (direction: string) => {
    const info = concat(utf8(`hls-stream-player transfer v1 ${direction}`), server, client);
    const bits = await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt: utf8(code), info }, base, 256);
    return crypto.subtle.importKey("raw", bits, "AES-GCM", false, ["encrypt", "decrypt"]);
  };
  return { request: await key("request"), reply: await key("reply") };
}

export async function seal(text: string, key: CryptoKey): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  return toBase64(concat(iv, new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, utf8(text)))));
}

export async function unseal(text: string, key: CryptoKey): Promise<string> {
  const data = fromBase64(text);
  return new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: data.subarray(0, 12) }, key, data.subarray(12)));
}

function timeout<T>(work: Promise<T>, ms: number): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new TransferError("unreachable")), ms);
    work.then((v) => { clearTimeout(timer); resolve(v); }, () => { clearTimeout(timer); reject(new TransferError("unreachable")); });
  });
}

interface Reply { device: string; payload?: { entries: unknown[] } }

async function exchange(base: string, code: string, request: unknown): Promise<Reply> {
  if (typeof crypto === "undefined" || !crypto.subtle) throw new TransferError("unsupported");
  const hello = await timeout(fetch(`${base}/v1/key`).then((r) => (r.ok ? r.text() : Promise.reject(new Error()))), 8000);
  let server: Uint8Array;
  try { server = fromBase64(hello); } catch { throw new TransferError("unreachable"); }
  if (server.length !== 64) throw new TransferError("unreachable");  // something else answers at this address
  let own, keys, body: string;
  try {
    own = await newKeyPair();
    keys = await deriveKeys(own.privateKey, server, own.raw, code);
    body = JSON.stringify({ key: toBase64(own.raw), data: await seal(JSON.stringify(request), keys.request) });
  } catch { throw new TransferError("unsupported"); }
  // A plain text body needs no CORS preflight.
  const { status, text } = await timeout(fetch(`${base}/v1/transfer`, { method: "POST", body }).then((r) => r.text().then((text) => ({ status: r.status, text }))), 30000);
  if (status === 403) throw new TransferError("code");
  if (status !== 200) throw new TransferError("failed");
  try { return JSON.parse(await unseal(text, keys.reply)); } catch { throw new TransferError("failed"); }
}

/** The Mac's playlists with favorites and history. */
export async function receiveFromMac(base: string, code: string): Promise<{ device: string; entries: TransferEntry[] }> {
  const reply = await exchange(base, code, { action: "get" });
  return { device: reply.device, entries: (reply.payload?.entries ?? []).map(entryFromMac).filter((e): e is TransferEntry => !!e) };
}

/** Adds this TV's playlists, favorites and history to the Mac's; returns the Mac's name. */
export async function sendToMac(base: string, code: string, entries: TransferEntry[], device: string): Promise<string> {
  return (await exchange(base, code, { action: "send", payload: { version: 1, device, entries: entries.map(entryToMac) } })).device;
}

// The Mac app's JSON ----------------------------------------------------------------------

/* eslint-disable @typescript-eslint/no-explicit-any */
type Json = any;

const isoDate = (ms: number) => new Date(ms).toISOString().replace(/\.\d+Z$/, "Z");

function mapValues<A, B>(o: Record<string, A> | undefined, fn: (v: A) => B): Record<string, B> {
  const out: Record<string, B> = {};
  for (const k of Object.keys(o ?? {})) out[k] = fn(o![k]);
  return out;
}

const itemToMac = ({ key: _, tvgId, ...item }: PlaylistItem): Json => ({ ...item, tvgID: tvgId });

function itemFromMac({ tvgID, tvgName: _, ...item }: Json): PlaylistItem {
  return tvgID ? { ...item, tvgId: tvgID } : item;
}

const randomId = () => `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;

function uuid(): string {
  const b = Array.from(crypto.getRandomValues(new Uint8Array(16)));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const s = b.map((x) => (x < 16 ? "0" : "") + x.toString(16)).join("");
  return [s.slice(0, 8), s.slice(8, 12), s.slice(12, 16), s.slice(16, 20), s.slice(20)].join("-");
}

export function entryToMac({ source, state }: TransferEntry): Json {
  const { userAgent, epgUrl, epgShift } = source as PlaylistSource & Extras;
  const loc = source.location;
  return {
    source: {
      id: uuid(), name: source.name, userAgent, epgURL: epgUrl, epgShift,
      location: loc.kind === "xtream" ? { xtream: { _0: loc.credentials } } : { remote: { _0: loc.url } },
    },
    state: {
      favorites: mapValues(state.favorites, itemToMac),
      history: state.history.map((h) => ({ item: itemToMac(h.item), watchedAt: isoDate(h.watchedAt), finished: h.finished })),
      resumePositions: state.resume,
      durations: state.durations,
      watched: mapValues(state.watched, isoDate),
    },
  };
}

/** null for playlists that are files on the Mac. */
export function entryFromMac({ source, state }: Json): TransferEntry | null {
  const loc = source.location;
  const location: PlaylistSource["location"] | null = loc.xtream ? { kind: "xtream", credentials: loc.xtream._0 } : loc.remote ? { kind: "remote", url: loc.remote._0 } : null;
  if (!location) return null;
  const out: PlaylistSource & Extras = { id: randomId(), name: source.name, location };
  if (source.userAgent) out.userAgent = source.userAgent;
  if (source.epgURL) out.epgUrl = source.epgURL;
  if (source.epgShift) out.epgShift = source.epgShift;
  const watched = mapValues(state.watched as Record<string, string> | undefined, Date.parse);
  const ordered: Record<string, number> = {};  // oldest first
  for (const k of Object.keys(watched).sort((a, b) => watched[a] - watched[b])) ordered[k] = watched[k];
  return {
    source: out,
    state: migrateWatched({
      ...emptyState(),
      favorites: mapValues(state.favorites as Record<string, Json>, itemFromMac),
      history: (state.history ?? []).map((h: Json): HistoryEntry => ({ item: itemFromMac(h.item), watchedAt: Date.parse(h.watchedAt), ...(h.finished ? { finished: true } : {}) })),
      resume: state.resumePositions ?? {},
      durations: state.durations ?? {},
      ...(state.watched ? { watched: ordered } : {}),
    }),
  };
}

// Merging (same rules as `SyncMerge` in the Mac app) ------------------------------------------

/** Tells "the same playlist" on two devices. */
function identity(source: PlaylistSource): string {
  if (source.location.kind === "remote") return `m3u:${source.location.url}`;
  const { server, username } = source.location.credentials;
  const m = /^(?:[a-z]+:\/\/)?(?:[^@/]*@)?([^:/]+)(?::(\d+))?/i.exec(server);
  return `xtream:${m ? m[1].toLowerCase() : server}:${(m && m[2]) || 80}:${username.toLowerCase()}`;
}

/** Union of both sides. Playlists known here keep their id and name and take the other side's password. */
export function mergeEntries(local: TransferEntry[], remote: TransferEntry[]): TransferEntry[] {
  const out = local.slice();
  for (const theirs of remote) {
    const i = out.findIndex((e) => identity(e.source) === identity(theirs.source));
    if (i < 0) { out.push(theirs); continue; }
    const { source, state } = out[i];
    const location = source.location.kind === "xtream" && theirs.source.location.kind === "xtream"
      ? { kind: "xtream" as const, credentials: { ...source.location.credentials, password: theirs.source.location.credentials.password } } : source.location;
    out[i] = { source: { ...source, location }, state: mergeStates(state, theirs.state) };
  }
  return out;
}

export function mergeStates(a: UserState, b: UserState, historyLimit = 100): UserState {
  const latest: Record<string, HistoryEntry> = {};
  for (const h of a.history.concat(b.history)) {
    if (!latest[h.item.url] || latest[h.item.url].watchedAt < h.watchedAt) latest[h.item.url] = h;
  }
  const lastSeen = (s: UserState) => {
    const at: Record<string, number> = {};
    for (const h of s.history) at[h.item.url] = h.watchedAt;
    return at;
  };
  const inA = lastSeen(a), inB = lastSeen(b);
  const resume: Record<string, number> = {}, durations: Record<string, number> = {};
  for (const url of Object.keys({ ...a.resume, ...b.resume })) {
    // The device that played it last decides; no position there means it was finished.
    const ta = inA[url] || 0, tb = inB[url] || 0;
    const position = ta === tb ? a.resume[url] ?? b.resume[url] : (tb > ta ? b : a).resume[url];
    if (position === undefined) continue;
    resume[url] = position;
    const duration = (tb > ta ? b : a).durations?.[url] ?? a.durations?.[url] ?? b.durations?.[url];
    if (duration !== undefined) durations[url] = duration;
  }
  const watched: Record<string, number> = {};
  for (const s of [migrateWatched(a), migrateWatched(b)]) {
    for (const url of Object.keys(s.watched ?? {})) watched[url] = Math.max(watched[url] || 0, s.watched![url]);
  }
  const merged: UserState = {
    favorites: { ...b.favorites, ...a.favorites },
    history: Object.keys(latest).map((k) => latest[k]).sort((x, y) => y.watchedAt - x.watchedAt).slice(0, historyLimit),
    resume, durations, watched: {},
  };
  return Object.keys(watched).sort((x, y) => watched[x] - watched[y]).reduce((s, url) => markWatched(s, url, watched[url]), merged);
}
