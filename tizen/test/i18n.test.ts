import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { EN, fmtNum, getLanguage, languageOf, resolveLanguage, setLanguage, systemLocale, t } from "../src/core/i18n.ts";

const SRC = new URL("../src/", import.meta.url).pathname;

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? sources(path) : path.endsWith(".ts") ? [path] : [];
  });
}

/** Every literal passed to t("…") / msg("…") in src/ (i18n.ts itself only has examples in comments). */
function usedKeys(): Map<string, string> {
  const keys = new Map<string, string>();
  for (const file of sources(SRC)) {
    if (file.endsWith("i18n.ts")) continue;
    const code = readFileSync(file, "utf8");
    const re = /\b(?:t|msg)\(\s*"((?:[^"\\]|\\.)*)"/g;
    let m: RegExpExecArray | null;
    while ((m = re.exec(code))) keys.set(JSON.parse(`"${m[1]}"`), file);
  }
  return keys;
}

const withLanguage = <T>(language: "tr" | "en", fn: () => T): T => {
  const before = getLanguage();
  setLanguage(language);
  try { return fn(); } finally { setLanguage(before); }
};

test("every t()/msg() key has an English translation", () => {
  const keys = usedKeys();
  assert.ok(keys.size > 100, `only found ${keys.size} keys`);
  const missing = [...keys].filter(([k]) => !(k in EN)).map(([k, f]) => `${k}  (${f.substring(SRC.length)})`);
  assert.deepEqual(missing, []);
});

test("no unused English entries", () => {
  const keys = usedKeys();
  assert.deepEqual(Object.keys(EN).filter((k) => !keys.has(k)), []);
});

test("translation keys are literals, not template strings", () => {
  for (const file of sources(SRC)) assert.doesNotMatch(readFileSync(file, "utf8"), /\bt\(\s*`/, file);
});

test("English placeholders match the Turkish key", () => {
  const holders = (s: string) => (s.match(/\{\d+\}/g) ?? []).sort().join();
  for (const [key, entry] of Object.entries(EN)) {
    for (const text of typeof entry === "string" ? [entry] : entry) assert.equal(holders(text), holders(key), key);
  }
});

test("placeholders and plurals", () => {
  withLanguage("en", () => {
    assert.equal(t("Canlı TV"), "Live TV");
    assert.equal(t("{0} kanal", 1), "1 channel");
    assert.equal(t("{0} kanal", 2), "2 channels");
    assert.equal(t("{0} kanal", 0), "0 channels");
    assert.equal(t("{0} sezon", 1), "1 season");
    assert.equal(t("{0} bölüm", 12), "12 episodes");
    assert.equal(t("{0} kategori", 1234), "1,234 categories");
    assert.equal(t("Bağlantı: {0}/{1}", 1, 2), "Connections: 1/2");
    assert.equal(t("“{0}” içinde ara", "Spor"), "Search in “Spor”");
    assert.equal(t("Sırala: {0}", t("Varsayılan")), "Sort: Default");
    assert.equal(t("S{0} · B{1}", 2, 5), "S2 · E5");
    assert.equal(t("Bilinmeyen anahtar {0}", "x"), "Bilinmeyen anahtar x");  // missing → Turkish key
    assert.equal(fmtNum(11500), "11,500");
  });
  withLanguage("tr", () => {
    assert.equal(t("Canlı TV"), "Canlı TV");
    assert.equal(t("{0} kanal", 1), "1 kanal");
    assert.equal(t("{0} kanal", 11500), "11.500 kanal");
    assert.equal(t("{0} sezon", 3), "3 sezon");
    assert.equal(t("Sırala: {0}", t("Varsayılan")), "Sırala: Varsayılan");
  });
});

test("About message", () => {
  const tr = "Bu uygulama, herkesin kendi HLS ve M3U yayın listelerini sade ve şık bir arayüzle izleyebilmesi için açık kaynak olarak geliştirilmiştir. İyi seyirler yo :)";
  assert.equal(withLanguage("tr", () => t(tr)), tr);
  assert.equal(withLanguage("en", () => t(tr)), "This app is developed as open source so that everyone can watch their own HLS and M3U playlists with a clean, elegant interface. İyi seyirler yo :)");
});

test("language resolution", () => {
  assert.equal(languageOf("tr-TR"), "tr");
  assert.equal(languageOf("tr"), "tr");
  assert.equal(languageOf("TR-tr"), "tr");
  assert.equal(languageOf("en-US"), "en");
  assert.equal(languageOf("de-DE"), "en");
  assert.equal(languageOf(undefined), "en");
  // system (no / unknown preference)
  assert.equal(resolveLanguage(null, "tr-TR"), "tr");
  assert.equal(resolveLanguage("system", "en-GB"), "en");
  assert.equal(resolveLanguage("system", "de-DE"), "en");
  assert.equal(resolveLanguage("bogus", "tr-TR"), "tr");
  // explicit override
  assert.equal(resolveLanguage("en", "tr-TR"), "en");
  assert.equal(resolveLanguage("tr", "de-DE"), "tr");
});

test("system locale detection (webOS first, then navigator)", () => {
  assert.equal(systemLocale({ PalmSystem: { locale: "tr-TR" }, navigator: { language: "en-US" } }), "tr-TR");
  assert.equal(systemLocale({ webOS: { systemInfo: { locale: "de-DE" } }, navigator: { language: "en-US" } }), "de-DE");
  assert.equal(systemLocale({ navigator: { language: "tr" } }), "tr");
  assert.equal(systemLocale({ navigator: { languages: ["tr-TR"] } }), "tr-TR");
  assert.equal(systemLocale({}), undefined);
  const throwing = { get PalmSystem(): never { throw new Error("host object"); }, navigator: { language: "en" } };
  assert.equal(systemLocale(throwing), undefined);
});
