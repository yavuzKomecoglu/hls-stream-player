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
  load(url: string, startAt?: number): void;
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

// <video> -------------------------------------------------------------------------------------

export class VideoEngine implements MediaEngine {
  readonly el: HTMLVideoElement;
  readonly native = false;
  on = noEvents();
  fit: Fit = "contain";

  constructor() {
    const v = document.createElement("video");
    v.className = "video";
    v.autoplay = true;
    v.addEventListener("playing", () => this.on.playing());
    v.addEventListener("waiting", () => this.on.waiting());
    v.addEventListener("timeupdate", () => this.on.time());
    v.addEventListener("loadedmetadata", () => this.on.meta());
    v.addEventListener("error", () => { if (v.getAttribute("src")) this.videoError(); });
    v.addEventListener("ended", () => this.on.ended());
    this.el = v;
  }

  /** A <video> error; the hls.js engine reports its own errors instead. */
  protected videoError(): void { this.on.error(); }

  get currentTime(): number { return this.el.currentTime; }
  get duration(): number { return this.el.duration; }
  get url(): string { return this.el.currentSrc || this.el.getAttribute("src") || ""; }

  load(url: string, startAt?: number): void {
    const v = this.el;
    v.src = url;
    v.load();
    const p = v.play() as Promise<void> | undefined;
    p?.catch?.(() => { /* autoplay may resolve later via canplay */ });
    if (startAt && startAt > 0) v.addEventListener("loadedmetadata", () => { try { v.currentTime = startAt; } catch { /* not seekable */ } }, { once: true } as AddEventListenerOptions);
  }

  play(): void { void this.el.play(); }
  pause(): void { this.el.pause(); }

  seek(seconds: number): void {
    const d = this.el.duration;
    if (!isFinite(d) || d <= 0) return;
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

  stop(): void {
    this.el.pause();
    this.el.removeAttribute("src");
    this.el.load();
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

/** HLS playlists (.m3u8, or output=m3u8 / ts→m3u8 style URLs); other formats stay on <video>. */
export const isHlsUrl = (url: string): boolean => /m3u8/i.test(url);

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
