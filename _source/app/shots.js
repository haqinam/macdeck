// The devices further down the page, drawn on canvases and turned by the scroll.
import { render, sample, SIZES } from './screens.js'
export function startShots(quiet) {
  const all = [...document.querySelectorAll('[data-shot]')], near = new Set(), dpr = Math.min(2, devicePixelRatio || 1), done = {}
  const paint = v => { const n = v.dataset.screen, S = sample(); S.pointer = { x: 905, y: 610 }; const s = Math.min(2.4, Math.max(.8, v.clientWidth * dpr / SIZES[n][0])), key = n + s.toFixed(2), p = done[key] ||= render(n, s, S); v.width = p.width; v.height = p.height; v.getContext('2d').drawImage(p, 0, 0) }
  const move = () => near.forEach(e => { const r = e.getBoundingClientRect(), p = quiet ? 0 : Math.max(-1, Math.min(1, (r.top + r.height / 2 - innerHeight / 2) / (innerHeight / 2 + r.height / 2))); e.style.setProperty('--p', p.toFixed(4)); const open = Math.max(0, Math.min(1, 1.15 - Math.max(0, p) * 1.5)); if (e.classList.contains('folds')) { e.style.setProperty('--a', (74 - 62 * open) + 'deg'); e.style.setProperty('--b', (74 - 14 * open) + 'deg') } })
  const io = new IntersectionObserver(es => { es.forEach(({ target: t, isIntersecting: on }) => { if (on) { near.add(t); if (!t.dataset.drawn) { t.dataset.drawn = 1; t.querySelectorAll('canvas').forEach(paint) } } else near.delete(t) }); move() }, { rootMargin: '500px' })
  all.forEach(e => io.observe(e)); addEventListener('scroll', move, { passive: true }); addEventListener('resize', move)
}
