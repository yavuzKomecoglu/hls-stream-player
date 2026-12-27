// Bundles src/ into dist/ for webOS. Targets Chromium 53 (webOS 4.x, 2018 TVs) so async/await and
// modern syntax are lowered by esbuild.
import * as esbuild from "esbuild";
import { cpSync, mkdirSync, readFileSync, rmSync } from "node:fs";

const watch = process.argv.includes("--watch");
const dev = watch || process.env.HSP_DEV === "1";
const { version } = JSON.parse(readFileSync("package.json", "utf8"));
rmSync("dist", { recursive: true, force: true });
mkdirSync("dist", { recursive: true });
cpSync("static", "dist", { recursive: true });
// hls.js (Advanced Playback engine) ships as its own ES5 file, loaded only when that engine is chosen,
// so it neither weighs on the app bundle nor trips the compat check below (its newer APIs are feature-detected).
cpSync("node_modules/hls.js/dist/hls.min.js", "dist/hls.min.js");

// esbuild's own helper for `{ ...a, b }` calls this; it arrived in Chromium 54 and webOS 4.x has 53.
const POLYFILL = `Object.getOwnPropertyDescriptors||(Object.getOwnPropertyDescriptors=function(o){var r={};` +
  `Object.getOwnPropertyNames(o).concat(Object.getOwnPropertySymbols(o)).forEach(function(k){r[k]=Object.getOwnPropertyDescriptor(o,k)});return r});`;

const options = {
  banner: { js: POLYFILL },
  entryPoints: ["src/main.ts"],
  bundle: true,
  outfile: "dist/app.js",
  target: ["chrome53"],
  format: "iife",
  minify: !watch,
  sourcemap: watch,
  legalComments: "none",
  // Dev-only hooks (scripted keys / seeded playlists for screenshots) are stripped from TV builds.
  define: { __DEV__: dev ? "true" : "false", APP_VERSION: JSON.stringify(version) },
};

// esbuild lowers syntax for chrome53 but does not polyfill missing built-ins. Fail the build if the bundle
// uses one (e.g. `globalThis` threw on webOS 5.x / Chromium 68 and the app never left the splash screen).
const UNSUPPORTED = {
  globalThis: "Chromium 71", isConnected: "Chromium 54", flatMap: "Chromium 69", fromEntries: "Chromium 73",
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
    console.error(`dist/app.js uses APIs missing on webOS 4.x (Chromium 53):\n` +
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
