import { test } from "node:test";
import assert from "node:assert/strict";
import { emptyState, recordWatched, toggleFavorite, withResume, type PlaylistSource } from "../src/core/store.ts";
import type { PlaylistItem } from "../src/core/models.ts";
import { deriveKeys, entryFromMac, entryToMac, fromBase64, mergeEntries, mergeStates, newKeyPair, seal, toBase64, transferAddress, unseal } from "../src/core/transfer.ts";

const item = (n: number, type: PlaylistItem["type"] = "movie"): PlaylistItem =>
  ({ id: `http://h/${n}`, url: `http://h/${n}`, name: `İçerik ${n}`, group: "G", duration: -1, type, tvgId: "x.tr" });
const xtream = (password: string, server = "http://panel.example:8080"): PlaylistSource =>
  ({ id: "a1", name: "Ev", location: { kind: "xtream", credentials: { server, username: "u", password } } });

test("address: port and scheme are optional, a TV keyboard's comma is a dot", () => {
  assert.equal(transferAddress(" 192.168.1.20 "), "http://192.168.1.20:48620");
  assert.equal(transferAddress("192,168,1,20:5000"), "http://192.168.1.20:5000");
  assert.equal(transferAddress("http://mac.local/"), "http://mac.local:48620");
  assert.equal(transferAddress(""), null);
  assert.equal(transferAddress("bir adres"), null);
});

test("encryption: both sides get the same keys, another code does not", async () => {
  const server = await newKeyPair(), client = await newKeyPair();
  const tv = await deriveKeys(client.privateKey, server.raw, client.raw, "123456");
  const text = await seal("Şifreli ✓", tv.request);
  assert.equal(await unseal(text, tv.request), "Şifreli ✓");
  await assert.rejects(unseal(text, tv.reply));
  const other = await deriveKeys(client.privateKey, server.raw, client.raw, "123457");
  await assert.rejects(unseal(text, other.request));
});

/** Same values in TVTransferTests.swift. */
test("encryption: fixed example shared with the Mac app", async () => {
  const jwk = { kty: "EC", crv: "P-256", ext: true, d: "AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI", x: VECTOR.client[0], y: VECTOR.client[1] };
  const key = await crypto.subtle.importKey("jwk", jwk, { name: "ECDH", namedCurve: "P-256" }, false, ["deriveBits"]);
  const raw = (xy: string[]) => fromBase64(toBase64(new Uint8Array([...Buffer.from(xy[0], "base64url"), ...Buffer.from(xy[1], "base64url")])));
  const keys = await deriveKeys(key, raw(VECTOR.server), raw(VECTOR.client), "123456");
  assert.equal(await unseal(VECTOR.request, keys.request), "merhaba");
  assert.equal(await unseal(VECTOR.reply, keys.reply), "selam");
});

const VECTOR = { server: ["b_A7lJJBzh2t1DUZ5pYOCoW0GmmgXDKBA6orzhWUyhY", "PE91OlW_AdxT9sCwx-7ni0DG_30lqW4igrmJzvccFEo"], client: ["VQ9HEAPz35fD31Bqx5f2ch-xoft7j2-D0iRJimXIjiQ", "E2CT1wEuUJpzcVy9CwCjzA_0tcAbP_oZarH7MnA2uOY"], request: "3QOPUuwJUZ/vYtMfdA6nATWlsucRmuwYRPZvHuzzgQ+LuA8=", reply: "5pZ4ZeqL0pYlxcXRS5c6ePReKudLDdEZ3gWQGzSG15VP" };

test("playlists, favorites and history survive the way to the Mac and back", () => {
  let state = toggleFavorite(emptyState(), item(1, "live"));
  state = recordWatched(state, item(2), 1_800_000_000_000);
  state = withResume(state, 600, 3600, item(2));
  state = withResume(recordWatched(state, item(3), 1_800_000_100_000), 3590, 3600, item(3));
  state.watched = { "http://h/3": 1_800_000_100_000 };
  const source = { ...xtream("p"), userAgent: "VLC", epgUrl: "http://e/g.xml", epgShift: -1.5 };
  const mac = JSON.parse(JSON.stringify(entryToMac({ source, state })));
  assert.match(mac.source.id, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  assert.equal(mac.state.history[0].watchedAt, "2027-01-15T08:01:40Z");
  assert.equal(mac.state.favorites["http://h/1"].tvgID, "x.tr");
  const back = entryFromMac(mac)!;
  assert.deepEqual({ ...back.source, id: "a1" }, source);
  assert.deepEqual(JSON.parse(JSON.stringify(back.state)), JSON.parse(JSON.stringify(state)));
  assert.equal(entryFromMac({ source: { name: "x", location: { file: { _0: "file:///a.m3u" } } }, state: {} }), null);
});

test("merge: same playlist keeps its id and takes the new password, others are added", () => {
  const list = { id: "m", name: "M3U", location: { kind: "remote" as const, url: "http://x/l.m3u" } };
  const merged = mergeEntries([{ source: xtream("old"), state: emptyState() }],
    [{ source: { ...xtream("new", "https://PANEL.example:8080/"), id: "zz", name: "Mac" }, state: toggleFavorite(emptyState(), item(1)) }, { source: list, state: emptyState() }]);
  assert.deepEqual(merged.map((e) => [e.source.id, e.source.name]), [["a1", "Ev"], ["m", "M3U"]]);
  assert.deepEqual(merged[0].source.location, xtream("new").location);
  assert.deepEqual(Object.keys(merged[0].state.favorites), ["http://h/1"]);
});

test("merge: whoever watched last decides about the position", () => {
  const here = withResume(recordWatched(emptyState(), item(1), 1000), 600, 3600, item(1));
  const finished = withResume(recordWatched(emptyState(), item(1), 2000), 3590, 3600, item(1));
  const done = mergeStates(here, finished);
  assert.deepEqual(done.resume, {});
  assert.equal(done.history.length, 1);
  assert.ok(done.watched!["http://h/1"]);
  const later = withResume(recordWatched(emptyState(), item(1), 3000), 900, 3600, item(1));
  assert.deepEqual(mergeStates(done, later).resume, { "http://h/1": 900 });
  assert.deepEqual(mergeStates(later, done).durations, { "http://h/1": 3600 });
});
