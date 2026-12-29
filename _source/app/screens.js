// Draws the app's sample Mac and MacDeck's own screens. Used live on the page and for the rendered images.
import {
  Folder, House, PanelTop, FileText, CircleArrowDown, NotebookPen, AudioLines, ChevronRight, ChevronUp, Option, Command,
  ArrowBigUp, Keyboard, LayoutGrid, Sparkles, Wifi, BatteryMedium, Volume2, SkipBack, Pause, SkipForward, Play, Plus, Sun, Cast,
  PanelLeft, PanelRight, Square, AppWindow, SquareTerminal, Search, Layers, Camera, ClipboardCopy, ClipboardPaste, Coffee, Lock,
  Settings, Image as Picture, Film, X, Ellipsis, Upload, CirclePlay, Delete, CornerDownLeft, ArrowRightToLine, ChevronLeft, ChevronDown, Pencil
} from 'lucide'

const icons = { Folder, House, PanelTop, FileText, CircleArrowDown, NotebookPen, AudioLines, ChevronRight, ChevronUp, Option, Command, ArrowBigUp, Keyboard, LayoutGrid, Sparkles, Wifi, BatteryMedium, Volume2, SkipBack, Pause, SkipForward, Play, Plus, Sun, Cast, PanelLeft, PanelRight, Square, AppWindow, SquareTerminal, Search, Layers, Camera, ClipboardCopy, ClipboardPaste, Coffee, Lock, Settings, Picture, Film, X, Ellipsis, Upload, CirclePlay, Delete, CornerDownLeft, ArrowRightToLine, ChevronLeft, ChevronDown, Pencil }
const F = 'Inter, -apple-system, system-ui, sans-serif'
export const MAC = { w: 1512, h: 982 }

export function icon(c, name, x, y, size, color = '#fff', { width = 2, fill } = {}) {
  c.save(); c.translate(x - size / 2, y - size / 2); c.scale(size / 24, size / 24)
  c.strokeStyle = color; c.lineWidth = width; c.lineCap = c.lineJoin = 'round'
  for (const [tag, a] of icons[name]) {
    const p = new Path2D()
    if (tag === 'path') p.addPath(new Path2D(a.d))
    else if (tag === 'rect') p.roundRect(+a.x, +a.y, +a.width, +a.height, +(a.rx || 0))
    else if (tag === 'circle') p.arc(+a.cx, +a.cy, +a.r, 0, 7)
    else if (tag === 'line') { p.moveTo(+a.x1, +a.y1); p.lineTo(+a.x2, +a.y2) }
    else if (tag === 'polygon' || tag === 'polyline') { a.points.trim().split(/\s+/).map(s => s.split(',')).forEach(([X, Y], i) => i ? p.lineTo(+X, +Y) : p.moveTo(+X, +Y)); if (tag === 'polygon') p.closePath() }
    if (fill) { c.fillStyle = fill; c.fill(p) }
    c.stroke(p)
  }
  c.restore()
}
function text(c, s, x, y, size, { weight = 400, color = '#fff', align = 'left', font = F, spacing = '-0.01em' } = {}) {
  c.font = `${weight} ${size}px ${font}`; c.fillStyle = color; c.textAlign = align; c.textBaseline = 'top'; c.letterSpacing = spacing
  c.fillText(s, x, y); return c.measureText(s).width
}
function box(c, x, y, w, h, r, fill, stroke) {
  c.beginPath(); c.roundRect(x, y, w, h, r)
  if (fill) { c.fillStyle = fill; c.fill() }
  if (stroke) { c.strokeStyle = stroke; c.lineWidth = 1; c.stroke() }
}
function fade(c, x0, y0, x1, y1, colors) { const g = c.createLinearGradient(x0, y0, x1, y1); colors.forEach((k, i) => g.addColorStop(i / (colors.length - 1), k)); return g }
const hex = n => '#' + n.toString(16).padStart(6, '0')
const mix = (a, b, t) => { const p = i => Math.round((a >> i & 255) * (1 - t) + (b >> i & 255) * t); return `rgb(${p(16)},${p(8)},${p(0)})` }

