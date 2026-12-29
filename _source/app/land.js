// Grows the mountains: land rises, rivers cut it, snow gathers in the gullies. Runs in a worker while the page opens.
const X0 = -11, X1 = 11, Y0 = 2.2, Y1 = 18.7
let seed = 11; const rnd = () => { seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 }
const P = new Uint8Array(512), GX = new Float32Array(256), GY = new Float32Array(256)
for (let i = 0; i < 256; i++) { P[i] = i; const a = rnd() * 6.2832; GX[i] = Math.cos(a); GY[i] = Math.sin(a) }
for (let i = 255; i > 0; i--) { const j = rnd() * (i + 1) | 0, t = P[i]; P[i] = P[j]; P[j] = t } for (let i = 0; i < 256; i++) P[i + 256] = P[i]
const noise = (x, y) => {
  const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi, a = xi & 255, b = yi & 255, u = fx * fx * fx * (fx * (fx * 6 - 15) + 10), v = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
  const g = (i, j, dx, dy) => { const q = P[P[a + i & 255] + (b + j & 255)]; return GX[q] * dx + GY[q] * dy }
  const n0 = g(0, 0, fx, fy), n1 = g(1, 0, fx - 1, fy), n2 = g(0, 1, fx, fy - 1), n3 = g(1, 1, fx - 1, fy - 1), p = n0 + u * (n1 - n0); return p + v * (n2 + u * (n3 - n2) - p)
}
const fbm = (x, y, o) => { let s = 0, a = 1, f = 1; for (let i = 0; i < o; i++) { s += a * noise(x * f + i * 17.3, y * f - i * 9.1); a *= .5; f *= 2.03 } return s }
const ridged = (x, y, o) => { let s = 0, a = .55, f = 1, w = 1; for (let i = 0; i < o; i++) { let n = Math.max(0, 1 - Math.abs(noise(x * f + i * 31.7, y * f + i * 11.9)) * 1.55); n = n * n * w; w = Math.min(1, n * 1.9); s += n * a; a *= .5; f *= 2.07 } return s }
const clamp = (x, a = 0, b = 1) => x < a ? a : x > b ? b : x, step = (a, b, x) => { x = clamp((x - a) / (b - a)); return x * x * (3 - 2 * x) }

function carve(nx, ny, steps) {
  const N = nx * ny, dx = (X1 - X0) / nx, U = new Float32Array(N), Q = new Float32Array(N), h = new Float64Array(N), A = new Float64Array(N), to = new Int32Array(N), far = new Float32Array(N), head = new Int32Array(N), next = new Int32Array(N), order = new Int32Array(N)
  const hill = (x, y, cx, cy, sx, sy) => Math.exp(-(((x - cx) / sx) ** 2 + ((y - cy) / sy) ** 2))
  for (let j = 0, i = 0; j < ny; j++) for (let k = 0; k < nx; k++, i++) {
    const x = X0 + k * dx, y = Y0 + j * (Y1 - Y0) / ny
    const env = .30 + 1.75 * hill(x, y, 1.5, 11.2, 1.9, 2.4) + 1.0 * hill(x, y, -3.6, 12.6, 2.2, 2.4) + .85 * hill(x, y, 5.9, 12.3, 2, 2.5) + 1.0 * hill(x, y, -8.8, 8, 2.7, 3.6) + 1.05 * hill(x, y, 9.2, 7.4, 2.7, 3.4)
    const shore = Math.max(Math.abs(x - .2) - 2.5 - .16 * (y - 2) - 1.2 * fbm(x * .5 + 3, y * .6, 4), y - 6.3 - 1.1 * fbm(x * .55, y * .3 + 4, 4))
    U[i] = shore > 0 ? Math.max(.0006, env * (.75 + .5 * fbm(x * .5, y * .5, 3)) * clamp(shore / 1.6 + .1) * .026) : 0; Q[i] = clamp(fbm(x * 2.2 + 7, y * 2.2, 5) * 1.3, -1, 1); h[i] = Q[i] * .05
  }
  const off = [1, -1, nx, -nx, nx + 1, 1 - nx, nx - 1, -nx - 1], L = [1, 1, 1, 1, Math.SQRT2, Math.SQRT2, Math.SQRT2, Math.SQRT2].map(v => v * dx), dt = 260 / steps
  for (let t = 0; t < steps; t++) {
    head.fill(-1)
    for (let i = 0; i < N; i++) { to[i] = i; const x = i % nx, y = i / nx | 0; if (U[i] <= 0 || !x || !y || x === nx - 1 || y === ny - 1) continue; let b = 0; for (let k = 0; k < 8; k++) { const j = i + off[k], s = (h[i] - h[j]) / L[k] * (1 + .25 * Q[j]); if (s > b) { b = s; to[i] = j; far[i] = L[k] } } }
    for (let i = 0; i < N; i++) if (to[i] !== i) { next[i] = head[to[i]]; head[to[i]] = i }
    let n = 0; for (let i = 0; i < N; i++) if (to[i] === i) { let a = n; order[n++] = i; while (a < n) for (let e = head[order[a++]]; e >= 0; e = next[e]) order[n++] = e }
    A.fill(dx * dx); for (let k = n - 1; k >= 0; k--) { const q = order[k]; if (to[q] !== q) A[to[q]] += A[q] }
    for (let k = 0; k < n; k++) { const i = order[k]; if (U[i] <= 0) { h[i] = 0; continue } h[i] += U[i] * dt; if (to[i] === i) continue; const F = .05 * (1 + .7 * Q[i]) * dt * Math.pow(A[i], .45) / far[i], r = h[to[i]]; h[i] = Math.min((h[i] + F * r) / (1 + F), r + far[i] * (1.2 + .5 * Q[i])) }
  }
  return { h, A, U }
}

