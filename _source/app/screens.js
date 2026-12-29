// Draws the app's sample Mac and MacDeck's own screens. Used live on the page and for the rendered images.
import {
  Folder, House, PanelTop, FileText, CircleArrowDown, NotebookPen, AudioLines, ChevronRight, ChevronUp, Option, Command,
  ArrowBigUp, Keyboard, LayoutGrid, Sparkles, Wifi, BatteryMedium, Volume2, SkipBack, Pause, SkipForward, Play, Plus, Sun, Cast,
  PanelLeft, PanelRight, Square, AppWindow, SquareTerminal, Search, Layers, Camera, ClipboardCopy, ClipboardPaste, Coffee, Lock,
  Settings, Image as Picture, Film, X, Ellipsis, Upload, CirclePlay, Delete, CornerDownLeft, ArrowRightToLine, ChevronLeft, ChevronDown, Pencil,
  Globe, Mail, CalendarDays, MessageCircle, Images, MapPin, Calculator, ListChecks, CodeXml, Presentation, Table, Clapperboard, CloudSun, SlidersHorizontal
} from 'lucide'

const icons = { Folder, House, PanelTop, FileText, CircleArrowDown, NotebookPen, AudioLines, ChevronRight, ChevronUp, Option, Command, ArrowBigUp, Keyboard, LayoutGrid, Sparkles, Wifi, BatteryMedium, Volume2, SkipBack, Pause, SkipForward, Play, Plus, Sun, Cast, PanelLeft, PanelRight, Square, AppWindow, SquareTerminal, Search, Layers, Camera, ClipboardCopy, ClipboardPaste, Coffee, Lock, Settings, Picture, Film, X, Ellipsis, Upload, CirclePlay, Delete, CornerDownLeft, ArrowRightToLine, ChevronLeft, ChevronDown, Pencil, Globe, Mail, CalendarDays, MessageCircle, Images, MapPin, Calculator, ListChecks, CodeXml, Presentation, Table, Clapperboard, CloudSun, SlidersHorizontal }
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
// The rest of a well-used Mac. The icons are our own.
Object.assign(apps, {
  browser: ['Globe', 0x5FD0E8, 0x2563D9], mail: ['Mail', 0x74B8FF, 0x2F5FE8], calendar: ['CalendarDays', 0xFF8A7A, 0xDB3B4B], messages: ['MessageCircle', 0x7BE38B, 0x1FA35A],
  photos: ['Images', 0xFFB45E, 0xE0528C], maps: ['MapPin', 0x8FD98A, 0x1F8E9E], calculator: ['Calculator', 0x8A8FA3, 0x3A3E4D], reminders: ['ListChecks', 0xB79BFF, 0x6A45D8],
  code: ['CodeXml', 0x4C6FFF, 0x1B2470], slides: ['Presentation', 0xFFA45C, 0xD9581F], tables: ['Table', 0x6FDCA5, 0x138A5E], videos: ['Clapperboard', 0xFF7A8A, 0x8E1F4F],
  weather: ['CloudSun', 0x7CC8FF, 0x3568D4], settings: ['SlidersHorizontal', 0xA9B0C4, 0x565C73],
})
export const allApps = Object.keys(apps).sort()
export const title = a => a[0].toUpperCase() + a.slice(1)
export function appIcon(c, app, x, y, s) {
  const [name, a, b] = apps[app]; box(c, x, y, s, s, s * .23, fade(c, 0, y, 0, y + s, [hex(a), hex(b)]))
  icon(c, name, x + s / 2, y + s / 2, s * .52, '#fff', { width: app === 'terminal' ? 2.8 : 2.2, fill: app === 'files' ? '#fff' : null })
}
export const dockAt = i => ({ x: (MAC.w - 62 * 4 - 14 * 3) / 2 + i * 76, y: MAC.h - 90, s: 62 })


