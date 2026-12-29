// The folding Duo and the Mac behind it, in one scene that follows the scroll.
import * as T from 'three'
import { render, LAPTOP, CLOSED, MAC, sample, dockAt } from './screens.js'

let air = null
const W = 117.8, H = 82.3, D = 5.2, BEZEL = 2.4
const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))
const ease = t => t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2
const mix = (a, b, t) => a + (b - a) * t

/** A rectangle with its own radius at the top and at the bottom corners, standing on y = 0. */
function plate(w, h, top, bottom) {
  const s = new T.Shape(), x = w / 2
  s.moveTo(-x + bottom, 0); s.lineTo(x - bottom, 0); if (bottom) s.absarc(x - bottom, bottom, bottom, -Math.PI / 2, 0)
  s.lineTo(x, h - top); s.absarc(x - top, h - top, top, 0, Math.PI / 2); s.lineTo(-x + top, h); s.absarc(-x + top, h - top, top, Math.PI / 2, Math.PI)
  s.lineTo(-x, bottom); if (bottom) s.absarc(-x + bottom, bottom, bottom, Math.PI, Math.PI * 1.5)
  return s
}
function flat(shape, map) { const g = new T.ShapeGeometry(shape, 24), p = g.attributes.position, uv = g.attributes.uv; for (let i = 0; i < p.count; i++) uv.setXY(i, ...map(p.getX(i), p.getY(i))); return g }
function slab(shape, depth, bevel) { const g = new T.ExtrudeGeometry(shape, { depth: depth - bevel * 2, bevelEnabled: true, bevelSize: bevel, bevelThickness: bevel, bevelOffset: -bevel, bevelSegments: 6, curveSegments: 24 }); g.translate(0, 0, bevel - depth); return g }

