import { beforeEach, test } from "node:test";
import assert from "node:assert/strict";
import { checkForUpdate, isNewer, knownUpdate, setUpdateCheck } from "../src/core/update.ts";

const DAY = 24 * 3600_000, NOW = 1_800_000_000_000;
let requests = 0;
const github = (tag: string, ok = true) => async () => { requests++; return { ok, json: async () => ({ tag_name: tag }) } as Response; };

beforeEach(() => {
  const data = new Map<string, string>();
  (globalThis as any).window = { localStorage: { getItem: (k: string) => data.get(k) ?? null, setItem: (k: string, v: string) => data.set(k, v), removeItem: (k: string) => data.delete(k) } };
  requests = 0;
});

test("versions compare by number", () => {
  assert.ok(isNewer("v1.10.0", "1.9.3"));
  assert.ok(isNewer("2", "1.9.3"));
  for (const v of ["1.3.2", "1.3", "1.3.1", "", "nightly", "1.4.0-beta"]) assert.ok(!isNewer(v, "1.3.2"), v);
});

test("asks once a day and announces a version once", async () => {
  assert.equal(await checkForUpdate("1.3.2", NOW, github("v1.4.0")), "1.4.0");
  assert.equal(await checkForUpdate("1.3.2", NOW + DAY / 2, github("v1.4.0")), null);
  assert.equal(requests, 1);
  assert.equal(await checkForUpdate("1.3.2", NOW + DAY, github("v1.4.0")), null);
  assert.equal(requests, 2);
  assert.equal(knownUpdate("1.3.2"), "1.4.0");
  assert.equal(knownUpdate("1.4.0"), null);  // updated meanwhile
});

test("switched off: no request, no notice", async () => {
  await checkForUpdate("1.3.2", NOW, github("v1.4.0"));
  setUpdateCheck(false);
  assert.equal(knownUpdate("1.3.2"), null);
  await checkForUpdate("1.3.2", NOW + 2 * DAY, github("v1.5.0"));
  assert.equal(requests, 1);
});

test("errors are silent, and a wrong clock does not stop the checks", async () => {
  assert.equal(await checkForUpdate("1.3.2", NOW, github("", false)), null);
  assert.equal(await checkForUpdate("1.3.2", NOW + DAY, async () => { throw new Error("offline"); }), null);
  assert.equal(await checkForUpdate("1.3.2", NOW - DAY, github("v1.4.0")), "1.4.0");
});