export function wallpaper(c, w, h, dark = true) {
  c.save(); c.beginPath(); c.rect(0, 0, w, h); c.clip()
  c.fillStyle = fade(c, 0, 0, 0, h, (dark ? [0x0E1240, 0x3A2380, 0x9A3D86, 0xF08A5D] : [0x4E9BE6, 0x9CC8F2, 0xF6D9C4, 0xFBC58F]).map(hex)); c.fillRect(0, 0, w, h)
  const sx = w * .66, sy = h * .6, g = c.createRadialGradient(sx, sy, 0, sx, sy, h * .43)
  g.addColorStop(0, `rgba(255,255,255,${dark ? .55 : .85})`); g.addColorStop(1, 'rgba(255,255,255,0)'); c.fillStyle = g; c.fillRect(0, 0, w, h)
  const k = h / 982
  ;(dark ? [0x7A3383, 0x552A7C, 0x36206A, 0x1C1650, 0x0C0D33] : [0xE79C8F, 0xB98BB8, 0x7F86C9, 0x4F78BF, 0x2C5C9E]).forEach((color, i) => {
    const base = h * (.60 + i * .082)
    c.beginPath(); c.moveTo(0, h)
    for (let x = 0; x <= w + 3; x += 3) { const t = x / w * Math.PI; c.lineTo(x, base - Math.sin(t * (1.3 + i * .35) + i * 1.7) * (58 - i * 5) * k - Math.sin(t * (3.1 + i * .4) + i) * 16 * k) }
    c.lineTo(w, h); c.closePath(); c.fillStyle = fade(c, 0, base - 80 * k, 0, h, [mix(color, 0xffffff, dark ? .10 : .22), hex(color)]); c.fill()
  })
  c.restore()
}

export const sample = () => ({
  dark: true, volume: 60, playing: true, song: 0, played: 84, note: 'Weekend trip\n\n• Book the cabin\n• Send Maya the photos\n• Finish the slides on the train\n', log: 'Last login: today on ttys001\nsample@mac ~ % ',
  windows: [{ app: 'files', x: 96, y: 92, w: 700, h: 440 }, { app: 'music', x: 1010, y: 96, w: 400, h: 540 }, { app: 'notes', x: 380, y: 250, w: 720, h: 520 }],
})
const songs = [['Blue Hour', 'The Hinges', 214, [0x2F6FD0, 0x8A4FB0, 0xE08A5C]], ['Paper Boats', 'Marlow & June', 187, [0x0FA3A3, 0x2F6FD0, 0x1B2A6B]], ['Slow Light', 'Northwindow', 241, [0xF2994A, 0xD0609A, 0x5B2A86]]]
const apps = { files: ['Folder', 0x5AC8FA, 0x1D6FE0], notes: ['Pencil', 0xFFD75E, 0xF29B1D], music: ['AudioLines', 0xFF7EB3, 0xC13BCB], terminal: ['ChevronRight', 0x4A4F5C, 0x16181D] }
export const appNames = Object.keys(apps)
export function appIcon(c, app, x, y, s) {
  const [name, a, b] = apps[app]; box(c, x, y, s, s, s * .23, fade(c, 0, y, 0, y + s, [hex(a), hex(b)]))
  icon(c, name, x + s / 2, y + s / 2, s * .52, '#fff', { width: app === 'terminal' ? 2.8 : 2.2, fill: app === 'files' ? '#fff' : null })
}
export const dockAt = i => ({ x: (MAC.w - 62 * 4 - 14 * 3) / 2 + i * 76, y: MAC.h - 90, s: 62 })

