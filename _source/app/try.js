// A sample Mac and a phone that controls it, both drawn from the same state.
import { desktop, wallpaper, arrow, MAC, sample, dockAt, appNames, appIcon } from './screens.js'
export function startTry(root, quiet) {
  const big = root.querySelector('.mac canvas'), little = root.querySelector('.phone canvas'), pad = root.querySelector('.pad'), glow = pad.querySelector('i'), S = sample(), at = { x: 760, y: 560 }
  const field = root.querySelector('input'), dpr = Math.min(2, devicePixelRatio || 1), scale = innerWidth < 820 ? 1 : 1.6, sheet = document.createElement('canvas'), papers = {}
  sheet.width = MAC.w * scale; sheet.height = MAC.h * scale
  for (const d of [true, false]) { const v = document.createElement('canvas'); v.width = MAC.w; v.height = MAC.h; wallpaper(v.getContext('2d'), MAC.w, MAC.h, d); papers[d] = v }
  let dirty = true, moved = true, seen = false, touched = false, drag = null
  const c = sheet.getContext('2d')
  const size = v => { const w = Math.round(v.clientWidth * dpr); if (w && v.width !== w) { v.width = w; v.height = Math.round(w * MAC.h / MAC.w); moved = true } }
  function frame() {
    if (seen && (dirty || moved)) {
      if (dirty) { c.setTransform(scale, 0, 0, scale, 0, 0); desktop(c, S, papers) }
      for (const v of [big, little]) { size(v); const g = v.getContext('2d'), k = v.width / MAC.w; g.setTransform(1, 0, 0, 1, 0, 0); g.imageSmoothingQuality = 'high'; g.drawImage(sheet, 0, 0, v.width, v.height); g.setTransform(k, 0, 0, k, 0, 0); arrow(g, at.x, at.y, v === big ? 1.7 : 2.6) }
      dirty = moved = false
    }
    if (seen && !touched && !quiet) { const t = performance.now() / 1000; at.x = 760 + Math.sin(t * .8) * 330; at.y = 500 + Math.sin(t * 1.25) * 170; glow.style.cssText = `opacity:.8;left:${50 + Math.sin(t * .8) * 34}%;top:${50 + Math.sin(t * 1.25) * 30}%`; moved = true }
    requestAnimationFrame(frame)
  }
  const front = app => { const w = S.windows.find(w => w.app === app) || { app, x: 300, y: 190, w: 800, h: 500 }; S.windows = [...S.windows.filter(o => o.app !== app), w]; dirty = true; sync() }
  const hit = () => [...S.windows].reverse().find(w => at.x > w.x && at.x < w.x + w.w && at.y > w.y && at.y < w.y + w.h)
  function click() {
    const i = appNames.findIndex((_, i) => { const d = dockAt(i); return at.x > d.x && at.x < d.x + 62 && at.y > d.y && at.y < d.y + 62 }); if (i >= 0) return front(appNames[i])
    const w = hit(); if (!w) return; front(w.app)
    if (at.y < w.y + 40 && at.x < w.x + 34 && at.x > w.x + 10) { S.windows = S.windows.filter(o => o !== w); dirty = true; sync() } else if (w.app === 'music' && at.y > w.y + w.h - 90) media(at.x < w.x + w.w * .4 ? -1 : at.x > w.x + w.w * .6 ? 1 : 0)
  }
  function media(n) { if (n) { S.song = (S.song + n + 3) % 3; S.played = 0; S.playing = true } else S.playing = !S.playing; if (!S.windows.some(w => w.app === 'music')) front('music'); dirty = true; sync() }
  function tile(side) { const w = S.windows.at(-1); if (!w) return; const L = { left: [12, 46, 738, 826], right: [762, 46, 738, 826], fill: [12, 46, 1488, 826] }[side]; [w.x, w.y, w.w, w.h] = L; dirty = true }
  // The trackpad: slide to move, tap to click, hold on a title bar and slide to drag a window.
  let start = null
  pad.addEventListener('pointerdown', e => { touched = true; pad.setPointerCapture(e.pointerId); start = { x: e.clientX, y: e.clientY, t: performance.now(), far: 0, lx: e.clientX, ly: e.clientY }; light(e); const w = hit(); start.hold = setTimeout(() => { if (start && start.far < 6 && w) { front(w.app); drag = S.windows.at(-1); pad.classList.add('hold') } }, 260) })
  pad.addEventListener('pointermove', e => { if (!start) return; const dx = e.clientX - start.lx, dy = e.clientY - start.ly, gain = 2.2 + Math.min(3, Math.hypot(dx, dy) * .16); start.lx = e.clientX; start.ly = e.clientY; start.far += Math.hypot(dx, dy); move(dx * gain, dy * gain); light(e) })
  const up = e => { if (!start) return; clearTimeout(start.hold); if (e.type === 'pointerup' && !drag && start.far < 8 && performance.now() - start.t < 400) click(); start = drag = null; pad.classList.remove('hold'); glow.style.opacity = 0 }
  pad.addEventListener('pointerup', up); pad.addEventListener('pointercancel', up)
  function light(e) { const r = pad.getBoundingClientRect(); glow.style.cssText = `opacity:1;left:${e.clientX - r.left}px;top:${e.clientY - r.top}px` }
  function move(dx, dy) { touched = true; const x = at.x, y = at.y; at.x = Math.min(MAC.w - 6, Math.max(2, at.x + dx)); at.y = Math.min(MAC.h - 6, Math.max(2, at.y + dy)); if (drag) { drag.x += at.x - x; drag.y = Math.max(34, drag.y + at.y - y); dirty = true } moved = true }
  pad.addEventListener('keydown', e => { const k = { ArrowLeft: [-24, 0], ArrowRight: [24, 0], ArrowUp: [0, -24], ArrowDown: [0, 24] }[e.key]; if (k) { e.preventDefault(); move(...k) } else if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); touched = true; click() } })
  const mark = document.createElement('canvas')
  root.querySelectorAll('[data-app]').forEach(b => { const v = document.createElement('canvas'); v.width = v.height = 120; appIcon(v.getContext('2d'), b.dataset.app, 0, 0, 120); b.prepend(v); b.addEventListener('click', () => { touched = true; front(b.dataset.app) }) })
  root.querySelectorAll('[data-do]').forEach(b => b.addEventListener('click', () => { touched = true; const d = b.dataset.do; if (d === 'light') { S.dark = !S.dark; dirty = true; sync() } else if (d === 'play') media(0); else if (d === 'next') media(1); else tile(d) }))
  const head = 'Weekend trip\n\n• Book the cabin\n• Send Maya the photos\n• Finish the slides on the train\n'
  field.addEventListener('input', () => { touched = true; const w = field.value.match(/.{1,46}(\s|$)|.{46}/g) || []; S.note = head + (w.length ? '• ' + w.slice(0, 7).map(x => x.trimEnd()).join('\n  ') : ''); front('notes') })
  field.addEventListener('focus', () => front('notes'))
  function sync() { root.querySelectorAll('[data-app]').forEach(b => b.classList.toggle('on', S.windows.at(-1)?.app === b.dataset.app)); root.querySelector('[data-do=play]').setAttribute('aria-label', S.playing ? 'Pause music' : 'Play music'); root.querySelector('[data-do=light]').setAttribute('aria-pressed', String(!S.dark)) }
  setInterval(() => { if (seen && S.playing && S.windows.some(w => w.app === 'music')) { S.played = (S.played + 1) % 180; dirty = true } }, 1000)
  new IntersectionObserver(e => { seen = e.at(-1).isIntersecting; moved = true }, { rootMargin: '200px' }).observe(root); addEventListener('resize', () => { moved = true }); sync(); frame()
}
