/**
 * Samsung Tizen TV glue: remote key codes, key registration and app exit.
 * Everything degrades gracefully in a desktop browser (no `tizen` global) so the UI can be developed
 * in Chrome with the keyboard.
 */

interface TizenGlobal {
  tvinputdevice?: { registerKey(name: string): void };
  application?: { getCurrentApplication(): { exit(): void; hide(): void } };
}

// `window`, not `globalThis`: globalThis is missing before Chromium 71 (Tizen 4.0 – 5.5), where it
// would stop the app before its first screen (the same bug webOS 1.0.0 had on webOS 4.x / 5.x).
const tizen = (): TizenGlobal | undefined =>
  typeof window === "undefined" ? undefined : (window as unknown as { tizen?: TizenGlobal }).tizen;

/** Tizen remote key codes (Samsung Smart Remote + "123" on-screen color/number pad). */
export const KEY = {
  LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, ENTER: 13,
  // Back on the Samsung remote is "Return" (10009); Esc / Backspace keep keyboard testing in Chrome working.
  BACK: 10009, ESC: 27, BACKSPACE: 8,
  PLAY: 415, PAUSE: 19, PLAY_PAUSE: 10252, STOP: 413, FF: 417, RW: 412,
  CH_UP: 427, CH_DOWN: 428, PAGE_UP: 33, PAGE_DOWN: 34,
  RED: 403, GREEN: 404, YELLOW: 405, BLUE: 406, INFO: 457,
  // Samsung on-screen keyboard (IME): "Done" and "Cancel".
  IME_DONE: 65376, IME_CANCEL: 65385,
};

/**
 * Keys outside the D-pad / OK / Return only reach a Tizen web app after registration
 * (names from `tizen.tvinputdevice.getSupportedKeys()`).
 */
export const REGISTERED_KEYS = [
  "MediaPlayPause", "MediaPlay", "MediaPause", "MediaStop", "MediaFastForward", "MediaRewind",
  "ChannelUp", "ChannelDown", "ColorF0Red", "ColorF1Green", "ColorF2Yellow", "ColorF3Blue", "Info",
];

export function registerKeys(): void {
  const input = tizen()?.tvinputdevice;
  if (!input) return;
  for (const name of REGISTERED_KEYS) {
    try { input.registerKey(name); } catch { /* key not on this model */ }
  }
}

export function exitApp(): void {
  const app = tizen()?.application;
  if (app) { try { app.getCurrentApplication().exit(); return; } catch { /* fall through */ } }
  window.close();
}

export const isTizen = (): boolean => !!tizen();
