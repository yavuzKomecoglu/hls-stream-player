import { Gunzip } from "fflate";
import { fold } from "./models.ts";

/**
 * XMLTV programme guides (`url-tvg` of an M3U list, or an address entered by hand). Guides can be larger than the
 * TV's memory, so they are read as a stream: only programmes of the playlist's own channels, close to now, are kept.
 * Same rules as `XMLTV.swift` in the macOS app.
 */

export interface Programme {
  title: string;
  /** Milliseconds since 1970. */
  start: number;
  end: number;
  summary?: string;
}

export interface GuideData {
  /** Programmes by lower-case channel id, sorted by start. */
  channels: Record<string, Programme[]>;
  /** Channel id by normalised display name, for playlists without (matching) tvg-ids. */
  names: Record<string, string>;
}

export interface GuideWindow { from: number; to: number }

/** "TR: Kanal Bir FHD" and "Kanal Bir" are the same channel: no country prefix, quality tag, bracket or punctuation. */
export function channelKey(name: string): string {
  const text = fold(name).replace(/\[[^\]]*\]|\([^)]*\)/g, " ").replace(/^\s*[a-z]{2,3}\s*[:|]/, " ");
  const words = text.split(/[\s!-*,-/:-@[-`{-~]+/).filter((w) => w && !/^(sd|hd|fhd|uhd|4k|8k|hevc|h265|h264|raw|1080p?|720p?)$/.test(w));
  return words.join("");
}

/** "20270101183000 +0300"; seconds may be missing, and without an offset the time is UTC. NaN when it is not a date. */
export function parseXmltvDate(text: string): number {
  const m = /^\s*(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)?\s*(?:([+-])(\d\d):?(\d\d))?/.exec(text);
  if (!m) return NaN;
  const utc = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +(m[6] || 0));
  const offset = m[7] ? (+m[8] * 60 + +m[9]) * 60_000 * (m[7] === "-" ? -1 : 1) : 0;
  return utc - offset;
}

const ENTITIES: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " " };

export function decodeXml(text: string): string {
  const cdata = /^\s*<!\[CDATA\[([\s\S]*?)\]\]>\s*$/.exec(text);
  if (cdata) return cdata[1].trim();
  if (text.indexOf("&") < 0) return text.trim();
  return text.replace(/&(#x?[0-9a-f]+|[a-z]+);/gi, (all, name: string) => {
    if (name[0] !== "#") return ENTITIES[name.toLowerCase()] ?? all;
    const code = /^#x/i.test(name) ? parseInt(name.substring(2), 16) : parseInt(name.substring(1), 10);
    return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : all;
  }).trim();
}

function attribute(tag: string, name: string): string {
  const m = new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`).exec(tag);
  return m ? decodeXml(m[1] ?? m[2] ?? "") : "";
}

/** Text of the first `<name>` child; guides with several languages list the main one first. */
function child(xml: string, name: string): string | undefined {
  const open = xml.indexOf(`<${name}`);
  if (open < 0) return undefined;
  const start = xml.indexOf(">", open);
  const end = xml.indexOf(`</${name}>`, start);
  return start < 0 || end < 0 ? undefined : decodeXml(xml.substring(start + 1, end)) || undefined;
}

/** Reads `<channel>` and `<programme>` elements from text that arrives in pieces of any size. Tolerates broken XML. */
export class XmltvReader {
  private rest = "";
  private window: GuideWindow;
  private keep: Record<string, boolean> = Object.create(null);
  private names: Record<string, string> = Object.create(null);
  private channels: Record<string, Programme[]> = Object.create(null);
  private wantedNames: Record<string, boolean> = Object.create(null);

  constructor(wanted: { tvgId?: string; name: string }[], window: GuideWindow) {
    this.window = window;
    for (const item of wanted) {
      if (item.tvgId) this.keep[item.tvgId.toLowerCase()] = true;
      this.wantedNames[channelKey(item.name)] = true;
    }
  }

  push(text: string): void {
    const xml = this.rest + text;
    let at = 0;
    // Searched again only once passed: looking for the next channel each time would scan all programmes each time.
    let channel = -2, programme = -2;
    for (;;) {
      if (channel !== -1 && channel < at) channel = xml.indexOf("<channel", at);
      if (programme !== -1 && programme < at) programme = xml.indexOf("<programme", at);
      const isChannel = channel >= 0 && (programme < 0 || channel < programme);
      const start = isChannel ? channel : programme;
      if (start < 0) { at = Math.max(at, xml.length - 10); break; }  // a tag may be cut in the middle of its name
      const close = isChannel ? "</channel>" : "</programme>";
      const end = xml.indexOf(close, start);
      if (end < 0) { at = start; break; }
      if (isChannel) this.channel(xml.substring(start, end)); else this.programme(xml, start, end);
      at = end + close.length;
    }
    // An element that never ends would otherwise collect the whole file.
    this.rest = xml.length - at > 1_000_000 ? "" : xml.substring(at);
  }

  private channel(xml: string): void {
    const id = attribute(xml.substring(0, xml.indexOf(">") + 1), "id").toLowerCase();
    if (!id) return;
    const names = xml.split("<display-name").slice(1).map((part) => decodeXml(part.substring(part.indexOf(">") + 1, part.indexOf("</"))));
    for (const key of names.concat(id).map(channelKey)) {
      if (!key || !this.wantedNames[key] || this.names[key]) continue;
      this.names[key] = id;
      this.keep[id] = true;
    }
  }

  private programme(xml: string, start: number, end: number): void {
    const body = xml.indexOf(">", start) + 1;
    const tag = xml.substring(start, body);
    const id = attribute(tag, "channel").toLowerCase();
    if (!this.keep[id]) return;
    const from = parseXmltvDate(attribute(tag, "start"));
    const to = parseXmltvDate(attribute(tag, "stop"));
    if (isNaN(from) || from >= this.window.to || (isNaN(to) ? from < this.window.from - 6 * 3600_000 : to <= this.window.from)) return;
    const title = child(xml.substring(body, end), "title");
    if (title) (this.channels[id] || (this.channels[id] = [])).push({ title, start: from, end: to });
  }

  finish(): GuideData {
    for (const id of Object.keys(this.channels)) this.channels[id] = tidy(this.channels[id]);
    return { channels: this.channels, names: this.names };
  }
}

/** Sorted, without repeats or overlaps; a missing end is the start of the next programme (an hour for the last one). */
function tidy(list: Programme[]): Programme[] {
  list.sort((a, b) => a.start - b.start);
  const out: Programme[] = [];
  list.forEach((p, i) => {
    const next = list[i + 1];
    if (next && next.start === p.start) return;  // listed twice: the later entry counts
    let end = isNaN(p.end) || p.end <= p.start ? (next ? next.start : p.start + 3600_000) : p.end;
    if (next && end > next.start) end = next.start;
    out.push({ ...p, end });
  });
  return out;
}

export function programmesOf(guide: GuideData, item: { tvgId?: string; name: string }): Programme[] {
  const own = item.tvgId ? guide.channels[item.tvgId.toLowerCase()] : undefined;
  if (own && own.length) return own;
  const id = guide.names[channelKey(item.name)];
  return (id && guide.channels[id]) || [];
}

export interface NowNext { now?: Programme; next?: Programme }

export function nowNext(list: Programme[], at = Date.now()): NowNext {
  const i = list.findIndex((p) => p.end > at);
  if (i < 0) return {};
  return list[i].start <= at ? { now: list[i], next: list[i + 1] } : { next: list[i] };
}

const pause = () => new Promise<void>((resolve) => setTimeout(resolve, 0));
/** Compressed bytes handled before the remote control gets a turn again. */
const STEP = 32 * 1024;

/** Downloads and reads a guide, plain or gzipped (whatever its name or headers say). */
export async function fetchGuide(url: string, wanted: { tvgId?: string; name: string }[], window: GuideWindow,
  fetcher: (url: string) => Promise<Response> = (u) => fetch(u)): Promise<GuideData> {
  const response = await fetcher(url);
  if (!response.ok || !response.body) throw new Error(`HTTP ${response.status}`);
  const reader = new XmltvReader(wanted, window);
  let decoder: TextDecoder | null = null;
  const text = (bytes: Uint8Array) => {
    if (!decoder) {
      let head = "";
      for (let i = 0; i < Math.min(200, bytes.length); i++) head += String.fromCharCode(bytes[i]);
      const encoding = /<\?xml[^>]*encoding\s*=\s*["']([\w-]+)["']/i.exec(head);
      try { decoder = new TextDecoder(encoding ? encoding[1] : "utf-8"); } catch { decoder = new TextDecoder("utf-8"); }
    }
    reader.push(decoder.decode(bytes, { stream: true }));
  };
  let gunzip: Gunzip | null = null;
  let first = true;
  const body = response.body.getReader();
  for (;;) {
    const { done, value } = await body.read();
    if (done || !value) break;
    if (first && value.length) {
      first = false;
      if (value[0] === 0x1f && (value.length < 2 || value[1] === 0x8b)) gunzip = new Gunzip((chunk) => { if (chunk.length) text(chunk); });
    }
    for (let i = 0; i < value.length; i += STEP) {
      const part = value.subarray(i, i + STEP);
      if (gunzip) gunzip.push(part); else text(part);
      await pause();
    }
  }
  return reader.finish();
}
