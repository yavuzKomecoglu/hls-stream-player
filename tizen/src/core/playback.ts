import { msg } from "./i18n.ts";
import { getPref, setPref } from "./store.ts";

/**
 * "Advanced Playback" settings: next episode, automatic reconnection, live-stream freeze detection and the playback engine.
 * Stored as one JSON preference; anything missing or unknown falls back to the defaults, which keep the
 * player behaving as before these settings existed.
 */

/** "native" is the TV's own pipeline (webOS <video>, Samsung AVPlay); "hlsjs" (webOS) and "html5" (Tizen) are alternatives. */
export type EngineId = "native" | "hlsjs" | "html5";

/** Background of the "Next Episode" button. All but white are dark shades that do not dazzle in a dark room. */
export type NextColor = "white" | "dark" | "blue" | "green" | "purple" | "red";

export interface PlaybackSettings {
  /** Retry after a stream error or freeze. */
  reconnect: boolean;
  /** Attempts before giving up; 0 = unlimited. */
  retries: number;
  /** Seconds between attempts. */
  delay: number;
  /** Seconds a live stream may stand still (no error) before reconnecting; 0 = off. */
  freeze: number;
  engine: EngineId;
  /** Play the next episode when a series episode ends. */
  autoNext: boolean;
  /** Offer a "Next Episode" button near the end of an episode. */
  showNext: boolean;
  /** Seconds before the end at which the button (and its countdown) appears. */
  nextSeconds: number;
  nextColor: NextColor;
}

export const DEFAULT_PLAYBACK: PlaybackSettings = {
  reconnect: true, retries: 3, delay: 2, freeze: 0, engine: "native", autoNext: true, showNext: true, nextSeconds: 60,
  nextColor: "white",
};

export const RETRY_CHOICES = [1, 3, 5, 10, 0];
export const DELAY_CHOICES = [1, 2, 3, 5, 10];
export const FREEZE_CHOICES = [0, 10, 20, 30];
export const NEXT_CHOICES = [15, 30, 60, 90, 120, 180, 300];
export const NEXT_COLORS: NextColor[] = ["white", "dark", "blue", "green", "purple", "red"];

/** Color names for the settings screen (translated with t() when shown); the colors are `.next-color-*` in styles.css. */
export const NEXT_COLOR_NAMES: Record<NextColor, string> = {
  white: msg("Beyaz"), dark: msg("Koyu"), blue: msg("Mavi"), green: msg("Yeşil"), purple: msg("Mor"), red: msg("Kırmızı"),
};

/** Engine names for the settings screen (translated with t() when shown). */
export const ENGINE_NAMES: Record<EngineId, string> = {
  native: msg("Yerleşik (TV)"),
  hlsjs: msg("hls.js"),
  html5: msg("HTML5 Video"),
};

/** One line under the engine choice, for the selected engine. */
export const ENGINE_HELP: Record<EngineId, string> = {
  native: msg("TV'nin kendi oynatıcısı; donanımla çözer. Önerilen."),
  hlsjs: msg("HLS (.m3u8) yayınlarını hls.js ile oynatır; diğer biçimler TV oynatıcısıyla açılır."),
  html5: msg("HTML5 video oynatıcısı; AVPlay'in açamadığı yayınlar için deneyin."),
};

const ENGINES: EngineId[] = ["native", "hlsjs", "html5"];
const pick = <T>(value: unknown, allowed: T[], fallback: T): T => (allowed.indexOf(value as T) >= 0 ? (value as T) : fallback);

export function parsePlayback(json: string | null | undefined): PlaybackSettings {
  let raw: Partial<Record<keyof PlaybackSettings, unknown>> = {};
  try { raw = (json && JSON.parse(json)) || {}; } catch { /* corrupt → defaults */ }
  const d = DEFAULT_PLAYBACK;
  const bool = (value: unknown, fallback: boolean) => (typeof value === "boolean" ? value : fallback);
  return {
    reconnect: bool(raw.reconnect, d.reconnect),
    retries: pick(raw.retries, RETRY_CHOICES, d.retries),
    delay: pick(raw.delay, DELAY_CHOICES, d.delay),
    freeze: pick(raw.freeze, FREEZE_CHOICES, d.freeze),
    engine: pick(raw.engine, ENGINES, d.engine),
    autoNext: bool(raw.autoNext, d.autoNext),
    showNext: bool(raw.showNext, d.showNext),
    nextSeconds: pick(raw.nextSeconds, NEXT_CHOICES, d.nextSeconds),
    nextColor: pick(raw.nextColor, NEXT_COLORS, d.nextColor),
  };
}

export function loadPlayback(): PlaybackSettings { return parsePlayback(getPref("playback")); }
export function savePlayback(s: PlaybackSettings): void { setPref("playback", JSON.stringify(s)); }

/** Milliseconds to wait before reconnect `attempt` (1-based), or null to give up and show the error. */
export function retryDelay(s: PlaybackSettings, attempt: number): number | null {
  if (!s.reconnect) return null;
  if (s.retries > 0 && attempt > s.retries) return null;
  return s.delay * 1000;
}

/**
 * Notices a live stream that stands still without an error (the picture freezes or the spinner never ends):
 * call `check` about once a second while playback should be moving; it returns true once the position has
 * not changed for `timeoutMs`.
 */
export class FreezeDetector {
  private readonly timeoutMs: number;
  private position = NaN;
  private since = 0;

  constructor(timeoutMs: number) { this.timeoutMs = timeoutMs; }

  reset(now: number): void { this.position = NaN; this.since = now; }

  check(position: number, now: number): boolean {
    if (this.timeoutMs <= 0) return false;
    if (position !== this.position) { this.position = position; this.since = now; return false; }
    return now - this.since >= this.timeoutMs;
  }
}
