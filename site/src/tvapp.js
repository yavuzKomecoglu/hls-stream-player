// The webOS app running on the TV: an iframe that is driven with remote keys and clicks, like on a real TV.
export const KEYS = { left: 37, up: 38, right: 39, down: 40, ok: 13, back: 461, play: 10252, chUp: 33, chDown: 34, red: 403, green: 404, yellow: 405, blue: 406 };
export const COLORS = { white: "#ffffff", dark: "#1c1c22", blue: "#1d3a5f", green: "#1d4636", purple: "#42305f", red: "#5c2630" };
const SHOW = "Open Movie Night";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** While a scene plays by itself the player's bars stay hidden and the Next Episode button is always highlighted. */
const QUIET_CSS = `
.quiet .player-top, .quiet .player-panel, .quiet .player-status { opacity: 0 !important; }
.quiet .player .next-card { bottom: 170px !important; }
.quiet .next-btn { background: var(--next-bg) !important; color: var(--next-fg, #fff) !important; box-shadow: 0 0 0 3px var(--next-ring, rgba(255,255,255,.6)) !important; }
.quiet .next-btn .next-sub { color: var(--next-sub, rgba(255,255,255,.72)) !important; }
.quiet .next-close { background: var(--glass) !important; color: #fff !important; box-shadow: none !important; }`;

export class TvApp {
  constructor(frame, cover) {
    this.frame = frame;
    this.cover = cover;
    this.scene = null;
    this.run = 0;
    this.muted = true;
    this.color = "white";
    setInterval(() => this.keepLooping(), 300);
    document.addEventListener("visibilitychange", () => { if (!document.hidden && this.scene) this.play(this.scene, true); });
  }

  get doc() { return this.frame.contentDocument; }
  get video() { return this.doc?.querySelector("video") ?? null; }
  get nextCard() { return this.doc?.querySelector(".player.next-shown .next-card") ?? null; }

  /** Starts the app with only the demo playlist, always from the same state. */
  async load(lang) {
    this.run++;
    this.cover.classList.remove("gone");
    try {
      for (const key of Object.keys(localStorage)) if (key.startsWith("hsp.")) localStorage.removeItem(key);
      localStorage.setItem("hsp.sources", JSON.stringify([{ id: "site-demo", name: "Demo", location: { kind: "remote", url: new URL("demo.m3u", document.baseURI).href } }]));
      localStorage.setItem("hsp.pref.selected", "site-demo");
      localStorage.setItem("hsp.pref.language", lang);
      this.savePlayback();
    } catch { /* storage blocked: the app shows its welcome screen */ }
    await new Promise((done) => {
      this.frame.onload = done;
      this.frame.src = `app/index.html?${lang}`;
    });
    const win = this.frame.contentWindow, app = this;
    win.close = () => {};
    const play = win.HTMLMediaElement.prototype.play;
    // Phones open a playing video full screen unless it is marked inline before it starts.
    const create = this.doc.createElement;
    this.doc.createElement = function (...args) {
      const el = create.apply(this, args);
      if (el.localName === "video") { el.playsInline = true; el.setAttribute("webkit-playsinline", ""); el.disablePictureInPicture = true; el.muted = app.muted; }
      return el;
    };
    win.HTMLMediaElement.prototype.play = function () {
      this.muted = app.muted;
      return play.call(this).catch((e) => {
        // Sound is only allowed right after a tap on some phones: go on silently instead of stopping.
        if (e.name !== "NotAllowedError" || this.muted) throw e;
        app.setMuted(true);
        return play.call(this);
      });
    };
    const style = this.doc.createElement("style");
    style.textContent = QUIET_CSS;
    this.doc.head.appendChild(style);
    await this.until(() => this.doc.querySelector(".tab"), 6000);
    if (this.scene) await this.play(this.scene, true); else this.cover.classList.add("gone");
  }

  savePlayback() {
    localStorage.setItem("hsp.pref.playback", JSON.stringify({ engine: "hlsjs", nextColor: this.color }));
  }

