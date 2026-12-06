import { classify, type ClassifierCache } from "./classifier.ts";
import { fold, type PlaylistItem } from "./models.ts";
import { t } from "./i18n.ts";

export interface Playlist {
  items: PlaylistItem[];
  epgUrl?: string;
}

/**
 * Parses extended M3U playlists — a port of the macOS / Android parser (`#EXTINF` attributes,
 * `#EXTGRP`, `#EXTVLCOPT` user-agent / referrer, header EPG URL, Kodi `url|User-Agent=…`).
 */
export function parseM3U(text: string, baseUrl?: string): Playlist {
  if (text.charCodeAt(0) === 0xfeff) text = text.slice(1);
  const items: PlaylistItem[] = [];
  const seen = new Set<string>();
  const cache: ClassifierCache = new Map();
  const groups = new Map<string, string>();
  let epgUrl: string | undefined;
  let pending = newPending();

  let pos = 0;
  const len = text.length;
  while (pos < len) {
    let end = text.indexOf("\n", pos);
    if (end < 0) end = len;
    const line = text.substring(pos, end).trim();
    pos = end + 1;
    if (!line) continue;

    if (line.charCodeAt(0) === 35 /* # */) {
      if (line.startsWith("#EXTINF:")) {
        pending = newPending();
        parseExtInf(line.substring(8), pending);
      } else if (line.startsWith("#EXTM3U")) {
        const attrs = parseAttributes(line.substring(7));
        const epg = attrs["url-tvg"] ?? attrs["x-tvg-url"];
        if (epg) epgUrl = epg.split(",")[0].trim();
      } else if (line.startsWith("#EXTGRP:")) {
        pending.extGroup = line.substring(8).trim();
      } else if (line.startsWith("#EXTVLCOPT:")) {
        const opt = splitOption(line.substring(11));
        if (opt) {
          const k = opt[0].toLowerCase();
          if (k === "http-user-agent") pending.userAgent = opt[1];
          else if (k === "http-referrer" || k === "http-referer") pending.referrer = opt[1];
        }
      }
      continue;
    }

    const item = makeItem(line, pending, baseUrl, cache, groups);
    if (item) {
      // Same stream listed more than once (e.g. in several groups) — keep each entry distinct.
      if (seen.has(item.id)) {
        let n = 2;
        while (seen.has(`${item.id}#${n}`)) n++;
        item.id = `${item.id}#${n}`;
      }
      seen.add(item.id);
      items.push(item);
    }
    pending = newPending();
  }
  if (!items.length) throw new Error(t("Playlist içinde oynatılabilir bir kayıt bulunamadı."));
  return { items, epgUrl };
}

interface Pending {
  duration: number;
  attributes: Record<string, string>;
  title?: string;
  extGroup?: string;
  userAgent?: string;
  referrer?: string;
}

function newPending(): Pending {
  return { duration: -1, attributes: {} };
}

function parseExtInf(body: string, p: Pending): void {
  // Title starts after the first comma that is not inside quotes.
  let inQuotes = false;
  let comma = -1;
  for (let i = 0; i < body.length; i++) {
    const c = body.charCodeAt(i);
    if (c === 34) inQuotes = !inQuotes;
    else if (c === 44 && !inQuotes) { comma = i; break; }
  }
  const head = comma >= 0 ? body.substring(0, comma) : body;
  if (comma >= 0) p.title = body.substring(comma + 1).trim();
  const space = head.search(/\s/);
  const durationToken = space < 0 ? head : head.substring(0, space);
  const d = parseFloat(durationToken);
  p.duration = isNaN(d) ? -1 : Math.trunc(d);
  p.attributes = parseAttributes(space < 0 ? "" : head.substring(space));
}

const ATTR = /([\w-]+)\s*=\s*(?:"([^"]*)"|(\S*))/g;

function parseAttributes(text: string): Record<string, string> {
  const out: Record<string, string> = {};
  ATTR.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = ATTR.exec(text))) out[m[1].toLowerCase()] = m[2] ?? m[3] ?? "";
  return out;
}

function splitOption(option: string): [string, string] | null {
  const eq = option.indexOf("=");
  if (eq < 0) return null;
  const value = option.substring(eq + 1).trim();
  return value ? [option.substring(0, eq).trim(), value] : null;
}

function makeItem(uriLine: string, p: Pending, baseUrl: string | undefined, cache: ClassifierCache, groups: Map<string, string>): PlaylistItem | null {
  const a = p.attributes;
  let uri = uriLine;
  let userAgent = p.userAgent ?? a["user-agent"] ?? a["tvg-user-agent"];
  let referrer = p.referrer ?? a["referrer"] ?? a["referer"];

  // Kodi style: http://host/stream.ts|User-Agent=Foo&Referer=http://bar
  const pipe = uri.indexOf("|");
  if (pipe >= 0) {
    for (const pair of uri.substring(pipe + 1).split("&")) {
      const opt = splitOption(pair);
      if (!opt) continue;
      let v = opt[1];
      try { v = decodeURIComponent(v); } catch { /* keep raw */ }
      const k = opt[0].toLowerCase();
      if (k === "user-agent") userAgent = v;
      else if (k === "referer" || k === "referrer") referrer = v;
    }
    uri = uri.substring(0, pipe);
  }

  const url = resolveUrl(uri, baseUrl);
  if (!url) return null;
  const tvgName = a["tvg-name"] || undefined;
  const title = p.title || tvgName || lastPathComponent(url);
  let group = (a["group-title"] ?? p.extGroup ?? "").trim();
  const shared = groups.get(group);
  if (shared !== undefined) group = shared; else groups.set(group, group);
  const c = classify(title, group, url, p.duration, cache);
  return {
    id: url, name: title, url, logo: (a["tvg-logo"] || a["logo"]) || undefined, group,
    tvgId: a["tvg-id"] || undefined, duration: p.duration, userAgent, referrer,
    type: c.type, seriesName: c.seriesName, season: c.season, episode: c.episode, key: fold(title),
  };
}

function lastPathComponent(url: string): string {
  const path = url.split(/[?#]/)[0].replace(/\/+$/, "");
  const name = path.substring(path.lastIndexOf("/") + 1);
  const dot = name.lastIndexOf(".");
  return dot > 0 ? name.substring(0, dot) : name;
}

function resolveUrl(raw: string, base?: string): string | null {
  const s = raw.trim();
  if (!s) return null;
  if (/^[a-z][a-z0-9+.-]*:\/\//i.test(s) || /^(rtmp|rtsp|udp):/i.test(s)) return s;
  if (!base) return null;
  try { return new URL(s.replace(/ /g, "%20"), base).toString(); } catch { return null; }
}
