import { test } from "node:test";
import assert from "node:assert/strict";
import { prefixDistance, search, wordsOf } from "../src/core/search.ts";

const list = ["TRT 1", "TRT 2", "TRT Haber", "Habertürk", "Galatasaray TV", "Fenerbahçe TV", "Yüzüklerin Efendisi: İki Kule", "Breaking Bad", "Матч ТВ"].map((name) => ({ name }));
const names = (q: string) => search(list, q).map((i) => i.name);

test("exact matches come first, in list order", () => {
  assert.deepEqual(names("haber").slice(0, 2), ["TRT Haber", "Habertürk"]);
  assert.deepEqual(names(""), list.map((i) => i.name));
});

test("typing errors: missing, extra, wrong and swapped letters", () => {
  assert.deepEqual(names("galatasray"), ["Galatasaray TV"]);
  assert.deepEqual(names("fenerbahcee"), ["Fenerbahçe TV"]);
  assert.deepEqual(names("braeking"), ["Breaking Bad"]);
  assert.deepEqual(names("yuzuklerin efendsi"), ["Yüzüklerin Efendisi: İki Kule"]);
  assert.deepEqual(names("матш"), ["Матч ТВ"]);
});

test("words in any order, and while still typing", () => {
  assert.deepEqual(names("haber trt"), ["TRT Haber"]);
  assert.deepEqual(names("galatsar"), ["Galatasaray TV"]);
});

test("numbers and short words are never guessed", () => {
  assert.deepEqual(names("trt 1"), ["TRT 1"]);
  assert.deepEqual(names("trt 3"), []);
  assert.deepEqual(names("tgt"), []);
  assert.deepEqual(names("xyzxyz"), []);
});

test("no guesses when there are enough exact results", () => {
  const many = ["Haber 1", "Haber 2", "Haber 3", "Haber 4", "Haber 5", "Habre"].map((name) => ({ name }));
  assert.equal(search(many, "haber").length, 5);
});

test("helpers", () => {
  assert.deepEqual(wordsOf("trt-1: haber/hd"), ["trt", "1", "haber", "hd"]);
  assert.equal(prefixDistance("haber", "haberturk", 1), 0);
  assert.equal(prefixDistance("haber", "saber", 1), Infinity);
});

test("a large list stays fast", () => {
  const large = Array.from({ length: 100_000 }, (_, i) => ({ name: `Film ${i} Uzun Bir Başlık (20${i % 30})` }));
  const start = performance.now();
  search(large, "yuzuklerin efendsi");
  assert.ok(performance.now() - start < 1500);
});
