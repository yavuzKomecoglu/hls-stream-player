import type { PlaylistItem } from "../core/models.ts";
import { clear, h, icon } from "./dom.ts";
import { bindNow, clock, fractionOf, nowLine } from "./guide.ts";
import { focus, focused, move } from "./nav.ts";
import { episodeLabel, formatTime, popLayer, pushLayer, type Layer } from "./pages.ts";
import { app } from "./state.ts";
import { t } from "../core/i18n.ts";
import { closingSeconds, nextEpisode } from "../core/nextEpisode.ts";
import { episodeCode } from "../core/progress.ts";
import { FreezeDetector, loadPlayback, retryDelay } from "../core/playback.ts";
import { createEngine, type Fit } from "../platform/media.ts";

/** webOS remote key codes. */
export const KEY = {
  LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, ENTER: 13, BACK: 461, ESC: 27, BACKSPACE: 8,
  PLAY: 415, PAUSE: 19, PLAY_PAUSE: 10252, STOP: 413, FF: 417, RW: 412, CH_UP: 33, CH_DOWN: 34,
  RED: 403, GREEN: 404, YELLOW: 405, BLUE: 406, INFO: 457,
};

type State = "opening" | "buffering" | "playing" | "paused" | "ended" | "error";

/**
 * Full-screen player on the TV's native media pipeline (<video> plays HLS, MPEG-TS, MP4 and MKV with
 * hardware decoding on webOS), or hls.js when chosen in Advanced Playback. Same controls and remote
 * behaviour as the Tizen app (whose player shares this code apart from keys and engines).
 */
