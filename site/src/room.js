// The living room: wall, floor and furniture, lit by whatever the TV shows.
import * as THREE from "three";
import { RoundedBoxGeometry } from "three/examples/jsm/geometries/RoundedBoxGeometry.js";
import { RectAreaLightUniformsLib } from "three/examples/jsm/lights/RectAreaLightUniformsLib.js";

export const SCREEN = { w: 3.2, h: 1.8, y: 1.78, z: 0.06 };
const LAMP = new THREE.Vector3(2.75, 1.72, 0.25);

/** Light from a 5×3 grid of points on the screen, each in the color of the picture there. */
const TV_LIGHT = /* glsl */`
  uniform sampler2D tv; uniform float tvOn; uniform float lamp;
  varying vec3 vP;
  vec3 tvAt(int i, int j) { return texture2D(tv, vec2((float(i) + .5) / 5., (float(j) + .5) / 3.)).rgb; }
  vec3 tvPos(int i, int j) { return vec3(((float(i) + .5) / 5. - .5) * ${SCREEN.w.toFixed(1)}, ${SCREEN.y.toFixed(2)} + ((float(j) + .5) / 3. - .5) * ${SCREEN.h.toFixed(1)}, ${SCREEN.z.toFixed(2)}); }
  const vec3 LAMP = vec3(${LAMP.x.toFixed(2)}, ${LAMP.y.toFixed(2)}, ${LAMP.z.toFixed(2)});
  float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
  float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }`;
const VERT = /* glsl */`varying vec3 vP; void main() { vec4 p = modelMatrix * vec4(position, 1.); vP = p.xyz; gl_Position = projectionMatrix * viewMatrix * p; }`;
const END = /* glsl */`
  gl_FragColor.rgb += (hash(gl_FragCoord.xy) - .5) / 180.;
  #include <tonemapping_fragment>
  #include <colorspace_fragment>`;