/** The Mac's picture at 1512 x 982. */
export function desktop(c, S, papers = {}) {
  const D = S.dark, ink = D ? '242,242,246' : '28,28,34', INK = a => `rgba(${ink},${a})`, paper = D ? 0x1F2028 : 0xFBFBFD
  if (papers[D]) c.drawImage(papers[D], 0, 0, MAC.w, MAC.h); else wallpaper(c, MAC.w, MAC.h, D)
  const front = S.windows.at(-1)?.app
  for (const W of S.windows) {
    const f = W.app === front, { x, y, w, h } = W
    c.save(); c.shadowColor = `rgba(0,0,0,${f ? .5 : .32})`; const k = c.getTransform().a; c.shadowBlur = (f ? 54 : 26) * k; c.shadowOffsetY = (f ? 22 : 10) * k
    box(c, x, y, w, h, 18, W.app === 'terminal' ? '#101216' : hex(paper)); c.restore()
    c.save(); c.beginPath(); c.roundRect(x, y, w, h, 18); c.clip()
    if (W.app === 'files') {
      c.fillStyle = INK(.06); c.fillRect(x, y, 170, h)
      ;[['House', 'Home'], ['PanelTop', 'Desktop'], ['FileText', 'Documents'], ['CircleArrowDown', 'Downloads']].forEach(([i, t], n) => { icon(c, i, x + 30, y + 75 + n * 36, 17, '#3B8CFF'); text(c, t, x + 50, y + 67 + n * 36, 15, { color: INK(1) }) })
      text(c, 'Home', x + 194, y + 14, 16, { weight: 700, color: INK(1) })
      ;['Desktop', 'Documents', 'Downloads', 'Pictures'].forEach((t, n) => { const X = x + 248 + n * 124, Y = y + 118; c.fillStyle = '#3f97ee'; c.beginPath(); c.roundRect(X - 35, Y - 26, 30, 14, 5); c.fill(); box(c, X - 35, Y - 20, 70, 48, 7, fade(c, 0, Y - 20, 0, Y + 28, ['#7cc4ff', '#4da8ff'])); text(c, t, X, Y + 38, 14, { weight: 500, color: INK(1), align: 'center' }) })
    } else if (W.app === 'notes') {
      c.fillStyle = INK(.05); c.fillRect(x, y, 220, h)
      ;[[S.note.split('\n')[0].slice(0, 22) || 'New note', 'Now'], ['Slides', 'Yesterday'], ['Recipes', 'Monday']].forEach(([a, b], n) => { const Y = y + 58 + n * 66; if (!n) box(c, x + 12, Y, 196, 58, 12, `rgba(245,181,46,${D ? .32 : .42})`); text(c, a, x + 26, Y + 10, 15, { weight: 600, color: INK(1) }); text(c, b, x + 26, Y + 32, 13, { color: INK(.55) }) })
      let Y = y + 58; const lines = S.note.split('\n')
      lines.forEach((l, n) => { const last = n === lines.length - 1, wd = text(c, l, x + 250, Y, n ? 18 : 28, { weight: n ? 400 : 700, color: INK(1) }); if (last && f) { c.fillStyle = '#F5B52E'; c.fillRect(x + 251 + wd, Y, 2, n ? 21 : 32) } Y += n ? 28 : 42 })
    } else if (W.app === 'music') {
      const [t, a, len, col] = songs[S.song]; c.fillStyle = fade(c, 0, y, 0, y + h, [mix(col[2], paper, .55), hex(paper)]); c.fillRect(x, y, w, h)
      const s = Math.min(w - 100, h - 250), ax = x + (w - s) / 2, ay = y + 58
      c.save(); c.beginPath(); c.roundRect(ax, ay, s, s, 20); c.clip(); c.fillStyle = fade(c, 0, ay, 0, ay + s, col.map(hex)); c.fillRect(ax, ay, s, s)
      for (let i = 0; i < 5; i++) { c.fillStyle = 'rgba(255,255,255,.1)'; c.beginPath(); c.arc(ax + s * .7, ay + s * .78, s * (.62 - i * .11), 0, 7); c.fill() } c.restore()
      text(c, t, x + w / 2, ay + s + 20, 22, { weight: 700, color: INK(1), align: 'center' }); text(c, a, x + w / 2, ay + s + 50, 16, { color: INK(.55), align: 'center' })
      box(c, x + 40, y + h - 100, w - 80, 5, 2.5, INK(.18)); box(c, x + 40, y + h - 100, (w - 80) * S.played / len, 5, 2.5, INK(.8))
      ;['SkipBack', S.playing ? 'Pause' : 'Play', 'SkipForward'].forEach((n, i) => icon(c, n, x + w / 2 + (i - 1) * 84, y + h - 48, i === 1 ? 34 : 24, INK(1), { fill: INK(1), width: 1.5 }))
    } else {
      text(c, 'sample — zsh', x + w / 2, y + 14, 14, { weight: 600, color: '#bfbfbf', align: 'center' })
      ;(S.log + '▌').split('\n').slice(-18).forEach((l, n) => text(c, l, x + 20, y + 52 + n * 22, 15, { color: '#B9F5C8', font: 'ui-monospace, Menlo, monospace', spacing: '0' }))
    }
    ;['#FF5F57', '#FEBC2E', '#28C840'].forEach((k, i) => { c.fillStyle = f ? k : 'rgba(128,128,128,.5)'; c.beginPath(); c.arc(x + 22.5 + i * 21, y + 22.5, 6.5, 0, 7); c.fill() })
    c.restore(); box(c, x, y, w, h, 18, null, `rgba(255,255,255,${D ? .14 : .5})`)
  }
  c.fillStyle = `rgba(0,0,0,${D ? .28 : .16})`; c.fillRect(0, 0, MAC.w, 34)
  for (let i = 0; i < 6; i++) { c.fillStyle = '#fff'; c.beginPath(); c.arc(28 + Math.cos(i * 1.047) * 5.5, 17 + Math.sin(i * 1.047) * 5.500, 2, 0, 7); c.fill() } c.beginPath(); c.arc(28, 17, 2, 0, 7); c.fill()
  let mx = 52; [front ? front[0].toUpperCase() + front.slice(1) : 'Files', 'File', 'Edit', 'View', 'Window', 'Help'].forEach((t, i) => mx += text(c, t, mx, 9, 14, { weight: i ? 500 : 700 }) + 22)
  text(c, 'Tue Jun 9  9:41 AM', MAC.w - 20, 9, 14, { weight: 500, align: 'right' }); ['BatteryMedium', 'Wifi', 'Volume2'].forEach((n, i) => icon(c, n, MAC.w - 190 - i * 34, 17, 18))
  const d = dockAt(0); box(c, d.x - 13, d.y - 8, 290 + 26, 84, 26, `rgba(255,255,255,${D ? .17 : .38})`, 'rgba(255,255,255,.25)')
  appNames.forEach((a, i) => { const p = dockAt(i); appIcon(c, a, p.x, p.y, p.s); if (S.windows.some(w => w.app === a)) { c.fillStyle = 'rgba(255,255,255,.9)'; c.beginPath(); c.arc(p.x + 31, p.y + 67, 2, 0, 7); c.fill() } })
  if (S.pointer) arrow(c, S.pointer.x, S.pointer.y, 2)
}
export function arrow(c, x, y, s = 1) {
  c.save(); c.translate(x - 2 * s, y - 2 * s); c.scale(s, s); c.beginPath();[[2, 2], [2, 18.5], [6, 14.8], [8.7, 21], [11.6, 19.7], [9, 13.8], [14.4, 13.6]].forEach(([a, b], i) => i ? c.lineTo(a, b) : c.moveTo(a, b)); c.closePath()
  c.lineJoin = 'round'; c.lineWidth = 2.4; c.strokeStyle = '#fff'; c.stroke(); c.fillStyle = '#000'; c.fill(); c.restore()
}

