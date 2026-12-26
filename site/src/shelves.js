// The playlist scene: loose M3U lines that turn over into channels, movies and episodes and settle on shelves.
import * as THREE from "three";
import { SCREEN } from "./room.js";
import { lang } from "./i18n.js";

const CHANNELS = ["City News", "Kitchen One", "Harbor Cam", "Jazz Room", "Match Day", "Wild Coast", "Kids Corner", "Old Films", "Weather 24", "Garage TV", "Quiz Night", "Space Feed", "Farm Life", "Night Radio", "Ski Report", "Opera House", "Chess Live", "Road Trip", "Tech Hour", "Local 7", "River Cam", "Comedy Box"];
const MOVIES = [["Big Buck Bunny", "bbb"], ["Tears of Steel", "tos"], ["Elephants Dream", "ed"], ["Sintel", "sintel"], ["The Lighthouse Shift"], ["Paper Moons"], ["Last Ferry"], ["Cold Harbor"], ["Orchard Road"], ["Nine Bridges"], ["Slow Comet"]];
const SERIES = ["Night Bakery", "Signal Hill", "The Long Table", "Low Tide", "Platform 4", "Second Attic", "Moth Season", "Kilometer Zero", "Glass Garden", "Tin Roof", "North Desk"];
const HUES = [348, 18, 38, 200, 262, 172, 312, 222, 8, 140];

const rand = ((s) => () => { s = (s * 16807) % 2147483647; return s / 2147483647; })(20261);
const items = [
  ...CHANNELS.map((name, i) => ({ kind: 0, i, name, line: `#EXTINF:-1 group-title="${["News", "Sport", "Local"][i % 3]}",${name}` })),
  ...MOVIES.map(([name, img], i) => ({ kind: 1, i, name, img, line: `#EXTINF:-1 group-title="Movies",${name}` })),
  ...SERIES.map((name, i) => ({ kind: 2, i, name, line: `#EXTINF:-1 group-title="Series",${name} S0${1 + (i % 3)}E${String(2 + ((i * 5) % 9)).padStart(2, "0")}` })),
];

const COLS = 8, CW = 252, CH = 336, LH = 46;
/** Atlas: 8 × 6 artwork cells; second texture: one text line per item in two columns. */
async function atlases() {
  const art = document.createElement("canvas"), lines = document.createElement("canvas");
  art.width = 2048; art.height = 2048; lines.width = 2048; lines.height = 1024 + 128;
  const g = art.getContext("2d"), l = lines.getContext("2d");
  const images = await Promise.all(items.map((it) => it.img ? new Promise((ok) => { const im = new Image(); im.onload = () => ok(im); im.onerror = () => ok(null); im.src = `posters/${it.img}.jpg`; }) : null));
  items.forEach((it, n) => {
    const x = (n % COLS) * 256, y = Math.floor(n / COLS) * 341, h = it.kind ? CH : 142, hue = HUES[(n * 7) % HUES.length];
    g.save(); g.beginPath(); g.rect(x, y, CW, h); g.clip();
    if (images[n]) g.drawImage(images[n], x, y, CW, CW * images[n].height / images[n].width);
    else {
      const sky = g.createLinearGradient(x, y, x, y + h);
      sky.addColorStop(0, `hsl(${hue} 62% 30%)`); sky.addColorStop(1, `hsl(${hue + 28} 74% 62%)`);
      g.fillStyle = sky; g.fillRect(x, y, CW, h);
      g.fillStyle = `hsl(${hue + 40} 90% 82%)`; g.beginPath(); g.arc(x + 60 + rand() * 130, y + h * (0.3 + rand() * 0.2), it.kind ? 34 + rand() * 26 : 20, 0, 7); g.fill();
      for (let k = 0; k < 3; k++) {
        g.fillStyle = `hsl(${hue + 6} 60% ${30 - k * 9}%)`; g.beginPath(); g.moveTo(x, y + h);
        const base = y + h * (0.56 + k * 0.13), a = rand() * 6;
        for (let q = 0; q <= CW; q += 12) g.lineTo(x + q, base + Math.sin(q / (34 + k * 14) + a) * h * 0.06);
        g.lineTo(x + CW, y + h); g.fill();
      }
      g.fillStyle = "#fff"; g.font = `800 ${it.kind ? 31 : 27}px Anybody, sans-serif`;
      const words = it.name.split(" "), rows = [];
      for (const w of words) { const last = rows[rows.length - 1]; if (last && g.measureText(`${last} ${w}`).width < CW - 36) rows[rows.length - 1] += ` ${w}`; else rows.push(w); }
      rows.forEach((row, k) => g.fillText(row, x + 18, y + h - 20 - (rows.length - 1 - k) * 33));
    }
    g.restore();
    const lx = (n % 2) * 1024, ly = Math.floor(n / 2) * LH;
    l.fillStyle = "#211924"; l.fillRect(lx, ly, 1016, LH - 4);
    l.font = '500 27px ui-monospace, "SF Mono", Menlo, Consolas, monospace';
    const [meta, name] = [it.line.slice(0, it.line.indexOf(",") + 1), it.line.slice(it.line.indexOf(",") + 1)];
    l.fillStyle = "#a5929f"; l.fillText(meta, lx + 16, ly + 30);
    l.fillStyle = "#fff3e2"; l.fillText(name, lx + 16 + l.measureText(meta).width, ly + 30);
  });
  return [art, lines].map((c) => { const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 8; return t; });
}

const ease = (x) => x * x * (3 - 2 * x), clamp = (x) => Math.min(1, Math.max(0, x)), mix = (a, b, k) => a + (b - a) * k;

