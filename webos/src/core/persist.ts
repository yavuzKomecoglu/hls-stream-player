/**
 * Survives app updates on webOS.
 *
 * LG wipes a packaged app's localStorage (and may wipe IndexedDB) whenever the app is *updated*, which
 * lost the user's playlists after installing a new version. DB8 — webOS's system database — keeps an
 * app's kinds across updates (they are only purged on uninstall). So every `hsp.*` localStorage entry
 * (playlists, favorites, history, preferences: a few KB) is mirrored into one DB8 object and restored
 * into localStorage before the UI starts. Large playlist caches stay in IndexedDB; if those are lost the
 * app simply re-downloads them, because the playlist settings survive.
 */

export const APP_ID = "com.hlsstreamplayer.tv";
export const KIND = `${APP_ID}.settings:1`;
const PREFIX = "hsp.";
const SNAPSHOT_KEY = "snapshot";

/** Minimal Luna bus client (what LG's webOSTV.js does under the hood). */
export type LunaCall = (uri: string, params: Record<string, unknown>) => Promise<any>;

interface PalmBridge {
  onservicecallback: (message: string) => void;
  call(uri: string, params: string): void;
}

export function palmBridgeCall(): LunaCall | null {
  // `window`, not `globalThis` (missing before Chromium 71, i.e. on webOS 4.x and 5.x).
  if (typeof window === "undefined") return null;
  const Bridge = (window as unknown as { PalmServiceBridge?: new () => PalmBridge }).PalmServiceBridge;
  if (!Bridge) return null;  // not on a TV (desktop browser / tests)
  return (uri, params) => new Promise((resolve, reject) => {
    const bridge = new Bridge();
    const timer = setTimeout(() => reject(new Error(`Luna timeout: ${uri}`)), 5000);
    bridge.onservicecallback = (message) => {
      clearTimeout(timer);
      let reply: any;
      try { reply = JSON.parse(message); } catch { reject(new Error("Luna: invalid reply")); return; }
      if (reply.returnValue === false) reject(new Error(reply.errorText ?? `Luna error ${reply.errorCode}`));
      else resolve(reply);
    };
    bridge.call(uri, JSON.stringify(params));
  });
}

type Store = Pick<Storage, "getItem" | "setItem" | "removeItem" | "key" | "length">;

export class Persist {
  private call: LunaCall | null;
  private storage: Store;
  private ready: Promise<boolean> | null = null;
  private objectId: string | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;

  constructor(call: LunaCall | null, storage: Store) {
    this.call = call;
    this.storage = storage;
  }

  private ensureKind(): Promise<boolean> {
    if (!this.call) return Promise.resolve(false);
    if (!this.ready) {
      this.ready = this.call("luna://com.webos.service.db/putKind", {
        id: KIND, owner: APP_ID, indexes: [{ name: "key", props: [{ name: "key" }] }],
      }).then(() => true, () => false);
    }
    return this.ready;
  }

  private snapshot(): Record<string, string> {
    const out: Record<string, string> = {};
    for (let i = 0; i < this.storage.length; i++) {
      const k = this.storage.key(i);
      if (k && k.startsWith(PREFIX)) out[k] = this.storage.getItem(k) ?? "";
    }
    return out;
  }

  /**
   * Call once before the UI reads any settings. Restores localStorage from DB8 after an update;
   * on the first run of this version, migrates the existing localStorage into DB8.
   */
  async restore(): Promise<"restored" | "migrated" | "none"> {
    if (!(await this.ensureKind())) return "none";
    try {
      const reply = await this.call!("luna://com.webos.service.db/find", {
        query: { from: KIND, where: [{ prop: "key", op: "=", val: SNAPSHOT_KEY }], limit: 1 },
      });
      const saved = reply.results?.[0];
      if (saved) {
        this.objectId = saved._id;
        const data: Record<string, string> = JSON.parse(saved.json || "{}");
        const local = this.snapshot();
        // DB8 is authoritative unless localStorage still holds newer data (normal launches, no update).
        const localTime = Number(local[`${PREFIX}savedAt`] ?? 0);
        const dbTime = Number(data[`${PREFIX}savedAt`] ?? 0);
        if (Object.keys(data).length && dbTime >= localTime) {
          for (const k of Object.keys(data)) this.storage.setItem(k, data[k]);
          return "restored";
        }
      }
      if (Object.keys(this.snapshot()).length) {
        await this.flush();
        return "migrated";
      }
    } catch { /* storage still works locally */ }
    return "none";
  }

  /** Debounced mirror of all settings into DB8; call after every settings write. */
  schedule(): void {
    if (!this.call) return;
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => { void this.flush(); }, 400);
  }

  async flush(): Promise<void> {
    if (this.timer) { clearTimeout(this.timer); this.timer = null; }
    if (!(await this.ensureKind())) return;
    this.storage.setItem(`${PREFIX}savedAt`, String(Date.now()));
    const json = JSON.stringify(this.snapshot());
    try {
      if (this.objectId) {
        await this.call!("luna://com.webos.service.db/merge", { objects: [{ _id: this.objectId, json }] });
      } else {
        const reply = await this.call!("luna://com.webos.service.db/put", { objects: [{ _kind: KIND, key: SNAPSHOT_KEY, json }] });
        this.objectId = reply.results?.[0]?.id ?? null;
      }
    } catch {
      this.objectId = null;  // e.g. object removed — recreate on the next write
    }
  }
}
