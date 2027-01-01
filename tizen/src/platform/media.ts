/**
 * Playback engines behind the player UI.
 *
 * - AvplayEngine: Samsung's native AVPlay (webapis.avplay). Hardware decoding of HLS, MPEG-TS, MP4 and
 *   MKV, with selectable audio / subtitle tracks — what IPTV apps on Tizen use. The picture is drawn on
 *   the TV's video plane *behind* the web page, so the page must be transparent while it plays.
 * - VideoEngine: a plain <video>, used in desktop browsers (development) and as a fallback.
 */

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

/** AVPlay can send a custom User-Agent (not a Referer); the "Add Playlist" form then offers one. */
export const SENDS_USER_AGENT = true;

// AVPlay --------------------------------------------------------------------------------------

/** Subset of webapis.avplay used here (Samsung TV Web API). */
export interface AVPlay {
  open(url: string): void;
  close(): void;
  prepareAsync(success: () => void, error: (e: unknown) => void): void;
  play(): void;
  pause(): void;
  stop(): void;
  seekTo(ms: number, success?: () => void, error?: (e: unknown) => void): void;
  getState(): string;
  getDuration(): number;
  getCurrentTime(): number;
  setDisplayRect(x: number, y: number, w: number, h: number): void;
  setDisplayMethod(method: string): void;
  setListener(listener: Record<string, (...args: any[]) => void>): void;
  getTotalTrackInfo(): { index: number; type: string; extra_info: string }[];
  getCurrentStreamInfo(): { index: number; type: string; extra_info: string }[];
  setSelectTrack(type: string, index: number): void;
  setSilentSubtitle(silent: boolean): void;
  /** Only between open() and prepareAsync(). */
  setStreamingProperty(type: string, value: string): void;
}

export function avplay(): AVPlay | null {
  // `window`, not `globalThis`: globalThis is missing before Chromium 71 (Tizen 4.0 – 5.5).
  if (typeof window === "undefined") return null;
  const w = (window as unknown as { webapis?: { avplay?: AVPlay } }).webapis;
  return w?.avplay ?? null;
}

const DISPLAY: Record<Fit, string> = {
  contain: "PLAYER_DISPLAY_MODE_LETTER_BOX",
  fill: "PLAYER_DISPLAY_MODE_FULL_SCREEN",
  cover: "PLAYER_DISPLAY_MODE_CROPPED_FULL",
};

/** Human label for an AVPlay track from its `extra_info` JSON (language codes, codec, channels). */
export function trackLabel(type: string, extraInfo: string, n: number): string {
  let info: Record<string, string> = {};
  try { info = JSON.parse(extraInfo) ?? {}; } catch { /* some firmwares send plain text */ }
  const lang = (info.language || info.track_lang || "").trim();
  const base = lang && lang !== "und" ? lang.toUpperCase() : t(type === "AUDIO" ? "Ses {0}" : "Altyazı {0}", n);
  const extras: string[] = [];
  if (type === "AUDIO") {
    if (info.fourCC) extras.push(info.fourCC);
    const ch = Number(info.channels);
    if (ch) extras.push(ch === 6 ? "5.1" : ch === 8 ? "7.1" : ch === 1 ? "Mono" : ch === 2 ? "Stereo" : t("{0} kanal", ch));
  }
  return extras.length ? `${base} (${extras.join(", ")})` : base;
}

export class AvplayEngine implements MediaEngine {
  readonly el: HTMLElement;
  readonly native = true;
  on = noEvents();
  fit: Fit = "contain";
  url = "";

  private player: AVPlay;
  private subtitle: HTMLElement;
  private subtitleTimer = 0;
  private time = 0;
  private length = 0;
  private textIndex = -1;
  /** Bumped on every load so callbacks of an abandoned stream are ignored. */
  private generation = 0;

  constructor(player: AVPlay) {
    this.player = player;
    const object = document.createElement("object");
    object.setAttribute("type", "application/avplayer");
    object.className = "av-player";
    this.subtitle = document.createElement("div");
    this.subtitle.className = "subtitle-line";
    this.el = document.createElement("div");
    this.el.className = "video native";
    this.el.appendChild(object);
    this.el.appendChild(this.subtitle);
  }

  get currentTime(): number { return this.time; }
  get duration(): number { return this.length; }

