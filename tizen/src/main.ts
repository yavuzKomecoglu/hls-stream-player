import { focus, focused, installPointer, isEditing, move, startEditing, stopEditing } from "./ui/nav.ts";
import { applyMotion, installMotion } from "./ui/motion.ts";
import { focusFirst, layers, popLayer, pushLayer, tabsLayer, toast, welcomeLayer } from "./ui/pages.ts";
import { app } from "./ui/state.ts";
import { getPref } from "./core/store.ts";
import { exitApp, KEY, registerKeys } from "./platform/tizen.ts";
import { checkForUpdate } from "./core/update.ts";
import { resolveLanguage, setLanguage, systemLocale, t } from "./core/i18n.ts";

declare const __DEV__: boolean;
declare const APP_VERSION: string;

/** Swaps the base screen between the welcome page (no playlists yet) and the tabbed browser. */
function showBase(): void {
  while (layers.length) popLayer();
  const layer = app.sources.length ? tabsLayer() : welcomeLayer();
  pushLayer(layer);
  requestAnimationFrame(() => { if (!focused()) focusFirst(layer.el); });
}

let hadSources = false;
app.onChange(() => {
  const has = app.sources.length > 0;
  if (has !== hadSources) { hadSources = has; showBase(); }
});

// OK: click on release; holding it ~0.7 s (or the red key) is a "long press" → favorite toggle.
let enterDown = 0;
let longFired = false;

document.addEventListener("keydown", (e) => {
  const top = layers[layers.length - 1];
  const k = e.keyCode;
  const onField = focused() instanceof HTMLInputElement;
  const editing = isEditing();

  // Text fields: OK starts typing; Enter / IME "Done" / Return / ↑↓ finish it.
  if (editing) {
    switch (k) {
      case KEY.BACK: case KEY.ESC: case KEY.IME_CANCEL:
        e.preventDefault(); stopEditing(); return;
      case KEY.ENTER: case KEY.IME_DONE:
        // Keyboard "Done": continue with the next field (keyboard stays open for it), like a form wizard.
        e.preventDefault(); stopEditing(); move("down");
        if (focused() instanceof HTMLInputElement) startEditing();
        return;
      case KEY.UP: case KEY.DOWN:
        e.preventDefault(); stopEditing(); move(k === KEY.UP ? "up" : "down"); return;
      default:
        return;  // typing, ←/→ caret movement, Backspace
    }
  }
  if (onField && k === KEY.ENTER) { e.preventDefault(); startEditing(); return; }

  if (k === KEY.BACK || k === KEY.ESC || k === KEY.BACKSPACE) {
    e.preventDefault();
    if (top?.onBack?.()) return;
    if (layers.length > 1) popLayer(); else exitApp();
    return;
  }
  if (top?.onKey?.(e)) { e.preventDefault(); return; }
  switch (k) {
    case KEY.LEFT: case KEY.RIGHT:
      e.preventDefault(); move(k === KEY.LEFT ? "left" : "right"); return;
    case KEY.UP: case KEY.DOWN:
      e.preventDefault(); move(k === KEY.UP ? "up" : "down"); return;
    case KEY.ENTER:
      e.preventDefault();
      if (!enterDown) { enterDown = Date.now(); longFired = false; }
      else if (!longFired && Date.now() - enterDown > 700) { longFired = true; focused()?.dispatchEvent(new CustomEvent("longpress")); }
      return;
    case KEY.RED:
      e.preventDefault(); focused()?.dispatchEvent(new CustomEvent("longpress")); return;
  }
});

document.addEventListener("keyup", (e) => {
  if (e.keyCode !== KEY.ENTER) return;
  const wasLong = longFired;
  const pressed = enterDown !== 0;
  enterDown = 0;
  longFired = false;
  // Only a press that started on a button/card clicks it (not the Enter that closed the keyboard).
  if (pressed && !wasLong && !(focused() instanceof HTMLInputElement)) focused()?.click();
});

/** UI language: the "language" setting (system / tr / en); "system" follows the TV's UI language. */
function applyLanguage(): void {
  const language = resolveLanguage(getPref("language"), systemLocale());
  setLanguage(language);
  document.documentElement.lang = language;
}
applyLanguage();

// Tizen keeps an app's localStorage / IndexedDB across updates (only uninstalling clears them), so unlike
// webOS no DB8-style mirror is needed: settings are read straight away.
async function start(): Promise<void> {
  registerKeys();
  applyMotion();
  installMotion();
  hadSources = app.sources.length > 0;
  installPointer();
  showBase();
  void app.loadSelected();
  // Later, so that it neither competes with the library nor appears over the launch animation.
  setTimeout(async () => {
    const version = await checkForUpdate(APP_VERSION);
    if (version) toast(t("Yeni sürüm çıktı: {0} (ayrıntılar Ayarlar'da)", version), 6000);
  }, 15_000);
}
start().catch((e) => { setTimeout(() => { throw e; }); });  // surface it to the index.html error screen
// Keep a focus target even if the first render had nothing focusable yet.
setTimeout(() => { if (!focused() && layers.length) focus(layers[layers.length - 1].el.querySelector<HTMLElement>(".focusable")); }, 500);

// Development only: `#add=xtream,<server>,<user>,<pass>` seeds a playlist and `#keys=Right,Down,Enter,…`
// replays remote keys, so the UI can be exercised in desktop Chrome for screenshots.
if (__DEV__) {
  const params = new URLSearchParams(location.hash.substring(1));
  const add = params.get("add");
  if (add && !app.sources.length) {
    const [kind, a, b, c] = add.split(",");
    void app.addSource(kind === "xtream"
      ? { id: "dev", name: "Demo", location: { kind: "xtream", credentials: { server: a, username: b, password: c } } }
      : { id: "dev", name: "Demo", location: { kind: "remote", url: a } });
  }
  const keys = params.get("keys");
  if (keys) {
    const codes: Record<string, number> = { Left: 37, Up: 38, Right: 39, Down: 40, Enter: 13, Back: KEY.BACK, Red: KEY.RED };
    let delay = Number(params.get("wait") ?? 2500);
    for (const k of keys.split(",")) {
      setTimeout(() => {
        for (const type of k === "Enter" ? ["keydown", "keyup"] : ["keydown"]) {
          const ev = new KeyboardEvent(type, { bubbles: true });
          Object.defineProperty(ev, "keyCode", { get: () => codes[k] });
          document.dispatchEvent(ev);
        }
      }, delay);
      delay += 700;
    }
  }
}
