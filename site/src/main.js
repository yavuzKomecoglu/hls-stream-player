import * as THREE from "three";
import { CSS3DObject, CSS3DRenderer } from "three/examples/jsm/renderers/CSS3DRenderer.js";
import { createRemote } from "./remote.js";
import { createRoom, SCREEN } from "./room.js";
import { createShelves } from "./shelves.js";
import { COLORS, TvApp } from "./tvapp.js";
import { firstLang, lang, setLang, t } from "./i18n.js";

const $ = (sel) => document.querySelector(sel);
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), ease = (x) => x * x * (3 - 2 * x);

// Texts and swatches work with or without the 3D scene.
const swatches = $(".swatches");
let color = "white", onColor = () => {};
function drawSwatches() {
  swatches.replaceChildren(...Object.entries(COLORS).map(([id, value]) => {
    const b = document.createElement("button");
    b.type = "button"; b.setAttribute("role", "radio"); b.setAttribute("aria-checked", String(id === color)); b.tabIndex = id === color ? 0 : -1;
    b.style.setProperty("--c", value);
    b.append(document.createElement("i"), t(id));
    b.onclick = () => { color = id; onColor(id); drawSwatches(); swatches.querySelector("[aria-checked=true]").focus({ preventScroll: true }); };
    return b;
  }));
}
swatches.addEventListener("keydown", (e) => {
  const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
  if (!step) return;
  e.preventDefault();
  const all = [...swatches.children];
  all[(all.indexOf(document.activeElement) + step + all.length) % all.length].click();
});
let onLang = () => {};
$("#lang").onclick = () => {
  setLang(lang === "tr" ? "en" : "tr");
  try { localStorage.setItem("site.lang", lang); } catch { /* storage blocked */ }
  drawSwatches(); onLang();
};
setLang(firstLang());
drawSwatches();

start().catch((e) => { console.error(e); document.body.classList.add("no3d"); });