onmessage = ({ data: { small } }) => {
  const nx = small ? 288 : 416, ny = nx * 3 / 4, { h, A, U } = carve(nx, ny, small ? 110 : 150), up = 2, NX = nx * up, NY = ny * up, N = NX * NY
  let top = 0; for (const v of h) if (v > top) top = v
  const Z = new Float32Array(N), G = new Float32Array(N), cell = (X1 - X0) / NX, kx = 1 / up
  const get = (a, x, y) => { x = clamp(x, 0, nx - 1.001); y = clamp(y, 0, ny - 1.001); const i = x | 0, j = y | 0; let u = x - i, v = y - j; u = u * u * (3 - 2 * u) * .4 + u * .6; v = v * v * (3 - 2 * v) * .4 + v * .6; const q = j * nx + i; return (a[q] * (1 - u) + a[q + 1] * u) * (1 - v) + (a[q + nx] * (1 - u) + a[q + nx + 1] * u) * v }
  const wet = A.map(v => Math.log(v))
  for (let j = 0, i = 0; j < NY; j++) for (let k = 0; k < NX; k++, i++) {
    const x = X0 + k * cell, y = Y0 + j * (Y1 - Y0) / NY; if (Math.abs(x) > y * .95 + 1.2) { Z[i] = -.03; continue }
    let z = get(h, k * kx, j * kx) / top; const land = get(U, k * kx, j * kx) > 0
    z *= 3.15; if (land) { const b = clamp(z * 2.2); z += (.075 * (ridged(x * 2.7, y * 2.7, 5) - .42) + .030 * fbm(x * 9, y * 9, 3)) * b; z *= 1.1 + .24 * Math.min(z, 2.6) } else z = -.03
    Z[i] = z; G[i] = get(wet, k * kx, j * kx)
  }
  const pos = new Float32Array(N * 3), nor = new Float32Array(N * 3), ext = new Float32Array(N * 3), sy = (Y1 - Y0) / NY
  // Morning sun from the left behind us, the moon from the upper right.
  const beam = (i0, j0, z, dx, dy, dz, soft) => { let s = 1; for (let t = 1.5; t < 150; t *= 1.09, t += .6) { const x = i0 + dx * t, y = j0 + dy * t; if (x < 0 || y < 0 || x >= NX || y >= NY) break; const g = z + dz * t * cell - Z[(y | 0) * NX + (x | 0)]; s = Math.min(s, .5 + g / (t * cell) * soft); if (s <= 0) return 0 } return clamp(s) }
  for (let j = 0, i = 0; j < NY; j++) for (let k = 0; k < NX; k++, i++) {
    const a = Z[k ? i - 1 : i], b = Z[k < NX - 1 ? i + 1 : i], c = Z[j ? i - NX : i], d = Z[j < NY - 1 ? i + NX : i]; let x = (a - b) / (2 * cell), y = (c - d) / (2 * sy), l = 1 / Math.hypot(x, y, 1)
    pos[i * 3] = X0 + k * cell; pos[i * 3 + 1] = Z[i]; pos[i * 3 + 2] = -(Y0 + j * sy); nor[i * 3] = x * l; nor[i * 3 + 1] = l; nor[i * 3 + 2] = -y * l
    if (Z[i] > 0) { ext[i * 3] = beam(k, j, Z[i] + .01, -.80, -.48, .20, 9); ext[i * 3 + 1] = beam(k, j, Z[i] + .01, .62, -.52, .62, 7); ext[i * 3 + 2] = G[i] }
  }
  // Keep the faces a visitor at the lake can see.
  const idx = []; for (let j = 0; j < NY - 1; j++) for (let k = 0; k < NX - 1; k++) { const i = j * NX + k; if (Math.max(Z[i], Z[i + 1], Z[i + NX], Z[i + NX + 1]) <= 0) continue; const x = X0 + k * cell, y = Y0 + j * sy; if (Math.abs(x) > y * .95 + 1) continue; if (nor[i * 3] * -x + nor[i * 3 + 1] * (.1 - Z[i]) + nor[i * 3 + 2] * y < -.12 * y) continue; idx.push(i, i + 1, i + NX + 1, i, i + NX + 1, i + NX) }
  // Spruce on the lower slopes.
  const trees = [], want = small ? 5200 : 11000; for (let n = 0; n < want * 14 && trees.length < want * 4; n++) { const y = Y0 + 9 * rnd() ** 1.7, x = (rnd() * 2 - 1) * (y * .8 + .6), i = (((y - Y0) / sy) | 0) * NX + ((x - X0) / cell | 0), z = Z[i]; if (!(z > .006) || nor[i * 3 + 1] < .52) continue; const p = fbm(x * 1.5, y * 1.5, 3); if (z > .5 + p * .5 || rnd() > .75 - z * .7 + p) continue; trees.push(x, z, -y, (.050 + .055 * rnd()) * (1 - .4 * clamp(z / .6))) }
  const out = { pos, nor, ext, idx: new Uint32Array(idx), trees: new Float32Array(trees) }; postMessage(out, Object.values(out).map(v => v.buffer))
}
