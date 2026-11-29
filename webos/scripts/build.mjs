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

const options = {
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

if (watch) {
  const ctx = await esbuild.context(options);
  await ctx.watch();
  console.log("watching…");
} else {
  await esbuild.build(options);
  console.log("built dist/");
}