export function openPlayer(item: PlaylistItem, queue: PlaylistItem[], startAt?: number): void {
  // Advanced Playback settings are read when the player opens; changes apply to the next one.
  const settings = loadPlayback();
  const media = createEngine(settings.engine);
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
  // "Next Episode" near the end of a series episode, with the time left until it starts by itself.
  const nextSub = h("div", { class: "next-sub" }), nextCount = h("span", { class: "next-count" });
  const nextBtn = h("div", { class: "next-btn focusable", onclick: next }, icon("next", 38),
    h("div", { class: "next-text" }, h("div", { class: "next-title" }, t("Sonraki Bölüm")), nextSub), nextCount);
  const nextClose = h("div", { class: "next-close focusable", onclick: dismissNext }, icon("close", 32));
  const nextCard = h("div", { class: `next-card next-color-${settings.nextColor}`, "data-row": true }, nextBtn, nextClose);
  const el = h("div", { class: "layer player" }, media.el, statusEl, top, panel, nextCard, side);

  let current = item;
  let list = queue.length ? queue : [item];
  let state: State = "opening";
  let controls = true;
  let sideOpen = false;
  let hideTimer = 0, retryTimer = 0, freezeTimer = 0;
  let retries = 0, triedHls = false, started = false, userPaused = false;
  let nextShown = false, nextDismissed = false, closed = false;
  const freeze = new FreezeDetector(settings.freeze * 1000);

  const isLive = () => current.type === "live" || !isFinite(media.duration) || media.duration <= 0;
  const index = () => list.findIndex((i) => i.id === current.id);

  const setState = (s: State, message?: string) => {
    state = s;
    clear(statusEl);
    statusEl.className = `player-status ${s}`;
    if (s === "opening" || s === "buffering") {
      statusEl.appendChild(h("div", { class: "spinner" }));
      if (message) statusEl.appendChild(h("p", { class: "status-note" }, message));
    }
    else if (s === "paused") statusEl.appendChild(icon("play", 64));
    else if (s === "error") {
      statusEl.appendChild(h("div", { class: "error-box" }, icon("warning", 48), h("p", null, message ?? t("Yayın açılamadı.")),
        h("div", { class: "btn primary focusable", onclick: retry }, h("span", null, t("Tekrar Dene")))));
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
      current.type === "live" ? programmeLines(current) : null,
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
      btn("next", next, !!upcoming()),
    ));
    buttons.appendChild(h("div", { class: "right-group" }, btn("subtitles", openTracks), btn("list", openQueue)));
    progressRow.style.display = live ? "none" : "";
    // The buttons were rebuilt: keep a focus target if the focused one is gone.
    if (!focused()) focus(playBtn);
  };
  playBtn.addEventListener("click", togglePause);

  function start(target: PlaylistItem, at: number | undefined, url = target.url) {
    clearTimeout(retryTimer);
    retryTimer = 0;
    freeze.reset(Date.now());
    started = false;
    userPaused = false;
    setState("opening");
    media.load(url, at, target.userAgent ?? app.selected?.userAgent);
  }

  /** `finished`: the current episode counts as watched although its credits were skipped. */
  function open(target: PlaylistItem, at?: number, finished = false) {
    saveProgress(finished);
    hideNext();
    nextDismissed = false;
    current = target;
    retries = 0;
    triedHls = false;
    app.recordWatched(target);
    renderChrome();
    start(target, at);
    if (sideOpen) openQueue();
    // Started from "Continue Watching": the show's episodes may not be loaded yet.
    if (target.type === "series" && !app.seasonsOf(target).length) {
      void app.loadSeasons(target).then((seasons) => {
        if (closed || current !== target || !seasons.length) return;
        if (list.length === 1) list = app.seasonOf(target)?.episodes ?? list;
        renderChrome();
      });
    }
  }

  function togglePause() {
    if (state === "playing" || state === "buffering") { userPaused = true; media.pause(); setState("paused"); }
    else if (state === "paused") { userPaused = false; media.play(); }
    else if (state === "ended" || state === "error") retry();
    showControls();
  }

  function seekBy(delta: number) {
    if (isLive()) return;
    media.seek(media.currentTime + delta);
    updateTime();
    showControls();
  }

  /** What "next" plays: the following entry of the list or, after a season's last episode, the next season. */
  function upcoming(): { item: PlaylistItem; list: PlaylistItem[] } | undefined {
    const i = index();
    if (i >= 0 && i < list.length - 1) return { item: list[i + 1], list };
    const following = current.type === "series" ? nextEpisode(app.seasonsOf(current), current) : undefined;
    return following && { item: following.episode, list: following.season.episodes };
  }

  function next() {
    const up = upcoming();
    if (!up) return;
    const finished = state === "ended" || closing() !== undefined;
    list = up.list;
    open(up.item, app.resumePosition(up.item), finished);
  }
  function prev() { const i = index(); if (i > 0) open(list[i - 1], app.resumePosition(list[i - 1])); }

  function failure(message: string) {
    // Xtream live: the TV may not take raw MPEG-TS from some panels; the same channel is offered as HLS.
    if (!triedHls && current.type === "live" && /\/live\/.+\.ts$/.test(current.url)) {
      triedHls = true;
      start(current, undefined, current.url.replace(/\.ts$/, ".m3u8"));
      return;
    }
    const wait = retryDelay(settings, retries + 1);
    if (wait === null) { setState("error", message); return; }
    retries++;
    setState("buffering", t("Yeniden bağlanılıyor… {0}", settings.retries > 0 ? `${retries}/${settings.retries}` : retries));
    const at = current.type === "live" ? undefined : media.currentTime || undefined;
    const url = media.url || current.url;
    retryTimer = window.setTimeout(() => start(current, at, url), wait);
  }

  /** "Try Again" after an error: a fresh round of reconnect attempts. */
  function retry() {
    retries = 0;
    hideNext();
    nextDismissed = false;
    start(current, undefined);
  }

  // A live stream that stands still without an error (frozen picture, endless spinner) is reconnected.
  if (settings.freeze > 0) {
    freezeTimer = window.setInterval(() => {
      const now = Date.now();
      if (current.type !== "live" || userPaused || retryTimer || state === "error" || state === "paused" || state === "ended") { freeze.reset(now); return; }
      if (freeze.check(media.currentTime, now)) failure(t("Yayın dondu."));
    }, 1000);
  }

  function updateTime() {
    const d = media.duration;
    if (!isFinite(d) || d <= 0) return;
    timeEl.textContent = formatTime(media.currentTime);
    remainEl.textContent = `-${formatTime(Math.max(0, d - media.currentTime))}`;
    bar.style.width = `${(media.currentTime / d) * 100}%`;
  }

  /** Seconds left once a series episode is about to end. */
  function closing(): number | undefined {
    if (current.type !== "series" || !started) return undefined;
    return closingSeconds(media.currentTime, media.duration, settings.nextSeconds);
  }

  /** Shows, updates or hides the "Next Episode" button. After the end it stays, without a countdown. */
  function updateNext() {
    if (!settings.showNext) return;
    const ended = state === "ended" && current.type === "series";
    const left = ended || nextDismissed ? undefined : closing();
    const up = ended || left !== undefined ? upcoming() : undefined;
    if (!up) { hideNext(); return; }
    nextCount.textContent = left !== undefined && settings.autoNext ? formatTime(left) : "";
    if (nextShown) return;
    nextShown = true;
    nextSub.textContent = `${episodeCode(up.item)} · ${up.item.name}`;
    el.classList.add("next-shown");
    if (!controls && !sideOpen) focus(nextBtn);
  }

  function hideNext() {
    if (!nextShown) return;
    nextShown = false;
    el.classList.remove("next-shown");
    if (nextFocused()) focus(playBtn);
  }

  function nextFocused(): boolean { const f = focused(); return !!f && nextCard.contains(f); }

  /** The viewer wants to see this episode to its end: no button and no automatic next episode. */
  function dismissNext() {
    nextDismissed = true;
    hideNext();
  }

  function saveProgress(finished = false) {
    if (current.type === "live") return;
    const duration = isFinite(media.duration) ? media.duration : 0;
    // After the end the TV may report any position (or none): it must not undo "watched".
    if (finished || state === "ended") { app.saveResume(duration, duration, current, true); return; }
    if (media.currentTime) app.saveResume(media.currentTime, duration, current);
  }

  // Progress is saved every ~15 s of playback (time events arrive a few times per second).
  let lastSave = 0;
  media.on = {
    playing: () => { if (userPaused) return; started = true; retries = 0; setState("playing"); showControls(); },
    waiting: () => { if (!userPaused) setState(started ? "buffering" : "opening"); },
    time: () => {
      updateTime();
      updateNext();
      if (Math.abs(media.currentTime - lastSave) >= 15) { lastSave = media.currentTime; saveProgress(); }
    },
    meta: () => { progressRow.style.display = isLive() ? "none" : ""; },
    error: () => failure(started ? t("Yayın bağlantısı kesildi.") : t("Yayın açılamadı. Bağlantıyı kontrol edin.")),
    ended: () => {
      if (current.type === "live") { failure(t("Yayın bağlantısı kesildi.")); return; }
      setState("ended");
      saveProgress(true);
      if (current.type === "series" && settings.autoNext && !nextDismissed && upcoming()) next();
      else updateNext();
    },
  };

  function showControls() {
    controls = true;
    el.classList.add("controls");
    clearTimeout(hideTimer);
    hideTimer = window.setTimeout(() => {
      if (state === "playing" && !sideOpen) hideControls();
    }, 4500);
  }

  function hideControls() {
    controls = false;
    el.classList.remove("controls");
    if (nextShown) focus(nextBtn);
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
        logoBox(entry), h("span", { class: "side-name" }, entry.type === "series" && entry.episode !== undefined ? `${entry.episode}. ${entry.name}` : entry.name,
          entry.type === "live" ? nowLine(entry) : null));
      row.addEventListener("click", () => open(entry));
      return row;
    });
    openSide(title, list.length, rows, i - from);
  }

  function openTracks() {
    const rows: HTMLElement[] = [];
    rows.push(h("div", { class: "side-section" }, t("SES")));
    const audio = media.audioTracks();
    if (audio.length) {
      audio.forEach((track, i) => {
        const row = h("div", { class: `side-row focusable ${track.selected ? "current" : ""}` }, h("span", { class: "side-name" }, track.label), track.selected ? "✓" : "");
        row.addEventListener("click", () => { media.selectAudio(i); openTracks(); });
        rows.push(row);
      });
    } else rows.push(h("div", { class: "side-row focusable" }, h("span", { class: "side-name muted" }, t("Varsayılan ses izi"))));
    rows.push(h("div", { class: "side-section" }, t("ALTYAZI")));
    const text = media.textTracks();
    const off = h("div", { class: `side-row focusable ${text.some((track) => track.selected) ? "" : "current"}` }, h("span", { class: "side-name" }, t("Kapalı")));
    off.addEventListener("click", () => { media.selectText(-1); openTracks(); });
    rows.push(off);
    text.forEach((track, i) => {
      const row = h("div", { class: `side-row focusable ${track.selected ? "current" : ""}` }, h("span", { class: "side-name" }, track.label));
      row.addEventListener("click", () => { media.selectText(i); openTracks(); });
      rows.push(row);
    });
    rows.push(h("div", { class: "side-section" }, t("GÖRÜNTÜ")));
    for (const [mode, label] of [["contain", t("Sığdır")], ["fill", t("Doldur")], ["cover", t("Yakınlaştır")]] as [Fit, string][]) {
      const row = h("div", { class: `side-row focusable ${media.fit === mode ? "current" : ""}` }, h("span", { class: "side-name" }, label));
      row.addEventListener("click", () => { media.setFit(mode); openTracks(); });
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
        case KEY.ENTER: if (nextShown && nextFocused()) return false; showControls(); focus(playBtn); return true;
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
      if (controls && state === "playing" && !nextFocused()) { hideControls(); return true; }
      if (nextShown && state !== "ended") { dismissNext(); return true; }
      return false;
    },
    onClose: () => {
      closed = true;
      saveProgress();
      clearTimeout(hideTimer);
      clearTimeout(retryTimer);
      clearInterval(freezeTimer);
      document.removeEventListener("visibilitychange", onHidden);
      media.stop();
    },
  };
  pushLayer(layer);
  open(item, startAt);
  showControls();
  requestAnimationFrame(() => focus(playBtn));
}

/** What is on now (with its progress) and next, once the guide has answered. */
function programmeLines(item: PlaylistItem): HTMLElement {
  const el = h("div", { class: "player-epg" });
  bindNow(el, item, ({ now, next }) => {
    clear(el);
    if (now) {
      el.appendChild(h("div", null, `${clock(now.start)}–${clock(now.end)}  `, h("b", null, now.title)));
      el.appendChild(h("div", { class: "player-epg-bar" }, h("div", { style: { width: `${fractionOf(now) * 100}%` } })));
    }
    if (next) el.appendChild(h("div", { class: "muted" }, t("Sıradaki: {0}", `${clock(next.start)} ${next.title}`)));
  });
  return el;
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

