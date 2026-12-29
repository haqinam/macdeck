// The folding Duo and the Mac, as shapes and materials.
import * as T from 'three'
import { MAC, LAPTOP, CLOSED, sample } from './screens.js'

export let air = null
export const setAir = t => { air = t }
export const W = 117.8, H = 82.3, D = 5.2, BEZEL = 2.4, MW = 312, MH = 206
export const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x))
export const ease = t => t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2
export const mix = (a, b, t) => a + (b - a) * t

/** A rectangle with its own radius at the top and at the bottom corners, standing on y = 0. */
export function plate(w, h, top, bottom) {
  const s = new T.Shape(), x = w / 2
  s.moveTo(-x + bottom, 0); s.lineTo(x - bottom, 0); if (bottom) s.absarc(x - bottom, bottom, bottom, -Math.PI / 2, 0)
  s.lineTo(x, h - top); s.absarc(x - top, h - top, top, 0, Math.PI / 2); s.lineTo(-x + top, h); s.absarc(-x + top, h - top, top, Math.PI / 2, Math.PI)
  s.lineTo(-x, bottom); if (bottom) s.absarc(-x + bottom, bottom, bottom, Math.PI, Math.PI * 1.5)
  return s
}
export function flat(shape, map) { const g = new T.ShapeGeometry(shape, 24), p = g.attributes.position, uv = g.attributes.uv; for (let i = 0; i < p.count; i++) uv.setXY(i, ...map(p.getX(i), p.getY(i))); return g }
export function slab(shape, depth, bevel) { const g = new T.ExtrudeGeometry(shape, { depth: depth - bevel * 2, bevelEnabled: true, bevelSize: bevel, bevelThickness: bevel, bevelOffset: -bevel, bevelSegments: 6, curveSegments: 24 }); g.translate(0, 0, bevel - depth); return g }

