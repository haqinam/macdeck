// The Mac's apps on a half-open Duo. Tapping one opens it on the Mac, on both screens.
import { desktop, drawWindow, wallpaper, appIcon, icon, deckPanel, allApps, title, places, sample, MAC } from './screens.js'
export function startDeck(root, quiet) {
  const big = root.querySelector('.mac canvas'), top = root.querySelector('.top canvas'), base = root.querySelector('.low>canvas'), row = root.querySelector('.running'), sheet = root.querySelector('.sheet'), grid = root.querySelector('.grid'), says = root.querySelector('.told')
  const dpr = Math.min(2, devicePixelRatio || 1), k = innerWidth < 820 ? 1 : 1.35, S = sample(), new2 = () => { const v = document.createElement('canvas'); v.width = MAC.w * k; v.height = MAC.h * k; return v }
  const place = a => { const [x, y, w, h] = places[a]; return { app: a, x, y, w, h } }
  S.windows = [{ ...place('files'), x: 90, y: 90 }, { ...place('mail'), x: 520, y: 200 }]; S.dock = ['files', 'mail', 'music']
  const under = new2(), whole = new2(), paper = document.createElement('canvas'); paper.width = MAC.w; paper.height = MAC.h; wallpaper(paper.getContext('2d'), MAC.w, MAC.h, true); const papers = { true: paper }
  let seen = false, touched = false, began = 0, dirty = true, showing = false, timer = 0
  // Pictures
  const layer = (v, S) => { const c = v.getContext('2d'); c.setTransform(k, 0, 0, k, 0, 0); desktop(c, S, papers) }
  const show = v => { for (const o of [big, top]) { const w = Math.round(o.offsetWidth * dpr); if (!w) continue; if (o.width !== w) { o.width = w; o.height = Math.round(w * MAC.h / MAC.w) } const c = o.getContext('2d'); c.imageSmoothingQuality = 'high'; c.drawImage(v, 0, 0, o.width, o.height) } }
  function frame(now) {
    showing = false; if (!seen) return
    const t = began ? Math.min(1, (now - began) / 420) : 1
    if (t < 1) {
      if (dirty) { layer(under, { ...S, windows: S.windows.slice(0, -1), front: S.windows.at(-1).app }); dirty = false }
      const c = whole.getContext('2d'), W = S.windows.at(-1), e = 1 - (1 - t) ** 4, i = S.dock.indexOf(W.app), dx = MAC.w / 2 + (i - (S.dock.length - 1) / 2) * 76, dy = MAC.h - 60, cx = W.x + W.w / 2, cy = W.y + W.h / 2, s = .06 + .94 * e
      c.setTransform(1, 0, 0, 1, 0, 0); c.drawImage(under, 0, 0); c.setTransform(k, 0, 0, k, 0, 0); c.save(); c.globalAlpha = Math.min(1, t * 4); c.translate(dx + (cx - dx) * e, dy + (cy - dy) * e); c.scale(s, s); c.translate(-cx, -cy); drawWindow(c, S, W, true); c.restore(); show(whole); ask()
    } else { began = 0; layer(whole, S); dirty = false; show(whole) }
  }
  const ask = () => { if (!showing) { showing = true; requestAnimationFrame(frame) } }
  function paint() { const w = Math.round(base.offsetWidth * dpr); if (w && base.width !== w) { base.width = w; base.height = Math.round(w * 445 / 626); const c = base.getContext('2d'); c.scale(w / 626, w / 626); deckPanel(c, S) } dirty = true; ask() }
  // The deck
  const face = a => { const v = document.createElement('canvas'); v.width = v.height = 128; appIcon(v.getContext('2d'), a, 0, 0, 128); return v }
  const button = (a, name) => { const b = document.createElement('button'); b.type = 'button'; b.dataset.app = a; b.append(face(a)); if (name) { const s = document.createElement('span'); s.textContent = title(a); b.append(s) } else b.setAttribute('aria-label', title(a)); b.addEventListener('click', () => { hands(); open(a) }); return b }
  const plus = document.createElement('button'); plus.type = 'button'; plus.className = 'plus'; plus.setAttribute('aria-label', 'Open an app'); { const v = document.createElement('canvas'); v.width = v.height = 128; icon(v.getContext('2d'), 'Plus', 64, 64, 58); plus.append(v) } plus.addEventListener('click', () => { hands(); lift(true) }); row.append(plus)
  grid.append(...allApps.map(a => button(a, true)))
  const close = root.querySelector('.close'); { const v = document.createElement('canvas'); v.width = v.height = 96; icon(v.getContext('2d'), 'X', 48, 48, 50); close.append(v) } close.addEventListener('click', () => { hands(); lift(false) })
  const look = root.querySelector('.look'); { const v = document.createElement('canvas'); v.width = v.height = 72; icon(v.getContext('2d'), 'Search', 36, 36, 60, 'rgba(255,255,255,.75)'); look.prepend(v) }
  function lift(on) { sheet.classList.toggle('up', on); sheet.inert = !on; row.inert = on }
  function list() { const front = S.windows.at(-1)?.app; S.dock.slice().sort().forEach((a, i) => { let b = row.querySelector(`[data-app=${a}]`); if (!b) { b = button(a); b.classList.add('new') } if (row.children[i] !== b) row.insertBefore(b, row.children[i]); b.classList.toggle('on', a === front); b.setAttribute('aria-current', String(a === front)) }); row.querySelectorAll('[data-app]').forEach(b => S.dock.includes(b.dataset.app) || b.remove()) }
  function open(a) {
    if (!S.dock.includes(a)) S.dock = [...S.dock, a]
    const had = S.windows.find(w => w.app === a); S.windows = [...S.windows.filter(w => w !== had), had || place(a)].slice(-4)
    began = had || quiet ? 0 : performance.now(); dirty = true; list(); lift(false); says.textContent = title(a) + ' is open on the Mac.'; ask()
  }
  // Until someone uses it, it plays by itself. It holds still while a finger or pointer is on it.
  function hands() { touched = true; clearTimeout(timer) }
  const wait = ms => { clearTimeout(timer); if (!touched) timer = setTimeout(play, ms) }
  const fold = root.querySelector('.fold'); fold.addEventListener('pointerdown', () => wait(5000)); fold.addEventListener('focusin', () => { if (fold.querySelector(':focus-visible')) hands() })
  fold.addEventListener('pointermove', e => { if (e.pointerType === 'mouse') wait(5000) })
  const press = b => { b?.classList.add('tap'); setTimeout(() => b?.classList.remove('tap'), 520) }
  const steps = ['+', 'photos', '+', 'calendar', 'mail', '+', 'maps', '+', 'browser', 'photos', '+', 'slides', 'x']
  let at = 0
  function play() {
    clearTimeout(timer); if (!seen || touched || quiet) return
    const s = steps[at++ % steps.length]
    if (s === 'x') { S.dock = ['files', 'mail', 'music']; S.windows = S.windows.slice(-1).map(() => place('mail')); dirty = true; list(); ask(); timer = setTimeout(play, 1200); return }
    const b = s === '+' ? plus : (sheet.classList.contains('up') ? grid : row).querySelector(`[data-app=${s}]`); press(b)
    timer = setTimeout(() => { if (touched) return; s === '+' ? lift(true) : open(s); timer = setTimeout(play, s === '+' ? 1300 : 2300) }, 300)
  }
  list(); lift(quiet)
  new IntersectionObserver(e => { seen = e.at(-1).isIntersecting; if (seen) { paint(); clearTimeout(timer); timer = setTimeout(play, 900) } }, { rootMargin: '0px 0px -15% 0px' }).observe(root.querySelector('.scene')); addEventListener('resize', () => seen && paint())
}