  async until(test, ms = 2500) {
    for (const end = Date.now() + ms; Date.now() < end; await sleep(40)) { const hit = test(); if (hit) return hit; }
    return null;
  }

  /** Presses and releases one remote key. */
  key(name) {
    const win = this.frame.contentWindow;
    if (!this.doc?.body) return;
    for (const type of ["keydown", "keyup"]) {
      const e = new win.KeyboardEvent(type, { bubbles: true, cancelable: true });
      Object.defineProperty(e, "keyCode", { get: () => KEYS[name] });
      this.doc.dispatchEvent(e);
    }
  }

  target(u, v) { return this.doc?.elementFromPoint(u * 1920, v * 1080)?.closest(".focusable") ?? null; }
  /** Pointer at (u, v) on the screen, 0–1 from the top left, like the Magic Remote. */
  point(u, v) {
    const el = this.doc?.elementFromPoint(u * 1920, v * 1080);
    if (!el) return;
    const init = { bubbles: true, clientX: u * 1920, clientY: v * 1080 };
    el.dispatchEvent(new this.frame.contentWindow.MouseEvent("mousemove", init));
    el.dispatchEvent(new this.frame.contentWindow.MouseEvent("mouseover", init));
  }
  click(u, v) { this.target(u, v)?.click(); }

  async home() {
    for (let i = 0; i < 12 && this.doc.querySelectorAll("#app > .layer").length > 1; i++) { this.key("back"); await sleep(30); }
    this.doc.querySelector(".tab")?.click();
  }

  async openEpisode(name) {
    const has = (sel, text) => () => [...this.doc.querySelectorAll(sel)].filter((e) => e.textContent.includes(text)).pop();
    this.doc.querySelectorAll(".tab")[3]?.click();
    (await this.until(() => [...this.doc.querySelectorAll(".focusable")].filter((e) => e.textContent.includes(SHOW) && !e.classList.contains("tab")).pop()))?.click();
    (await this.until(has("#app > .layer:last-child .focusable", name)))?.click();
    return this.until(() => { const v = this.video; return v && v.duration > 0 ? v : null; }, 8000);
  }

  /**
   * Scenes: "film" plays a clip, "next" loops the end of an episode with the Next Episode button,
   * "browse" is the app's home page, free to use.
   */
  async play(scene, restart = false) {
    if (scene === this.scene && !restart) return;
    this.scene = scene;
    const run = ++this.run;
    if (!this.doc?.querySelector(".tab")) return;  // still loading: load() starts the scene
    this.doc.body.classList.toggle("quiet", scene !== "browse");
    if (scene !== "browse") this.cover.classList.remove("gone");
    await this.home();
    if (run !== this.run) return;
    if (scene === "browse") { this.cover.classList.add("gone"); return; }
    await sleep(200);
    if (run !== this.run) return;
    const video = await this.openEpisode(scene === "next" ? "Sintel" : "Tears");
    if (run !== this.run) return;
    if (video) video.currentTime = this.window(video)[0];
    this.setColor(this.color);
    await sleep(350);
    if (run === this.run) this.cover.classList.add("gone");
  }

  window(video) { return this.scene === "next" ? [video.duration - 12.9, video.duration - 2] : [15, video.duration * 0.72]; }

  keepLooping() {
    const v = this.video;
    if (!v || !(v.duration > 0) || (this.scene !== "film" && this.scene !== "next")) return;
    const [from, to] = this.window(v);
    if (v.currentTime > to || v.currentTime < from - 1) v.currentTime = from;
  }

  setMuted(muted) {
    this.muted = muted;
    if (this.video) this.video.muted = muted;
    this.onMuted?.(muted);
  }

  /** Same setting as Advanced Playback › Button color, applied at once. */
  setColor(color) {
    this.color = color;
    try { this.savePlayback(); } catch { /* storage blocked */ }
    const card = this.doc?.querySelector(".next-card");
    if (card) card.className = `next-card next-color-${color}`;
  }
}
