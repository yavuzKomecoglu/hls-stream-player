// Serves site/dist at http://127.0.0.1:8790/hls-stream-player/ (same path as GitHub Pages, with range requests for video).
import { createReadStream, existsSync, statSync } from "node:fs";
import { createServer } from "node:http";
import { extname, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../dist", import.meta.url)), base = "/hls-stream-player";
const port = Number(process.env.PORT ?? 8790);
const types = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".png": "image/png", ".jpg": "image/jpeg", ".mp4": "video/mp4", ".m3u": "audio/x-mpegurl", ".woff2": "font/woff2" };
createServer((req, res) => {
  let path = normalize(decodeURIComponent(req.url.split("?")[0]));
  if (!path.startsWith(base + "/")) { res.writeHead(302, { location: base + "/" }).end(); return; }
  path = root + path.slice(base.length) + (path.endsWith("/") ? "index.html" : "");
  if (!existsSync(path) || !statSync(path).isFile()) { res.writeHead(404).end(); return; }
  const size = statSync(path).size, head = { "content-type": types[extname(path)] ?? "application/octet-stream", "accept-ranges": "bytes", "cache-control": "no-cache" };
  const range = /bytes=(\d+)-(\d*)/.exec(req.headers.range ?? "");
  const start = range ? Number(range[1]) : 0, end = range?.[2] ? Number(range[2]) : size - 1;
  res.writeHead(range ? 206 : 200, { ...head, "content-length": end - start + 1, ...(range && { "content-range": `bytes ${start}-${end}/${size}` }) });
  createReadStream(path, { start, end }).on("error", () => res.end()).pipe(res);
}).listen(port, "127.0.0.1", () => console.log(`http://127.0.0.1:${port}${base}/`));
