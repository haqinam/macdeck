// A mountain lake from dawn to night. Sky and water are one shader; the mountains are real geometry, drawn once per frame.
import * as T from 'three'
const NOISE = `
float h1(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(h1(i), h1(i + vec2(1,0)), f.x), mix(h1(i + vec2(0,1)), h1(i + vec2(1,1)), f.x), f.y); }
float fb(vec2 p){ float s = 0., a = .5; for (int i = 0; i < 5; i++) { s += a * vn(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p + 3.1; a *= .5; } return s; }
float fb3(vec2 p){ return vn(p) * .55 + vn(p * 2.1 + 7.) * .3 + vn(p * 4.3 + 3.) * .15; }`
const FILM = `vec3 film(vec3 x){ x = max(x, 0.) * .92; x = (x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14); return pow(clamp(x, 0., 1.), vec3(.4545)); }`
const AIR = `const vec3 HAZE_D = vec3(.66,.36,.34), HAZE_N = vec3(.030,.058,.115);`

export function makeLake(renderer, small) {
  const night = { value: 0 }, grow = { value: 0 }, scene = new T.Scene(), camera = new T.PerspectiveCamera()
  camera.position.set(0, .05, -.2)
  // Mountains and clouds are drawn once for the day and once for the night, then mixed.
  const made = (w, h, samples = 0) => new T.WebGLRenderTarget(w, h, { type: T.HalfFloatType, samples, depthBuffer: samples > 0 }), rt = [made(16, 16, 4), made(16, 16, 4)], air = [made(small ? 1024 : 1536, small ? 512 : 768), made(small ? 1024 : 1536, small ? 512 : 768)], reach = { value: new T.Vector2(1, 1) }
  const light = `
    uniform float night; ${AIR}
    vec3 lit(vec3 alb, vec3 n, vec2 shade, float open){
      vec3 sun = normalize(vec3(-.80, .26, .48)), moon = normalize(vec3(.62, .62, .52));
      vec3 day = alb * (vec3(4.1, 1.55, .72) * max(dot(n, sun), 0.) * shade.x + vec3(.17, .23, .46) * (.45 + .55 * n.y) * open + vec3(.30,.16,.13) * (.5 - .5 * n.y));
      vec3 dark = alb * (vec3(.30, .42, .70) * max(dot(n, moon), 0.) * shade.y * .62 + vec3(.022, .036, .075) * open);
      return mix(day, dark, night); }
    vec3 airy(vec3 c, float dist, float y){ float f = 1. - exp(-dist * (.014 + .10 * exp(-max(y, 0.) * 6.))); return mix(c, mix(HAZE_D * .62, HAZE_N, night), f); }`
  const land = new T.ShaderMaterial({ uniforms: { night, grow }, side: T.DoubleSide,
    vertexShader: 'uniform float grow; attribute vec3 ext; varying vec3 vP, vN, vE; void main(){ vP = position; vP.y *= grow; vN = normal; vE = ext; gl_Position = projectionMatrix * viewMatrix * vec4(vP, 1.); }',
    fragmentShader: `precision highp float; varying vec3 vP, vN, vE; ${NOISE} ${light}
      void main(){ vec3 n = normalize(vN); vec2 q = vP.xz * 1.; float a = fb(q * 9. + vP.y * 5.), b = fb(vec2(vP.x - vP.z, vP.y * 2.2) * 22.);
        float e = .012; vec3 bump = vec3(fb3((q + vec2(e, 0.)) * 26.) - fb3((q - vec2(e, 0.)) * 26.), 0., fb3((q + vec2(0., e)) * 26.) - fb3((q - vec2(0., e)) * 26.)); vec3 m = normalize(n - bump * .55);
        float gully = smoothstep(-6.6, -2.2, vE.z + (a - .5) * 1.6), hi = smoothstep(.45, 1.9, vP.y + (a - .5) * .7);
        float snow = smoothstep(.27, .45, hi * (.26 + gully * .66) + (n.y - .60) * .80 + (b - .5) * .30) * smoothstep(.38, .95, vP.y + (a - .5) * .35);
        vec3 rock = mix(vec3(.060,.057,.066), vec3(.20,.18,.18), b * .7 + a * .35); vec3 wood = mix(vec3(.014,.024,.016), vec3(.045,.055,.028), a); vec3 alb = mix(wood, rock, smoothstep(.28, .85, vP.y + (a - .5) * .5));
        alb = mix(alb, vec3(.80,.84,.92), snow); vec3 c = lit(alb, mix(m, n, snow * .55), vE.xy, .55 + .45 * smoothstep(-3., -7.5, vE.z)); c = airy(c, -vP.z, vP.y); gl_FragColor = vec4(c, 1.); }` })
  const tree = new T.ShaderMaterial({ uniforms: { night, grow }, side: T.DoubleSide,
    vertexShader: 'uniform float grow; varying vec3 vP, vN; varying float vS, vH; void main(){ vec4 p = instanceMatrix * vec4(position, 1.); p.y = p.y * grow; vP = p.xyz; vH = position.y; vS = fract(p.x * 17.3 + p.z * 5.1); vN = normalize(vec3(position.x, .12, position.z)); gl_Position = projectionMatrix * viewMatrix * p; }',
    fragmentShader: `precision highp float; varying vec3 vP, vN; varying float vS, vH; ${light} void main(){ vec3 c = lit(mix(vec3(.018,.032,.022), vec3(.055,.058,.026), vS * .8) * (.45 + .8 * vH), normalize(vN), vec2(.42, .5), .8); gl_FragColor = vec4(airy(c, -vP.z, vP.y), 1.); }` })
  function cone() { const g = [], tiers = small ? 3 : 4, sides = small ? 5 : 7; for (let t = 0; t < tiers; t++) { const y = t / tiers * .82 + .04, r = .19 * (1 - t / tiers) ** .8 + .02, top = Math.min(1, y + .46); for (let i = 0; i < sides; i++) { const a = i / sides * 6.2832 + t, b = (i + 1) / sides * 6.2832 + t; g.push(0, top, 0, Math.cos(a) * r, y, Math.sin(a) * r, Math.cos(b) * r, y, Math.sin(b) * r) } } const q = new T.BufferGeometry(); q.setAttribute('position', new T.Float32BufferAttribute(g, 3)); return q }
  function setLand({ pos, nor, ext, idx, trees }) {
    const g = new T.BufferGeometry(); g.setAttribute('position', new T.BufferAttribute(pos, 3)); g.setAttribute('normal', new T.BufferAttribute(nor, 3)); g.setAttribute('ext', new T.BufferAttribute(ext, 3)); g.setIndex(new T.BufferAttribute(idx, 1)); const m = new T.Mesh(g, land); m.frustumCulled = false; scene.add(m)
    const n = trees.length / 4, f = new T.InstancedMesh(cone(), tree, n), M = new T.Matrix4(); for (let i = 0; i < n; i++) { const s = trees[i * 4 + 3]; M.makeScale(s, s, s).setPosition(trees[i * 4], trees[i * 4 + 1] - .004, trees[i * 4 + 2]); f.setMatrixAt(i, M) } f.frustumCulled = false; scene.add(f); ready = true
  }
  let ready = false
  const u = { land: { value: rt[0].texture }, landN: { value: rt[1].texture }, airD: { value: air[0].texture }, airN: { value: air[1].texture }, reach, duo: { value: null }, asp: { value: 1 }, span: { value: .75 }, hy: { value: .36 }, night, time: { value: 0 }, pan: { value: 0 }, wet: { value: .1 }, show: { value: 0 }, px: { value: 1 } }
  const quad = new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ depthTest: false, depthWrite: false, uniforms: u,
    vertexShader: 'varying vec2 v; void main(){ v = uv; gl_Position = vec4(position.xy, 1., 1.); }',
    fragmentShader: `precision highp float; varying vec2 v; uniform sampler2D land, landN, airD, airN, duo; uniform vec2 reach; uniform float asp, span, hy, night, time, pan, wet, show, px; ${NOISE} ${FILM} ${AIR}
      vec3 sky(vec2 p, float stars){ vec2 q = vec2((p.x + sin(time * .012) * .05) / 2.6 + .5, max(p.y, 0.)); vec3 c = night > 0. ? mix(texture2D(airD, q).rgb, texture2D(airN, q).rgb, night) : texture2D(airD, q).rgb; float e = max(p.y, 0.);
        if (stars > 0. && night > .02) { float band = smoothstep(.01, .10, texture2D(airN, q).b); for (int i = 0; i < 2; i++) { float g = i == 0 ? 58. : 122.; vec2 s = p * g + 40., id = floor(s), f = fract(s) - .5; float k = h1(id + float(i) * 9.); vec2 o = (vec2(h1(id + 3.1), h1(id + 7.7)) - .5) * .7; float th = i == 0 ? .955 : .885 - band * .26; float b = step(th, k) * pow(h1(id + 1.7), i == 0 ? 3. : 2.); float d = length(f - o) / g / span / px; c += night * stars * b * smoothstep(1.35, .25, d) * (i == 0 ? 1.5 : .42) * (.72 + .28 * sin(time * (1. + k * 3.) + k * 60.)) * smoothstep(.0, .14, e) * mix(vec3(1.,.86,.74), vec3(.76,.86,1.), h1(id + 5.)); } }
        return c; }
      vec4 hills(vec2 p){ vec2 q = vec2(p.x / reach.x + .5, p.y / reach.y); q.x = clamp(q.x, .001, .999); if (q.y > 1.) return vec4(0.); return night <= 0. ? texture2D(land, q) : mix(texture2D(land, q), texture2D(landN, q), night); }
      void main(){ vec2 p = vec2((v.x - .5) * asp, v.y - hy) * span; vec3 c; vec3 haze = mix(HAZE_D, HAZE_N, night);
        if (p.y >= 0.) { vec4 m = hills(p); c = sky(vec2(p.x + pan, p.y), 1. - m.a); c = c * (1. - m.a) + m.rgb; float mist = fb3(vec2(p.x * 7. + time * .02, p.y * 60.)); c = mix(c, haze * .72, exp(-p.y * 42.) * (.35 + .5 * mist)); }
        else { float d = -p.y, far = .05 / d; vec2 w = vec2(p.x * far, far); float calm = fb3(vec2(p.x * 3., far * 2.) + 5.);
          float a = fb3(w * vec2(26., 60.) + vec2(time * .10, time * .5)) - .5, b = fb3(w * vec2(90., 210.) + vec2(-time * .3, time * .9)) - .5; float amp = (a * .11 + b * .045 * smoothstep(1.2, .1, far)) * smoothstep(0., .10, d) + a * .010; amp *= .55 + calm * .8;
          vec2 r = vec2(p.x + amp * .22, abs(d * .97 + amp * .85) + .001); vec4 m = hills(r); vec3 s = sky(vec2(r.x + pan, r.y), 0.); vec3 re = s * (1. - m.a) + m.rgb;
          float fr = mix(.46, .94, exp(-d * 5.5)); c = re * fr * mix(vec3(.86,.90,1.), vec3(1.), .4) + mix(vec3(.006,.016,.026), vec3(.001,.004,.010), night);
          if (show > 0.) { vec2 q = vec2(v.x + amp * .45 / asp, 2. * wet - v.y + amp * 1.5); if (q.y > 0. && q.y < 1. && v.y < wet + .02) { vec4 k = texture2D(duo, q) * .4 + texture2D(duo, q + vec2(.004, .010)) * .3 + texture2D(duo, q + vec2(-.004, -.010)) * .3; float f = show * .62 * smoothstep(wet + .02, wet - .02, v.y); c = mix(c, k.rgb / max(k.a, .001), k.a * f); } }
          c = mix(c, haze * .72, exp(-d * 46.) * .55); }
        c *= 1. - .30 * pow(length((v - .5) * vec2(1.05, .9)), 2.4); c = film(c * mix(1., 1.5, night)); c += (h1(v * 913. + fract(time)) - .5) * .012; gl_FragColor = vec4(c, 1.); }` }))
  quad.frustumCulled = false; const flat = new T.Scene(); flat.add(quad); const eye = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1)
  { const n = { value: 0 }, m = new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ depthTest: false, uniforms: { night: n }, vertexShader: 'varying vec2 v; void main(){ v = uv; gl_Position = vec4(position.xy, 1., 1.); }', fragmentShader: `precision highp float; varying vec2 v; uniform float night; const float time = 8.; ${NOISE}
      vec3 ramp(float e, vec3 a, vec3 b, vec3 c, vec3 d, vec3 f){ return e < .10 ? mix(a, b, e / .10) : e < .24 ? mix(b, c, (e - .10) / .14) : e < .46 ? mix(c, d, (e - .24) / .22) : mix(d, f, clamp((e - .46) / .45, 0., 1.)); }
      vec3 sky(vec2 p){ float e = max(p.y, 0.);
        vec3 day = ramp(e, vec3(1.10,.47,.24), vec3(.84,.33,.27), vec3(.36,.19,.32), vec3(.085,.105,.29), vec3(.018,.038,.150)), dark = ramp(e, vec3(.040,.085,.135), vec3(.020,.048,.092), vec3(.0095,.023,.053), vec3(.0045,.011,.030), vec3(.002,.005,.016));
        day += vec3(1.5,.62,.24) * exp(-length((p - vec2(-.42, .015)) * vec2(1.35, 3.6)) * 3.2) * .75;
        float r = 1. / (e + .16); vec2 q = vec2(p.x * r * .8 + time * .004, r * 1.35); float cl = smoothstep(.47, .80, fb(q * vec2(1.05, 1.7) + vec2(3.4, 1.) + .5 * fb3(q * 2.3))) * smoothstep(.02, .16, e) * smoothstep(.98, .5, e);
        day = mix(day, vec3(1.25,.40,.32) * (1.10 - e * 1.05), cl * .66); vec3 c = mix(day, dark, night);
        if (night > .02) { vec2 w = p - vec2(.02, .30); float t = w.x * .80 - w.y * .60, along = w.x * .60 + w.y * .80, n = fb(vec2(along * 5., t * 9.) + 11.); float band = exp(-t * t * 26.) * smoothstep(.02, .3, e); float rift = smoothstep(.40, .72, fb(vec2(along * 7. + 4., t * 17.)) ) * exp(-t * t * 130.);
          c += night * band * (smoothstep(.22, .85, n) * vec3(.085,.105,.20) + vec3(.09,.045,.05) * smoothstep(.55, .9, n)) * (1. - rift * .85);
          }
        return c; }
      void main(){ gl_FragColor = vec4(sky(vec2((v.x - .5) * 2.6, v.y)), 1.); }` })), q = new T.Scene(); m.frustumCulled = false; q.add(m); air.forEach((t, i) => { n.value = i; renderer.setRenderTarget(t); renderer.render(q, eye) }); renderer.setRenderTarget(null) }
  let last = ''
  return {
    setLand, get ready() { return ready }, u, night, grow,
    /** Draws the mountains for a view x wide and y high (in slopes) at a number of device pixels per slope. Only when something changed. */
    hills(x, y, px) {
      const done = grow.value === 1, key = [x, y, px, done].join(); if (key === last && done) return; last = key; reach.value.set(x, y)
      const lim = small ? 2048 : 3072, W = Math.min(lim, Math.round(x * px)), H = Math.min(lim, Math.round(y * px)), n = .05, was = night.value; camera.projectionMatrix.makePerspective(-x / 2 * n, x / 2 * n, y * n, 0, n, 40); camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert()
      for (const i of done ? [0, 1] : [0]) { if (rt[i].width !== W || rt[i].height !== H) rt[i].setSize(W, H); night.value = i; renderer.setRenderTarget(rt[i]); renderer.setClearColor(0, 0); renderer.clear(); if (ready) renderer.render(scene, camera) }
      renderer.setRenderTarget(null); night.value = was },
    draw() { renderer.render(flat, eye) },
  }
}
