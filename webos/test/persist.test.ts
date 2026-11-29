import { test } from "node:test";
import assert from "node:assert/strict";
import { KIND, Persist, type LunaCall } from "../src/core/persist.ts";

/** In-memory DB8 with the subset of the Luna API the app uses. */
function fakeDb8() {
  const objects = new Map<string, any>();
  let kinds = 0, next = 1;
  const call: LunaCall = async (uri, p: any) => {
    const method = uri.split("/").pop();
    if (method === "putKind") { kinds++; return { returnValue: true }; }
    if (method === "put") {
      return { returnValue: true, results: p.objects.map((o: any) => { const id = `id${next++}`; objects.set(id, { ...o, _id: id }); return { id }; }) };
    }
    if (method === "merge") {
      for (const o of p.objects) { if (!objects.has(o._id)) throw new Error("not found"); Object.assign(objects.get(o._id), o); }
      return { returnValue: true };
    }
    if (method === "find") {
      const w = p.query.where[0];
      return { returnValue: true, results: [...objects.values()].filter((o) => o._kind === p.query.from && o[w.prop] === w.val) };
    }
    throw new Error(`unexpected ${uri}`);
  };
  return { call, objects, kinds: () => kinds };
}

class MemoryStorage {
  map = new Map<string, string>();
  get length() { return this.map.size; }
  key(i: number) { return [...this.map.keys()][i] ?? null; }
  getItem(k: string) { return this.map.get(k) ?? null; }
  setItem(k: string, v: string) { this.map.set(k, v); }
  removeItem(k: string) { this.map.delete(k); }
}

test("settings survive an app update that wipes localStorage", async () => {
  const db = fakeDb8();
  // Version N: user adds a playlist; the write is mirrored into DB8.
  let storage = new MemoryStorage();
  let p = new Persist(db.call, storage);
  assert.equal(await p.restore(), "none");
  storage.setItem("hsp.sources", JSON.stringify([{ id: "a", name: "Ev Listesi" }]));
  storage.setItem("hsp.state.a", JSON.stringify({ favorites: { x: 1 } }));
  storage.setItem("other.key", "ignored");
  await p.flush();
  assert.equal([...db.objects.values()][0]._kind, KIND);

  // Update installed: webOS wiped localStorage. Version N+1 starts.
  storage = new MemoryStorage();
  p = new Persist(db.call, storage);
  assert.equal(await p.restore(), "restored");
  assert.equal(JSON.parse(storage.getItem("hsp.sources")!)[0].name, "Ev Listesi");
  assert.deepEqual(JSON.parse(storage.getItem("hsp.state.a")!), { favorites: { x: 1 } });
  assert.equal(storage.getItem("other.key"), null);

  // Later changes keep updating the same DB8 object.
  storage.setItem("hsp.sources", JSON.stringify([{ id: "a", name: "Yeni Ad" }]));
  await p.flush();
  assert.equal(db.objects.size, 1);
  storage = new MemoryStorage();
  p = new Persist(db.call, storage);
  await p.restore();
  assert.equal(JSON.parse(storage.getItem("hsp.sources")!)[0].name, "Yeni Ad");
});

test("first run of the DB8-aware version migrates existing localStorage", async () => {
  const db = fakeDb8();
  const storage = new MemoryStorage();
  storage.setItem("hsp.sources", JSON.stringify([{ id: "a", name: "Mevcut" }]));
  const p = new Persist(db.call, storage);
  assert.equal(await p.restore(), "migrated");
  assert.equal(db.objects.size, 1);
  assert.match([...db.objects.values()][0].json, /Mevcut/);
});

test("newer local data is not overwritten by an older DB8 copy", async () => {
  const db = fakeDb8();
  const storage = new MemoryStorage();
  const p = new Persist(db.call, storage);
  storage.setItem("hsp.sources", JSON.stringify([{ id: "a", name: "Eski" }]));
  await p.flush();
  // A later write that never reached DB8 (e.g. TV switched off mid-debounce).
  storage.setItem("hsp.sources", JSON.stringify([{ id: "a", name: "Yeni" }]));
  storage.setItem("hsp.savedAt", String(Date.now() + 1000));
  const p2 = new Persist(db.call, storage);
  assert.equal(await p2.restore(), "migrated");
  assert.equal(JSON.parse(storage.getItem("hsp.sources")!)[0].name, "Yeni");
});

test("no DB8 (desktop browser) is a no-op", async () => {
  const p = new Persist(null, new MemoryStorage());
  assert.equal(await p.restore(), "none");
  p.schedule();
  await p.flush();
});
