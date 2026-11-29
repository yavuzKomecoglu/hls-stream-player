import type { PlaylistItem } from "../core/models.ts";
import { clear, h, icon } from "./dom.ts";
import { focus, focused, move } from "./nav.ts";
import { episodeLabel, formatTime, popLayer, pushLayer, type Layer } from "./pages.ts";
import { app } from "./state.ts";
import { t } from "../core/i18n.ts";

/** webOS remote key codes. */
export const KEY = {
  LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, ENTER: 13, BACK: 461, ESC: 27, BACKSPACE: 8,
  PLAY: 415, PAUSE: 19, PLAY_PAUSE: 10252, STOP: 413, FF: 417, RW: 412, CH_UP: 33, CH_DOWN: 34,
  RED: 403, GREEN: 404, YELLOW: 405, BLUE: 406, INFO: 457,
};

type State = "opening" | "buffering" | "playing" | "paused" | "ended" | "error";

/**
 * Full-screen player on the TV's native media pipeline (<video> plays HLS, MPEG-TS, MP4 and MKV with
 * hardware decoding on webOS). Same controls and remote behaviour as the Android TV app.
 */
export function openPlayer(item: PlaylistItem, queue: PlaylistItem[], startAt?: number): void {
  const video = h("video", { class: "video", autoplay: true });
  const statusEl = h("div", { class: "player-status" });
  const top = h("div", { class: "player-top" });
  const timeEl = h("span"), remainEl = h("span");
  const bar = h("div", { class: "bar-fill" });
  const scrubber = h("div", { class: "scrubber focusable" }, h("div", { class: "bar" }, bar));
  const progressRow = h("div", { class: "progress-row" }, timeEl, scrubber, remainEl);
  const playBtn = h("div", { class: "pbtn big focusable" });
  const buttons = h("div", { class: "pbuttons", "data-row": true });
  const panel = h("div", { class: "player-panel" }, progressRow, buttons);
  const side = h("div", { class: "side-panel" });
  const el = h("div", { class: "layer player" }, video, statusEl, top, panel, side);

  let current = item;
  let list = queue.length ? queue : [item];
  let state: State = "opening";
  let controls = true;
  let sideOpen = false;
  let hideTimer = 0, retryTimer = 0, saveCounter = 0;
  let retries = 0, triedHls = false, started = false, userPaused = false;

  const isLive = () => current.type === "live" || !isFinite(video.duration) || video.duration <= 0;
  const index = () => list.findIndex((i) => i.id === current.id);

  const setState = (s: State, message?: string) => {
    state = s;
    clear(statusEl);
    statusEl.className = `player-status ${s}`;
    if (s === "opening" || s === "buffering") statusEl.appendChild(h("div", { class: "spinner" }));
    else if (s === "paused") statusEl.appendChild(icon("play", 64));
    else if (s === "error") {
      statusEl.appendChild(h("div", { class: "error-box" }, icon("warning", 48), h("p", null, message ?? t("Yayın açılamadı.")),
        h("div", { class: "btn primary focusable", onclick: () => start(current, undefined) }, h("span", null, t("Tekrar Dene")))));
      showControls();
    }
    clear(playBtn);
    playBtn.appendChild(icon(s === "playing" || s === "buffering" ? "pause" : "play", 44));
  };

  const renderChrome = () => {
    clear(top);
    if (current.type === "live") top.appendChild(logoBox(current));
    top.appendChild(h("div", null,
      h("div", { class: "player-title" }, current.type === "series" ? current.seriesName ?? current.name : current.name, current.type === "live" ? h("span", { class: "live" }, t("CANLI")) : null),
      h("div", { class: "player-sub" }, current.type === "series" ? `${episodeLabel(current)} — ${current.name}` : current.group),
    ));
    clear(buttons);
    const btn = (glyph: string, action: () => void, enabled = true) => {
      const b = h("div", { class: `pbtn focusable ${enabled ? "" : "disabled"}` }, icon(glyph, 34));
      b.addEventListener("click", () => enabled && action());
      return b;
    };
    const live = current.type === "live";
    buttons.appendChild(h("div", { class: "center-group" },
      btn("prev", prev, index() > 0),
      live ? null : btn("back10", () => seekBy(-10)),
      playBtn,
      live ? null : btn("fwd30", () => seekBy(30)),
      btn("next", next, index() < list.length - 1),
    ));
    buttons.appendChild(h("div", { class: "right-group" }, btn("subtitles", openTracks), btn("list", openQueue)));
    progressRow.style.display = live ? "none" : "";
  };
  playBtn.addEventListener("click", togglePause);

  function start(target: PlaylistItem, at: number | undefined, url = target.url) {
    clearTimeout(retryTimer);
    started = false;
    userPaused = false;
    setState("opening");
    video.src = url;
    video.load();
    const p = video.play() as Promise<void> | undefined;
    p?.catch?.(() => { /* autoplay may resolve later via canplay */ });
    if (at && at > 0) video.addEventListener("loadedmetadata", () => { try { video.currentTime = at; } catch { /* not seekable */ } }, { once: true } as AddEventListenerOptions);
  }

  function open(target: PlaylistItem, at?: number) {
    saveProgress();
    current = target;
    retries = 0;
    triedHls = false;
    app.recordWatched(target);
    renderChrome();
    start(target, at);
    if (sideOpen) openQueue();
  }

  function togglePause() {
    if (state === "playing" || state === "buffering") { userPaused = true; video.pause(); setState("paused"); }
    else if (state === "paused") { userPaused = false; void video.play(); }
    else if (state === "ended" || state === "error") start(current, undefined);
    showControls();
  }

  function seekBy(delta: number) {
    if (isLive()) return;
    video.currentTime = Math.max(0, Math.min(video.duration - 1, video.currentTime + delta));
    updateTime();
    showControls();
  }

  function next() { const i = index(); if (i >= 0 && i < list.length - 1) open(list[i + 1], app.resumePosition(list[i + 1])); }
  function prev() { const i = index(); if (i > 0) open(list[i - 1], app.resumePosition(list[i - 1])); }

  function failure(message: string) {
    // Xtream live: the TV may not take raw MPEG-TS from some panels; the same channel is offered as HLS.
    if (!triedHls && current.type === "live" && /\/live\/.+\.ts$/.test(current.url)) {
      triedHls = true;
      start(current, undefined, current.url.replace(/\.ts$/, ".m3u8"));
      return;
    }
    if (retries < 3) {
      retries++;
      setState("buffering");
      const at = current.type === "live" ? undefined : video.currentTime || undefined;
      const url = video.currentSrc || current.url;
      retryTimer = window.setTimeout(() => start(current, at, url), retries * 1500);
    } else {
      setState("error", message);
    }
  }

  function updateTime() {
    const d = video.duration;
    if (!isFinite(d) || d <= 0) return;
    timeEl.textContent = formatTime(video.currentTime);
    remainEl.textContent = `-${formatTime(Math.max(0, d - video.currentTime))}`;
    bar.style.width = `${(video.currentTime / d) * 100}%`;
  }

  function saveProgress() {
    if (current.type === "live" || !video.currentTime) return;
    app.saveResume(video.currentTime, isFinite(video.duration) ? video.duration : 0, current);
  }

  video.addEventListener("playing", () => { started = true; retries = 0; setState("playing"); showControls(); });
  video.addEventListener("waiting", () => { if (!userPaused) setState(started ? "buffering" : "opening"); });
  video.addEventListener("pause", () => { if (userPaused) setState("paused"); });
  video.addEventListener("timeupdate", () => {
    updateTime();
    if (++saveCounter % 60 === 0) saveProgress();  // ~every 15 s (timeupdate fires ~4×/s)
  });
  video.addEventListener("loadedmetadata", () => { progressRow.style.display = isLive() ? "none" : ""; });
  video.addEventListener("error", () => failure(started ? t("Yayın bağlantısı kesildi.") : t("Yayın açılamadı. Bağlantıyı kontrol edin.")));
  video.addEventListener("ended", () => {
    if (current.type === "live") { failure(t("Yayın bağlantısı kesildi.")); return; }
    setState("ended");
    app.saveResume(video.duration, video.duration, current);
    if (current.type === "series" && index() < list.length - 1) next();
  });

  function showControls() {
    controls = true;
    el.classList.add("controls");
    clearTimeout(hideTimer);
    hideTimer = window.setTimeout(() => {
      if (state === "playing" && !sideOpen) { controls = false; el.classList.remove("controls"); }
    }, 4500);
  }

  function hideControls() {
    controls = false;
    el.classList.remove("controls");
  }

  // Side panels -----------------------------------------------------------------------------

  function openSide(title: string, count: number | null, rows: HTMLElement[], focusIndex = 0) {
    sideOpen = true;
    clear(side);
    side.setAttribute("data-nav-scope", "");
    const listEl = h("div", { class: "side-list", "data-vscroll": true, "data-pad-top": "120" }, rows);
    side.appendChild(h("div", { class: "side-head" }, h("span", { class: "side-title" }, title), count !== null ? h("span", { class: "muted" }, String(count)) : null));
    side.appendChild(listEl);
    el.classList.add("side-open");
    const target = rows[focusIndex] ?? rows[0];
    if (target) focus(target);
  }

  function closeSide() {
    sideOpen = false;
    side.removeAttribute("data-nav-scope");
    el.classList.remove("side-open");
    clear(side);
    showControls();
    focus(playBtn);
  }

  function openQueue() {
    const title = current.type === "live" ? t("Kanallar") : current.type === "series" ? t("Bölümler") : t("Oynatma Listesi");
    // Only render a window around the current entry (channel lists can hold thousands).
    const i = Math.max(0, index());
    const from = Math.max(0, i - 100), to = Math.min(list.length, i + 300);
    const rows = list.slice(from, to).map((entry) => {
      const row = h("div", { class: `side-row focusable ${entry.id === current.id ? "current" : ""}` },
        logoBox(entry), h("span", { class: "side-name" }, entry.type === "series" && entry.episode !== undefined ? `${entry.episode}. ${entry.name}` : entry.name));
      row.addEventListener("click", () => open(entry));
      return row;
    });
    openSide(title, list.length, rows, i - from);
  }

  function openTracks() {
    const rows: HTMLElement[] = [];
    const tracks = (video as unknown as { audioTracks?: { length: number; [i: number]: { label: string; language: string; enabled: boolean } } }).audioTracks;
    rows.push(h("div", { class: "side-section" }, t("SES")));
    if (tracks && tracks.length) {
      for (let i = 0; i < tracks.length; i++) {
        const track = tracks[i];
        const row = h("div", { class: `side-row focusable ${track.enabled ? "current" : ""}` }, h("span", { class: "side-name" }, track.label || track.language || t("Ses {0}", i + 1)), track.enabled ? "✓" : "");
        row.addEventListener("click", () => { for (let j = 0; j < tracks.length; j++) tracks[j].enabled = j === i; openTracks(); });
        rows.push(row);
      }
    } else rows.push(h("div", { class: "side-row focusable" }, h("span", { class: "side-name muted" }, t("Varsayılan ses izi"))));
    rows.push(h("div", { class: "side-section" }, t("ALTYAZI")));
    const text = video.textTracks;
    const off = h("div", { class: "side-row focusable" }, h("span", { class: "side-name" }, t("Kapalı")));
    off.addEventListener("click", () => { for (let j = 0; j < text.length; j++) text[j].mode = "disabled"; openTracks(); });
    rows.push(off);
    for (let i = 0; i < text.length; i++) {
      const track = text[i];
      const row = h("div", { class: `side-row focusable ${track.mode === "showing" ? "current" : ""}` }, h("span", { class: "side-name" }, track.label || track.language || t("Altyazı {0}", i + 1)));
      row.addEventListener("click", () => { for (let j = 0; j < text.length; j++) text[j].mode = j === i ? "showing" : "disabled"; openTracks(); });
      rows.push(row);
    }
    rows.push(h("div", { class: "side-section" }, t("GÖRÜNTÜ")));
    for (const [mode, label] of [["contain", t("Sığdır")], ["fill", t("Doldur")], ["cover", t("Yakınlaştır")]] as const) {
      const row = h("div", { class: `side-row focusable ${video.style.objectFit === mode || (!video.style.objectFit && mode === "contain") ? "current" : ""}` }, h("span", { class: "side-name" }, label));
      row.addEventListener("click", () => { video.style.objectFit = mode; openTracks(); });
      rows.push(row);
    }
    openSide(t("Ses ve Altyazı"), null, rows, 1);
  }

  // Keys --------------------------------------------------------------------------------------

  const onKey = (e: KeyboardEvent): boolean => {
    const k = e.keyCode;
    showControlsOnly(k);
    switch (k) {
      case KEY.PLAY: case KEY.PAUSE: case KEY.PLAY_PAUSE: togglePause(); return true;
      case KEY.STOP: popLayer(); return true;
      case KEY.FF: seekBy(30); return true;
      case KEY.RW: seekBy(-10); return true;
      case KEY.CH_UP: prev(); return true;
      case KEY.CH_DOWN: next(); return true;
      case KEY.BLUE: case KEY.GREEN: if (sideOpen) closeSide(); else openQueue(); return true;
      case KEY.YELLOW: if (sideOpen) closeSide(); else openTracks(); return true;
      case KEY.INFO: showControls(); return true;
    }
    if (sideOpen) return false;  // D-pad navigates inside the panel
    if (!controls) {
      // Chrome hidden: the D-pad drives playback directly.
      switch (k) {
        case KEY.ENTER: showControls(); focus(playBtn); return true;
        case KEY.LEFT: if (isLive()) prev(); else seekBy(-10); return true;
        case KEY.RIGHT: if (isLive()) next(); else seekBy(30); return true;
        case KEY.UP: if (isLive()) prev(); else { showControls(); focus(playBtn); } return true;
        case KEY.DOWN: if (isLive()) next(); else { showControls(); focus(playBtn); } return true;
      }
    }
    if (focused() === scrubber && (k === KEY.LEFT || k === KEY.RIGHT)) { seekBy(k === KEY.LEFT ? -10 : 10); return true; }
    if (k >= KEY.LEFT && k <= KEY.DOWN) { if (!move(k === KEY.LEFT ? "left" : k === KEY.RIGHT ? "right" : k === KEY.UP ? "up" : "down")) showControls(); return true; }
    return false;
  };
  const showControlsOnly = (k: number) => { if (controls && k !== KEY.BACK && k !== KEY.ESC) showControls(); };

  // Leaving the app (Home button, input switch) stops playback — nothing keeps playing in the background.
  const onHidden = () => { if (document.hidden) popLayer(); };
  document.addEventListener("visibilitychange", onHidden);

  const layer: Layer = {
    el,
    onKey,
    onBack: () => {
      if (sideOpen) { closeSide(); return true; }
      if (controls && state === "playing") { hideControls(); return true; }
      return false;
    },
    onClose: () => {
      saveProgress();
      clearTimeout(hideTimer);
      clearTimeout(retryTimer);
      document.removeEventListener("visibilitychange", onHidden);
      video.pause();
      video.removeAttribute("src");
      video.load();
    },
  };
  pushLayer(layer);
  open(item, startAt);
  showControls();
  requestAnimationFrame(() => focus(playBtn));
}

function logoBox(item: PlaylistItem): HTMLElement {
  const box = h("div", { class: "logo-box" });
  if (item.logo) {
    const image = h("img", { src: item.logo, alt: "" });
    image.onerror = () => { image.remove(); box.textContent = item.name.slice(0, 2).toUpperCase(); };
    box.appendChild(image);
  } else box.textContent = item.name.slice(0, 2).toUpperCase();
  return box;
}

