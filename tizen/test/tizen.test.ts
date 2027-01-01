import { test } from "node:test";
import assert from "node:assert/strict";
import { AvplayEngine, trackLabel, type AVPlay } from "../src/platform/media.ts";
import { exitApp, REGISTERED_KEYS, registerKeys } from "../src/platform/tizen.ts";

// Just enough DOM for AvplayEngine (it builds an <object> and a subtitle <div>).
class FakeEl {
  children: FakeEl[] = [];
  attrs: Record<string, string> = {};
  className = "";
  textContent = "";
  style: Record<string, string> = {};
  tag: string;
  constructor(tag: string) { this.tag = tag; }
  setAttribute(k: string, v: string) { this.attrs[k] = v; }
  appendChild(c: FakeEl) { this.children.push(c); return c; }
}
// The app reads Tizen globals from `window` (globalThis is missing on older TVs).
(globalThis as any).window = globalThis;
(globalThis as any).document = { createElement: (tag: string) => new FakeEl(tag) };

/** Records calls and lets the test drive AVPlay's async callbacks. */
function fakeAvplay(opts: { duration?: number; tracks?: { index: number; type: string; extra_info: string }[]; failOpen?: boolean; failProperty?: boolean } = {}) {
  const calls: string[] = [];
  let listener: Record<string, (...a: any[]) => void> = {};
  let prepared: { ok: () => void; fail: (e: unknown) => void } | null = null;
  let state = "NONE";
  const p: AVPlay = {
    open: (url) => { if (opts.failOpen) throw new Error("bad url"); calls.push(`open ${url}`); state = "IDLE"; },
    close: () => { calls.push("close"); state = "NONE"; },
    prepareAsync: (ok, fail) => { calls.push("prepare"); prepared = { ok: () => { state = "READY"; ok(); }, fail }; },
    play: () => { calls.push("play"); state = "PLAYING"; },
    pause: () => { calls.push("pause"); state = "PAUSED"; },
    stop: () => { calls.push("stop"); state = "IDLE"; },
    seekTo: (ms) => { calls.push(`seek ${ms}`); },
    getState: () => state,
    getDuration: () => opts.duration ?? 0,
    getCurrentTime: () => 0,
    setDisplayRect: (x, y, w, h) => { calls.push(`rect ${x},${y},${w},${h}`); },
    setDisplayMethod: (m) => { calls.push(`display ${m}`); },
    setListener: (l) => { listener = l; },
    getTotalTrackInfo: () => opts.tracks ?? [],
    getCurrentStreamInfo: () => (opts.tracks ?? []).filter((t) => t.type === "AUDIO").slice(0, 1),
    setSelectTrack: (type, i) => { calls.push(`select ${type} ${i}`); },
    setSilentSubtitle: (s) => { calls.push(`silent ${s}`); },
    setStreamingProperty: (type, value) => { if (opts.failProperty) throw new Error("unsupported"); calls.push(`property ${type} ${value}`); },
  };
  return { p, calls, fire: (name: string, ...a: any[]) => listener[name]?.(...a), prepare: () => prepared!.ok(), pending: () => prepared!.ok, failPrepare: () => prepared!.fail("x") };
}

function events(engine: AvplayEngine) {
  const log: string[] = [];
  engine.on = { playing: () => log.push("playing"), waiting: () => log.push("waiting"), time: () => log.push("time"), meta: () => log.push("meta"), error: () => log.push("error"), ended: () => log.push("ended") };
  return log;
}

test("AVPlay: a custom User-Agent is set between open and prepare; without one the TV's own is used", () => {
  const f = fakeAvplay();
  new AvplayEngine(f.p).load("http://host/live/1.ts", undefined, "VLC/3.0.20");
  assert.deepEqual(f.calls.slice(2), ["open http://host/live/1.ts", "property USER_AGENT VLC/3.0.20", "rect 0,0,1920,1080", "display PLAYER_DISPLAY_MODE_LETTER_BOX", "prepare"]);
  const plain = fakeAvplay();
  new AvplayEngine(plain.p).load("http://host/live/1.ts");
  assert.ok(!plain.calls.some((c) => c.startsWith("property")));
  const old = fakeAvplay({ failProperty: true });
  new AvplayEngine(old.p).load("http://host/live/1.ts", undefined, "VLC/3.0.20");
  assert.equal(old.calls[old.calls.length - 1], "prepare");
});

test("AVPlay: open → full-screen rect → prepare → play, VOD duration and resume seek", () => {
  const f = fakeAvplay({ duration: 5_400_000 });
  const e = new AvplayEngine(f.p);
  const log = events(e);
  e.load("http://host/movie/1.mkv", 120);
  assert.deepEqual(f.calls, ["stop", "close", "open http://host/movie/1.mkv", "rect 0,0,1920,1080", "display PLAYER_DISPLAY_MODE_LETTER_BOX", "prepare"]);
  f.prepare();
  assert.deepEqual(f.calls.slice(-2), ["play", "seek 120000"]);
  assert.equal(e.duration, 5400);
  assert.deepEqual(log, ["meta", "playing"]);
  f.fire("oncurrentplaytime", 125_500);
  assert.equal(e.currentTime, 125.5);
});