/** A room of soft lamps, for the reflections in the metal and glass. */
function room(renderer) {
  const s = new T.Scene(); s.background = new T.Color(0x07071a)
  const lamp = (color, power, x, y, z, w, h) => { const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ color: new T.Color(color).multiplyScalar(power), side: T.DoubleSide })); m.position.set(x, y, z); m.lookAt(0, 0, 0); s.add(m) }
  lamp(0xffffff, 14, 0, 9, 3, 10, 2.4); lamp(0xff9a62, 9, 9, -1, -2, 2.4, 9); lamp(0x6a6bff, 8, -9, 1, 1, 2.2, 9); lamp(0xd45fae, 4, 3, -3, -9, 12, 2); lamp(0xffffff, 3, -4, 3, 9, 1.2, 6); lamp(0x9aa0ff, 2.2, 5, 2, 10, 5, 5); lamp(0xffb0c0, 1.6, -6, -4, 8, 6, 3)
  const g = new T.PMREMGenerator(renderer), t = g.fromScene(s, .035).texture; g.dispose(); return t
}
function paint(canvas, renderer) { const t = new T.CanvasTexture(canvas); t.colorSpace = T.SRGBColorSpace; t.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy()); t.generateMipmaps = true; t.minFilter = T.LinearMipmapLinearFilter; return t }
/** Glass that shows one picture and can melt into another. */
function screen(a, b) {
  const m = new T.MeshPhysicalMaterial({ color: 0x000000, roughness: .22, metalness: 0, emissive: 0xffffff, emissiveMap: a, envMapIntensity: .16, clearcoat: .4, clearcoatRoughness: .1, toneMapped: false, envMap: air })
  m.userData = { other: { value: b || a }, blend: { value: 0 }, power: { value: 1 } }
  m.onBeforeCompile = s => { s.uniforms.other = m.userData.other; s.uniforms.blend = m.userData.blend; s.uniforms.power = m.userData.power
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nattribute vec2 uvb; varying vec2 vB;').replace('#include <uv_vertex>', '#include <uv_vertex>\nvB = uvb;')
    s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nuniform sampler2D other; uniform float blend, power; varying vec2 vB;').replace('#include <emissivemap_fragment>', 'totalEmissiveRadiance *= mix(texture2D(emissiveMap, vEmissiveMapUv).rgb, texture2D(other, vB).rgb, blend) * power;') }
  return m
}
const twin = (g, map) => { const p = g.attributes.position, a = new Float32Array(p.count * 2); for (let i = 0; i < p.count; i++) a.set(map(p.getX(i), p.getY(i)), i * 2); g.setAttribute('uvb', new T.BufferAttribute(a, 2)); return g }
function dot(size, stops) { const v = document.createElement('canvas'); v.width = v.height = 128; const c = v.getContext('2d'), g = c.createRadialGradient(64, 64, 0, 64, 64, 64); stops.forEach(([p, k]) => g.addColorStop(p, k)); c.fillStyle = g; c.fillRect(0, 0, 128, 128); return new T.Mesh(new T.PlaneGeometry(size, size), new T.MeshBasicMaterial({ map: new T.CanvasTexture(v), transparent: true, depthWrite: false, toneMapped: false, blending: T.AdditiveBlending })) }
function pointer(size) { const v = document.createElement('canvas'); v.width = 128; v.height = 160; const c = v.getContext('2d'); c.scale(7, 7); c.beginPath();[[1.5, 1.5], [1.5, 18], [5.5, 14.3], [8.2, 20.500], [11.1, 19.2], [8.500, 13.300], [13.9, 13.1]].forEach(([x, y], i) => i ? c.lineTo(x, y) : c.moveTo(x, y)); c.closePath(); c.lineJoin = 'round'; c.lineWidth = 2.4; c.strokeStyle = '#fff'; c.stroke(); c.fillStyle = '#000'; c.fill(); const t = new T.CanvasTexture(v); t.colorSpace = T.SRGBColorSpace; t.anisotropy = 8; const g = new T.PlaneGeometry(size * .8, size); g.translate(size * .32, -size * .43, 0); return new T.Mesh(g, new T.MeshBasicMaterial({ map: t, transparent: true, depthWrite: false, toneMapped: false })) }

/** The sample Mac with one app brought to the front. */
function showing(app) {
  const S = sample(); let w = S.windows.find(w => w.app === app)
  if (!w) { w = { app, x: 300, y: 190, w: 800, h: 500 }; S.log = 'Last login: today on ttys001\nsample@mac ~ % ls\nDesktop    Documents    Downloads    Pictures\nsample@mac ~ % cd site && git pull\nAlready up to date.\nsample@mac ~ % ' }
  S.windows = [...S.windows.filter(o => o !== w), w]; return S
}
export function makeStage(canvas, { small, still }) {
  const renderer = new T.WebGLRenderer({ canvas, antialias: true, alpha: true, powerPreference: 'high-performance' })
  renderer.setClearColor(0x0a0b1c, 1); renderer.toneMapping = T.ACESFilmicToneMapping; renderer.toneMappingExposure = 1.05
  const scene = new T.Scene(), camera = new T.PerspectiveCamera(26, 1, 80, 4000); scene.environment = air = room(renderer)
  const key = new T.DirectionalLight(0xffb48a, 1.6); key.position.set(300, 120, 200); scene.add(key); const rim = new T.DirectionalLight(0x8890ff, 1.3); rim.position.set(-300, 260, 60); scene.add(rim)
  const S = sample(), k = small ? 1.25 : 2, tex = (n, s, state = S) => paint(render(n, s, state), renderer)
  const shots = { laptop: tex('duoLaptop', k), open: tex('duoOpen', k), closed: tex('duoClosed', small ? 2 : 3), mac: tex('desktop', small ? 1.1 : 2) }

  const shell = new T.MeshPhysicalMaterial({ color: 0x6d759f, metalness: 1, roughness: .24, clearcoat: .5, clearcoatRoughness: .15 })
  const back = new T.MeshPhysicalMaterial({ color: 0x2b3060, metalness: .35, roughness: .42, clearcoat: .6, clearcoatRoughness: .3 })
  const black = new T.MeshPhysicalMaterial({ color: 0x020204, roughness: .12, clearcoat: 1 }), lens = new T.MeshPhysicalMaterial({ color: 0x05060c, roughness: .05, metalness: .3, clearcoat: 1 })

  const duo = new T.Group(); scene.add(duo)
  const iw = W - BEZEL * 2, ih = H - BEZEL, inner = screen(shots.laptop, shots.open), outer = screen(shots.closed)
  const half = up => {
    const g = new T.Group(); duo.add(g)
    // Built pointing up from the hinge. The lower half is the same thing turned over around the view axis.
    const b = new T.Group(); g.add(b); if (!up) b.rotation.z = Math.PI
    b.add(new T.Mesh(slab(plate(W, H, 11, .8), D, .9), shell))
    const face = new T.Mesh(new T.ShapeGeometry(plate(W - 1.4, H - .7, 10.4, 0), 24), black); face.position.z = .02; b.add(face)
    const s = up ? 1 : -1, x01 = x => (x * s) / iw + .5, y01 = y => .5 + s * y / (2 * ih)
    // Lying open the picture is turned a quarter, so it gets its own coordinates.
    const geo = twin(flat(plate(iw, ih, 8.4, 0), (x, y) => [x01(x), y01(y)]), (x, y) => [1 - y01(y), x01(x)])
    geo.translate(0, -.12, 0); const glass = new T.Mesh(geo, inner); glass.position.z = .06; b.add(glass)
    const cover = new T.Mesh(new T.ShapeGeometry(plate(W - 1.6, H - 1.6, 10.3, 3), 24), up ? black : back); cover.rotation.y = Math.PI; cover.position.set(0, .8, -D - .02); b.add(cover)
    // Covers the outside of the hinge as it opens.
    const arc = new T.CylinderGeometry(D - .06, D - .06, W - .5, 24, 1, true, up ? Math.PI : Math.PI / 2, Math.PI / 2); const spine = new T.Mesh(arc, shell); spine.rotation.z = Math.PI / 2; spine.position.z = -.4; g.add(spine); g.userData.spine = spine
    return g
  }
  const lid = half(true), base = half(false)
  shell.side = T.DoubleSide
  // Outer screen, on the back of the lid.
  {
    const w = W - 5, h = H - 4.6, g = flat(plate(w, h, 8.6, 3), (x, y) => [y / h, .5 - x / w]); twin(g, (x, y) => [0, 0]); const m = new T.Mesh(g, outer); m.rotation.y = Math.PI; m.position.set(0, 2, -D - .06); lid.add(m); lid.userData.outer = m
  }
  // Rear cameras, on the back of the base.
  {
    const bump = new T.Mesh(slab(plate(20, 40, 10, 10), 2, .7), back); bump.position.set(-W / 2 + 15, -H + 5 + 0, -D); bump.rotation.y = Math.PI; bump.position.z = -D - 2 + 0; bump.rotation.y = 0; base.add(bump)
    for (const y of [10, 30]) { const r = new T.Mesh(new T.CylinderGeometry(7.4, 7.4, 1.4, 40), shell); r.rotation.x = Math.PI / 2; r.position.set(-W / 2 + 15, -H + 5 + y, -D - 2.4); base.add(r); const l = new T.Mesh(new T.CylinderGeometry(6, 6, 1.5, 40), lens); l.rotation.x = Math.PI / 2; l.position.copy(r.position); l.position.z -= .1; base.add(l) }
  }
  // The light in the fold.
  const line = new T.Mesh(new T.PlaneGeometry(W * 1.5, 30), dot(1, [[0, 'rgba(255,240,250,.85)'], [.12, 'rgba(255,210,235,.35)'], [.5, 'rgba(200,120,255,.08)'], [1, 'rgba(0,0,0,0)']]).material); line.position.z = 1.5; duo.add(line)

  // Pointer on the phone, the light under the finger, and the same pointer on the Mac.
  const arrowA = pointer(5.6), touch = dot(34, [[0, 'rgba(255,255,255,.75)'], [.22, 'rgba(255,225,245,.35)'], [.6, 'rgba(220,150,255,.08)'], [1, 'rgba(0,0,0,0)']]); arrowA.position.z = .3; touch.position.z = .4; lid.add(arrowA); base.add(touch)
  const arrowB = pointer(5.6); arrowB.rotation.z = -Math.PI / 2; arrowB.position.z = .5; duo.add(arrowB)
  const arrowC = pointer(4.6), touchC = dot(22, [[0, 'rgba(255,255,255,.75)'], [.25, 'rgba(255,225,245,.35)'], [1, 'rgba(0,0,0,0)']]); lid.userData.outer.add(arrowC, touchC); arrowC.rotation.z = Math.PI / 2; arrowC.position.z = .3; touchC.position.z = .25

  // The Mac.
  const mac = new T.Group(); scene.add(mac); const MW = 312, MH = 206
  {
    const alu = new T.MeshPhysicalMaterial({ color: 0x9ea1bd, metalness: .6, roughness: .4 }), top = new T.Group(); mac.add(top); top.rotation.x = -.2
    top.add(new T.Mesh(slab(plate(MW, MH, 9, 2), 4.4, .8), alu)); const f = new T.Mesh(new T.ShapeGeometry(plate(MW - 1.6, MH - 1, 8.4, 1), 24), black); f.position.set(0, .4, .12); top.add(f)
    const w = MW - 9, h = w * MAC.h / MAC.w, g = twin(flat(plate(w, h, 5, 0), (x, y) => [x / w + .5, y / h]), () => [0, 0]); const m = new T.Mesh(g, screen(shots.mac)); m.position.set(0, 4.4, .35); top.add(m)
    const p = pointer(15); p.position.z = .6; top.add(p); mac.userData = { w, h, p, m }
    const deck = new T.Mesh(slab(plate(MW, 216, 10, 2), 9, 1.6), alu); deck.rotation.x = Math.PI / 2; deck.scale.y = 1; deck.position.set(0, -5, 2); deck.rotation.x = Math.PI / 2 ; mac.add(deck)
    const keys = new T.Mesh(new T.ShapeGeometry(plate(268, 96, 4, 4), 8), black); keys.rotation.x = -Math.PI / 2; keys.position.set(0, 4.15, 118); mac.add(keys)
    const cap = new T.MeshPhysicalMaterial({ color: 0x2b2d3e, roughness: .55 }), one = new T.BoxGeometry(16.6, 1, 12.6), caps = new T.InstancedMesh(one, cap, 78), M = new T.Matrix4(); let n = 0
    for (let r = 0; r < 6; r++) for (let q = 0; q < 13; q++) caps.setMatrixAt(n++, M.makeTranslation(-111 - 4.5 + q * 19.25, 4.6, 30.5 + r * 15.9)); caps.count = n; mac.add(caps)
    const tp = new T.Mesh(new T.ShapeGeometry(plate(126, 76, 5, 5), 12), new T.MeshPhysicalMaterial({ color: 0x9a9db4, metalness: .9, roughness: .28 })); tp.rotation.x = -Math.PI / 2; tp.position.set(0, 4.14, 206); mac.add(tp)
  }

  const shade = (w, h) => { const v = document.createElement('canvas'); v.width = v.height = 128; const c = v.getContext('2d'), g = c.createRadialGradient(64, 64, 0, 64, 64, 64); g.addColorStop(0, 'rgba(6,4,24,.85)'); g.addColorStop(.55, 'rgba(6,4,24,.5)'); g.addColorStop(1, 'rgba(6,4,24,0)'); c.fillStyle = g; c.fillRect(0, 0, 128, 128); const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ map: new T.CanvasTexture(v), transparent: true, depthWrite: false })); m.rotation.x = -Math.PI / 2; return m }
  const under = shade(560, 460); under.position.set(0, -7, 105); mac.add(under); const beneath = shade(210, 190); scene.add(beneath)

  // The evening outside: the sample Mac's wallpaper, grown into a place.
  const sky = new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ depthTest: false, depthWrite: false, uniforms: { size: { value: new T.Vector2(1, 1) }, late: { value: 0 }, time: { value: 0 }, pan: { value: new T.Vector2() } },
    vertexShader: 'varying vec2 v; void main(){ v = uv; gl_Position = vec4(position.xy, 1., 1.); }',
    fragmentShader: `precision highp float; varying vec2 v; uniform vec2 size, pan; uniform float late, time;
      float hash(float n){ return fract(sin(n * 127.1) * 43758.5453); } float hash2(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
      float n1(float x){ float i = floor(x), f = fract(x); f = f * f * (3. - 2. * f); return mix(hash(i), hash(i + 1.), f); }
      float ridge(float x){ return n1(x) * .55 + n1(x * 2.1 + 7.) * .27 + n1(x * 4.7 + 3.) * .12 + n1(x * 11. + 5.) * .035; }
      vec3 grade(float y){ vec3 a = vec3(.035,.043,.16), b = vec3(.16,.11,.42), c = vec3(.50,.20,.52), d = vec3(.93,.50,.40), e = vec3(1.,.74,.52); y = clamp(y, 0., 1.); return y < .3 ? mix(e, d, y / .3) : y < .55 ? mix(d, c, (y - .3) / .25) : y < .8 ? mix(c, b, (y - .55) / .25) : mix(b, a, (y - .8) / .2); }
      void main(){ float asp = size.x / size.y, px = 1.5 / size.y; vec2 p = vec2((v.x - .5) * asp, v.y); float horizon = .34 - late * .10;
        float up = (p.y - horizon) / (1.02 - horizon); vec3 c = grade(pow(max(up, 0.), .8) + late * .3);
        vec2 sun = vec2(.17 * min(asp, 1.6), horizon + .055 - late * .13); float d = length((p - sun) * vec2(1., 1.12)); c += vec3(1., .72, .5) * exp(-d * 5.2) * .42 * (1. - late * .6); c += vec3(1., .86, .74) * smoothstep(.052 + px, .052 - px, d) * .8; c = mix(c, vec3(1.,.9,.8), exp(-d * 17.) * .5);
        vec2 g = floor(vec2(p.x + 3., p.y) * 95.), q = fract(vec2(p.x + 3., p.y) * 95.) - .5; float st = hash2(g); vec2 o = vec2(hash2(g + 3.), hash2(g + 9.)) - .5; c += smoothstep(.09, .0, length(q - o * .7)) * step(.965, st) * smoothstep(.45, .95, up + late * .35) * (.55 + .45 * sin(time * (.6 + st * 2.) + st * 90.)) * vec3(.9, .9, 1.);
        for (int i = 0; i < 6; i++) { float f = float(i), k = f / 5., x = p.x * (1.55 - k * .75) + f * 9.7 + pan.x * (.02 + k * .12); float h = horizon + .035 - f * .058 + (ridge(x * (1. + k * .4)) - .42) * (.20 - k * .02) + pan.y * k * .02;
          vec3 far = vec3(.62,.27,.50), mid = vec3(.26,.13,.42), near = vec3(.030,.032,.105); vec3 col = k < .5 ? mix(far, mid, k * 2.) : mix(mid, near, k * 2. - 1.); float in_ = h - p.y; float lit = exp(-abs(p.x - sun.x) * 2.4);
          col += vec3(.95,.42,.36) * exp(-in_ * 46.) * (.42 * lit + .06) * (1. - k * .72); col = mix(col, vec3(.72,.34,.50), smoothstep(.0, .17, in_) * (.42 - k * .5) * step(k, .84)); col = mix(col, col * vec3(.34,.36,.62), late * .75); c = mix(c, col, smoothstep(-px, px, in_)); }
        c = mix(c, vec3(.039,.043,.110), smoothstep(.17, -.02, p.y)); c += (hash2(v * size + fract(time)) - .5) * .014; gl_FragColor = vec4(c, 1.); }` }))
  sky.frustumCulled = false; sky.renderOrder = -10; scene.add(sky)

  // What the phone taps on: an app in the Dock comes to the front on both screens at once.
  const views = [{ app: 'notes', laptop: shots.laptop, mac: shots.mac }], more = still ? [] : ['terminal', 'music']
  const dock = { files: 0, notes: 1, music: 2, terminal: 3 }, spot = app => ({ x: (dockAt(dock[app]).x + 31) / MAC.w, y: (dockAt(dock[app]).y + 31) / MAC.h })
  let view = 0, tapped = -9, pulse = 9
  const load = () => { const app = more.shift(); if (!app) return; const state = showing(app); const v = { app, laptop: tex('duoLaptop', k, state), mac: tex('desktop', small ? 1.1 : 2, state) }; renderer.initTexture(v.laptop); setTimeout(() => { renderer.initTexture(v.mac); views.push(v); setTimeout(load, 500) }, 120) }
  setTimeout(load, 3200)
  const show = i => { view = i; inner.emissiveMap = views[i].laptop; mac.userData.m.material.emissiveMap = views[i].mac }
  // The light that runs from the phone to the Mac with every tap.
  const sparks = Array.from({ length: 22 }, (_, i) => { const d = dot(i ? 15 - i * .5 : 30, [[0, 'rgba(255,255,255,1)'], [.2, 'rgba(255,205,225,.7)'], [.55, 'rgba(190,110,255,.16)'], [1, 'rgba(0,0,0,0)']]); d.renderOrder = 5; d.material.depthTest = false; scene.add(d); return d }), path = new T.QuadraticBezierCurve3(new T.Vector3(), new T.Vector3(), new T.Vector3())
  const ring = new T.Mesh(new T.RingGeometry(.86, 1, 48), new T.MeshBasicMaterial({ color: 0xffffff, transparent: true, depthWrite: false, toneMapped: false, blending: T.AdditiveBlending })); ring.position.z = .5; base.add(ring)
  const tap = () => { tapped = performance.now() / 1000; pulse = 0 }

  // Poses: fold angle, how the phone is turned, where it is, how big the scene is, and where the Mac waits.
  const Q = (x, y, z) => new T.Quaternion().setFromEuler(new T.Euler(x, y, z, 'YXZ')), R = Math.PI
  const poses = {
    shut: { fold: 0, q: Q(.04, R / 2 + .5, 0).multiply(Q(0, 0, R / 2)), p: [0, 0, 0], box: [104, 128], up: 0, mac: 0 },
    laptop: { fold: 112 * R / 180, q: Q(-.3, -.42, 0), p: [0, 0, 0], box: [152, 146], up: 0, mac: 0 },
    open: { fold: R, q: Q(-.1, .26, 0).multiply(Q(0, 0, R / 2)), p: [0, 0, 0], box: [172, 126], up: 0, mac: 0 },
    pocket: { fold: 0, q: Q(-.06, R / 2 - .34, 0).multiply(Q(0, 0, R / 2)), p: [0, 0, 0], box: [100, 128], up: 0, mac: 0 },
    desk: { fold: 114 * R / 180, q: Q(-.98, -.3, 0), p: [112, -52, 150], box: [430, 268], up: 14, mac: 1 },
  }
  const order = ['laptop', 'desk', 'open', 'pocket']
  // How far back the camera stands so a pose fits the part of the view that words leave free.
  const fit = ({ box }) => { const k = Math.tan(13 * Math.PI / 180) * 2, { w, h } = layout; return Math.max(box[0] / (k * aspect * w), box[1] / (k * h)) + 60 }
  const st = { q: new T.Quaternion(), p: new T.Vector3(), fold: 0, dist: 520, up: 0, mac: 0 }
  const blend = (a, b, t) => { st.q.slerpQuaternions(a.q, b.q, t); st.p.set(...a.p.map((v, i) => mix(v, b.p[i], t))); st.fold = mix(a.fold, b.fold, t); st.dist = mix(fit(a), fit(b), t); st.up = mix(a.up, b.up, t); st.mac = mix(a.mac, b.mac, t) }

  let intro = still ? 1 : 0, scroll = 0, shown = 0, last = 0, want = { x: .5, y: .5 }, at = { x: .5, y: .5 }, held = 0, look = { x: 0, y: 0 }, aspect = 1, visible = true, needs = 3, layout = { x: 0, y: 0, w: .8, h: .7 }
  function place(m, x, y) { m.position.x = x; m.position.y = y }
  function draw(now) {
    const dt = Math.min(.05, (now - last) / 1000 || 0); last = now
    if (intro < 1 && document.visibilityState === 'visible') intro = Math.min(1, intro + dt / 2.6)
    shown = still ? Math.round(scroll) : mix(shown, scroll, 1 - Math.exp(-dt * 9))
    const i = Math.min(order.length - 2, Math.floor(shown)), t = shown - i
    if (intro < 1) blend(poses.shut, poses.laptop, ease(clamp((intro - .12) / .88))); else blend(poses[order[i]], poses[order[i + 1]], ease(clamp((t - .18) / .64)))
    // Without a visitor's pointer, the phone moves its own.
    held = Math.max(0, held - dt); const s = now / 1000
    if (!held && !still) {
      // Wander, then go to the Dock and tap the next app.
      const beat = s % 5.2, next = (view + 1) % views.length
      if (views.length > 1 && beat > 2.6 && st.mac + (st.fold > .5 && st.fold < 3 ? 1 : 0) > .5) { want = spot(views[next].app); if (beat > 4.1 && s - tapped > 3) tap() }
      else want = { x: .5 + .3 * Math.sin(s * .9), y: .44 + .22 * Math.sin(s * 1.3 + 1) }
    }
    if (pulse < 9) { const before = pulse; pulse += dt; if (before < .22 && pulse >= .22 && views.length > 1) show((view + 1) % views.length) }
    const f = still ? 1 : 1 - Math.exp(-dt * (held ? 16 : 4)); at.x = mix(at.x, want.x, f); at.y = mix(at.y, want.y, f)
    const wob = still ? 0 : 1
    duo.quaternion.copy(st.q).premultiply(Q(look.y * .1 + wob * Math.sin(s * .7) * .018, look.x * .16 + wob * Math.sin(s * .5) * .03, 0)); duo.position.copy(st.p); duo.position.y += wob * Math.sin(s * .9) * 1.6 * (1 - st.mac)
    beneath.position.set(st.p.x - 8, st.p.y - 6, st.p.z + 34); beneath.material.opacity = clamp((st.mac - .8) / .2); beneath.visible = st.mac > .8
    const a = (R - st.fold) / 2; lid.rotation.x = a; base.rotation.x = -a; lid.userData.spine.visible = base.userData.spine.visible = st.fold < R - .02
    // Keep the closed phone centered on its body, not on its hinge.
    const mid = new T.Vector3(0, 0, H / 2 * Math.cos(st.fold / 2)); mid.applyQuaternion(duo.quaternion); duo.position.sub(mid)
    const upright = Math.abs(2 * (st.q.x * st.q.y + st.q.w * st.q.z)); inner.userData.blend.value = clamp((upright - .4) / .3)
    const lap = 1 - inner.userData.blend.value, o = clamp((st.fold - .12) / .5); inner.userData.power.value = o; outer.userData.power.value = 1 - clamp((st.fold - .15) / .6)
    line.material.opacity = lap * clamp(st.fold / 1.2) * clamp((R - st.fold) / .6) * .95; line.scale.y = 1
    // The finger moves on the pad, and the pointer moves on the picture.
    const L = LAPTOP, u = iw / L.w, my = (L.h / 2 - L.mac.y) * u, mh = L.w * MAC.h / MAC.w * u
    const big = 2 * ih, hh = big * MAC.h / MAC.w
    place(arrowA, (at.x - .5) * iw, my - at.y * mh); arrowA.visible = o > .5 && lap > .5
    place(arrowB, (.5 - at.y) * hh, (.5 - at.x) * big); arrowB.visible = lap < .1 && st.fold > R - .04
    place(touch, (at.x - .5) * iw * .84, -((L.pad.y - L.h / 2 + L.pad.h * (.14 + .72 * at.y)) * u)); touch.material.opacity = lap * o * .9
    const ow = H - 4.6, oh = W - 5, on = (m, x, y) => place(m, (y / CLOSED.h - .5) * oh, x / CLOSED.w * ow)
    on(arrowC, at.x * CLOSED.w, CLOSED.mac.y + at.y * CLOSED.w * MAC.h / MAC.w); on(touchC, CLOSED.w * (.12 + .76 * at.x), CLOSED.pad.y + CLOSED.pad.h * (.2 + .6 * at.y))
    arrowC.visible = touchC.visible = outer.userData.power.value > .6
    const U = mac.userData; U.p.position.x = (at.x - .5) * U.w; U.p.position.y = 4.4 + U.h * (1 - at.y)
    mac.visible = st.mac > .01; mac.position.set(-56, -62 - (1 - st.mac) * 260, -110 - (1 - st.mac) * 500); mac.rotation.y = .16 + look.x * .04
    camera.position.set(0, 0, st.dist); camera.position.y = st.mac * st.dist * .36; camera.lookAt(0, st.up, 0)
    mac.userData.p.updateWorldMatrix(true, false); duo.updateWorldMatrix(true, true)
    { const t = clamp(pulse / .5), on = st.mac > .9 && pulse < .62; if (on) { duo.localToWorld(path.v0.set(0, 0, 4)); mac.userData.m.localToWorld(path.v2.set(MW * .12, 4, 6)); path.v1.copy(path.v0).add(path.v2).multiplyScalar(.5); path.v1.y += 78 }
      sparks.forEach((d, i) => { const q = t * 1.25 - i * .016; d.visible = on && q > 0 && q < 1; if (d.visible) { path.getPoint(q, d.position); d.quaternion.copy(camera.quaternion); d.material.opacity = 1 - i / 22 } })
      const age = s - tapped; ring.visible = age < .6 && lap > .5; if (ring.visible) { ring.position.x = touch.position.x; ring.position.y = touch.position.y; ring.scale.setScalar(3 + age * 26); ring.material.opacity = (.6 - age) * 1.3 } }
    const u2 = sky.material.uniforms; u2.late.value = clamp(shown / 3); u2.time.value = still ? 0 : s; u2.pan.value.set(look.x + shown * .5, look.y); renderer.getDrawingBufferSize(u2.size.value)
    renderer.render(scene, camera)
  }
  // Moves the picture aside or down, away from the words.
  function aim() { const w = canvas.clientWidth, h = canvas.clientHeight; camera.setViewOffset(w, h, -w * layout.x, -h * layout.y, w, h) }
  function resize() {
    const w = canvas.clientWidth, h = canvas.clientHeight; if (!w || !h) return; aspect = w / h
    renderer.setPixelRatio(Math.min(devicePixelRatio, small ? 2 : 2)); renderer.setSize(w, h, false); camera.aspect = aspect
    aim(); camera.updateProjectionMatrix(); needs = 3
  }
  function frame(now) { if (visible) { if (!still || needs-- > 0) draw(now) } requestAnimationFrame(frame) }
  resize(); requestAnimationFrame(frame)
  return {
    resize, setScroll(v) { scroll = v; needs = 3 }, setLayout(v) { layout = v; aim(); needs = 3 },
    setVisible(v) { visible = v }, steer(x, y) { want = { x: clamp(x, .02, .97), y: clamp(y, .02, .95) }; look = { x: x - .5, y: y - .5 }; held = 2.5; needs = 3 }, tap() { held = 2.5; if (views.length > 1 && pulse > .5) tap() }, lookAt(x, y) { look = { x, y } }, bare() { duo.visible = mac.visible = false; duo.scale.setScalar(0); mac.scale.setScalar(0); beneath.scale.setScalar(0) }, debug(v) { intro = v; still = true; needs = 3; shown = scroll }, order,
  }
}