/** The glow behind the controls. It continues the Mac's colors and falls into black. */
export function glow(c, w, h, from = 0) {
  c.fillStyle = '#08080f'; c.fillRect(0, 0, w, h)
  const y = from; c.save(); c.filter = 'none'
  ;[[.02, 0x2b4be0, .95], [.34, 0x7a3fe0, .9], [.66, 0xd8508f, .9], [1, 0xf08a4a, .95]].forEach(([p, k, a]) => { const g = c.createRadialGradient(w * p, y, 0, w * p, y, w * .62); g.addColorStop(0, mix(k, k, 0).replace('rgb', 'rgba').replace(')', `,${a})`)); g.addColorStop(1, mix(k, k, 0).replace('rgb', 'rgba').replace(')', ',0)')); c.fillStyle = g; c.fillRect(0, 0, w, h) })
  c.fillStyle = fade(c, 0, y, 0, h, ['rgba(8,8,15,0)', 'rgba(8,8,15,.55)', 'rgba(8,8,15,.97)']); c.fillRect(0, y, w, h - y); c.restore()
}
export function light(c, x, y, w) {
  c.save(); c.shadowColor = '#fff'; c.shadowBlur = 26 * c.getTransform().a; for (let i = 0; i < 3; i++) box(c, x, y, w, 3, 1.5, '#fff'); c.restore()
}
const glass = (c, x, y, w, h, r) => { box(c, x, y, w, h, r, fade(c, 0, y, 0, y + h, ['rgba(255,255,255,.17)', 'rgba(255,255,255,.07)'])); c.beginPath(); c.roundRect(x + .6, y + .6, w - 1.2, h - 1.2, r); c.lineWidth = 1.2; c.strokeStyle = fade(c, 0, y, 0, y + h, ['rgba(255,255,255,.62)', 'rgba(255,255,255,.14)', 'rgba(255,255,255,.3)']); c.stroke() }
export function strip(c, x, y, w, h = 54, on) {
  glass(c, x, y, w, h, h / 2); const m = y + h / 2
  text(c, 'esc', x + 24, m - 10, 18, { weight: 500 });['ChevronUp', 'Option', 'Command', 'ArrowBigUp'].forEach((n, i) => icon(c, n, x + 90 + i * Math.min(52, w * .1), m, 21))
  ;['Sparkles', 'Keyboard', 'LayoutGrid'].forEach((n, i) => { const X = x + w - 34 - (2 - i) * Math.min(56, w * .12); if (on === n) { box(c, X - 24, y + 6, 48, h - 12, 99, '#fff') } icon(c, n, X, m, 22, on === n ? '#0a0b1c' : '#fff') })
}
export function pad(c, x, y, w, h, r = 34) { glass(c, x, y, w, h, r) }
function mac(c, S, x, y, w, shot) { c.save(); c.beginPath(); c.rect(x, y, w, w * MAC.h / MAC.w); c.clip(); if (shot) c.drawImage(shot, x, y, w, w * MAC.h / MAC.w); else { c.translate(x, y); c.scale(w / MAC.w, w / MAC.w); desktop(c, S) } c.restore() }
function clock(c, x, y, size = 17) { text(c, '9:41', x, y, size, { weight: 600 }) }