  load(url: string, startAt?: number, userAgent?: string): void {
    this.release();
    const gen = ++this.generation;
    const alive = () => gen === this.generation;
    this.url = url;
    this.time = startAt ?? 0;
    this.length = 0;
    this.textIndex = -1;
    this.showSubtitle("");
    const p = this.player;
    try {
      p.open(url);
      // A firmware that refuses the property still plays the stream with its own User-Agent.
      if (userAgent) try { p.setStreamingProperty("USER_AGENT", userAgent); } catch { /* unsupported */ }
      p.setListener({
        onbufferingstart: () => { if (alive()) this.on.waiting(); },
        onbufferingcomplete: () => { if (alive() && p.getState() === "PLAYING") this.on.playing(); },
        oncurrentplaytime: (ms: number) => { if (!alive()) return; this.time = ms / 1000; this.on.time(); },
        onstreamcompleted: () => { if (alive()) this.on.ended(); },
        onerror: () => { if (alive()) this.on.error(); },
        onsubtitlechange: (duration: number, text: string) => {
          if (!alive() || this.textIndex < 0) return;
          this.showSubtitle(text, Number(duration));
        },
      });
      p.setDisplayRect(0, 0, 1920, 1080);
      p.setDisplayMethod(DISPLAY[this.fit]);
    } catch {
      setTimeout(() => { if (alive()) this.on.error(); }, 0);
      return;
    }
    p.prepareAsync(() => {
      if (!alive()) return;
      const d = p.getDuration();
      this.length = d > 0 && d < 24 * 3600 * 1000 ? d / 1000 : 0;  // live streams report 0 or garbage
      this.on.meta();
      try {
        p.play();
        if (startAt && startAt > 0 && this.length) p.seekTo(startAt * 1000);
        this.on.playing();
      } catch { this.on.error(); }
    }, () => { if (alive()) this.on.error(); });
  }

  play(): void {
    try { this.player.play(); this.on.playing(); } catch { /* not ready */ }
  }

  pause(): void {
    try { this.player.pause(); } catch { /* not playing */ }
  }

  seek(seconds: number): void {
    if (!this.length) return;
    const target = Math.max(0, Math.min(this.length - 1, seconds));
    this.time = target;
    try { this.player.seekTo(Math.round(target * 1000), undefined, () => { /* keeps playing where it was */ }); } catch { /* not seekable */ }
  }

  private tracks(type: "AUDIO" | "TEXT"): { index: number; label: string }[] {
    let all: { index: number; type: string; extra_info: string }[] = [];
    try { all = this.player.getTotalTrackInfo() || []; } catch { return []; }
    return all.filter((t) => t.type === type).map((t, n) => ({ index: t.index, label: trackLabel(type, t.extra_info, n + 1) }));
  }

  audioTracks(): Track[] {
    let current = -1;
    try { current = (this.player.getCurrentStreamInfo() || []).find((t) => t.type === "AUDIO")?.index ?? -1; } catch { /* ignore */ }
    return this.tracks("AUDIO").map((t) => ({ label: t.label, selected: t.index === current }));
  }

  selectAudio(i: number): void {
    const t = this.tracks("AUDIO")[i];
    if (t) try { this.player.setSelectTrack("AUDIO", t.index); } catch { /* unsupported for this stream */ }
  }

  textTracks(): Track[] {
    return this.tracks("TEXT").map((t, n) => ({ label: t.label, selected: n === this.textIndex }));
  }

  selectText(i: number): void {
    const t = this.tracks("TEXT")[i];
    this.textIndex = t ? i : -1;
    this.showSubtitle("");
    try {
      if (t) { this.player.setSelectTrack("TEXT", t.index); this.player.setSilentSubtitle(false); }
      else this.player.setSilentSubtitle(true);
    } catch { /* no subtitle support for this stream */ }
  }

  setFit(fit: Fit): void {
    this.fit = fit;
    try { this.player.setDisplayMethod(DISPLAY[fit]); } catch { /* not open */ }
  }

  stop(): void {
    this.generation++;
    this.release();
    this.url = "";
  }

  private release(): void {
    clearTimeout(this.subtitleTimer);
    try { this.player.stop(); } catch { /* idle */ }
    try { this.player.close(); } catch { /* not open */ }
  }

  private showSubtitle(text: string, durationMs = 0): void {
    clearTimeout(this.subtitleTimer);
    // AVPlay delivers plain text; strip the simple markup some SRT/WebVTT files carry.
    this.subtitle.textContent = text.replace(/<[^>]+>/g, "");
    this.subtitle.style.display = text ? "" : "none";
    if (text && durationMs > 0) this.subtitleTimer = setTimeout(() => this.showSubtitle(""), durationMs);
  }
}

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
    v.addEventListener("error", () => { if (v.getAttribute("src")) this.on.error(); });
    v.addEventListener("ended", () => this.on.ended());
    this.el = v;
  }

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

/** Engines offered in Settings → Advanced Playback (first = default). */
export const ENGINES: EngineId[] = ["native", "html5"];

/** AVPlay on a Samsung TV (unless HTML5 Video is chosen in Advanced Playback), <video> anywhere else. */
export function createEngine(engine: EngineId = "native"): MediaEngine {
  const p = engine === "html5" ? null : avplay();
  return p ? new AvplayEngine(p) : new VideoEngine();
}