// What the other apps show, from the top left of their window.
const dot = (c, x, y, r, k) => { c.fillStyle = k; c.beginPath(); c.arc(x, y, r, 0, 7); c.fill() }
const bar = (c, w, INK, t) => { c.fillStyle = INK(.05); c.fillRect(0, 0, w, 46); text(c, t, w / 2, 14, 15, { weight: 600, color: INK(.8), align: 'center' }) }
const hills = (c, x, y, w, h, k, r = 10) => { c.save(); c.beginPath(); c.roundRect(x, y, w, h, r); c.clip(); c.fillStyle = fade(c, 0, y, 0, y + h, k.slice(0, 2)); c.fillRect(x, y, w, h); dot(c, x + w * .7, y + h * .38, h * .1, 'rgba(255,255,255,.85)'); [[.62, .22, 2], [.76, .16, 3]].forEach(([b, a, n]) => { c.fillStyle = k[n]; c.beginPath(); c.moveTo(x, y + h); for (let i = 0; i <= 40; i++) c.lineTo(x + w * i / 40, y + h * (b - a * Math.sin(i / 40 * 5 + n * 2))); c.lineTo(x + w, y + h); c.fill() }); c.restore() }
const views = [['#5b8df0', '#f6c6a8', '#7a6fb8', '#2d3a78'], ['#f0a35b', '#ffe0a8', '#c96a5b', '#6a2d4a'], ['#69c7d8', '#e2f4e8', '#4f9f86', '#1f5a58'], ['#2b2f78', '#d06a9a', '#4a3a8c', '#171a4a'], ['#9fd0f5', '#fff0d8', '#8fb56a', '#48733c'], ['#e88a9a', '#ffd9c0', '#a85a8c', '#4a2d68']]
const inside = {
  browser(c, w, h, INK) { c.fillStyle = INK(.05); c.fillRect(0, 0, w, 54); box(c, 170, 12, w - 260, 31, 15.5, INK(.09)); icon(c, 'Lock', 192, 27, 13, INK(.6)); text(c, 'lakecabins.example', 206, 19, 14, { color: INK(.85) }); icon(c, 'ChevronLeft', 112, 27, 20, INK(.8)); icon(c, 'ChevronRight', 140, 27, 20, INK(.35)); hills(c, 0, 54, w, h * .48, views[0], 0); text(c, 'A quiet week by the lake', 44, 54 + h * .48 + 26, 32, { weight: 700, color: INK(1) }); text(c, 'Six cabins, one jetty and no reason to hurry.', 44, 54 + h * .48 + 70, 17, { color: INK(.65) }); box(c, 44, 54 + h * .48 + 108, 128, 42, 21, '#3B8CFF'); text(c, 'See dates', 108, 54 + h * .48 + 120, 16, { weight: 600, align: 'center' }) },
  mail(c, w, h, INK) { c.fillStyle = INK(.05); c.fillRect(0, 0, 270, h); [['Maya', 'Cabin keys', '9:32'], ['Sam', 'Slides, last version', '8:10'], ['Northwindow', 'Your tickets', 'Mon'], ['Studio', 'Invoice 214', 'Mon'], ['June', 'Dinner on Friday?', 'Sun']].forEach(([a, b, t], i) => { const y = 54 + i * 76; if (!i) box(c, 12, y, 246, 68, 12, '#2F6FE8'); if (i && i < 3) dot(c, 24, y + 22, 4, '#3B8CFF'); text(c, a, 36, y + 13, 16, { weight: 600, color: i ? INK(1) : '#fff' }); text(c, b, 36, y + 36, 14, { color: i ? INK(.6) : '#e3ecff' }); text(c, t, 246, y + 15, 12, { color: i ? INK(.5) : '#e3ecff', align: 'right' }) }); text(c, 'Cabin keys', 306, 58, 28, { weight: 700, color: INK(1) }); dot(c, 324, 126, 18, '#D0609A'); text(c, 'M', 324, 118, 16, { weight: 600, align: 'center' }); text(c, 'Maya', 354, 117, 16, { weight: 600, color: INK(1) }); ['Hi! The keys are in the blue box by the door.', 'The code is the same as last year.', '', 'Take the lake road, the view is worth it.'].forEach((l, i) => text(c, l, 306, 172 + i * 30, 17, { color: INK(.9) })) },
  calendar(c, w, h, INK) { text(c, 'June', 30, 56, 32, { weight: 700, color: INK(1) }); const W = (w - 60) / 7, H = (h - 160) / 5; ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].forEach((d, i) => text(c, d, 30 + W * (i + .5), 108, 13, { weight: 500, color: INK(.5), align: 'center' })); for (let i = 0; i < 30; i++) { const x = 30 + W * (i % 7), y = 134 + H * Math.floor(i / 7); box(c, x + 3, y + 3, W - 6, H - 6, 9, INK(.045)); if (i === 8) dot(c, x + 22, y + 21, 13, '#FF5A5F'); text(c, String(i + 1), x + 22, y + 13, 15, { weight: i === 8 ? 700 : 500, color: i === 8 ? '#fff' : INK(.8), align: 'center' }); const e = { 2: ['Dentist', '#3B8CFF'], 8: ['Slides', '#F2994A'], 11: ['Lake', '#33B679'], 12: ['Lake', '#33B679'], 13: ['Lake', '#33B679'], 18: ['Rent', '#8E6BFF'], 24: ['Maya', '#E0609A'] }[i]; if (e) { box(c, x + 8, y + H - 32, W - 16, 22, 6, e[1]); text(c, e[0], x + 15, y + H - 28, 13, { weight: 600 }) } } },
  messages(c, w, h, INK) { c.fillStyle = INK(.05); c.fillRect(0, 0, 210, h); [['Maya', 'See you there!', '#D0609A'], ['Sam', 'Got it, thanks', '#2F6FD0'], ['June', 'Friday works', '#33A06F'], ['Studio', 'All set', '#F2994A']].forEach(([a, b, k], i) => { const y = 54 + i * 70; if (!i) box(c, 10, y, 190, 62, 12, INK(.12)); dot(c, 42, y + 31, 19, k); text(c, a[0], 42, y + 22, 17, { weight: 600, align: 'center' }); text(c, a, 72, y + 12, 15, { weight: 600, color: INK(1) }); text(c, b, 72, y + 34, 13, { color: INK(.55) }) }); let y = 66; [['Did you find the keys?', 0], ['Yes, in the blue box', 1], ['The lake is so still this morning', 1], ['Send a photo!', 0], ['See you there!', 0]].forEach(([t, me]) => { c.font = `400 17px ${F}`; const W = c.measureText(t).width + 34, x = me ? w - 26 - W : 236; box(c, x, y, W, 42, 21, me ? '#2F8CFF' : INK(.13)); text(c, t, x + 17, y + 11, 17, { color: me ? '#fff' : INK(1) }); y += 54 }); box(c, 236, h - 56, w - 262, 38, 19, null, INK(.25)); text(c, 'Message', 254, h - 46, 15, { color: INK(.5) }) },
  photos(c, w, h, INK) { text(c, 'Lake', 30, 54, 28, { weight: 700, color: INK(1) }); const W = (w - 60 - 24) / 3, H = (h - 126) / 2; for (let i = 0; i < 6; i++) hills(c, 30 + (i % 3) * (W + 12), 100 + Math.floor(i / 3) * (H + 10), W, H, views[i], 12) },
  maps(c, w, h, INK, D) { c.fillStyle = D ? '#26352f' : '#dfeed8'; c.fillRect(0, 0, w, h); c.fillStyle = D ? '#254a78' : '#9fd0f5'; c.beginPath(); c.moveTo(w * .52, 0); c.bezierCurveTo(w * .4, h * .4, w * .85, h * .5, w * .66, h); c.lineTo(w, h); c.lineTo(w, 0); c.fill(); const road = (k, W) => { c.strokeStyle = k; c.lineWidth = W; c.lineCap = 'round'; c.beginPath(); c.moveTo(-10, h * .82); c.bezierCurveTo(w * .28, h * .7, w * .16, h * .3, w * .46, h * .34); c.stroke() }; c.strokeStyle = D ? '#3d4a4f' : '#fff'; c.lineWidth = 9; [[0, .25, .5, .1], [.1, 1, .34, 0], [0, .55, .55, .75]].forEach(([a, b, d, e]) => { c.beginPath(); c.moveTo(w * a, h * b); c.lineTo(w * d, h * e); c.stroke() }); road('#1f63d8', 15); road('#5fa8ff', 9); dot(c, w * .46, h * .34, 21, '#FF5A5F'); dot(c, w * .46, h * .34, 8, '#fff'); box(c, 26, 58, 230, 78, 16, D ? 'rgba(20,22,30,.85)' : 'rgba(255,255,255,.92)'); text(c, 'Lake road', 46, 74, 18, { weight: 700, color: INK(1) }); text(c, '2 hr 10 min', 46, 100, 16, { color: INK(.7) }) },
  calculator(c, w, h, INK) { text(c, '1,284', w - 28, 62, 58, { weight: 300, color: INK(1), align: 'right' }); const g = 10, W = (w - 40 - g * 3) / 4, H = (h - 164 - g * 4) / 5; ['AC', '±', '%', '÷', 7, 8, 9, '×', 4, 5, 6, '−', 1, 2, 3, '+', 0, '.', '⌫', '='].forEach((k, i) => { const x = 20 + (i % 4) * (W + g), y = 144 + Math.floor(i / 4) * (H + g); box(c, x, y, W, H, 16, i % 4 === 3 ? '#F2994A' : INK(i < 3 ? .24 : .12)); text(c, String(k), x + W / 2, y + H / 2 - 13, 24, { weight: 500, color: i % 4 === 3 ? '#fff' : INK(1), align: 'center' }) }) },
  reminders(c, w, h, INK) { text(c, 'Before the trip', 34, 58, 30, { weight: 700, color: '#A98BFF' }); [['Book the cabin', 1], ['Charge the camera', 1], ['Water the plants', 0], ['Pack a warm sweater', 0], ['Ask Sam to feed the cat', 0], ['Print the tickets', 0]].forEach(([t, on], i) => { const y = 122 + i * 52; c.beginPath(); c.arc(47, y + 11, 11, 0, 7); c.lineWidth = 2; c.strokeStyle = on ? '#A98BFF' : INK(.4); c.stroke(); if (on) dot(c, 47, y + 11, 7, '#A98BFF'); text(c, t, 74, y, 18, { color: INK(on ? .45 : 1) }); c.fillStyle = INK(.09); c.fillRect(74, y + 36, w - 104, 1) }) },
  code(c, w, h, INK, D) { bar(c, w, INK, 'lake.js'); const K = '#D58BFF', B = D ? '#7FB8FF' : '#2563D9', G = D ? '#9BE59B' : '#1d8a4a', N = INK(.95); [[['const ', K], ['lake', B], [' = ', N], ["'still'", G]], [], [['function ', K], ['ripple', B], ['(x, y) {', N]], [['  let ', K], ['size = ', N], ['1', '#F2994A']], [['  while ', K], ['(size < ', N], ['40', '#F2994A'], [') {', N]], [['    draw', B], ['(x, y, size)', N]], [['    size += ', N], ['2', '#F2994A']], [['  }', N]], [['}', N]], [], [['ripple', B], ['(', N], ['120', '#F2994A'], [', ', N], ['80', '#F2994A'], [')', N]]].forEach((l, i) => { const o = { font: 'ui-monospace, Menlo, monospace', spacing: '0' }, y = 72 + i * 31; text(c, String(i + 1), 44, y, 16, { ...o, color: INK(.35), align: 'right' }); let x = 66; l.forEach(([t, k]) => { x += text(c, t, x, y, 17, { ...o, color: k }) }) }) },
  slides(c, w, h, INK) { bar(c, w, INK, 'Slides for Tuesday'); c.fillStyle = INK(.05); c.fillRect(0, 46, 170, h); for (let i = 0; i < 4; i++) { hills(c, 20, 66 + i * 96, 130, 78, views[(i + 3) % 6], 8); if (!i) box(c, 17, 63, 136, 84, 10, null, '#F2994A') } const W = w - 230, H = W * .5625; hills(c, 200, 80, W, H, views[3], 14); text(c, 'Slow mornings', 240, 80 + H * .16, W * .085, { weight: 700, spacing: '-0.03em' }); text(c, 'What we learned by the lake', 240, 80 + H * .16 + W * .115, W * .034, { color: 'rgba(255,255,255,.85)' }) },
  tables(c, w, h, INK) { bar(c, w, INK, 'Budget'); const W = (w - 56) / 5, rows = [['', 'April', 'May', 'June', 'Total'], ['Cabin', 0, 0, 420, 420], ['Train', 64, 0, 128, 192], ['Food', 210, 236, 180, 626], ['Books', 18, 42, 24, 84], ['Total', 292, 278, 752, '1,322']]; rows.forEach((r, i) => r.forEach((v, j) => { const x = 28 + j * W, y = 70 + i * 40; c.fillStyle = !i ? '#1FA36F' : i === 5 ? INK(.13) : INK(i % 2 ? .04 : .08); c.fillRect(x, y, W - 1, 39); text(c, String(v), j ? x + W - 14 : x + 14, y + 11, 16, { weight: !i || i === 5 || !j ? 600 : 400, color: i ? INK(1) : '#fff', align: j ? 'right' : 'left' }) })); [.42, .4, 1].forEach((v, i) => { const H = (h - 370) * v; box(c, 60 + i * 110, h - 30 - H, 74, H, 8, ['#6FDCA5', '#3FB98A', '#138A5E'][i]) }) },
  videos(c, w, h) { c.fillStyle = '#050509'; c.fillRect(0, 0, w, h); hills(c, 0, 46, w, h - 46, views[5], 0); dot(c, w / 2, h / 2 + 10, 42, 'rgba(0,0,0,.45)'); icon(c, 'Pause', w / 2, h / 2 + 10, 40, '#fff', { fill: '#fff', width: 1 }); box(c, 30, h - 36, w - 60, 6, 3, 'rgba(255,255,255,.4)'); box(c, 30, h - 36, (w - 60) * .38, 6, 3, '#fff'); text(c, 'Trailer cut 2', w / 2, 14, 15, { weight: 600, align: 'center' }) },
  weather(c, w, h) { c.fillStyle = fade(c, 0, 0, 0, h, ['#2b62c8', '#6fb4ee', '#f3c9a6']); c.fillRect(0, 0, w, h); text(c, 'Lake', w / 2, 58, 26, { weight: 600, align: 'center' }); text(c, '64°', w / 2, 92, 96, { weight: 200, align: 'center' }); text(c, 'Clear until evening', w / 2, 204, 18, { weight: 500, align: 'center' }); box(c, 28, h - 150, w - 56, 120, 20, 'rgba(20,50,110,.38)'); [['Now', 'Sun', 64], ['11', 'Sun', 67], ['1', 'CloudSun', 70], ['3', 'CloudSun', 71], ['5', 'Sun', 69], ['7', 'Sun', 62]].forEach(([t, i, d], n) => { const x = 28 + (w - 56) * (n + .5) / 6; text(c, t, x, h - 136, 15, { weight: 500, align: 'center' }); icon(c, i, x, h - 92, 26); text(c, d + '°', x, h - 66, 17, { weight: 600, align: 'center' }) }) },
  settings(c, w, h, INK) { c.fillStyle = INK(.05); c.fillRect(0, 0, 210, h); ['General', 'Network', 'Sound', 'Displays', 'Privacy', 'Battery'].forEach((t, i) => { const y = 56 + i * 44; if (i === 3) box(c, 12, y, 186, 38, 10, '#2F6FE8'); box(c, 22, y + 7, 24, 24, 7, ['#8A8FA3', '#3B8CFF', '#E0528C', '#33A0E8', '#6A45D8', '#33A06F'][i]); text(c, t, 58, y + 10, 16, { color: i === 3 ? '#fff' : INK(1) }) }); text(c, 'Displays', 244, 58, 26, { weight: 700, color: INK(1) }); hills(c, 244, 108, 210, 132, views[3], 12); [['Brightness', .78], ['Night warmth', .35]].forEach(([t, v], i) => { const y = 270 + i * 62; text(c, t, 244, y, 16, { color: INK(1) }); box(c, 400, y + 7, w - 440, 6, 3, INK(.18)); box(c, 400, y + 7, (w - 440) * v, 6, 3, '#3B8CFF'); dot(c, 400 + (w - 440) * v, y + 10, 11, '#fff') }) },
}
/** Where each app opens. Everything stays above the Dock. */
export const places = { browser: [250, 84, 980, 760], mail: [300, 130, 880, 560], calendar: [330, 100, 860, 720], messages: [430, 190, 720, 480], photos: [300, 110, 900, 640], maps: [280, 100, 920, 680], calculator: [580, 170, 360, 540], reminders: [500, 180, 520, 480], code: [360, 130, 780, 560], slides: [250, 110, 1000, 640], tables: [340, 100, 820, 680], videos: [230, 90, 1040, 720], weather: [420, 130, 680, 560], settings: [420, 170, 700, 460], files: [390, 200, 720, 440], notes: [390, 180, 740, 520], music: [560, 130, 400, 560], terminal: [400, 210, 740, 440] }
export function drawWindow(c, S, W, f) {
    const D = S.dark, ink = D ? '242,242,246' : '28,28,34', INK = a => `rgba(${ink},${a})`, paper = D ? 0x1F2028 : 0xFBFBFD
    const { x, y, w, h } = W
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
    } else if (inside[W.app]) {
      c.save(); c.translate(x, y); inside[W.app](c, w, h, INK, D, W.app); c.restore()
    } else {
      text(c, 'sample — zsh', x + w / 2, y + 14, 14, { weight: 600, color: '#bfbfbf', align: 'center' })
      ;(S.log + '▌').split('\n').slice(-18).forEach((l, n) => text(c, l, x + 20, y + 52 + n * 22, 15, { color: '#B9F5C8', font: 'ui-monospace, Menlo, monospace', spacing: '0' }))
    }
    ;['#FF5F57', '#FEBC2E', '#28C840'].forEach((k, i) => { c.fillStyle = f ? k : 'rgba(128,128,128,.5)'; c.beginPath(); c.arc(x + 22.5 + i * 21, y + 22.5, 6.5, 0, 7); c.fill() })
    c.restore(); box(c, x, y, w, h, 18, null, `rgba(255,255,255,${D ? .14 : .5})`)
}
/** The Mac's picture at 1512 x 982. */
export function desktop(c, S, papers = {}) {
  const D = S.dark, ink = D ? '242,242,246' : '28,28,34', INK = a => `rgba(${ink},${a})`, paper = D ? 0x1F2028 : 0xFBFBFD
  if (papers[D]) c.drawImage(papers[D], 0, 0, MAC.w, MAC.h); else wallpaper(c, MAC.w, MAC.h, D)
  const front = S.front || S.windows.at(-1)?.app
  for (const W of S.windows) drawWindow(c, S, W, W.app === front)
  c.fillStyle = `rgba(0,0,0,${D ? .28 : .16})`; c.fillRect(0, 0, MAC.w, 34)
  for (let i = 0; i < 6; i++) { c.fillStyle = '#fff'; c.beginPath(); c.arc(28 + Math.cos(i * 1.047) * 5.5, 17 + Math.sin(i * 1.047) * 5.500, 2, 0, 7); c.fill() } c.beginPath(); c.arc(28, 17, 2, 0, 7); c.fill()
  let mx = 52; [title(front || 'files'), 'File', 'Edit', 'View', 'Window', 'Help'].forEach((t, i) => mx += text(c, t, mx, 9, 14, { weight: i ? 500 : 700 }) + 22)
  text(c, 'Tue Jun 9  9:41 AM', MAC.w - 20, 9, 14, { weight: 500, align: 'right' }); ['BatteryMedium', 'Wifi', 'Volume2'].forEach((n, i) => icon(c, n, MAC.w - 190 - i * 34, 17, 18))
  const dock = S.dock || appNames, wide = dock.length * 76 - 14, left = (MAC.w - wide) / 2, top = MAC.h - 90; box(c, left - 13, top - 8, wide + 26, 84, 26, `rgba(255,255,255,${D ? .17 : .38})`, 'rgba(255,255,255,.25)')
  dock.forEach((a, i) => { const X = left + i * 76; appIcon(c, a, X, top, 62); if (S.dock || S.windows.some(w => w.app === a)) { c.fillStyle = 'rgba(255,255,255,.9)'; c.beginPath(); c.arc(X + 31, top + 67, 2, 0, 7); c.fill() } })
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
/** Below the fold with the Mac's controls open, 626 x 445 points. The row of running apps goes on top at 18, 68. */
export function deckPanel(c, S) {
  const w = 626, h = 445; c.save(); c.translate(0, -445); glow(c, w, 890, 432); c.restore(); strip(c, 10, 6, w - 20, 40, 'LayoutGrid'); glass(c, 10, 54, w - 20, h - 64, 28)
  c.save(); c.beginPath(); c.roundRect(10, 54, w - 20, h - 64, 28); c.clip()
  let rx = 28; ['Yes, go ahead', 'Continue', 'Not yet'].forEach(t => { c.font = `500 15px ${F}`; const W = c.measureText(t).width + 30; box(c, rx, 141, W, 40, 20, 'rgba(255,255,255,.12)'); text(c, t, rx + 15, 152, 15, { weight: 500 }); rx += W + 8 })
  ;[['Volume2', S.volume / 100], ['Sun', .78]].forEach(([n, v], i) => { const X = 28 + i * 290; c.save(); c.beginPath(); c.roundRect(X, 195, 280, 52, 17); c.clip(); c.fillStyle = 'rgba(255,255,255,.12)'; c.fillRect(X, 195, 280, 52); c.fillStyle = 'rgba(255,255,255,.92)'; c.fillRect(X, 195, 280 * v, 52); icon(c, n, X + 27, 221, 20, '#0a0b1c'); c.restore() })
  ;['SkipBack', 'Play', 'SkipForward', 'Cast', 'PanelLeft', 'PanelRight', 'Square', 'AppWindow', 'Folder', 'SquareTerminal', 'Search', 'Layers'].forEach((n, i) => { const X = 28 + (i % 4) * 145, Y = 261 + Math.floor(i / 4) * 62, on = n === 'Cast'; box(c, X, Y, 135, 52, 17, on ? '#fff' : 'rgba(255,255,255,.12)'); icon(c, n, X + 67.5, Y + 26, 21, on ? '#0a0b1c' : '#fff') })
  c.restore()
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