/** Half open, 939 x 1335: the Mac above the fold, the deck below. */
export const LAPTOP = { w: 939, h: 1335, mac: { x: 0, y: 40, w: 939 }, pad: { x: 16, y: 748, w: 907, h: 560 } }
export function duoLaptop(c, S, { keys = false, shot } = {}) {
  const { w, h } = LAPTOP; glow(c, w, h, h / 2 - 20); c.fillStyle = '#0a0b22'; c.fillRect(0, 0, w, 60); mac(c, S, 0, LAPTOP.mac.y, w, shot); light(c, 70, h / 2 - 1, w - 140)
  strip(c, 16, h / 2 + 16, w - 32, 54, keys ? 'Keyboard' : null)
  if (!keys) return pad(c, LAPTOP.pad.x, LAPTOP.pad.y, LAPTOP.pad.w, LAPTOP.pad.h)
  keyboard(c, 16, 750, w - 32, 556)
}
function keyboard(c, x, y, w, h) {
  glass(c, x, y, w, h, 34); const g = 8, X = x + 11, W = w - 22, H = (h - 22 - g * 4) / 5
  const rows = [
    ['~`', '!1', '@2', '#3', '$4', '%5', '^6', '&7', '*8', '(9', ')0', '_-', '+=', ['Delete', 1.5]],
    [['ArrowRightToLine', 1.5], ...'QWERTYUIOP', '{[', '}]', '|\\'], [['esc', 1.75], ...'ASDFGHJKL', ':;', '"\'', ['CornerDownLeft', 1.75]],
    [['ArrowBigUp', 2.3], ...'ZXCVBNM', '<,', '>.', '?/', ['ChevronUp', 1], ['X', 1.2]], [['fn', 1.05], ['ChevronUp', 1.05], ['Option', 1.05], ['Command', 1.4], [' ', 5.2], ['Command', 1.4], ['ChevronLeft', 1], ['ChevronDown', 1], ['ChevronRight', 1]]]
  rows.forEach((r, n) => { const u = r.reduce((a, k) => a + (Array.isArray(k) ? k[1] : 1), 0), U = (W - g * (r.length - 1)) / u; let kx = X; const ky = y + 11 + n * (H + g)
    for (const k of r) { const s = Array.isArray(k), kw = (s ? k[1] : 1) * U, m = kx + kw / 2, l = s ? k[0] : k; box(c, kx, ky, kw, H, 13, fade(c, 0, ky, 0, ky + H, ['rgba(255,255,255,.2)', 'rgba(255,255,255,.1)']), 'rgba(255,255,255,.3)')
      if (icons[l] && l.length > 1 || s && l === 'X') icon(c, l, m, ky + H / 2, 23); else if (l === ' ') box(c, m - 24, ky + H / 2 - 2, 48, 4, 2, 'rgba(255,255,255,.5)'); else if (!s && l.length === 2) { text(c, l[0], m, ky + 20, 19, { align: 'center', color: 'rgba(255,255,255,.6)' }); text(c, l[1], m, ky + 48, 21, { weight: 500, align: 'center' }) } else text(c, l, m, ky + H / 2 - (s ? 11 : 14), s ? 18 : 25, { weight: 500, align: 'center' })
      kx += kw + g } })
}
/** Open flat, 1335 x 939. */
export function duoOpen(c, S, { shot } = {}) { const w = 1335, h = 939; c.fillStyle = '#05050b'; c.fillRect(0, 0, w, h); const H = w * MAC.h / MAC.w, y = (h - H) / 2; mac(c, S, 0, y, w, shot); box(c, w / 2 - 34, h - 16, 68, 4, 2, '#fff') }
/** Closed, 466 x 678. The camera sits top right. */
export const CLOSED = { w: 466, h: 678, mac: { x: 0, y: 72, w: 466 }, pad: { x: 10, y: 448, w: 446, h: 214 } }
export function duoClosed(c, S, { shot } = {}) {
  const { w, h } = CLOSED; glow(c, w, h, 380); c.fillStyle = '#0a0b22'; c.fillRect(0, 0, w, 90); clock(c, 34, 28); icon(c, 'Wifi', 330, 38, 19); icon(c, 'BatteryMedium', 362, 38, 24)
  mac(c, S, 0, CLOSED.mac.y, w, shot); light(c, 40, 381, w - 80); strip(c, 10, 392, w - 20, 48); pad(c, CLOSED.pad.x, CLOSED.pad.y, CLOSED.pad.w, CLOSED.pad.h, 38); c.fillStyle = '#000'; c.beginPath(); c.arc(424, 38, 15, 0, 7); c.fill()
}
/** iPad, 1376 x 1032. */
export function ipad(c, S, { shot } = {}) { const w = 1376, h = 1032; c.fillStyle = '#05050b'; c.fillRect(0, 0, w, h); mac(c, S, 0, (h - w * MAC.h / MAC.w) / 2, w, shot); clock(c, 28, 26, 16); icon(c, 'Wifi', w - 74, 34, 18); icon(c, 'BatteryMedium', w - 42, 34, 22); box(c, w / 2 - 34, h - 24, 68, 4, 2, '#fff') }