/** A room of soft lamps, for the reflections in the metal and glass. */
export function lamps(renderer) {
  const s = new T.Scene(); s.background = new T.Color(0x07071a)
  const lamp = (color, power, x, y, z, w, h) => { const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ color: new T.Color(color).multiplyScalar(power), side: T.DoubleSide })); m.position.set(x, y, z); m.lookAt(0, 0, 0); s.add(m) }
  lamp(0xffffff, 14, 0, 9, 3, 10, 2.4); lamp(0xff9a62, 9, 9, -1, -2, 2.4, 9); lamp(0x6a6bff, 8, -9, 1, 1, 2.2, 9); lamp(0xd45fae, 4, 3, -3, -9, 12, 2); lamp(0xffffff, 3, -4, 3, 9, 1.2, 6); lamp(0x9aa0ff, 2.2, 5, 2, 10, 5, 5); lamp(0xffb0c0, 1.6, -6, -4, 8, 6, 3)
  const g = new T.PMREMGenerator(renderer), t = g.fromScene(s, .035).texture; g.dispose(); return t
}
export function paint(canvas, renderer) { const t = new T.CanvasTexture(canvas); t.colorSpace = T.SRGBColorSpace; t.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy()); t.generateMipmaps = true; t.minFilter = T.LinearMipmapLinearFilter; return t }
/** Glass that shows one picture and can melt into another. */
export function screen(a, b) {
  const m = new T.MeshPhysicalMaterial({ color: 0x000000, roughness: .22, metalness: 0, emissive: 0xffffff, emissiveMap: a, envMapIntensity: .16, clearcoat: .4, clearcoatRoughness: .1, toneMapped: false, envMap: air })
  m.userData = { other: { value: b || a }, blend: { value: 0 }, power: { value: 1 } }
  m.onBeforeCompile = s => { s.uniforms.other = m.userData.other; s.uniforms.blend = m.userData.blend; s.uniforms.power = m.userData.power
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nattribute vec2 uvb; varying vec2 vB;').replace('#include <uv_vertex>', '#include <uv_vertex>\nvB = uvb;')
    s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nuniform sampler2D other; uniform float blend, power; varying vec2 vB;').replace('#include <emissivemap_fragment>', 'totalEmissiveRadiance *= mix(texture2D(emissiveMap, vEmissiveMapUv).rgb, (vB.y < 0. || vB.y > 1. ? vec3(.02,.02,.045) : texture2D(other, vB).rgb), blend) * power;') }
  return m
}
export const twin = (g, map) => { const p = g.attributes.position, a = new Float32Array(p.count * 2); for (let i = 0; i < p.count; i++) a.set(map(p.getX(i), p.getY(i)), i * 2); g.setAttribute('uvb', new T.BufferAttribute(a, 2)); return g }
export function dot(size, stops) { const v = document.createElement('canvas'); v.width = v.height = 128; const c = v.getContext('2d'), g = c.createRadialGradient(64, 64, 0, 64, 64, 64); stops.forEach(([p, k]) => g.addColorStop(p, k)); c.fillStyle = g; c.fillRect(0, 0, 128, 128); return new T.Mesh(new T.PlaneGeometry(size, size), new T.MeshBasicMaterial({ map: new T.CanvasTexture(v), transparent: true, depthWrite: false, toneMapped: false, blending: T.AdditiveBlending })) }
export function pointer(size) { const v = document.createElement('canvas'); v.width = 128; v.height = 160; const c = v.getContext('2d'); c.scale(7, 7); c.beginPath();[[1.5, 1.5], [1.5, 18], [5.5, 14.3], [8.2, 20.500], [11.1, 19.2], [8.500, 13.300], [13.9, 13.1]].forEach(([x, y], i) => i ? c.lineTo(x, y) : c.moveTo(x, y)); c.closePath(); c.lineJoin = 'round'; c.lineWidth = 2.4; c.strokeStyle = '#fff'; c.stroke(); c.fillStyle = '#000'; c.fill(); const t = new T.CanvasTexture(v); t.colorSpace = T.SRGBColorSpace; t.anisotropy = 8; const g = new T.PlaneGeometry(size * .8, size); g.translate(size * .32, -size * .43, 0); return new T.Mesh(g, new T.MeshBasicMaterial({ map: t, transparent: true, depthWrite: false, toneMapped: false })) }

/** The sample Mac with one app brought to the front. */
export function showing(app) {
  const S = sample(); let w = S.windows.find(w => w.app === app)
  if (!w) { w = { app, x: 300, y: 190, w: 800, h: 500 }; S.log = 'Last login: today on ttys001\nsample@mac ~ % ls\nDesktop    Documents    Downloads    Pictures\nsample@mac ~ % cd site && git pull\nAlready up to date.\nsample@mac ~ % ' }
  S.windows = [...S.windows.filter(o => o !== w), w]; return S
}

export function makeDuo(shots) {
  const shell = new T.MeshPhysicalMaterial({ color: 0x6d759f, metalness: 1, roughness: .24, clearcoat: .5, clearcoatRoughness: .15 })
  const back = new T.MeshPhysicalMaterial({ color: 0x2b3060, metalness: .35, roughness: .42, clearcoat: .6, clearcoatRoughness: .3 })
  const black = new T.MeshPhysicalMaterial({ color: 0x020204, roughness: .12, clearcoat: 1 }), lens = new T.MeshPhysicalMaterial({ color: 0x05060c, roughness: .05, metalness: .3, clearcoat: 1 })

  const duo = new T.Group()
  const iw = W - BEZEL * 2, ih = H - BEZEL, inner = screen(shots.laptop, shots.mac), outer = screen(shots.closed)
  const half = up => {
    const g = new T.Group(); duo.add(g)
    // Built pointing up from the hinge. The lower half is the same thing turned over around the view axis.
    const b = new T.Group(); g.add(b); if (!up) b.rotation.z = Math.PI
    b.add(new T.Mesh(slab(plate(W, H, 11, .8), D, .9), shell))
    const face = new T.Mesh(new T.ShapeGeometry(plate(W - 1.4, H - .7, 10.4, 0), 24), black); face.position.z = .02; b.add(face)
    const s = up ? 1 : -1, x01 = x => (x * s) / iw + .5, y01 = y => .5 + s * y / (2 * ih)
    // Lying open the picture is turned a quarter, so it gets its own coordinates.
    const geo = twin(flat(plate(iw, ih, 8.4, 0), (x, y) => [x01(x), y01(y)]), (x, y) => [1 - y01(y), (x01(x) * 939 - 36) / 867])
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

  return { duo, lid, base, inner, outer, line, arrowA, arrowB, arrowC, touch, touchC, iw, ih }
}
export function makeMac(shots) {
  const mac = new T.Group(), black = new T.MeshPhysicalMaterial({ color: 0x020204, roughness: .12, clearcoat: 1 })
  {
    const alu = new T.MeshPhysicalMaterial({ color: 0x9ea1bd, metalness: .6, roughness: .4 }), top = new T.Group(); mac.add(top); top.rotation.x = -.2
    top.add(new T.Mesh(slab(plate(MW, MH, 9, 2), 4.4, .8), alu)); const f = new T.Mesh(new T.ShapeGeometry(plate(MW - 1.6, MH - 1, 8.4, 1), 24), black); f.position.set(0, .4, .12); top.add(f)
    const w = MW - 9, h = w * MAC.h / MAC.w, g = twin(flat(plate(w, h, 5, 0), (x, y) => [x / w + .5, y / h]), () => [0, 0]); const m = new T.Mesh(g, screen(shots.mac)); m.position.set(0, 4.4, .35); m.material.clearcoat = 0; m.material.specularIntensity = 0; m.material.envMapIntensity = 0; m.material.roughness = 1; top.add(m)
    const p = pointer(15); p.position.z = .6; top.add(p); mac.userData = { w, h, p, m, top }
    const deck = new T.Mesh(slab(plate(MW, 216, 10, 2), 9, 1.6), alu); deck.rotation.x = Math.PI / 2; deck.scale.y = 1; deck.position.set(0, -5, 2); deck.rotation.x = Math.PI / 2 ; mac.add(deck)
    const keys = new T.Mesh(new T.ShapeGeometry(plate(268, 96, 4, 4), 8), black); keys.rotation.x = -Math.PI / 2; keys.position.set(0, 4.15, 118); mac.add(keys)
    const cap = new T.MeshPhysicalMaterial({ color: 0x2b2d3e, roughness: .55 }), one = new T.BoxGeometry(16.6, 1, 12.6), caps = new T.InstancedMesh(one, cap, 78), M = new T.Matrix4(); let n = 0
    for (let r = 0; r < 6; r++) for (let q = 0; q < 13; q++) caps.setMatrixAt(n++, M.makeTranslation(-111 - 4.5 + q * 19.25, 4.6, 30.5 + r * 15.9)); caps.count = n; mac.add(caps)
    const tp = new T.Mesh(new T.ShapeGeometry(plate(126, 76, 5, 5), 12), new T.MeshPhysicalMaterial({ color: 0x9a9db4, metalness: .9, roughness: .28 })); tp.rotation.x = -Math.PI / 2; tp.position.set(0, 4.14, 206); mac.add(tp)
  }

  return mac
}