async function start() {
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, powerPreference: "high-performance" });
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.5;
  const css = new CSS3DRenderer(), stage = $("#stage");
  stage.append(css.domElement, renderer.domElement);

  const scene = new THREE.Scene(), cssScene = new THREE.Scene(), camera = new THREE.PerspectiveCamera(36, 1, 0.1, 60);
  scene.add(camera);
  const load = (url) => new Promise((ok) => new THREE.TextureLoader().load(url, (x) => { x.colorSpace = THREE.SRGBColorSpace; x.anisotropy = 8; ok(x); }, undefined, () => ok(new THREE.Texture())));
  const mac = {};
  /** What the Mac shows: the home screen, or the transfer page while the TV shows its side of it. */
  async function macPicture(chapter) {
    const name = `${chapter === "transfer" ? "mac-transfer" : "mac"}-${lang}`;
    if (!mac[name]) {
      const map = mac[name] = await load(`img/${name}.jpg`);
      // This window is taller than the Mac's screen: leave out its title bar.
      if (chapter === "transfer") { map.repeat.y = 0.907; map.offset.y = 0.02; }
    }
    return mac[name];
  }
  const room = createRoom(scene, { mac: await macPicture() });
  const showMac = async () => { const on = chapter, l = lang, map = await macPicture(on); if (on === chapter && l === lang) room.macScreen.material.map = map; };

  // The app on the TV ------------------------------------------------------------------------
  const panel = document.createElement("div");
  panel.className = "tv";
  const frame = document.createElement("iframe");
  frame.title = "HLS Stream Player"; frame.tabIndex = -1; frame.allow = "autoplay";
  const cover = document.createElement("div");
  cover.className = "cover";
  const logo = document.createElement("img");
  logo.src = "img/icon.png"; logo.alt = "";
  cover.append(logo);
  panel.append(frame, cover);
  const tvObject = new CSS3DObject(panel);
  tvObject.position.set(0, SCREEN.y, SCREEN.z);
  tvObject.scale.setScalar(SCREEN.w / 1920);
  cssScene.add(tvObject);
  const app = new TvApp(frame, cover);

  const remote = createRemote(), hand = new THREE.PointLight("#ffe9d6", 3.2, 4, 1.5);
  camera.add(remote.group, hand);
  hand.position.set(-0.5, 0.9, -0.6);

  let shelves = null;
  createShelves().then((s) => { shelves = s; scene.add(s.group); resize(); });

  onColor = (id) => app.setColor(id);
  onLang = async () => {
    void app.load(lang);
    shelves?.drawTitles();
    await showMac();
  };
  const sound = $("#sound");
  sound.onclick = () => app.setMuted(!app.muted);
  app.onMuted = () => {
    sound.setAttribute("aria-pressed", String(!app.muted));
    sound.dataset.t = app.muted ? "soundOn" : "soundOff";
    sound.textContent = t(sound.dataset.t);
  };

  // Camera: one place per chapter ------------------------------------------------------------
  // Each entry: position, target, lamp, and how much the remote is in view.
  const WIDE = {
    hero: [[-2.3, 1.5, 7.1], [-1.25, 1.5, 0], 0.75, 0],
    playlist: [[-0.6, 1.72, 7.5], [-1.15, 1.7, 0], 0.12, 0],
    remote: [[-0.2, 1.62, 6.0], [-0.85, 1.6, 0], 0.35, 1],
    guide: [[-0.3, 1.58, 5.6], [-0.8, 1.58, 0], 0.3, 0],
    search: [[-0.1, 1.5, 5.9], [-0.85, 1.55, 0], 0.5, 0],
    next: [[-0.3, 1.5, 5.7], [-0.8, 1.55, 0], 0, 0],
    transfer: [[-0.35, 1.75, 7.1], [-0.55, 1.08, 2], 0.45, 0],
    devices: [[-0.35, 1.75, 6.9], [-0.55, 1.0, 2], 0.6, 0],
    features: [[-3.3, 1.35, 8.6], [-1.55, 1.25, 0], 0.9, 0],
    get: [[-3.3, 1.35, 8.6], [-1.55, 1.25, 0], 0.9, 0],
  };
  const TALL = {
    hero: [[-0.5, 1.6, 11.6], [0, 0.55, 0], 0.75, 0],
    playlist: [[0, 1.7, 12], [0, 0.45, 0], 0.12, 0],
    remote: [[0, 1.6, 11.2], [0, 0.2, 0], 0.35, 0],
    guide: [[0, 1.6, 10.6], [0, 0.4, 0], 0.3, 0],
    search: [[0, 1.6, 10.8], [0, 0.4, 0], 0.5, 0],
    next: [[0.1, 1.6, 10.6], [0, 0.45, 0], 0, 0],
    transfer: [[0.3, 2.3, 11.2], [0.22, -0.1, 2], 0.45, 0],
    devices: [[0.3, 2.3, 11.6], [0.22, -0.1, 2], 0.6, 0],
    features: [[0.4, 1.6, 12], [0, 0.3, 0], 0.9, 0],
    get: [[0.4, 1.6, 12], [0, 0.3, 0], 0.9, 0],
  };
  const SCENES = { hero: "film", playlist: "browse", remote: "browse", guide: "guide", search: "search", next: "next", transfer: "transfer", devices: "browse", features: "film", get: "film" };
  const sections = [...document.querySelectorAll("section")];
  const copies = sections.map((s) => s.querySelector(".copy"));
  let tall = false, vw = 1, vh = 1, stops = [], quality = 1;

  function resize() {
    // The stage is as tall as the window without browser bars, so it stays still while a phone's bars come and go.
    vw = stage.clientWidth; vh = stage.clientHeight;
    tall = vw / vh < 0.95;
    renderer.setPixelRatio(Math.min(devicePixelRatio, vw < 800 ? 1.5 : 1.75) * quality);
    renderer.setSize(vw, vh); css.setSize(vw, vh);
    camera.aspect = vw / vh;
    camera.updateProjectionMatrix();
    stops = sections.flatMap((s) => {
      const top = s.offsetTop, end = Math.max(top, top + s.offsetHeight - vh * 1.35);
      return [{ y: top, ch: s.dataset.ch }, { y: end, ch: s.dataset.ch }];
    });
    if (shelves) {
      // The shelves fill the space beside the text (wide) or above it (tall).
      const h = Math.tan(THREE.MathUtils.degToRad(18)) * 2, w = h * camera.aspect;
      if (tall) { const d = 10; shelves.group.scale.setScalar(Math.min(1.3, (w * d * 0.92) / 3.8)); shelves.group.position.set(0, 1.75, 2); }
      else { const d = 5.5, s = Math.min(1, (w * d * 0.55) / 3.8); shelves.group.scale.setScalar(s); shelves.group.position.set(-1 + (w * d) / 2 - 2.15 * s, 1.62, 2); }
    }
  }
  resize();
  addEventListener("resize", () => { if (stage.clientWidth !== vw || stage.clientHeight !== vh) resize(); });
  document.fonts.ready.then(resize);

  const pos = new THREE.Vector3(), target = new THREE.Vector3(), eye = new THREE.Vector3(), look = new THREE.Vector3(), a = new THREE.Vector3(), b = new THREE.Vector3();
  let lampNow = 1, remoteNow = 0, macNow = 0, gain = 1, first = true, chapter = "", cue = 0;
  const mouse = new THREE.Vector2(), sway = new THREE.Vector2();

  function place(dt) {
    const y = scrollY, set = tall ? TALL : WIDE;
    let i = stops.findIndex((s) => s.y > y);
    if (i < 0) i = stops.length;
    const from = stops[Math.max(0, i - 1)], to = stops[Math.min(stops.length - 1, i)];
    let k = to.y > from.y ? ease(clamp((y - from.y) / (to.y - from.y))) : 0;
    if (calm.matches) k = Math.round(k);
    const A = set[from.ch], B = set[to.ch];
    pos.lerpVectors(a.fromArray(A[0]), b.fromArray(B[0]), k);
    target.lerpVectors(a.fromArray(A[1]), b.fromArray(B[1]), k);
    // Narrow landscape windows: step back so the TV still fits next to the text.
    if (!tall) pos.z += clamp((1.6 - camera.aspect) * 3.4, 0, 3);
    const lamp = THREE.MathUtils.lerp(A[2], B[2], k), show = THREE.MathUtils.lerp(A[3], B[3], k);
    const f = first || calm.matches ? 1 : 1 - Math.exp(-dt * 7);
    first = false;
    eye.lerp(pos, f); look.lerp(target, f);
    lampNow += (lamp - lampNow) * f; remoteNow += (show - remoteNow) * f;
    sway.lerp(calm.matches ? a.set(0, 0, 0) : mouse, 1 - Math.exp(-dt * 3));
    camera.position.copy(eye);
    camera.position.x += sway.x * 0.22; camera.position.y += sway.y * 0.1;
    camera.lookAt(look);

    macNow += ((chapter === "devices" || chapter === "transfer" ? 1 : 0) - macNow) * (calm.matches ? 1 : 1 - Math.exp(-dt * 3.5));
    gain += ((chapter === "next" ? 3 : 1) - gain) * (1 - Math.exp(-dt * 3));
    room.openMac(macNow);
    const now = (k < 0.5 ? from : to).ch;
    if (now !== chapter) { chapter = now; document.body.dataset.ch = now; void showMac(); clearTimeout(cue); if (ready) cue = setTimeout(() => app.play(SCENES[chapter]), 220); }

    // On phones the text would slide over the TV: it fades out before it gets there.
    copies.forEach((el, n) => {
      if (el.closest("#features, #get")) return;
      const top = tall ? el.getBoundingClientRect().top / vh : 0;
      const seen = clamp(1.15 - (top < 0 ? -top * 8 : n ? top * 1.6 : 0));
      el.style.opacity = seen > 0.99 ? "" : seen.toFixed(2);
      el.style.visibility = seen ? "" : "hidden";
    });

    const list = sections[1], span = list.offsetHeight - vh;
    const sorted = clamp((y - list.offsetTop + vh * 0.35) / (span + vh * 0.35));
    shelves?.update(sorted, clock);
    // The TV waits, dark, until the shelves move into it.
    panel.classList.toggle("wait", !!shelves && sorted > 0.03 && sorted < 0.9);

    // The remote stays in the lower right corner of the window.
    const d = 2.4, halfH = Math.tan(THREE.MathUtils.degToRad(18)) * d, halfW = halfH * camera.aspect;
    remote.group.visible = remoteNow > 0.01;
    remote.group.position.set(Math.min(halfW - 0.3, 1.12), -halfH + 0.46 - (1 - remoteNow) * 1.3, -d);
    remote.group.rotation.set(-0.5 + sway.y * 0.12, -0.3 + sway.x * 0.2, 0.16);
    remote.update(dt);
  }

  // Light: a tiny copy of the picture --------------------------------------------------------
  let canvas = room.canvas, g = canvas.getContext("2d", { willReadFrequently: true }), blocked = "";
  const poster = new Image();
  poster.src = "img/tv-en.jpg";
  const rgb = [0, 0, 0];
  let tvOn = 0, sampled = 0;
  function sample() {
    const v = app.video, W = 32, H = 18, off = !cover.classList.contains("gone") || panel.classList.contains("wait");
    g.fillStyle = "#000"; g.fillRect(0, 0, W, H);
    if (off) {
      const s = g.createLinearGradient(6, 0, 26, 12);
      s.addColorStop(0, "#1f7bd6"); s.addColorStop(0.5, "#8a2bd8"); s.addColorStop(1, "#f0692a");
      g.globalAlpha = 0.5; g.fillStyle = s; g.fillRect(10, 5, 12, 8); g.globalAlpha = 1;
    } else if (v && v.readyState >= 2 && v.videoWidth && v.currentSrc !== blocked) {
      const h = Math.min(H, (W * v.videoHeight) / v.videoWidth);
      g.drawImage(v, 0, (H - h) / 2, W, h);
      try { g.getImageData(0, 0, 1, 1); } catch {
        // A film from another site: its pixels are off limits, so use a fresh canvas and a neutral light.
        blocked = v.currentSrc;
        canvas = Object.assign(document.createElement("canvas"), { width: W, height: H });
        g = canvas.getContext("2d", { willReadFrequently: true });
        room.setCanvas(canvas);
        return sample();
      }
    } else if (v && v.currentSrc === blocked && blocked) { g.fillStyle = "#6f7480"; g.fillRect(0, 2, W, H - 4); }
    else if (poster.complete && poster.naturalWidth) g.drawImage(poster, 0, 0, W, H);
    if (!off && app.nextCard) {
      // The room follows the button more than the film here: that is what this chapter shows.
      if (chapter === "next") { g.fillStyle = "rgb(0 0 0 / 0.65)"; g.fillRect(0, 0, W, H); }
      g.fillStyle = app.color === "white" ? "#fff" : `color-mix(in srgb, ${COLORS[app.color]} 72%, white)`; g.fillRect(21, 13, 9, 3); }
    const px = g.getImageData(0, 0, W, H).data;
    let r = 0, gr = 0, bl = 0;
    for (let i = 0; i < px.length; i += 4) { r += (px[i] / 255) ** 2.2; gr += (px[i + 1] / 255) ** 2.2; bl += (px[i + 2] / 255) ** 2.2; }
    const n = px.length / 4;
    [r / n, gr / n, bl / n].forEach((c, i) => { rgb[i] += (c - rgb[i]) * 0.35; });
  }

  // Remote, pointer and keyboard ---------------------------------------------------------------
  const ray = new THREE.Raycaster(), ndc = new THREE.Vector2();
  const press = (key) => { remote.press(key); app.key(key); };
  const interactive = (el) => el instanceof Element && el.closest("a, button, footer");
  function aim(e) {
    ndc.set((e.clientX / vw) * 2 - 1, 1 - (e.clientY / vh) * 2);
    ray.setFromCamera(ndc, camera);
    const key = remote.group.visible ? remote.pick(ray) : null;
    if (key) return { key };
    const hit = ray.intersectObject(room.screen)[0];
    return hit ? { u: hit.uv.x, v: 1 - hit.uv.y } : {};
  }
  addEventListener("pointermove", (e) => {
    if (e.pointerType === "mouse") mouse.set((e.clientX / vw) * 2 - 1, 1 - (e.clientY / vh) * 2);
    if (chapter !== "remote" || interactive(e.target)) { document.body.style.cursor = ""; remote.hover(null); return; }
    const at = aim(e);
    remote.hover(at.key ?? null);
    if (at.u !== undefined && e.pointerType === "mouse") app.point(at.u, at.v);
    document.body.style.cursor = (at.key && at.key !== "body") || (at.u !== undefined && app.target(at.u, at.v)) ? "pointer" : "";
  });
  addEventListener("click", (e) => {
    if (chapter !== "remote" || interactive(e.target)) return;
    const at = aim(e);
    if (at.key) { if (at.key !== "body") press(at.key); } else if (at.u !== undefined) app.click(at.u, at.v);
  });
  const KEYMAP = { ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down", Enter: "ok", Escape: "back", Backspace: "back" };
  addEventListener("keydown", (e) => {
    const key = KEYMAP[e.key];
    if (chapter !== "remote" || !key || e.metaKey || e.ctrlKey || e.altKey || interactive(document.activeElement) && e.key === "Enter") return;
    e.preventDefault();
    press(key);
  });
  for (const b of document.querySelectorAll("[data-key]")) b.onclick = () => press(b.dataset.key);

  // Run ------------------------------------------------------------------------------------------
  let clock = 0, last = performance.now(), ready = false, frames = 0, busy = 0;
  renderer.setAnimationLoop((now) => {
    const dt = Math.min(0.1, (now - last) / 1000);
    last = now; clock += dt;
    // Slow device: draw the room in fewer pixels. The TV's picture is not affected.
    if (ready && dt < 0.1) { frames++; busy += dt; }
    if (frames === 60) { if (busy > 60 / 40 && quality > 0.5) { quality *= 0.8; resize(); } frames = busy = 0; }
    place(dt);
    if (now - sampled > 80) { sampled = now; sample(); }
    tvOn += ((ready ? 1 : 0) - tvOn) * (1 - Math.exp(-dt * 2.2));
    room.light(rgb, tvOn * gain, lampNow);
    css.render(cssScene, camera);
    renderer.render(scene, camera);
  });
  document.body.classList.add("ready");
  app.scene = SCENES[chapter || "hero"];
  await new Promise((r) => setTimeout(r, calm.matches ? 0 : 500));
  ready = true;
  document.body.classList.add("tv-on");
  app.scene = SCENES[chapter || "hero"];
  await app.load(lang);
}
