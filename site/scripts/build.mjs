// Builds the website into site/dist/. The TV on the page runs the real webOS app, so that is built first
// and copied to dist/app/.
import * as esbuild from "esbuild";
import { execFileSync } from "node:child_process";
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

process.chdir(fileURLToPath(new URL("..", import.meta.url)));
const webos = "../webos", shots = "../docs/screenshots";
execFileSync("npm", ["run", "build"], { cwd: webos, stdio: "inherit" });

rmSync("dist", { recursive: true, force: true });
mkdirSync("dist/img", { recursive: true });
mkdirSync("dist/fonts");
cpSync("public", "dist", { recursive: true });
cpSync(`${webos}/dist`, "dist/app", { recursive: true });
// Playlist logos are relative to the app's page, not to the playlist.
cpSync("public/posters", "dist/app/posters", { recursive: true });
for (const lang of ["en", "tr"]) {
  cpSync(`${shots}/${lang}/macos-home.jpg`, `dist/img/mac-${lang}.jpg`);
  cpSync(`${shots}/${lang}/macos-transfer.jpg`, `dist/img/mac-transfer-${lang}.jpg`);
  cpSync(`${shots}/${lang}/webos-home.jpg`, `dist/img/tv-${lang}.jpg`);
  for (const name of ["guide", "search"]) cpSync(`${shots}/${lang}/webos-${name}.jpg`, `dist/img/${name}-${lang}.jpg`);
}
cpSync(`${shots}/en/webos-next-episode.jpg`, "dist/img/next.jpg");
cpSync("../docs/covers/cover-social-en.png", "dist/img/social.png");
cpSync(`${webos}/static/largeIcon.png`, "dist/img/icon.png");
for (const [pkg, files] of [["anybody", "standard"], ["hanken-grotesk", "wght"]]) {
  for (const set of ["latin", "latin-ext"]) {
    const name = `${pkg}-${set}-${files}-normal.woff2`;
    cpSync(`node_modules/@fontsource-variable/${pkg}/files/${name}`, `dist/fonts/${name}`);
  }
}

const { version } = JSON.parse(readFileSync(`${webos}/package.json`, "utf8"));
await esbuild.build({
  entryPoints: ["src/main.js"], bundle: true, minify: true, format: "esm", target: ["es2022"],
  outfile: "dist/main.js", legalComments: "linked",
});
await esbuild.build({ entryPoints: ["src/style.css"], bundle: true, minify: true, external: ["fonts/*"], outfile: "dist/style.css" });
writeFileSync("dist/index.html", readFileSync("src/index.html", "utf8").replaceAll("{{version}}", version));
writeFileSync("dist/.nojekyll", "");
console.log(`built site/dist (app ${version})`);
