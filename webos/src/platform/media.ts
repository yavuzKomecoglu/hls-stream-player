/**
 * Playback engines behind the player UI.
 *
 * - VideoEngine: the TV's own media pipeline through a plain <video> (hardware decoding of HLS, MPEG-TS,
 *   MP4 and MKV on webOS). The default.
 * - HlsEngine: hls.js on Media Source Extensions for HLS streams, chosen in Settings → Advanced Playback.
 *   hls.js is a separate file (dist/hls.min.js) loaded on first use, so the default engine costs nothing;
 *   anything that is not HLS still plays on the <video> pipeline.
 *
 * Same interface as the Tizen app's engines (tizen/src/platform/media.ts), so the player code matches.
 */

import type HlsType from "hls.js";
import { t } from "../core/i18n.ts";
import type { EngineId } from "../core/playback.ts";

export interface Track { label: string; selected: boolean }
export type Fit = "contain" | "fill" | "cover";

export interface MediaEvents {
  playing(): void;
  waiting(): void;
  time(): void;
  meta(): void;
  error(): void;
  ended(): void;
}

export interface MediaEngine {
  /** Element to mount in the player layer (the <video>, or the AVPlay <object> + subtitle overlay). */
  readonly el: HTMLElement;
  /** True when the picture is on the video plane behind the page (page must be transparent). */
  readonly native: boolean;
  on: MediaEvents;
  /** `userAgent` is used only where `SENDS_USER_AGENT` says so. */
  load(url: string, startAt?: number, userAgent?: string): void;
  play(): void;
  pause(): void;
  seek(seconds: number): void;
  /** Seconds. */
  readonly currentTime: number;
  /** Seconds; 0 / NaN / Infinity when unknown (live). */
  readonly duration: number;
  /** URL currently loaded. */
  readonly url: string;
  audioTracks(): Track[];
  selectAudio(index: number): void;
  textTracks(): Track[];
  /** -1 turns subtitles off. */
  selectText(index: number): void;
  readonly fit: Fit;
  setFit(fit: Fit): void;
  /** Stops and releases the stream. */
  stop(): void;
}

const noop = () => { /* replaced by the player */ };
const noEvents = (): MediaEvents => ({ playing: noop, waiting: noop, time: noop, meta: noop, error: noop, ended: noop });

/** webOS has no documented way to set request headers for its player, so the option is not offered. */
export const SENDS_USER_AGENT = false;

/** HLS playlists (.m3u8, or output=m3u8 / ts→m3u8 style URLs). */
export const isHlsUrl = (url: string): boolean => /m3u8/i.test(url);

// <video> -------------------------------------------------------------------------------------

/**
 * `type` of a <source> that makes webOS open the stream at `startAt` seconds (LG's "mediaOption"), so the TV does
 * not start the file from the beginning and then seek. Undefined off webOS and for formats without a known MIME type.
 * https://webostv.developer.lge.com/develop/guides/resuming-media-with-mediaoption
 */
