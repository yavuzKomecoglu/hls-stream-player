import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

/**
 * The Tizen app is the webOS app with a Samsung platform layer (src/platform: AVPlay, keys, exit). Everything
 * else is shared code kept as identical copies, so a fix in one TV app must also land in the other.
 * Files that legitimately differ: main.ts, core/store.ts (no DB8 mirror), ui/player.ts (AVPlay engine),
 * ui/pages.ts (no DB8 flush before a language reload), static/index.html and static/styles.css.
 */
const SHARED = [
  "src/core/categories.ts", "src/core/classifier.ts", "src/core/i18n.ts", "src/core/library.ts", "src/core/m3u.ts",
  "src/core/models.ts", "src/core/nextEpisode.ts", "src/core/playback.ts", "src/core/progress.ts", "src/core/search.ts",
  "src/core/sorting.ts", "src/core/transfer.ts", "src/core/update.ts", "src/core/xmltv.ts", "src/core/xtream.ts",
  "src/ui/artwork.ts", "src/ui/categories.ts", "src/ui/dom.ts", "src/ui/guide.ts", "src/ui/guidePage.ts",
  "src/ui/motion.ts", "src/ui/nav.ts", "src/ui/state.ts", "src/ui/transferPage.ts",
  "test/core.test.ts", "test/i18n.test.ts", "test/search.test.ts", "test/state.test.ts", "test/transfer.test.ts",
  "test/update.test.ts", "test/xmltv.test.ts",
];

test("shared code is identical to the webOS app", () => {
  const differ = SHARED.filter((f) => readFileSync(new URL(`../${f}`, import.meta.url), "utf8") !==
    readFileSync(new URL(`../../webos/${f}`, import.meta.url), "utf8"));
  assert.deepEqual(differ, [], `copy the change to both webos/ and tizen/: ${differ.join(", ")}`);
});
