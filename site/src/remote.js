// A 3D remote held in front of the camera. Its buttons press the same keys as the keyboard.
import * as THREE from "three";
import { RoundedBoxGeometry } from "three/examples/jsm/geometries/RoundedBoxGeometry.js";

function face(draw, size = 128) {
  const c = document.createElement("canvas");
  c.width = c.height = size;
  const g = c.getContext("2d");
  g.scale(size / 100, size / 100);
  g.strokeStyle = g.fillStyle = "#f4ece2"; g.lineWidth = 7; g.lineCap = g.lineJoin = "round";
  g.textAlign = "center"; g.textBaseline = "middle";
  draw(g);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4;
  return t;
}
const path = (...points) => (g) => { g.beginPath(); points.forEach(([x, y], i) => g[i ? "lineTo" : "moveTo"](x, y)); g.stroke(); };
const text = (s, size) => (g) => { g.font = `700 ${size}px "Hanken Grotesk", sans-serif`; g.fillText(s, 50, 53); };

export function createRemote() {
  const group = new THREE.Group(), buttons = {}, hits = [];
  const body = new THREE.Mesh(new RoundedBoxGeometry(0.3, 1.02, 0.07, 6, 0.034), new THREE.MeshStandardMaterial({ color: "#4a4450", roughness: 0.5, metalness: 0.1 }));
  group.add(body);

  const add = (key, x, y, r, draw, color = "#6a6272") => {
    const mesh = new THREE.Mesh(new THREE.CylinderGeometry(r, r, 0.022, 40), new THREE.MeshStandardMaterial({ color, roughness: 0.55, emissive: "#ffffff", emissiveIntensity: 0 }));
    mesh.rotation.x = Math.PI / 2;
    const holder = new THREE.Group();
    holder.position.set(x, y, 0.04);
    holder.add(mesh);
    if (draw) {
      const label = new THREE.Mesh(new THREE.PlaneGeometry(r * 1.5, r * 1.5), new THREE.MeshBasicMaterial({ map: face(draw), transparent: true, depthWrite: false }));
      label.position.z = 0.0125;
      holder.add(label);
    }
    mesh.userData.key = key;
    hits.push(mesh);
    group.add(holder);
    buttons[key] = { holder, mesh, press: 0 };
  };

  // Direction ring: one disc, the pressed direction comes from where it is hit.
  const ring = new THREE.Mesh(new THREE.CylinderGeometry(0.122, 0.122, 0.018, 64), new THREE.MeshStandardMaterial({ color: "#5d5664", roughness: 0.5 }));
  ring.rotation.x = Math.PI / 2;
  const pad = new THREE.Group();
  pad.position.set(0, 0.16, 0.037);
  pad.add(ring);
  ring.userData.ring = true;
  hits.push(ring);
  const arrows = new THREE.Mesh(new THREE.PlaneGeometry(0.235, 0.235), new THREE.MeshBasicMaterial({
    map: face((g) => { g.lineWidth = 2.6; path([45, 11], [50, 6], [55, 11])(g); path([45, 89], [50, 94], [55, 89])(g); path([11, 45], [6, 50], [11, 55])(g); path([89, 45], [94, 50], [89, 55])(g); }, 256),
    transparent: true, depthWrite: false }));
  arrows.position.z = 0.0105;
  pad.add(arrows);
  group.add(pad);

  add("ok", 0, 0.16, 0.058, text("OK", 40), "#fa3d45");
  buttons.ok.holder.position.z = 0.047;
  add("back", -0.082, -0.035, 0.036, (g) => { path([42, 26], [24, 42], [42, 58])(g); g.beginPath(); g.moveTo(26, 42); g.lineTo(60, 42); g.arc(60, 57, 15, -Math.PI / 2, Math.PI / 2); g.lineTo(46, 72); g.stroke(); });
  add("play", 0.082, -0.035, 0.036, (g) => { g.beginPath(); g.moveTo(22, 28); g.lineTo(50, 50); g.lineTo(22, 72); g.fill(); g.fillRect(58, 28, 8, 44); g.fillRect(74, 28, 8, 44); });
  add("chUp", 0.082, -0.15, 0.036, path([28, 60], [50, 38], [72, 60]));
  add("chDown", 0.082, -0.245, 0.036, path([28, 40], [50, 62], [72, 40]));
  add("yellow", -0.082, -0.15, 0.036, text("CC", 42));
  add("green", -0.082, -0.245, 0.036, (g) => { for (const y of [30, 50, 70]) path([26, y], [74, y])(g); });
  const power = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.02, 0.012, 24), new THREE.MeshStandardMaterial({ color: "#fa3d45", roughness: 0.5 }));
  power.rotation.x = Math.PI / 2; power.position.set(0, 0.42, 0.038);
  group.add(power);

  const tilt = new THREE.Vector2(), local = new THREE.Vector3();
  let hover = null;
  const keyOf = (hit) => {
    if (!hit.object.userData.ring) return hit.object.userData.key;
    pad.worldToLocal(local.copy(hit.point));
    return Math.abs(local.x) > Math.abs(local.y) ? (local.x > 0 ? "right" : "left") : (local.y > 0 ? "up" : "down");
  };
  return {
    group,
    /** The key under a ray, or null; "body" when only the case is hit. */
    pick(raycaster) {
      const hit = raycaster.intersectObjects(hits, false)[0];
      if (hit) return keyOf(hit);
      return raycaster.intersectObject(body, false).length ? "body" : null;
    },
    hover(key) { hover = key; },
    press(key) {
      if (buttons[key]) buttons[key].press = 1;
      else tilt.set(key === "up" ? -1 : key === "down" ? 1 : 0, key === "left" ? -1 : key === "right" ? 1 : 0);
    },
    update(dt) {
      for (const [key, b] of Object.entries(buttons)) {
        b.press = Math.max(0, b.press - dt * 5);
        b.mesh.position.z = -0.009 * b.press;
        b.mesh.material.emissiveIntensity = (key === hover ? 0.09 : 0) + 0.2 * b.press;
      }
      tilt.multiplyScalar(Math.exp(-dt * 9));
      pad.rotation.set(tilt.x * 0.12, tilt.y * 0.12, 0);
      ring.material.emissive.setScalar(["up", "down", "left", "right"].includes(hover) ? 0.05 : 0);
    },
  };
}
