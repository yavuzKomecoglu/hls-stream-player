import { afterEach, beforeEach, test } from "node:test";
import assert from "node:assert/strict";
import { resumeType, VideoEngine } from "../src/platform/media.ts";

const TV = "Mozilla/5.0 (Web0S; Linux/SmartTV) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36";
const URL_HLS = "http://example.com/series/u/p/1.m3u8";

/** Just enough of a DOM element for VideoEngine; `log` records loads and seeks in order. */
class FakeElement extends EventTarget {
  children: FakeElement[] = [];
  parentNode: FakeElement | null = null;
  attributes = new Map<string, string>();
  log: string[] = [];
  type = "";
  duration = 3000;
  time = 0;
  get src() { return this.attributes.get("src") ?? ""; }
  set src(v: string) { this.attributes.set("src", v); }
  get currentTime() { return this.time; }
  set currentTime(v: number) { this.time = v; this.log.push(`seek ${v}`); }
  get firstChild() { return this.children[0] ?? null; }
  getAttribute(n: string) { return this.attributes.get(n) ?? null; }
  removeAttribute(n: string) { this.attributes.delete(n); }
  appendChild(c: FakeElement) { this.children.push(c); c.parentNode = this; }
  removeChild(c: FakeElement) { this.children = this.children.filter((x) => x !== c); c.parentNode = null; }
  load() { this.log.push(this.src ? "load src" : this.children.length ? "load source" : "unload"); }
  play() { return Promise.resolve(); }
  pause() { /* nothing to do */ }
  fire(type: string, at?: number) { if (at !== undefined) this.time = at; this.dispatchEvent(new Event(type)); }
}

const saved = ["document", "navigator"].map((k) => [k, Object.getOwnPropertyDescriptor(globalThis, k)] as const);
const setGlobal = (k: string, value: unknown) => Object.defineProperty(globalThis, k, { value, configurable: true, writable: true });
beforeEach(() => {
  setGlobal("document", { createElement: () => new FakeElement() });
  setGlobal("navigator", { userAgent: TV });
});
afterEach(() => {
  for (const [k, d] of saved) if (d) Object.defineProperty(globalThis, k, d); else delete (globalThis as any)[k];
});

function engine() {
  const e = new VideoEngine();
  return { e, v: e.el as unknown as FakeElement };
}

test("resume type carries the start position in milliseconds", () => {
  const [mime, option] = resumeType(URL_HLS, 61.5, TV)!.split(";mediaOption=");
  assert.equal(mime, "application/vnd.apple.mpegurl");
  assert.deepEqual(JSON.parse(decodeURIComponent(option)), { option: { transmission: { playTime: { start: 61500 } } } });
  assert.match(resumeType("http://x/1.mp4?t=a", 5, TV)!, /^video\/mp4;/);
  assert.match(resumeType("http://x/1.mkv", 5, TV)!, /^video\/x-matroska;/);
  assert.equal(resumeType("http://x/1.avi", 5, TV), undefined);
  assert.equal(resumeType(URL_HLS, 5, "Mozilla/5.0 Chrome/120"), undefined);
});

test("resuming on webOS opens at the position without a seek", () => {
  const { e, v } = engine();
  e.load(URL_HLS, 600);
  assert.equal(e.currentTime, 600);  // closing now keeps the saved position
  v.fire("loadedmetadata");
  v.fire("timeupdate", 0);
  v.fire("timeupdate", 596);         // starts at the keyframe before the position
  assert.equal(e.currentTime, 596);
  assert.deepEqual(v.log, ["load source"]);
});

test("a TV that ignores the start position is seeked once", () => {
  const { e, v } = engine();
  e.load(URL_HLS, 600);
  v.fire("loadedmetadata");
  v.fire("timeupdate", 0.2);
  v.fire("timeupdate", 601);
  assert.deepEqual(v.log, ["load source", "seek 600"]);
});

test("a refused source falls back to src and a seek, and real errors are still reported", () => {
  const { e, v } = engine();
  let errors = 0;
  e.on = { ...e.on, error: () => errors++ };
  e.load(URL_HLS, 600);
  v.children[0].fire("error");
  assert.equal(errors, 0);
  v.fire("loadedmetadata");
  assert.deepEqual(v.log, ["load source", "load src", "seek 600"]);
  v.fire("error");
  assert.equal(errors, 1);
});

test("playing from the start uses a plain src", () => {
  const { e, v } = engine();
  e.load(URL_HLS);
  v.fire("loadedmetadata");
  assert.deepEqual(v.log, ["load src"]);
});

test("the previous stream is released before the next one, and stop leaves nothing behind", () => {
  const { e, v } = engine();
  let errors = 0;
  e.on = { ...e.on, error: () => errors++ };
  e.load(URL_HLS, 600);
  const old = v.children[0];
  e.load("http://example.com/2.mp4");
  old.fire("error");                 // late event of the first stream
  v.fire("loadedmetadata");          // must not apply the first stream's position
  assert.deepEqual(v.log, ["load source", "unload", "load src"]);
  e.stop();
  v.fire("error");
  assert.equal(errors, 0);
  assert.equal(v.children.length, 0);
  assert.equal(v.getAttribute("src"), null);
  assert.equal(e.url, "");
});
