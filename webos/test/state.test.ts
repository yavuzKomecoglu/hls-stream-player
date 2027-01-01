import { afterEach, beforeEach, test } from "node:test";
import assert from "node:assert/strict";
import { AppState } from "../src/ui/state.ts";
import { loadPayload, loadSources, savePayload, type PlaylistSource } from "../src/core/store.ts";

/** What the fake database does with a write: commit it, abort without an `error` event (storage full) or never answer. */
let writes: "ok" | "abort" | "hang";
let opens: "ok" | "hang";
let downloads: number;
let rows: Map<string, unknown>;
const saved: Record<string, unknown> = {};

const M3U = "#EXTM3U\n#EXTINF:-1 group-title=\"Ulusal\",TRT 1\nhttp://example.com/1.ts\n";
const source = (): PlaylistSource => ({ id: "a", name: "A", location: { kind: "remote", url: "http://example.com/list.m3u" } });
const settle = () => new Promise((r) => setTimeout(r, 20));

function fakeDb() {
  return {
    close() {},
    transaction(_name: string, mode: string) {
      const tx: any = { error: null };
      const finish = (req: any, commit: () => unknown) => {
        setTimeout(() => {
          if (mode === "readwrite" && writes === "hang") return;
          if (mode === "readwrite" && writes === "abort") { tx.onabort?.(); return; }
          req.result = commit();
          tx.oncomplete?.();
        });
        return req;
      };
      tx.objectStore = () => ({
        get: (id: string) => finish({}, () => rows.get(id)),
        put: (v: unknown, id: string) => finish({}, () => { rows.set(id, v); return id; }),
        delete: (id: string) => finish({}, () => { rows.delete(id); }),
      });
      return tx;
    },
  };
}

beforeEach(() => {
  writes = "ok"; opens = "ok"; downloads = 0; rows = new Map();
  const items = new Map<string, string>();
  const g = globalThis as any;
  for (const k of ["window", "indexedDB", "fetch"]) saved[k] = g[k];
  g.window = { localStorage: {
    getItem: (k: string) => items.get(k) ?? null, setItem: (k: string, v: string) => { items.set(k, v); }, removeItem: (k: string) => { items.delete(k); },
    key: (i: number) => Array.from(items.keys())[i] ?? null, get length() { return items.size; },
  } };
  g.indexedDB = { open: () => {
    const req: any = {};
    if (opens === "ok") setTimeout(() => { req.result = fakeDb(); req.onsuccess(); });
    return req;
  } };
  g.fetch = async () => { downloads++; return new Response(M3U); };
});
afterEach(() => { for (const k of Object.keys(saved)) (globalThis as any)[k] = saved[k]; });

test("adding a playlist caches it for the next launch", async () => {
  const app = new AppState();
  await app.addSource(source());
  assert.equal(app.library?.allLive.length, 1);
  assert.equal(app.loading, false);
  await settle();
  assert.ok(loadSources()[0].lastUpdated);

  const next = new AppState();
  await next.loadSelected();
  assert.equal(next.library?.allLive.length, 1);
  assert.equal(downloads, 1);
});

for (const mode of ["abort", "hang"] as const) {
  test(`a playlist that cannot be saved still works (${mode})`, async () => {
    writes = mode;
    const app = new AppState();
    await app.addSource(source());
    assert.equal(app.selectedId, "a");
    assert.equal(app.library?.allLive.length, 1);
    await settle();
    assert.equal(loadSources()[0].lastUpdated, undefined);

    const next = new AppState();
    await next.loadSelected();
    assert.equal(next.library?.allLive.length, 1);
    assert.equal(downloads, 2);
  });
}

test("a failed save after a refresh does not make the old cache look fresh", async () => {
  const app = new AppState();
  await app.addSource(source());
  await settle();
  writes = "abort";
  await app.refresh();
  await settle();
  assert.equal(app.error, null);
  assert.equal(loadSources()[0].lastUpdated, undefined);
});

test("storage errors and timeouts are reported", async () => {
  writes = "abort";
  await assert.rejects(savePayload("a", { kind: "m3u", text: M3U }));
  opens = "hang";
  await assert.rejects(loadPayload("a", 10), /timeout/);
});

test("transfer: the Mac's playlists are added, the first one is opened", async () => {
  const app = new AppState();
  const item = { id: "http://example.com/1.ts", url: "http://example.com/1.ts", name: "TRT 1", group: "", duration: -1, type: "live" as const };
  const state = { favorites: { [item.url]: item }, history: [], resume: {} };
  app.applyTransfer([{ source: source(), state }]);
  await settle();
  assert.equal(app.selectedId, "a");
  assert.ok(app.library);
  assert.ok(app.isFavorite(item));
  // Again, from another device: nothing twice, what is open stays open.
  app.applyTransfer([{ source: { ...source(), id: "b" }, state: { favorites: {}, history: [{ item, watchedAt: 5 }], resume: {} } }]);
  assert.deepEqual(loadSources().map((s) => s.id), ["a"]);
  assert.ok(app.isFavorite(item));
  assert.equal(app.user.history.length, 1);
});
