// Bundles src/ into dist/ for Samsung Tizen TVs. Targets Chromium 56 (Tizen 4.0, 2018 TVs) so async/await
// and modern syntax are lowered by esbuild; config.xml gets the version from package.json.
import * as esbuild from "esbuild";
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";

const watch = process.argv.includes("--watch");
const dev = watch || process.env.HSP_DEV === "1";
const { version } = JSON.parse(readFileSync("package.json", "utf8"));
rmSync("dist", { recursive: true, force: true });
mkdirSync("dist", { recursive: true });
cpSync("static", "dist", { recursive: true });
// Tizen versions are x.y.z (x, y ≤ 255, z ≤ 65535) — the same scheme as package.json.
writeFileSync("dist/config.xml", readFileSync("static/config.xml", "utf8").replace("__VERSION__", version));

const options = {
  entryPoints: ["src/main.ts"],
  bundle: true,
  outfile: "dist/app.js",
  target: ["chrome56"],
  format: "iife",
  minify: !watch,
  sourcemap: watch,
  legalComments: "none",
  // Dev-only hooks (scripted keys / seeded playlists for screenshots) are stripped from TV builds.
  define: { __DEV__: dev ? "true" : "false", APP_VERSION: JSON.stringify(version) },
};

// esbuild lowers syntax for chrome56 but does not polyfill missing built-ins. Fail the build if the bundle
// uses one (e.g. `globalThis` would throw on Tizen 4.0 – 5.5 and the app would never leave the splash screen).
const UNSUPPORTED = {
  globalThis: "Chromium 71", flatMap: "Chromium 69", fromEntries: "Chromium 73",
  replaceAll: "Chromium 85", matchAll: "Chromium 73", allSettled: "Chromium 76", structuredClone: "Chromium 98",
  queueMicrotask: "Chromium 71", replaceChildren: "Chromium 86", ResizeObserver: "Chromium 64",
  AbortController: "Chromium 66", padStart: "Chromium 57", padEnd: "Chromium 57",
};
function checkCompat(code) {
  // The constructor exists, but before Chromium 61 it only takes a string: an object becomes "[object Object]".
  const params = code.match(/new URLSearchParams\((?!\)|["'`]|location\.)/);
  if (params) {
    console.error(`dist/app.js: pass URLSearchParams a string, objects and lists need Chromium 61`);
    process.exit(1);
  }
  const found = Object.keys(UNSUPPORTED).filter((name) => new RegExp(`\\b${name}\\b`).test(code));
  if (found.length) {
    console.error(`dist/app.js uses APIs missing on Tizen 4.0 (Chromium 56):\n` +
      found.map((n) => `  - ${n} (${UNSUPPORTED[n]})`).join("\n"));
    process.exit(1);
  }
}

if (watch) {
  const ctx = await esbuild.context(options);
  await ctx.watch();
  console.log("watching…");
} else {
  await esbuild.build(options);
  checkCompat(readFileSync("dist/app.js", "utf8"));
  console.log("built dist/");
}