export function createRoom(scene, textures) {
  RectAreaLightUniformsLib.init();
  scene.background = new THREE.Color("#0c080d");

  // A small copy of the picture on the TV; drawing into it changes the light in the room.
  const canvas = document.createElement("canvas");
  canvas.width = 32; canvas.height = 18;
  const tv = new THREE.CanvasTexture(canvas);
  tv.colorSpace = THREE.SRGBColorSpace;
  tv.minFilter = tv.magFilter = THREE.LinearFilter;
  tv.generateMipmaps = false;
  const uniforms = { tv: { value: tv }, tvOn: { value: 0 }, lamp: { value: 1 } };

  const wall = new THREE.Mesh(new THREE.PlaneGeometry(26, 10), new THREE.ShaderMaterial({
    uniforms, vertexShader: VERT, fragmentShader: /* glsl */`${TV_LIGHT}
      void main() {
        vec3 light = vec3(.020, .015, .026);
        for (int i = 0; i < 5; i++) for (int j = 0; j < 3; j++) {
          vec3 d = tvPos(i, j) - vP; float r = dot(d, d);
          light += tvAt(i, j) * tvOn * .30 / (r + .30);
        }
        vec3 l = LAMP - vP;
        light += vec3(1., .55, .24) * lamp * .62 / (dot(l, l) + .22);
        // Fluted wood behind the TV, plain paint around it.
        float slat = vP.x / .13, w = fwidth(slat);
        float groove = 1. - smoothstep(.36, .5, abs(fract(slat) - .5)) ;
        groove = mix(groove, .75, smoothstep(.25, .7, w));
        float panel = step(abs(vP.x), 2.86);
        vec3 paint = vec3(.44, .27, .36) * (.93 + .07 * noise(vP.xy * 40.));
        vec3 wood = mix(vec3(.62, .37, .25), vec3(.46, .25, .18), hash(vec2(floor(slat), 1.))) * (.3 + .7 * groove) * (.88 + .24 * noise(vec2(slat * 6., vP.y * 1.3)));
        gl_FragColor = vec4(mix(paint, wood, panel) * light, 1.);
        ${END}
      }` }));
  wall.position.set(0, 5, -0.3);
  scene.add(wall);

  const floor = new THREE.Mesh(new THREE.PlaneGeometry(26, 20), new THREE.ShaderMaterial({
    uniforms, vertexShader: VERT, fragmentShader: /* glsl */`${TV_LIGHT}
      void main() {
        vec3 light = vec3(.026, .021, .032);
        for (int i = 0; i < 5; i++) for (int j = 0; j < 3; j++) {
          vec3 d = tvPos(i, j) - vP; float r = dot(d, d);
          light += tvAt(i, j) * tvOn * 1.5 * max(d.y, 0.) * max(-d.z + .25, 0.) / (r * r + .4) ;
        }
        vec3 l = LAMP - vP;
        light += vec3(1., .55, .24) * lamp * .9 / (dot(l, l) + .3);
        float row = floor(vP.x / .24), along = vP.z / 1.9 + hash(vec2(row, 3.)) * 5.;
        float plank = hash(vec2(row, floor(along)));
        float seam = smoothstep(0., .03 + fwidth(vP.x) * 4., abs(fract(vP.x / .24 + .5) - .5)) * smoothstep(0., .006, abs(fract(along + .5) - .5));
        float grain = noise(vec2(vP.x * 46. + plank * 30., vP.z * 2.4));
        vec3 wood = mix(vec3(.30, .17, .12), vec3(.42, .25, .17), plank) * (.8 + .35 * grain) * (.55 + .45 * seam);
        vec3 color = wood * light;
        // Soft reflection of the picture in the varnish.
        vec3 v = normalize(vP - cameraPosition), r = vec3(v.x, -v.y, v.z);
        float k = (${SCREEN.z.toFixed(2)} - vP.z) / min(r.z, -.001);
        vec2 hit = (vP + r * k).xy;
        vec2 uv = vec2(hit.x / ${SCREEN.w.toFixed(1)} + .5, (hit.y - ${SCREEN.y.toFixed(2)}) / ${SCREEN.h.toFixed(1)} + .5);
        uv.x += (grain - .5) * .03;
        float soft = .05 + .05 * k;
        vec2 e = smoothstep(vec2(-soft), vec2(soft), uv) * smoothstep(vec2(-soft), vec2(soft), 1. - uv);
        float fresnel = .17 + .6 * pow(1. - max(-v.y, 0.), 4.);
        color += texture2D(tv, clamp(uv, .03, .97)).rgb * e.x * e.y * fresnel * tvOn * step(0., k) * (.6 + .4 * seam);
        gl_FragColor = vec4(color, 1.);
        ${END}
      }` }));
  floor.rotation.x = -Math.PI / 2;
  floor.position.set(0, 0, 9.7);
  scene.add(floor);

  const mat = (color, roughness = 0.7, metalness = 0) => new THREE.MeshStandardMaterial({ color, roughness, metalness });
  const add = (geometry, material, x, y, z, parent = scene) => {
    const mesh = new THREE.Mesh(geometry, material);
    mesh.position.set(x, y, z);
    parent.add(mesh);
    return mesh;
  };
  const box = (w, h, d, r = 0.02) => new RoundedBoxGeometry(w, h, d, 3, r);
  const black = mat("#0b0b0e", 0.35, 0.4), walnut = mat("#6b4030", 0.55), brass = mat("#b98a4a", 0.35, 0.9);

  // TV
  add(box(SCREEN.w + 0.05, SCREEN.h + 0.05, 0.07, 0.02), black, 0, SCREEN.y, SCREEN.z - 0.037);
  add(box(0.5, 0.22, 0.05), black, 0, SCREEN.y - SCREEN.h / 2 - 0.08, 0);
  add(box(1.3, 0.025, 0.42, 0.01), black, 0, 0.695, 0.1);
  // The screen is a hole in the canvas: the app is a real page behind it.
  const screen = add(new THREE.PlaneGeometry(SCREEN.w, SCREEN.h), new THREE.ShaderMaterial({
    vertexShader: "void main() { gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }",
    fragmentShader: "void main() { gl_FragColor = vec4(0.); }", blending: THREE.NoBlending,
  }), 0, SCREEN.y, SCREEN.z);

  // Media console
  add(box(4.5, 0.42, 0.62), walnut, 0, 0.47, 0.08);
  for (let i = 0; i < 4; i++) add(box(1.06, 0.34, 0.02, 0.01), mat("#5a3427", 0.6), -1.65 + i * 1.1, 0.47, 0.395);
  for (let i = 0; i < 4; i++) add(new THREE.SphereGeometry(0.018, 12, 8), brass, -1.65 + i * 1.1 + (i % 2 ? -0.45 : 0.45), 0.47, 0.415);
  for (const x of [-2, 2]) for (const z of [-0.12, 0.28]) add(new THREE.CylinderGeometry(0.02, 0.014, 0.27, 10), brass, x, 0.13, z);
  add(box(1.5, 0.075, 0.11, 0.03), mat("#17161a", 0.95), 0, 0.745, 0.32);
  const books = [["#8c3b2e", 0.3], ["#d8c8a8", 0.26], ["#2f4a52", 0.32], ["#c08a3e", 0.24]];
  books.forEach(([c, h], i) => add(box(0.055, h, 0.2, 0.006), mat(c, 0.9), -2.1 + i * 0.062, 0.68 + h / 2, 0.1));

  // Floor lamp
  const shade = add(new THREE.CylinderGeometry(0.17, 0.25, 0.34, 40, 1, true), new THREE.MeshStandardMaterial({ color: "#e9cfa6", emissive: "#ff9a4a", emissiveIntensity: 1, roughness: 0.9, side: THREE.DoubleSide }), LAMP.x, LAMP.y, LAMP.z);
  add(new THREE.CylinderGeometry(0.012, 0.012, 1.6, 10), brass, LAMP.x, 0.8, LAMP.z);
  add(new THREE.CylinderGeometry(0.17, 0.18, 0.025, 32), brass, LAMP.x, 0.015, LAMP.z);
  const lampLight = new THREE.PointLight("#ff9c50", 3, 9, 1.8);
  lampLight.position.copy(LAMP);
  scene.add(lampLight);

  // Plant
  const plant = new THREE.Group();
  plant.position.set(3.55, 0, 0.75);
  scene.add(plant);
  add(new THREE.CylinderGeometry(0.2, 0.15, 0.38, 32), mat("#c9b8a2", 0.95), 0, 0.19, 0, plant);
  const leafShape = new THREE.Shape();
  leafShape.moveTo(0, 0); leafShape.bezierCurveTo(0.16, 0.12, 0.17, 0.42, 0, 0.66); leafShape.bezierCurveTo(-0.17, 0.42, -0.16, 0.12, 0, 0);
  const leafGeo = new THREE.ShapeGeometry(leafShape, 14), p = leafGeo.attributes.position;
  for (let i = 0; i < p.count; i++) p.setZ(i, -0.55 * p.getY(i) ** 2 + 0.5 * Math.abs(p.getX(i)));
  leafGeo.computeVertexNormals();
  const leafMat = new THREE.MeshStandardMaterial({ color: "#4d7a4a", roughness: 0.6, side: THREE.DoubleSide });
  for (let i = 0; i < 15; i++) {
    const stem = new THREE.Group(), a = i * 2.4, h = 0.36 + (i / 15) * 0.75;
    stem.position.y = h * 0.6; stem.rotation.y = a;
    const leaf = add(leafGeo, leafMat, 0, h * 0.35, 0.05, stem);
    leaf.rotation.x = 0.95 - (i / 15) * 0.75; leaf.scale.setScalar(0.75 + (i % 4) * 0.12);
    plant.add(stem);
  }

  // Coffee table with the Mac
  const table = new THREE.Group();
  table.position.set(0.95, 0, 3.2);
  scene.add(table);
  add(new THREE.CylinderGeometry(0.95, 0.95, 0.05, 64), walnut, 0, 0.42, 0, table);
  for (let i = 0; i < 3; i++) add(new THREE.CylinderGeometry(0.022, 0.016, 0.42, 10), brass, Math.cos(i * 2.1 + 0.5) * 0.62, 0.2, Math.sin(i * 2.1 + 0.5) * 0.62, table);
  const alu = mat("#b9bbc2", 0.38, 0.85), mac = new THREE.Group();
  mac.position.set(-0.1, 0.45, 0.18); mac.rotation.y = 0.16;
  table.add(mac);
  add(box(1.0, 0.028, 0.68, 0.012), alu, 0, 0.014, 0, mac);
  add(new THREE.PlaneGeometry(0.86, 0.3), mat("#141417", 0.9), 0, 0.0295, -0.12, mac).rotation.x = -Math.PI / 2;
  add(new THREE.PlaneGeometry(0.34, 0.2), mat("#a3a5ad", 0.4, 0.8), 0, 0.0295, 0.19, mac).rotation.x = -Math.PI / 2;
  const lid = new THREE.Group();
  lid.position.set(0, 0.034, -0.33);
  mac.add(lid);
  add(box(1.0, 0.64, 0.02, 0.01), alu, 0, 0.32, -0.006, lid);
  add(new THREE.PlaneGeometry(0.985, 0.62), new THREE.MeshBasicMaterial({ color: "#050506" }), 0, 0.32, 0.0062, lid);
  const macScreen = add(new THREE.PlaneGeometry(0.95, 0.595), new THREE.MeshBasicMaterial({ map: textures.mac, toneMapped: false }), 0, 0.322, 0.0085, lid);
  add(new THREE.CylinderGeometry(0.055, 0.045, 0.11, 28), mat("#d65b45", 0.6), 0.58, 0.5, 0.05, table);

  // Rug
  const rug = add(new THREE.CircleGeometry(1.75, 72), mat("#7d4452", 1), 0.75, 0.004, 3.1);
  rug.rotation.x = -Math.PI / 2;

  const glow = new THREE.RectAreaLight("#ffffff", 0, SCREEN.w, SCREEN.h);
  glow.position.set(0, SCREEN.y, SCREEN.z + 0.02);
  glow.lookAt(0, SCREEN.y, 5);
  scene.add(glow);
  // Light that the wall throws back on the furniture next to the TV.
  const bounce = new THREE.PointLight("#ffffff", 0, 7, 1.6);
  bounce.position.set(0, 2.2, 1.1);
  scene.add(bounce);
  scene.add(new THREE.HemisphereLight("#9a86b4", "#3a2219", 0.45));
  const fill = new THREE.DirectionalLight("#ffd9c0", 0.5);
  fill.position.set(-3, 4, 9);
  scene.add(fill);

  return {
    canvas, uniforms, screen, macScreen,
    /** 0 = the Mac is closed, 1 = open and lit. */
    openMac(k) {
      lid.rotation.x = Math.PI / 2 - 0.004 - k * (Math.PI / 2 + 0.236);
      macScreen.material.color.setScalar(Math.max(0, k * 1.6 - 0.6));
    },
    setCanvas(next) { tv.image = next; tv.needsUpdate = true; },
    /** rgb: average color of the picture (0–1, linear). */
    light(rgb, on, lamp) {
      tv.needsUpdate = true;
      uniforms.tvOn.value = on;
      uniforms.lamp.value = lamp;
      glow.color.setRGB(...rgb); glow.intensity = 5 * on;
      bounce.color.setRGB(...rgb); bounce.intensity = 5 * on;
      fill.intensity = 0.16 + 0.5 * lamp;
      lampLight.intensity = 4 * lamp;
      shade.material.emissiveIntensity = 0.02 + 1.1 * lamp;
    },
  };
}