test("AVPlay: live streams have no duration and are never seeked", () => {
  const f = fakeAvplay({ duration: 0 });
  const e = new AvplayEngine(f.p);
  events(e);
  e.load("http://host/live/u/p/1.ts", 50);
  f.prepare();
  assert.equal(e.duration, 0);
  assert.ok(!f.calls.some((c) => c.startsWith("seek")));
  e.seek(100);
  assert.ok(!f.calls.some((c) => c.startsWith("seek")));
});

test("AVPlay: callbacks of a replaced stream are ignored", () => {
  const f = fakeAvplay({ duration: 1000 });
  const e = new AvplayEngine(f.p);
  const log = events(e);
  e.load("http://a");
  const stale = f.pending();
  e.load("http://b");
  stale();  // prepare of "a" finishing late
  assert.deepEqual(log, []);
  f.prepare();
  assert.deepEqual(log, ["meta", "playing"]);
});

test("AVPlay: errors from open, prepare and the listener all surface once", async () => {
  const bad = fakeAvplay({ failOpen: true });
  const e1 = new AvplayEngine(bad.p);
  const log1 = events(e1);
  e1.load("nope");
  await new Promise((r) => setTimeout(r, 1));
  assert.deepEqual(log1, ["error"]);

  const f = fakeAvplay();
  const e2 = new AvplayEngine(f.p);
  const log2 = events(e2);
  e2.load("http://x");
  f.failPrepare();
  f.fire("onerror", "PLAYER_ERROR_CONNECTION_FAILED");
  assert.deepEqual(log2, ["error", "error"]);
});

test("AVPlay: buffering maps to waiting / playing, end of stream to ended", () => {
  const f = fakeAvplay({ duration: 1000 });
  const e = new AvplayEngine(f.p);
  const log = events(e);
  e.load("http://x");
  f.prepare();
  f.fire("onbufferingstart");
  f.fire("onbufferingcomplete");
  f.fire("onstreamcompleted");
  assert.deepEqual(log, ["meta", "playing", "waiting", "playing", "ended"]);
});

test("AVPlay: tracks, audio switch and subtitles only rendered when enabled", () => {
  const f = fakeAvplay({
    duration: 1000,
    tracks: [
      { index: 1, type: "AUDIO", extra_info: JSON.stringify({ language: "tur", fourCC: "AAC", channels: "2" }) },
      { index: 2, type: "AUDIO", extra_info: JSON.stringify({ language: "eng", fourCC: "AC3", channels: "6" }) },
      { index: 3, type: "TEXT", extra_info: JSON.stringify({ track_lang: "tur" }) },
    ],
  });
  const e = new AvplayEngine(f.p);
  events(e);
  e.load("http://x");
  f.prepare();
  assert.deepEqual(e.audioTracks(), [{ label: "TUR (AAC, Stereo)", selected: true }, { label: "ENG (AC3, 5.1)", selected: false }]);
  e.selectAudio(1);
  assert.ok(f.calls.includes("select AUDIO 2"));

  const line = (e.el as unknown as FakeEl).children[1];
  f.fire("onsubtitlechange", 2000, "hidden");
  assert.equal(line.textContent, "");
  e.selectText(0);
  assert.ok(f.calls.includes("select TEXT 3") && f.calls.includes("silent false"));
  assert.deepEqual(e.textTracks(), [{ label: "TUR", selected: true }]);
  f.fire("onsubtitlechange", 0, "<i>Merhaba</i>");
  assert.equal(line.textContent, "Merhaba");
  e.selectText(-1);
  assert.ok(f.calls.includes("silent true"));
  assert.equal(line.textContent, "");
});

test("AVPlay: fit maps to display modes; stop releases the player", () => {
  const f = fakeAvplay();
  const e = new AvplayEngine(f.p);
  e.setFit("cover");
  e.setFit("fill");
  assert.ok(f.calls.includes("display PLAYER_DISPLAY_MODE_CROPPED_FULL") && f.calls.includes("display PLAYER_DISPLAY_MODE_FULL_SCREEN"));
  f.calls.length = 0;
  e.stop();
  assert.deepEqual(f.calls, ["stop", "close"]);
});

test("trackLabel falls back to numbered names", () => {
  assert.equal(trackLabel("AUDIO", "not json", 2), "Ses 2");
  assert.equal(trackLabel("TEXT", JSON.stringify({ track_lang: "und" }), 1), "Altyazı 1");
});

test("registerKeys registers media, channel and color keys; exit uses the Tizen app API", () => {
  const registered: string[] = [];
  let exited = false;
  (globalThis as any).tizen = {
    tvinputdevice: { registerKey: (k: string) => { if (k === "Info") throw new Error("unsupported"); registered.push(k); } },
    application: { getCurrentApplication: () => ({ exit: () => { exited = true; }, hide: () => {} }) },
  };
  registerKeys();
  assert.deepEqual(registered, REGISTERED_KEYS.filter((k) => k !== "Info"));
  exitApp();
  assert.ok(exited);
  delete (globalThis as any).tizen;
});