export function resumeType(url: string, startAt: number, userAgent = navigator.userAgent): string | undefined {
  if (!/web0s/i.test(userAgent)) return undefined;
  const path = url.split(/[?#]/)[0];
  const mime = isHlsUrl(url) ? "application/vnd.apple.mpegurl"
    : /\.(mp4|m4v)$/i.test(path) ? "video/mp4"
    : /\.mkv$/i.test(path) ? "video/x-matroska" : undefined;
  const option = { option: { transmission: { playTime: { start: Math.round(startAt * 1000) } } } };
  return mime && `${mime};mediaOption=${encodeURIComponent(JSON.stringify(option))}`;
}

export class VideoEngine implements MediaEngine {
  readonly el: HTMLVideoElement;
  readonly native = false;
  on = noEvents();
  fit: Fit = "contain";
  /** URL given to the <video>; empty when nothing is loaded (its events are then leftovers). */
  private source = "";
  /** Resume position the stream has not reached yet; 0 when there is none. */
  private resumeAt = 0;
  /** The resume position was passed as a mediaOption, so the page must not seek unless the TV ignored it. */
  private opensAtResume = false;

  constructor() {
    const v = document.createElement("video");
    v.className = "video";
    v.autoplay = true;
    v.addEventListener("playing", () => this.on.playing());
    v.addEventListener("waiting", () => this.on.waiting());
    v.addEventListener("timeupdate", () => { this.checkResume(); this.on.time(); });
    v.addEventListener("loadedmetadata", () => { if (!this.opensAtResume) this.seekToResume(); this.on.meta(); });
    v.addEventListener("error", () => { if (this.source) this.videoError(); });
    v.addEventListener("ended", () => this.on.ended());
    this.el = v;
  }

  /** A <video> error; the hls.js engine reports its own errors instead. */
  protected videoError(): void { this.on.error(); }

  /** The resume position counts as current until it is reached, so closing or reconnecting early keeps it. */
  get currentTime(): number { return this.resumeAt || this.el.currentTime; }
  get duration(): number { return this.el.duration; }
  get url(): string { return this.source; }

  load(url: string, startAt?: number): void {
    this.unload();
    this.source = url;
    this.resumeAt = startAt && startAt > 0 ? startAt : 0;
    const type = this.resumeAt ? resumeType(url, this.resumeAt) : undefined;
    if (type) this.openAtResume(url, type); else this.openPlain(url);
  }

  private openPlain(url: string): void {
    this.opensAtResume = false;
    this.el.src = url;
    this.begin();
  }

  private openAtResume(url: string, type: string): void {
    this.opensAtResume = true;
    const s = document.createElement("source");
    // The TV refused the type or could not open the stream: open it the plain way, which also reports real errors.
    s.addEventListener("error", () => {
      if (s.parentNode !== this.el) return;
      this.el.removeChild(s);
      this.openPlain(url);
    });
    s.src = url;
    s.type = type;
    this.el.appendChild(s);
    this.begin();
  }

  private begin(): void {
    this.el.load();
    const p = this.el.play() as Promise<void> | undefined;
    p?.catch?.(() => { /* autoplay may resolve later via canplay */ });
  }

  private seekToResume(): void {
    const at = this.resumeAt;
    this.resumeAt = 0;
    if (at) try { this.el.currentTime = at; } catch { /* not seekable */ }
  }

  /** Once the picture moves: playing near the start instead of the resume position means mediaOption was ignored. */
  private checkResume(): void {
    const now = this.el.currentTime;
    if (!this.resumeAt || !this.opensAtResume || !now) return;
    if (now < this.resumeAt / 2) this.seekToResume(); else this.resumeAt = 0;
  }

  play(): void { void this.el.play(); }
  pause(): void { this.el.pause(); }

  seek(seconds: number): void {
    const d = this.el.duration;
    if (!isFinite(d) || d <= 0) return;
    this.resumeAt = 0;
    this.el.currentTime = Math.max(0, Math.min(d - 1, seconds));
  }

  audioTracks(): Track[] {
    const tracks = (this.el as unknown as { audioTracks?: { length: number; [i: number]: { label: string; language: string; enabled: boolean } } }).audioTracks;
    const out: Track[] = [];
    if (tracks) for (let i = 0; i < tracks.length; i++) out.push({ label: tracks[i].label || tracks[i].language || t("Ses {0}", i + 1), selected: tracks[i].enabled });
    return out;
  }

  selectAudio(i: number): void {
    const tracks = (this.el as unknown as { audioTracks?: { length: number; [i: number]: { enabled: boolean } } }).audioTracks;
    if (tracks) for (let j = 0; j < tracks.length; j++) tracks[j].enabled = j === i;
  }

  textTracks(): Track[] {
    const text = this.el.textTracks;
    const out: Track[] = [];
    for (let i = 0; i < text.length; i++) out.push({ label: text[i].label || text[i].language || t("Altyazı {0}", i + 1), selected: text[i].mode === "showing" });
    return out;
  }

  selectText(i: number): void {
    const text = this.el.textTracks;
    for (let j = 0; j < text.length; j++) text[j].mode = j === i ? "showing" : "disabled";
  }

  setFit(fit: Fit): void {
    this.fit = fit;
    this.el.style.objectFit = fit;
  }

  stop(): void { this.unload(); }

  /** Empties the <video>, so the TV frees its decoder before anything else is opened. */
  protected unload(): void {
    const v = this.el;
    const loaded = !!this.source || !!v.getAttribute("src");
    this.source = "";
    this.resumeAt = 0;
    this.opensAtResume = false;
    if (!loaded) return;
    v.pause();
    v.removeAttribute("src");
    while (v.firstChild) v.removeChild(v.firstChild);
    v.load();
  }
}

// hls.js ------------------------------------------------------------------------------------

type HlsCtor = typeof HlsType;
let hlsScript: Promise<HlsCtor | null> | null = null;

/** Loads dist/hls.min.js once; null when it cannot load (the caller falls back to <video>). */
function loadHlsJs(): Promise<HlsCtor | null> {
  const w = window as unknown as { Hls?: HlsCtor };
  if (w.Hls) return Promise.resolve(w.Hls);
  if (!hlsScript) {
    // hls.js uses Object.entries, which arrived in Chromium 54; webOS 4.x has 53.
    const o = Object as unknown as { entries?: (x: object) => [string, unknown][] };
    if (!o.entries) o.entries = (x: object) => Object.keys(x).map((k) => [k, (x as Record<string, unknown>)[k]] as [string, unknown]);
    hlsScript = new Promise((resolve) => {
      const s = document.createElement("script");
      s.src = "hls.min.js";
      s.onload = () => resolve(w.Hls ?? null);
      s.onerror = () => { hlsScript = null; resolve(null); };
      document.head.appendChild(s);
    });
  }
  return hlsScript;
}

/** hls.js for HLS; other formats stay on <video>. */
export class HlsEngine extends VideoEngine {
  private hls: HlsType | null = null;
  private hlsUrl = "";
  private recovered = false;
  /** Bumped on every load so a slow hls.js script load cannot attach to a newer stream. */
  private generation = 0;

  get url(): string { return this.hls ? this.hlsUrl : super.url; }

  protected videoError(): void { if (!this.hls) super.videoError(); }

  load(url: string, startAt?: number): void {
    this.release();
    this.unload();
    const gen = ++this.generation;
    if (!isHlsUrl(url)) { super.load(url, startAt); return; }
    void loadHlsJs().then((Hls) => {
      if (gen !== this.generation) return;
      if (!Hls || !Hls.isSupported()) { super.load(url, startAt); return; }
      // Reconnecting is the player's job (Advanced Playback settings); hls.js only retries single segments.
      const hls = new Hls({ startPosition: startAt && startAt > 0 ? startAt : -1 });
      hls.on(Hls.Events.ERROR, (_event, data) => {
        if (gen !== this.generation || !data.fatal) return;
        if (data.type === Hls.ErrorTypes.MEDIA_ERROR && !this.recovered) { this.recovered = true; hls.recoverMediaError(); return; }
        this.on.error();
      });
      this.hls = hls;
      this.hlsUrl = url;
      this.recovered = false;
      hls.loadSource(url);
      hls.attachMedia(this.el);
      const p = this.el.play() as Promise<void> | undefined;
      p?.catch?.(() => { /* starts once the manifest is parsed (autoplay) */ });
    });
  }

  audioTracks(): Track[] {
    const hls = this.hls;
    if (!hls || hls.audioTracks.length < 2) return super.audioTracks();
    return hls.audioTracks.map((a, i) => ({ label: a.name || a.lang || t("Ses {0}", i + 1), selected: i === hls.audioTrack }));
  }

  selectAudio(i: number): void { if (this.hls && this.hls.audioTracks.length > 1) this.hls.audioTrack = i; else super.selectAudio(i); }

  textTracks(): Track[] {
    const hls = this.hls;
    if (!hls || !hls.subtitleTracks.length) return super.textTracks();
    return hls.subtitleTracks.map((s, i) => ({ label: s.name || s.lang || t("Altyazı {0}", i + 1), selected: hls.subtitleDisplay && i === hls.subtitleTrack }));
  }

  selectText(i: number): void {
    const hls = this.hls;
    if (!hls || !hls.subtitleTracks.length) { super.selectText(i); return; }
    hls.subtitleTrack = i;
    hls.subtitleDisplay = i >= 0;
  }

  stop(): void {
    this.generation++;
    this.release();
    super.stop();
  }

  private release(): void {
    if (!this.hls) return;
    this.hls.destroy();
    this.hls = null;
    this.hlsUrl = "";
  }
}

/** Engines offered in Settings → Advanced Playback (first = default). */
export const ENGINES: EngineId[] = ["native", "hlsjs"];

/** The engine chosen in Advanced Playback; the TV's <video> pipeline unless hls.js is picked. */
export function createEngine(engine: EngineId): MediaEngine {
  return engine === "hlsjs" ? new HlsEngine() : new VideoEngine();
}
