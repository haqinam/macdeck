// The room at home in the evening: a desk, a lamp, a window over the city, and the Mac.
import * as T from 'three'
import { plate, makeMac, dot } from './devices.js'
const N = `float h1(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); } float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h1(i), h1(i + vec2(1,0)), f.x), mix(h1(i + vec2(0,1)), h1(i + vec2(1,1)), f.x), f.y); } float fb(vec2 p){ float s = 0., a = .5; for (int i = 0; i < 4; i++) { s += a * vn(p); p = p * 2.03 + 3.1; a *= .5; } return s; }
  vec3 film(vec3 x){ x = max(x, 0.); x = (x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14); return pow(clamp(x, 0., 1.), vec3(.4545)); }`
const LX = 292, LZ = -70, DY = -5.4, WALL = -250

export function makeHome(shots, small, renderer) {
  const scene = new T.Scene(), mac = makeMac(shots), time = { value: 0 }; scene.add(mac)
  const plane = (w, h, frag) => new T.Mesh(new T.PlaneGeometry(w, h), new T.ShaderMaterial({ uniforms: { time }, vertexShader: 'varying vec3 P; void main(){ vec4 w = modelMatrix * vec4(position, 1.); P = w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }', fragmentShader: `precision highp float; varying vec3 P; uniform float time; ${N} const vec2 L = vec2(${LX}., ${LZ}.); ${frag}` }))
  const wall = plane(4200, 2200, `
    float win(vec2 p, vec2 a, vec2 b){ vec2 d = max(a - p, p - b); return max(d.x, d.y); }
    vec3 city(vec2 p){ vec2 q = p * .0042; vec3 c = mix(vec3(.30,.13,.12), vec3(.050,.065,.16), smoothstep(-.1, .95, q.y)); c = mix(c, vec3(.010,.016,.050), smoothstep(.7, 2.4, q.y));
      for (int i = 0; i < 3; i++) { float f = float(i); float x = q.x * (2.6 - f * .5) + f * 13.; float h = .92 - f * .24 + .42 * (h1(vec2(floor(x), f)) - .4); float e = .07; float m = mix(h1(vec2(floor(x), f)), h1(vec2(floor(x) + 1., f)), smoothstep(1. - e * 3., 1., fract(x))); h = .92 - f * .24 + .42 * (m - .4); c = mix(c, vec3(.022,.024,.050) * (1.7 - f * .5), smoothstep(e, -e, q.y - h)); }
      for (int i = 0; i < 3; i++) { float f = float(i), g = 4.6 + f * 2.3; vec2 s = q * g + f * 7.3, id = floor(s); for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++) { vec2 o = id + vec2(a, b); float k = h1(o + f * 3.); vec2 at = o + .5 + (vec2(h1(o + 5.), h1(o + 9.)) - .5) * .8; float up = (at.y - f * 7.3) / g; float r = .30 + .20 * h1(o + 2.); float d = length(s - at);
        float on = step(.52, k) * smoothstep(1.02, .30, up) * (.55 + .45 * sin(time * (.25 + k) + k * 50.)); vec3 t = k > .93 ? vec3(1.,.22,.12) : k > .84 ? vec3(.40,.62,1.) : mix(vec3(1.,.50,.18), vec3(1.,.78,.48), h1(o + 4.)); c += t * on * smoothstep(r, r - .07, d) * (.62 + .5 * smoothstep(r - .16, r, d)) * (.40 - f * .08); } }
      return c; }
    void main(){ vec2 p = P.xy; vec2 a = vec2(-560., 46.), b = vec2(150., 760.); float w = win(p, a, b); float mull = min(abs(p.x + 205.) - 4., abs(p.y - 470.) - 4.);
      vec2 l = p - vec2(L.x, 196.); float up = smoothstep(-.12, .42, (l.y - 28.) / (abs(l.x) + 60.) - .55), dn = smoothstep(-.10, .5, (-l.y - 30.) / (abs(l.x) + 60.) - .25); float d = length(l * vec2(1., .9)); float lamp = (up * 1.15 + dn * .9 + .16) * exp(-d / 230.) * .72;
      vec3 paint = vec3(.115,.125,.150) * (.94 + .12 * fb(p * .03)); vec3 c = paint * (vec3(.10,.13,.24) + vec3(5.2,2.7,1.15) * lamp);
      if (w < 0.) { c = city(p + vec2(120., -90.)); c *= mix(.72, 1.05, smoothstep(0., -60., w)); c += vec3(1.,.55,.25) * exp(-length(p - vec2(118., 250.)) / 62.) * .10; }
      float fr = max(w - 9., -w - 6.); fr = min(max(w - 10., -(w + 5.)), max(mull, w)); if (fr < 0.) c = vec3(.018,.018,.024) + vec3(.34,.19,.10) * lamp * .5 + vec3(.05,.06,.10) * smoothstep(-3., 0., fr) * .4;
      c *= 1. - .35 * smoothstep(400., 1300., length(p - vec2(0., 150.))); gl_FragColor = vec4(film(c), 1.); }`)
  wall.position.set(0, 400, WALL)
  const desk = plane(3400, 1160, `
    float box(vec2 p, vec2 c, vec2 h, float r){ vec2 d = abs(p - c) - h + r; return length(max(d, 0.)) + min(max(d.x, d.y), 0.) - r; }
    void main(){ vec2 p = P.xz; float plank = floor(p.y / 118.); vec2 q = vec2(p.x * .0042 + plank * 7.7, p.y * .052); float g = fb(q * vec2(1., 2.) + fb(q * vec2(.6, .5)) * 1.7), fine = fb(vec2(p.x * .02, p.y * 1.4)); vec3 wood = mix(vec3(.085,.036,.016), vec3(.30,.145,.066), smoothstep(.22, .74, g)) * (.80 + .4 * fine) * (.88 + .24 * h1(vec2(plank, 2.))); wood *= mix(.45, 1., smoothstep(0., 2.2, abs(fract(p.y / 118. + .5) - .5) * 118.));
      float d = length(vec3(p.x - L.x, 190., p.y - L.y)); vec3 light = vec3(.060,.070,.115) + vec3(4.6,2.45,1.05) * 36000. / (d * d + 9000.) * .30 * smoothstep(620., 60., length(p - L)); light += vec3(.20,.17,.34) * exp(-max(box(p, vec2(0., 110.), vec2(156., 108.), 8.), 0.) / 60.) * .55 * smoothstep(-30., 120., p.y);
      float sh = 1. - .86 * smoothstep(26., -8., box(p - vec2(-10., 3.), vec2(0., 110.), vec2(154., 106.), 10.)); sh *= 1. - .75 * smoothstep(34., 0., length((p - vec2(-262., 118.)) * vec2(.72, 1.)) - 30.); sh *= 1. - .7 * smoothstep(60., 0., box(p - vec2(-12., 6.), vec2(-352., -96.), vec2(98., 66.), 8.)); sh *= 1. - .6 * smoothstep(14., 0., length(p - L) - 42.);
      vec3 c = wood * light * sh; float gl = pow(clamp(1. - abs(p.x - L.x * .86) / 170., 0., 1.), 2.) * smoothstep(-60., 60., p.y) * smoothstep(420., 60., p.y); c += vec3(.95,.52,.24) * gl * .10 * sh * (.6 + .8 * fine); c *= smoothstep(520., 120., abs(p.x) * .42 + p.y * .28);
      gl_FragColor = vec4(film(c), 1.); }`)
  desk.rotation.x = -Math.PI / 2; desk.position.set(0, DY, WALL + 580)
  // Painted once. The city lights get two moments, and the page drifts between them.
  const bake = (mesh, box, w, h, t) => { const rt = new T.WebGLRenderTarget(w, h, { generateMipmaps: true, minFilter: T.LinearMipmapLinearFilter }), s = new T.Scene(), [x0, x1, y0, y1] = box, c = new T.OrthographicCamera(x0, x1, y1, y0, 1, 9000); rt.texture.anisotropy = 8; const back = mesh.rotation.x; if (back) { c.position.set(0, 4000, 0); c.up.set(0, 0, -1); c.lookAt(0, 0, 0) } else c.position.set(0, 0, 4000); time.value = t; s.add(mesh); renderer.setRenderTarget(rt); renderer.setClearColor(0, 1); renderer.clear(); renderer.render(s, c); renderer.setRenderTarget(null); return rt.texture }
  const big = small ? 1 : 2, a0 = bake(wall, [-1000, 1000, -20, 980], 1024 * big, 512 * big, 3), a1 = bake(wall, [-1000, 1000, -20, 980], 1024 * big, 512 * big, 11), d0 = bake(desk, [-1000, 1000, -910, 250], 1024 * big, 600 * big, 0)
  const show = (w, h, a, b) => new T.Mesh(new T.PlaneGeometry(w, h), new T.ShaderMaterial({ uniforms: { a: { value: a }, b: { value: b }, time }, vertexShader: 'varying vec2 v; void main(){ v = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }', fragmentShader: 'precision highp float; varying vec2 v; uniform sampler2D a, b; uniform float time; void main(){ gl_FragColor = mix(texture2D(a, v), texture2D(b, v), .5 + .5 * sin(time * .7)); }' }))
  const wallPic = show(2000, 1000, a0, a1), deskPic = show(2000, 1160, d0, d0); wallPic.position.set(0, 480, WALL); deskPic.rotation.x = -Math.PI / 2; deskPic.position.set(0, DY, 330); scene.add(wallPic, deskPic)

  const std = (color, rough, metal = 0) => new T.MeshStandardMaterial({ color, roughness: rough, metalness: metal, envMapIntensity: .35 }), add = (g, m, x, y, z) => { const o = new T.Mesh(g, m); o.position.set(x, y, z); scene.add(o); return o }
  const brass = std(0xb58a4e, .3, 1); brass.envMapIntensity = 1; add(new T.CylinderGeometry(40, 42, 6, 64), brass, LX, DY + 3, LZ); add(new T.CylinderGeometry(3.4, 3.4, 170, 24), brass, LX, DY + 88, LZ)
  const shade = new T.Mesh(new T.CylinderGeometry(56, 88, 118, 72, 1, true), new T.ShaderMaterial({ side: T.DoubleSide, vertexShader: 'varying vec2 v; varying float f; void main(){ v = uv; vec3 n = normalize(normalMatrix * normal); f = abs(n.z); gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }', fragmentShader: `precision highp float; varying vec2 v; varying float f; ${N} void main(){ float y = v.y; float g = exp(-pow((y - .42) * 2.1, 2.)); vec3 c = mix(vec3(.55,.18,.05), vec3(1.55,.82,.34), g * (.35 + .65 * f)); c *= .92 + .10 * vn(v * vec2(900., 260.)); c *= smoothstep(0., .02, y) * .25 + .75; gl_FragColor = vec4(film(c), 1.); }` })); shade.position.set(LX, DY + 224, LZ); scene.add(shade)
  const halo = dot(620, [[0, 'rgba(255,170,90,.34)'], [.3, 'rgba(255,140,70,.12)'], [1, 'rgba(0,0,0,0)']]); halo.material.depthTest = false; halo.renderOrder = 4; halo.position.set(LX, DY + 214, LZ + 60); scene.add(halo)
  const bulb = new T.PointLight(0xffa35c, 620, 0, 1.15); bulb.position.set(LX - 6, DY + 176, LZ + 20); scene.add(bulb); const dusk = new T.DirectionalLight(0x7f9bff, .55); dusk.position.set(-300, 420, -120); scene.add(dusk); const fill = new T.DirectionalLight(0xffc49a, .35); fill.position.set(200, 260, 700); scene.add(fill)
  // Books, a mug and a plant.
  let y = DY; const slab = (w, h, d) => { const g = new T.ExtrudeGeometry(plate(w, d, 2, 2), { depth: h, bevelEnabled: true, bevelSize: .8, bevelThickness: .8, bevelSegments: 3 }); g.rotateX(-Math.PI / 2); return g }
  ;[[176, 20, 124, .06, 0x2c4c5c], [164, 15, 116, -.05, 0xa4573a], [170, 24, 118, .11, 0xc3ad86], [140, 12, 100, -.08, 0x3a4a3a]].forEach(([w, h, d, r, k]) => { const b = add(slab(w, h, d), std(k, .75), -352, y, -40); b.rotation.y = r; const p = add(slab(w - 4, h - 5, d - 3), std(0xd9d0c0, .95), -352, y + 2.5, -37.4); p.rotation.y = r; y += h + 1.6 })
  const lathe = (pts, m, x, Y, z) => add(new T.LatheGeometry(pts.map(p => new T.Vector2(...p)), 72), m, x, Y, z), clay = std(0xe2d8c8, .42); clay.side = T.DoubleSide
  lathe([[0, 0], [24, 0], [28, 2], [29.5, 10], [30.5, 66], [29.8, 68], [28, 66], [27, 12]], clay, -262, DY, 118); lathe([[0, 58], [28, 58]], std(0x1a0c06, .12), -262, DY, 118); const ear = add(new T.TorusGeometry(17, 3.8, 18, 48), clay, -296, DY + 36, 118); ear.rotation.y = .3
  lathe([[0, 0], [32, 0], [37, 5], [45, 64], [45, 70], [40, 70], [38, 60], [0, 58]], std(0x8f5c44, .85), -352, y, -44)
  { const V = [], I = []; let s = 7; const R = () => (s = s * 16807 % 2147483647) / 2147483647
    for (let i = 0; i < (small ? 30 : 48); i++) { const a = i * 2.4 + R(), len = 90 + 110 * R(), up = .65 + .75 * R(), w = 8 + 7 * R(), K = 10, b0 = V.length / 3, cx = Math.cos(a), cz = Math.sin(a)
      for (let k = 0; k <= K; k++) { const t = k / K, r = len * t * Math.cos(up) + 26 * t * t, h = len * (t * Math.sin(up) - .62 * t * t * (1.45 - up)), ww = w * Math.sin(Math.PI * Math.min(1, .1 + t * .9)) ** .8; for (const e of [-1, 0, 1]) V.push(cx * r - cz * ww * e, h - (e ? 0 : ww * .35), cz * r + cx * ww * e) }
      for (let k = 0; k < K; k++) for (const j of [0, 1]) { const p = b0 + 3 * k + j; I.push(p, p + 1, p + 4, p, p + 4, p + 3) } }
    const g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(V, 3)); g.setIndex(I); g.computeVertexNormals(); const m = std(0x3f6a42, .5); m.side = T.DoubleSide; add(g, m, -352, y + 60, -44) }
  return { scene, mac, time }
}