export async function createShelves() {
  await document.fonts.load('800 30px Anybody').catch(() => {});
  const [art, lines] = await atlases();
  const n = items.length, geo = new THREE.PlaneGeometry(1, 1);
  const front = new Float32Array(n * 4), back = new Float32Array(n * 4);
  items.forEach((it, k) => {
    const h = it.kind ? CH : 142;
    front.set([((k % 2) * 1024) / 2048, 1 - (Math.floor(k / 2) * LH + LH - 4) / lines.image.height, 1016 / 2048, (LH - 4) / lines.image.height], k * 4);
    back.set([((k % COLS) * 256) / 2048, 1 - (Math.floor(k / COLS) * 341 + h) / 2048, CW / 2048, h / 2048], k * 4);
  });
  geo.setAttribute("front", new THREE.InstancedBufferAttribute(front, 4));
  geo.setAttribute("back", new THREE.InstancedBufferAttribute(back, 4));
  const mesh = new THREE.InstancedMesh(geo, new THREE.ShaderMaterial({
    uniforms: { art: { value: art }, lines: { value: lines }, dim: { value: 1 } }, side: THREE.DoubleSide,
    vertexShader: `attribute vec4 front, back; varying vec2 vF, vB; void main() { vF = front.xy + uv * front.zw; vB = back.xy + vec2(uv.x, 1. - uv.y) * back.zw; gl_Position = projectionMatrix * modelViewMatrix * instanceMatrix * vec4(position, 1.); }`,
    fragmentShader: `uniform sampler2D art, lines; uniform float dim; varying vec2 vF, vB; void main() { gl_FragColor = vec4((gl_FrontFacing ? texture2D(lines, vF) : texture2D(art, vB)).rgb * dim, 1.); \n#include <colorspace_fragment>\n }`,
  }), n);
  mesh.frustumCulled = false;
  const group = new THREE.Group();
  group.add(mesh);

  const cloud = items.map(() => ({ x: mix(-1.7, 2.9, rand()), y: mix(-1.35, 1.45, rand()), z: mix(-1.0, 2.3, rand()), rx: mix(-0.25, 0.25, rand()), ry: mix(-0.5, 0.5, rand()), rz: mix(-0.16, 0.16, rand()), s: rand() * 6, d: rand() }));
  const slot = (it) => it.kind === 0
    ? { x: ((it.i % 11) - 5) * 0.345, y: 1.12 - Math.floor(it.i / 11) * 0.215, w: 0.322, h: 0.181 }
    : { x: (it.i - 5) * 0.345, y: it.kind === 1 ? 0.33 : -0.44, w: 0.322, h: 0.429 };

  const titles = [];
  function drawTitles() {
    [["Live TV", "Canlı TV", 1.32], ["Movies", "Filmler", 0.63], ["Series", "Diziler", -0.14]].forEach(([en, tr, y], i) => {
      const c = document.createElement("canvas"); c.width = 512; c.height = 80;
      const g = c.getContext("2d"); g.font = "800 50px Anybody, sans-serif"; g.fillStyle = "#fff3e2"; g.fillText(lang === "tr" ? tr : en, 2, 56);
      const map = new THREE.CanvasTexture(c); map.colorSpace = THREE.SRGBColorSpace;
      titles[i] ??= group.add(new THREE.Mesh(new THREE.PlaneGeometry(0.8, 0.125), new THREE.MeshBasicMaterial({ transparent: true, toneMapped: false, depthWrite: false }))).children.at(-1);
      titles[i].material.map?.dispose(); titles[i].material.map = map; titles[i].material.needsUpdate = true;
      titles[i].position.set(-1.886 + 0.4, y, 0.02);
    });
  }
  drawTitles();

  const m = new THREE.Object3D(), tvAt = new THREE.Vector3();
  return {
    group, drawTitles,
    /** p: progress through the playlist scene, 0–1. */
    update(p, time) {
      group.visible = p > 0.001 && p < 0.999;
      if (!group.visible) return;
      const still = matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 1;
      group.updateMatrixWorld();
      items.forEach((it, k) => {
        const c = cloud[k], s = slot(it), order = (it.kind * 11 + (it.i % 11)) / 33;
        const born = ease(clamp((p - c.d * 0.1) / 0.09));
        const go = ease(clamp((p - 0.27 - order * 0.17 - c.d * 0.04) / 0.2));
        const end = ease(clamp((p - 0.86 - order * 0.05) / 0.085));
        const drift = (1 - go) * still;
        tvAt.set((s.x / 1.9) * SCREEN.w * 0.4, SCREEN.y + s.y * 0.5, SCREEN.z + 0.02);
        group.worldToLocal(tvAt);
        const arc = Math.sin(go * Math.PI);
        m.position.set(mix(mix(c.x, s.x, go) + Math.sin(time * 0.35 + c.s) * 0.07 * drift, tvAt.x, end),
          mix(mix(c.y, s.y, go) + Math.cos(time * 0.42 + c.s) * 0.06 * drift + arc * 0.12, tvAt.y, end), mix(mix(c.z, 0, go) + arc * 0.5, tvAt.z, end));
        // Turns over around its long edge half way: text in front, artwork behind.
        m.rotation.set(c.rx * (1 - go) + Math.PI * go, c.ry * (1 - go), c.rz * (1 - go));
        const size = born * (1 - end * 0.97);
        m.scale.set(mix(1.5, s.w, go) * size, mix(0.062, s.h, go) * size, 1);
        m.updateMatrix();
        mesh.setMatrixAt(k, m.matrix);
      });
      mesh.instanceMatrix.needsUpdate = true;
      titles.forEach((title, i) => { title.material.opacity = clamp((p - 0.47 - i * 0.06) / 0.06) * (1 - clamp((p - 0.84) / 0.04)); });
    },
  };
}
