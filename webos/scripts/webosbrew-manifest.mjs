// Writes the webOS Homebrew manifest (<app id>.manifest.json) for a release .ipk. Homebrew Channel and
// webOS Dev Manager read it from the latest GitHub Release to install and update the app.
// Usage: node webos/scripts/webosbrew-manifest.mjs <path/to/release.ipk>
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { basename, dirname, join } from "node:path";

const REPO = "yavuzKomecoglu/hls-stream-player";
const ipkPath = process.argv[2];
if (!ipkPath) {
  console.error("Usage: webosbrew-manifest.mjs <path/to/release.ipk>");
  process.exit(1);
}

const app = JSON.parse(readFileSync(new URL("../static/appinfo.json", import.meta.url), "utf8"));
const ipk = readFileSync(ipkPath);
const file = basename(ipkPath);
if (!file.includes(`-${app.version}-`)) {
  console.error(`${file} does not match appinfo.json version ${app.version}`);
  process.exit(1);
}

const manifest = {
  id: app.id,
  version: app.version,
  type: app.type,
  title: app.title,
  appDescription: "Open-source player for your own HLS / M3U playlists and Xtream Codes accounts",
  iconUri: `https://raw.githubusercontent.com/${REPO}/main/webos/static/largeIcon.png`,
  sourceUrl: `https://github.com/${REPO}`,
  rootRequired: false,
  ipkUrl: `https://github.com/${REPO}/releases/download/v${app.version}/${file}`,
  ipkHash: { sha256: createHash("sha256").update(ipk).digest("hex") },
  ipkSize: ipk.length,
};
const out = join(dirname(ipkPath), `${app.id}.manifest.json`);
writeFileSync(out, JSON.stringify(manifest, null, 2) + "\n");
console.log(`wrote ${out}`);