const PH = { w: 440, h: 956 }
function phoneTop(c) { clock(c, 52, 24); icon(c, 'Wifi', 346, 33, 19); icon(c, 'BatteryMedium', 380, 33, 25); box(c, 158, 14, 124, 37, 19, '#000') }
/** iPhone with the controls open. */
export function phoneControls(c, S, { shot } = {}) {
  const { w, h } = PH; glow(c, w, h, 360); c.fillStyle = '#0a0b22'; c.fillRect(0, 0, w, 80); mac(c, S, 0, 66, w, shot); phoneTop(c); light(c, 40, 360, w - 80); strip(c, 10, 374, w - 20, 50, 'LayoutGrid')
  appNames.forEach((a, i) => appIcon(c, a, 22 + i * 64, 446, 50)); c.fillStyle = '#fff'; c.beginPath(); c.arc(22 + 64 + 25, 503, 2, 0, 7); c.fill(); box(c, 22 + 256, 446, 50, 50, 12, 'rgba(255,255,255,.12)'); icon(c, 'Plus', 303, 471, 22)
  let rx = 18; ['Yes, go ahead', 'Continue', 'Not yet'].forEach(t => { c.font = `500 15px ${F}`; const W = c.measureText(t).width + 30; box(c, rx, 522, W, 40, 20, 'rgba(255,255,255,.12)'); text(c, t, rx + 15, 533, 15, { weight: 500 }); rx += W + 8 })
  ;[['Volume2', S.volume / 100], ['Sun', .78]].forEach(([n, v], i) => { const X = 18 + i * 207; c.save(); c.beginPath(); c.roundRect(X, 578, 197, 52, 17); c.clip(); c.fillStyle = 'rgba(255,255,255,.12)'; c.fillRect(X, 578, 197, 52); c.fillStyle = 'rgba(255,255,255,.92)'; c.fillRect(X, 578, 197 * v, 52); icon(c, n, X + 27, 604, 20, '#0a0b1c'); c.restore() })
  ;['SkipBack', 'Play', 'SkipForward', 'Cast', 'PanelLeft', 'PanelRight', 'Square', 'AppWindow', 'Folder', 'SquareTerminal', 'Search', 'Layers', 'Camera', 'ClipboardCopy', 'ClipboardPaste', 'Coffee'].forEach((n, i) => { const X = 18 + (i % 4) * 103.5, Y = 640 + Math.floor(i / 4) * 62, on = n === 'Coffee' || n === 'Cast'; box(c, X, Y, 93.5, 52, 17, on ? '#fff' : 'rgba(255,255,255,.12)'); icon(c, n, X + 46.7, Y + 26, 21, on ? '#0a0b1c' : '#fff') })
  c.fillStyle = '#fff'; c.beginPath(); c.arc(26, 913, 4, 0, 7); c.fill(); text(c, 'Studio Mac', 40, 904, 15, { weight: 500 }); icon(c, 'Settings', 406, 912, 20); box(c, 150, 942, 140, 5, 3, '#fff')
}
function sheet(c, title, l, r) { const { w, h } = PH; c.fillStyle = '#14141f'; c.fillRect(0, 0, w, h); c.fillStyle = fade(c, 0, 0, 0, 420, ['rgba(74,60,190,.5)', 'rgba(20,20,31,0)']); c.fillRect(0, 0, w, 420); phoneTop(c); box(c, 18, 68, 44, 44, 22, 'rgba(255,255,255,.14)', 'rgba(255,255,255,.2)'); icon(c, l, 40, 90, 20); r.forEach((n, i) => { const X = w - 62 - i * 54; box(c, X, 68, 44, 44, 22, 'rgba(255,255,255,.14)', 'rgba(255,255,255,.2)'); icon(c, n, X + 22, 90, 20) }); text(c, title, 22, 132, 34, { weight: 700, spacing: '-0.03em' }) }
export function phoneFiles(c) {
  sheet(c, 'Documents', 'ChevronLeft', ['Ellipsis', 'Upload']); box(c, 18, 188, 404, 42, 21, 'rgba(255,255,255,.1)'); icon(c, 'Search', 40, 209, 17, 'rgba(255,255,255,.6)'); text(c, 'Search this folder', 58, 200, 16, { color: 'rgba(255,255,255,.55)' })
  ;[['Folder', 'Trip photos', '24 items', '#4DA8FF'], ['Folder', 'Invoices', '8 items', '#4DA8FF'], ['FileText', 'Slides for Tuesday.key', '18.2 MB, today', '#F2994A'], ['FileText', 'Cabin booking.pdf', '340 KB, today', '#FF6E6E'], ['Picture', 'Lake at sunrise.heic', '3.1 MB, yesterday', '#6FD08C'], ['Film', 'Trailer cut 2.mov', '212 MB, Sunday', '#C58BFF'], ['FileText', 'Budget.numbers', '96 KB, Sunday', '#6FD08C'], ['FileText', 'Letter to Sam.pages', '44 KB, Friday', '#F2994A'], ['Picture', 'Porch light.heic', '2.8 MB, Friday', '#6FD08C']].forEach(([i, a, b, k], n) => { const y = 250 + n * 72; box(c, 18, y + 6, 48, 48, 12, 'rgba(255,255,255,.08)'); icon(c, i, 42, y + 30, 26, k, { width: 1.8, fill: i === 'Folder' ? k : null }); text(c, a, 82, y + 11, 17, { weight: 500 }); text(c, b, 82, y + 34, 14, { color: 'rgba(255,255,255,.58)' }); icon(c, i === 'Folder' ? 'ChevronRight' : 'CircleArrowDown', 408, y + 30, 20, 'rgba(255,255,255,.45)'); c.fillStyle = 'rgba(255,255,255,.09)'; c.fillRect(82, y + 66, 358, 1) }); box(c, 150, 942, 140, 5, 3, '#fff')
}
export function phoneCommands(c) {
  sheet(c, 'Commands', 'X', ['Plus']); box(c, 18, 188, 404, 56, 18, 'rgba(255,255,255,.1)'); text(c, 'Type a command', 38, 206, 17, { color: 'rgba(255,255,255,.55)' }); icon(c, 'CirclePlay', 392, 216, 26); text(c, 'Saved', 34, 276, 15, { weight: 600, color: 'rgba(255,255,255,.6)' }); box(c, 18, 302, 404, 400, 22, 'rgba(255,255,255,.08)')
  ;[['Free space', 'df -h /'], ['What’s using power', 'top -l 1 -o cpu | head -20'], ['Update tools', 'brew upgrade'], ['Pull the project', 'cd ~/site && git pull'], ['Newest downloads', 'ls -t ~/Downloads | head']].forEach(([a, b], n) => { const y = 302 + n * 80; text(c, a, 38, y + 17, 17, { weight: 500 }); text(c, b, 38, y + 43, 14, { font: 'ui-monospace, Menlo, monospace', color: 'rgba(255,255,255,.6)', spacing: '0' }); icon(c, 'Play', 394, y + 40, 18, '#fff', { fill: '#fff' }); if (n) { c.fillStyle = 'rgba(255,255,255,.09)'; c.fillRect(38, y, 384, 1) } }); box(c, 150, 942, 140, 5, 3, '#fff')
}
export const SIZES = { duoLaptop: [939, 1335], duoKeys: [939, 1335], duoOpen: [1335, 939], duoClosed: [466, 678], ipad: [1376, 1032], phoneControls: [440, 956], phoneFiles: [440, 956], phoneCommands: [440, 956], desktop: [1512, 982] }
/** Any screen on its own canvas. */
export function render(name, scale, S = sample(), options = {}) {
  const [w, h] = SIZES[name], v = document.createElement('canvas'); v.width = Math.round(w * scale); v.height = Math.round(h * scale); const c = v.getContext('2d'); c.scale(scale, scale)
  ;({ duoLaptop, duoKeys: (c, S, o) => duoLaptop(c, S, { ...o, keys: true }), duoOpen, duoClosed, ipad, phoneControls, phoneFiles, phoneCommands, desktop: (c, S) => desktop(c, S) })[name](c, S, options); return v
}
