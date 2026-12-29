// The film behind the first screens. The Duo unfolds over a lake, the view flies into its screen and comes out of the Mac at home.
import * as T from 'three'
import { render, LAPTOP, CLOSED, MAC, sample, dockAt } from './screens.js'
import { W, H, D, MW, clamp, ease, mix, lamps, setAir, paint, makeDuo, showing, dot } from './devices.js'
import { makeLake } from './lake.js'
import { makeHome } from './home.js'

export function makeFilm(canvas, { small, still }) {
  const renderer = new T.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' }); renderer.toneMapping = T.ACESFilmicToneMapping; renderer.toneMappingExposure = 1.05; renderer.autoClear = false; renderer.setClearColor(0x0a0b1c, 1)
  const air = lamps(renderer); setAir(air)
  const S = sample(), k = small ? 1.25 : 2, big = small ? 1.55 : 2, tex = (n, s, state = S) => paint(render(n, s, state), renderer)
  const shots = { laptop: tex('duoLaptop', k), closed: tex('duoClosed', small ? 2 : 3), mac: tex('desktop', big) }
  const lake = makeLake(renderer, small), home = makeHome(shots, small, renderer), { duo, lid, base, inner, outer, line, arrowA, arrowB, arrowC, touch, touchC, iw, ih } = makeDuo(shots), mac = home.mac; home.scene.environment = air
  const shore = new T.Scene(); shore.environment = air; shore.add(duo); const sun = new T.DirectionalLight(0xff9a66, 2.4); sun.position.set(-300, 120, 120); shore.add(sun); const cool = new T.DirectionalLight(0x8ea2ff, 1.1); cool.position.set(260, 260, 120); shore.add(cool)
  const camA = new T.PerspectiveCamera(26, 1, 20, 4000), camB = new T.PerspectiveCamera(26, 1, 20, 6000), TAN = Math.tan(13 * Math.PI / 180)
  const mirror = new T.WebGLRenderTarget(16, 16, { type: T.HalfFloatType }); lake.u.duo.value = mirror.texture

  // The mountains grow in a worker.
  let clear = .3; let grown = -1; const worker = new Worker(new URL(document.querySelector('[data-land]').dataset.land, location.href), { type: 'module' }); worker.onmessage = e => { lake.setLand(e.data); grown = 0; needs = 5; worker.terminate() }; worker.onerror = e => console.error('land', e.message); worker.postMessage({ small })

  // What the phone taps on: an app in the Dock comes to the front on both screens at once.
  const views = [{ app: 'notes', laptop: shots.laptop, mac: shots.mac }], more = still ? [] : ['terminal', 'music'], place = { files: 0, notes: 1, music: 2, terminal: 3 }, spot = app => ({ x: (dockAt(place[app]).x + 31) / MAC.w, y: (dockAt(place[app]).y + 31) / MAC.h })
  let view = 0, tapped = -9, pulse = 9
  const load = () => { const app = more.shift(); if (!app) return; const state = showing(app), v = { app, laptop: tex('duoLaptop', k, state), mac: tex('desktop', small ? 1.1 : 1.6, state) }; renderer.initTexture(v.laptop); setTimeout(() => { renderer.initTexture(v.mac); views.push(v); setTimeout(load, 600) }, 150) }
  setTimeout(load, 4200)
  const show = i => { view = i; inner.emissiveMap = views[i].laptop; inner.userData.other.value = views[i].mac; mac.userData.m.material.emissiveMap = views[i].mac }
  const ring = new T.Mesh(new T.RingGeometry(.86, 1, 48), new T.MeshBasicMaterial({ color: 0xffffff, transparent: true, depthWrite: false, toneMapped: false, blending: T.AdditiveBlending })); ring.position.z = .5; base.add(ring)
  const seam = new T.Mesh(new T.PlaneGeometry(W - 6, .8), new T.MeshBasicMaterial({ color: 0x0b0a12, toneMapped: false })); seam.position.z = -.25; duo.add(seam)
  let fresh = false; const tap = () => { fresh = true; tapped = performance.now() / 1000; pulse = 0 }

  // The line of light between the two places, and the spark that crosses it.
  const over = new T.Scene(), eye = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1), beam = new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ transparent: true, depthTest: false, depthWrite: false, blending: T.AdditiveBlending, uniforms: { size: { value: new T.Vector2(1, 1) }, cut: { value: 0 }, tall: { value: 0 }, power: { value: 0 }, a: { value: new T.Vector2() }, b: { value: new T.Vector2() }, go: { value: 0 }, time: { value: 0 } },
    vertexShader: 'varying vec2 v; void main(){ v = uv; gl_Position = vec4(position.xy, 0., 1.); }',
    fragmentShader: `precision highp float; varying vec2 v; uniform vec2 size, a, b; uniform float cut, tall, power, go, time;
      vec2 at(float t){ vec2 m = (a + b) * .5; m += tall > .5 ? vec2(size.x * .16, 0.) : vec2(0., size.y * .13); return mix(mix(a, m, t), mix(m, b, t), t); }
      void main(){ vec2 p = v * size; float d = tall > .5 ? abs(p.y - (1. - cut) * size.y) : abs(p.x - cut * size.x), l = tall > .5 ? v.x : v.y; float ends = smoothstep(0., .22, l) * smoothstep(1., .78, l), hot = 1. + .25 * sin(l * 9. - time * 2.);
        vec3 c = (vec3(1.,.93,.97) * smoothstep(1.6, .4, d) + vec3(1.,.62,.72) * exp(-d / 9.) * .42 * hot + vec3(.50,.36,1.) * exp(-d / 46.) * .20) * ends * power;
        if (go > 0. && go < 1.4) { for (int i = 0; i < 14; i++) { float t = go - float(i) * .022; if (t < 0. || t > 1.) continue; float r = length(p - at(t)); float w = 1. - float(i) / 14.; c += (vec3(1.) * exp(-r * r / (22. * w + 2.)) + vec3(1.,.55,.75) * exp(-r / (15. * w + 2.)) * .30) * w * power; } vec2 x = at(.5); float g = clamp(1. - abs(go - .5) * 3.2, 0., 1.); float q = tall > .5 ? abs(p.x - x.x) : abs(p.y - x.y); c += vec3(1.,.72,.84) * exp(-d / 7.) * exp(-q * q / 14000.) * g * power * 1.1;
          float land = go - 1.; if (land > 0.) { float r = length(p - b); c += vec3(1.,.8,.9) * smoothstep(7., 0., abs(r - land * 170.)) * (1. - land / .4) * .6 * power; } }
        gl_FragColor = vec4(c, max(c.r, max(c.g, c.b))); }` })); beam.frustumCulled = false; over.add(beam)

  const Q = (x, y, z) => new T.Quaternion().setFromEuler(new T.Euler(x, y, z, 'YXZ')), R = Math.PI, flat = new T.Quaternion().setFromAxisAngle(new T.Vector3(0, 0, 1), R / 2)
  const poses = { shut: { fold: .0, q: Q(.04, R / 2 + .5, 0).multiply(flat) }, laptop: { fold: 114 * R / 180, q: Q(-.30, -.34, 0) }, open: { fold: R, q: flat.clone() }, pocket: { fold: 0, q: Q(-.06, R / 2 - .34, 0).multiply(flat) } }
  let intro = still ? 1 : 0, scroll = 0, shown = 0, last = 0, want = { x: .5, y: .5 }, at = { x: .5, y: .5 }, held = 0, look = { x: 0, y: 0 }, soft = { x: 0, y: 0 }, visible = true, needs = 5, CW = 1, CH = 1, quality = 1, slow = 0, q = new T.Quaternion(), fold = 0, info = {}
  const part = (s, a, b) => ease(clamp((s - a) / (b - a))), log = (a, b, t) => Math.exp(mix(Math.log(a), Math.log(b), t)), put = (m, x, y) => { m.position.x = x; m.position.y = y }
  const view3 = new T.Vector3(), up = new T.Vector3(), nrm = new T.Vector3()

  function pointer(s, now, lap) {
    const o = clamp((fold - .12) / .5), L = LAPTOP, u = iw / L.w, my = (L.h / 2 - L.mac.y) * u, mh = L.w * MAC.h / MAC.w * u, wide = 2 * ih, tall = wide * MAC.h / MAC.w
    inner.userData.power.value = o; outer.userData.power.value = 1 - clamp((fold - .15) / .6); line.material.opacity = lap * clamp(fold / 1.2) * clamp((R - fold) / .6) * .95
    put(arrowA, (at.x - .5) * iw, my - at.y * mh); arrowA.visible = o > .5 && lap > .5; put(arrowB, (.5 - at.y) * tall, (.5 - at.x) * wide); arrowB.visible = lap < .1 && fold > R - .04
    put(touch, (at.x - .5) * iw * .84, -((L.pad.y - L.h / 2 + L.pad.h * (.14 + .72 * at.y)) * u)); touch.material.opacity = lap * o * .9
    const ow = H - 4.6, oh = W - 5, on = (m, x, y) => put(m, (y / CLOSED.h - .5) * oh, x / CLOSED.w * ow); on(arrowC, at.x * CLOSED.w, CLOSED.mac.y + at.y * CLOSED.w * MAC.h / MAC.w); on(touchC, CLOSED.w * (.12 + .76 * at.x), CLOSED.pad.y + CLOSED.pad.h * (.2 + .6 * at.y)); arrowC.visible = touchC.visible = outer.userData.power.value > .6
    const U = mac.userData; U.p.position.x = (at.x - .5) * U.w; U.p.position.y = 4.4 + U.h * (1 - at.y)
    const age = now - tapped; ring.visible = age < .6 && lap > .5; if (ring.visible) { ring.position.x = touch.position.x; ring.position.y = touch.position.y; ring.scale.setScalar(3 + age * 26); ring.material.opacity = (.6 - age) * 1.3 }
  }
  /** The lake with the phone, in a part of the page. */
  function drawLake(s, now, x, y, w, h, clip) {
    const asp = w / h, tall = asp < 1, dive = part(s, .10, .95), late = part(s, 3.30, 3.85), side = s > 1.5 && s < 3.32, wob = still ? 0 : 1
    // Pose
    const a = part(s, .06, .55), begin = ease(clamp((intro - .10) / .90))
    if (s > 1.5) { q.slerpQuaternions(poses.laptop.q, poses.pocket.q, late); fold = mix(poses.laptop.fold, 0, late) } else if (intro < 1 && !still) { q.slerpQuaternions(poses.shut.q, poses.laptop.q, begin); fold = mix(0, poses.laptop.fold, begin) } else { q.slerpQuaternions(poses.laptop.q, poses.open.q, a); fold = mix(poses.laptop.fold, R, a) }
    seam.visible = fold > R - .05; const calm = 1 - (s < 1.5 ? dive : 0); duo.quaternion.copy(q).premultiply(Q((soft.y * .10 + wob * Math.sin(now * .7) * .018) * calm, (soft.x * .16 + wob * Math.sin(now * .5) * .03) * calm, 0)); duo.position.set(0, wob * Math.sin(now * .9) * 1.4 * calm, 0)
    const e = (R - fold) / 2; lid.rotation.x = e; base.rotation.x = -e; lid.userData.spine.visible = base.userData.spine.visible = fold < R - .02; view3.set(0, 0, H / 2 * Math.cos(fold / 2)).applyQuaternion(duo.quaternion); duo.position.sub(view3)
    const turned = Math.abs(2 * (q.x * q.y + q.w * q.z)); inner.userData.blend.value = clamp((turned - .4) / .3); pointer(s, now, 1 - inner.userData.blend.value)
    // Camera
    const bx = side ? [150, 176] : s > 1.5 ? [mix(150, 96, late), mix(176, 150, late)] : [138, 152], box = tall ? .82 : .62, high0 = side ? (tall || h < 420 ? .45 : .62) : s > 1.5 ? mix(.62, .60, late) : tall ? .46 : h < 420 ? .42 : h < 520 ? .48 : .55, room = clear + 20 / h, high = side || s > 1.5 ? high0 : Math.min(high0, (.95 - room) / .87), far = Math.max(bx[0] / (2 * TAN * asp * box), bx[1] / (2 * TAN * high)) + 50
    const pw = 2 * ih, ph = pw * MAC.h / MAC.w, close = Math.min(ph, pw / asp) * .985 / (2 * TAN) + .1, z = s < 1.5 ? log(far, close, part(s, .30, .96)) : far, drop = (side ? (tall || h < 420 ? .19 : .07) : s > 1.5 ? mix(.08, .13, late) : Math.max(tall ? .18 : .165, room - .49 + .435 * high)) * (s < 1.5 ? 1 - part(s, .18, .80) : 1)
    camA.aspect = asp; camA.position.set(0, 0, z); camA.lookAt(0, 0, 0); camA.setViewOffset(w, h, 0, -h * drop, w, h); camA.updateProjectionMatrix()
    // Lake
    const U = lake.u, zoom = s < 1.5 ? mix(1, .62, dive) : 1; U.asp.value = asp; U.span.value = (tall ? .92 : .80) * zoom; U.hy.value = tall ? .33 : .335; U.time.value = still ? 40 : now; U.pan.value = soft.x * .03; U.px.value = 1 / h; lake.night.value = clamp((s - 2.75) / .85); sun.intensity = 2.4 * (1 - lake.night.value) + .1; cool.intensity = 1.1 + lake.night.value * .5
    if (grown >= 0) lake.grow.value = still ? 1 : 1 - (1 - clamp(grown)) ** 3; else lake.grow.value = 0
    const wet = .5 - drop - bx[1] / 2 / (2 * TAN * far) * .98 - .012; U.wet.value = Math.max(.03, wet); U.show.value = s < 1.5 ? 1 - part(s, .1, .4) : 1
    { const wide = CW / CH, up = wide < 1; const X = up ? Math.max(wide * .92, wide * 2 * .80) : wide * .80; lake.hills(Math.min(X, 2.4), up ? .92 * .67 : .80 * .665, CH * renderer.getPixelRatio() / (up ? .92 : .80)) }
    if (U.show.value > 0) { const mw = Math.round(w * .4), mh = Math.round(h * .4); if (Math.abs(mirror.width - mw) > 1 || Math.abs(mirror.height - mh) > 1) mirror.setSize(mw, mh); renderer.setRenderTarget(mirror); renderer.setClearColor(0, 0); renderer.clear(); renderer.render(shore, camA); renderer.setRenderTarget(null) }
    frameTo(x, y, w, h, clip); if (z > close * 1.02) lake.draw(); renderer.clearDepth(); renderer.render(shore, camA)
    touch.getWorldPosition(up).project(camA); info.a = [x + (up.x * .5 + .5) * w, y + (up.y * .5 + .5) * h]
  }
  /** The room with the Mac. */
  function drawHome(s, now, x, y, w, h, clip) {
    const asp = w / h, tall = asp < 1, U = mac.userData, out = still ? 1 : part(s, 1.02, 1.80), side = part(s, 2.1, 2.6); home.time.value = still ? 9 : now; mac.updateWorldMatrix(true, true)
    // Start square to the screen, then draw back to the desk.
    view3.set(0, 4.4 + U.h / 2, .35); U.top.localToWorld(view3); nrm.set(0, 0, 1).applyQuaternion(U.top.getWorldQuaternion(new T.Quaternion())); const close = Math.min(U.h, U.w / asp) * .985 / (2 * TAN), far = Math.max((tall ? 372 : mix(620, 430, side)) / (2 * TAN * asp), (tall ? mix(430, 390, side) : 400) / (2 * TAN)), z = log(close, far, out), turn = part(s, 1.05, 1.7)
    const cx = view3.x + nrm.x * z, cy = view3.y + nrm.y * z, cz = view3.z + nrm.z * z; camB.position.set(cx + soft.x * 40 * out, mix(cy, 88 + z * .115 - soft.y * 20, turn), mix(cz, z, turn)); camB.aspect = asp; camB.lookAt(0, mix(view3.y, 88, turn), mix(view3.z, 0, turn)); camB.setViewOffset(w, h, 0, -h * (tall ? mix(.10, .13, side) : mix(.115, .09, side)) * out, w, h); camB.updateProjectionMatrix()
    frameTo(x, y, w, h, clip); renderer.clearDepth(); renderer.render(home.scene, camB); U.p.getWorldPosition(up).project(camB); info.b = [x + (up.x * .5 + .5) * w, y + (up.y * .5 + .5) * h]
  }
  // Viewports count from the bottom left in CSS pixels.
  function frameTo(x, y, w, h, [cx, cy, cw, ch]) { renderer.setViewport(x, y, w, h); renderer.setScissor(cx, cy, cw, ch); renderer.setScissorTest(true) }

  function draw(ms) {
    const dt = Math.min(.05, (ms - last) / 1000 || 0), now = ms / 1000; last = ms
    if (intro < 1 && document.visibilityState === 'visible') intro = Math.min(1, intro + dt / 2.8); if (grown >= 0 && grown < 1) grown = Math.min(1, grown + dt / 2.6)
    shown = still ? [0, 1.95, 2.7, 4].reduce((a, b) => Math.abs(b - scroll) < Math.abs(a - scroll) ? b : a) : mix(shown, scroll, 1 - Math.exp(-dt * 8)); if (Math.abs(shown - scroll) < .0004) shown = scroll
    const s = shown, both = s > 2.1 && s < 3.36
    held = Math.max(0, held - dt)
    if (!held && !still) { // Without a visitor's pointer, the phone moves its own: wander, then tap the next app in the Dock.
      const beat = now % 4.6, next = (view + 1) % views.length
      if (views.length > 1 && beat > 2.2 && s < 3.3 && (s < .2 || s > 1.2)) { want = spot(views[next].app); if (beat > 3.5 && now - tapped > 3) tap() } else want = { x: .5 + .3 * Math.sin(now * .9), y: .44 + .22 * Math.sin(now * 1.3 + 1) }
    }
    const lag = both ? .55 : .22; if (pulse < 9) { const before = pulse; pulse += dt; if (before < lag && pulse >= lag && views.length > 1) show((view + 1) % views.length) }
    const f = still ? 1 : 1 - Math.exp(-dt * (held ? 16 : 4.5)); at.x = mix(at.x, want.x, f); at.y = mix(at.y, want.y, f); soft.x = mix(soft.x, look.x, 1 - Math.exp(-dt * 3)); soft.y = mix(soft.y, look.y, 1 - Math.exp(-dt * 3))
    const tall = CW / CH < 1, cut = s <= 2.1 ? 0 : s < 2.85 ? part(s, 2.12, 2.55) * .5 : .5 + part(s, 2.95, 3.40) * .5
    if (s < .985) drawLake(s, now, 0, 0, CW, CH, [0, 0, CW, CH])
    else if (!cut) drawHome(s, now, 0, 0, CW, CH, [0, 0, CW, CH])
    else {
      const len = tall ? CH : CW, c = Math.round(cut * len), n = Math.max(cut, .5) * len, m = Math.max(1 - cut, .5) * len
      if (c < len) { if (tall) drawHome(s, now, 0, len - c - m, CW, m, [0, 0, CW, len - c]); else drawHome(s, now, c, 0, m, CH, [c, 0, len - c, CH]) }
      if (tall) drawLake(s, now, 0, len - c, CW, n, [0, len - c, CW, c]); else drawLake(s, now, c - n, 0, n, CH, [0, 0, c, CH])
      const u = beam.material.uniforms; u.size.value.set(CW, CH); u.cut.value = cut; u.tall.value = tall ? 1 : 0; u.power.value = clamp(cut * 8) * clamp((1 - cut) * 8); u.time.value = still ? 0 : now; u.go.value = s > 2.45 && s < 3 && pulse < 1 ? pulse / .52 : 0; if (info.a && info.b && fresh) { fresh = false; u.a.value.set(...info.a); u.b.value.set(...info.b) }
      frameTo(0, 0, CW, CH, [0, 0, CW, CH]); renderer.render(over, eye)
    }
    renderer.setScissorTest(false)
  }
  function resize() { CW = canvas.clientWidth; CH = canvas.clientHeight; if (!CW || !CH) return; canvas.closest('.stage').classList.toggle('brief', CH <= 520 && CW > CH); renderer.setPixelRatio(Math.min(devicePixelRatio, 2) * quality); renderer.setSize(CW, CH, false); measure(); needs = 5 }
  // Where the first words and buttons end, as a part of the height. The Duo stays below that.
  function measure() {
    const box = canvas.closest('.stage').querySelector('.say'), was = box.style.transform; box.style.transform = 'none'
    clear = clamp((Math.max(...[...box.children].map(e => e.getBoundingClientRect().bottom)) - canvas.getBoundingClientRect().top) / CH, .1, .6); box.style.transform = was; needs = 5
  }
  document.fonts?.ready.then(() => CH && measure())
  let ticks = 0, prev = 0, before = 0, settled = false
  function frame(ms) {
    if (visible) { if (!still || needs-- > 0) draw(ms)
      // Lower the resolution a step if this device can't keep up. If that doesn't help, the wait is not ours, so go back.
      if (!still && !settled && intro === 1 && grown === 1) { const gap = ms - prev; if (gap < 200) { slow += gap; ticks++ } if (ticks === 50) { const mean = slow / 50; if (before && mean > before * .9) { quality = Math.min(1, quality / .8); settled = true; resize() } else if (mean > 22 && quality > .6) { before = mean; quality *= .8; resize() } else before = 0; slow = ticks = 0 } prev = ms }
    }
    requestAnimationFrame(frame)
  }
  resize(); requestAnimationFrame(frame)
  return { resize, setScroll(v) { scroll = v; needs = 5 }, setVisible(v) { visible = v }, steer(x, y) { want = { x: clamp(x, .02, .97), y: clamp(y, .02, .95) }; look = { x: x - .5, y: y - .5 }; held = 2.5; needs = 5 }, tap() { held = 2.5; if (views.length > 1 && pulse > 1) tap() }, get quality() { return quality },
    /** Milliseconds for one picture, measured to the last pixel. */
    time(at, n = 12) { const c = renderer.getContext(), px = new Uint8Array(4), was = scroll; scroll = shown = at; intro = 1; const end = () => c.readPixels(0, 0, 1, 1, c.RGBA, c.UNSIGNED_BYTE, px); draw(performance.now()); end(); const t = performance.now(); for (let i = 0; i < n; i++) draw(performance.now()); end(); scroll = shown = was; return (performance.now() - t) / n }, get ready() { return grown >= 1 && intro >= 1 }, debug(v) { intro = 1; if (grown >= 0) grown = 1; shown = scroll = v } }
}
