// Renders docs/logo/logo-{light,dark}.png with a transparent background from docs/logo/src/logo.html.
//   (cd site && npm ci) && node scripts/render-logo.mjs     needs Google Chrome (or CHROME=…) and Node.js 22+
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const dir = fileURLToPath(new URL("../docs/logo/", import.meta.url));
const profile = mkdtempSync(join(tmpdir(), "logo-"));
const chrome = spawn(process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  ["--headless=new", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--allow-file-access-from-files", "about:blank"]);
const endpoint = await new Promise((resolve) => {
  let text = "";
  chrome.stderr.on("data", (d) => { text += d; const m = /ws:\/\/\S+/.exec(text); if (m) resolve(m[0]); });
});
const pages = await (await fetch(`http://${new URL(endpoint).host}/json`)).json();
const socket = new WebSocket(pages.find((p) => p.type === "page").webSocketDebuggerUrl);
await new Promise((resolve) => { socket.onopen = resolve; });
let id = 0;
const waiting = new Map();
socket.onmessage = (e) => { const m = JSON.parse(e.data); waiting.get(m.id)?.(m.result); };
const call = (method, params = {}) => new Promise((resolve) => { waiting.set(++id, resolve); socket.send(JSON.stringify({ id, method, params })); });

await call("Emulation.setDeviceMetricsOverride", { width: 1200, height: 300, deviceScaleFactor: 2, mobile: false });
await call("Emulation.setDefaultBackgroundColorOverride", { color: { r: 0, g: 0, b: 0, a: 0 } });
for (const theme of ["light", "dark"]) {
  await call("Page.navigate", { url: `file://${dir}src/logo.html?theme=${theme}` });
  await new Promise((resolve) => setTimeout(resolve, 800));
  const { result } = await call("Runtime.evaluate", {
    expression: "ready.then(() => { const r = document.getElementById('logo').getBoundingClientRect(); return { width: Math.ceil(r.width), height: Math.ceil(r.height) }; })",
    awaitPromise: true, returnByValue: true,
  });
  if (!result?.value) throw new Error("the logo page did not load");
  const shot = await call("Page.captureScreenshot", { format: "png", clip: { x: 0, y: 0, ...result.value, scale: 1 } });
  writeFileSync(`${dir}logo-${theme}.png`, Buffer.from(shot.data, "base64"));
  console.log(`✓ docs/logo/logo-${theme}.png`, result.value);
}
socket.close();
chrome.kill();
await new Promise((resolve) => chrome.on("exit", resolve));
rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
