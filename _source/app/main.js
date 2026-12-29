import { startTry } from './try.js'
const quiet = matchMedia('(prefers-reduced-motion: reduce)').matches, small = matchMedia('(max-width: 820px)').matches || (navigator.deviceMemory || 8) < 4
const section = document.querySelector('.stage'), canvas = section.querySelector('canvas'), words = [...section.querySelectorAll('.say')]
const layout = () => innerWidth >= 800 && innerWidth / innerHeight > 1.15 ? { x: .215, y: .025, w: .52, h: .78 } : { x: 0, y: innerHeight < 720 ? .185 : .16, w: .9, h: innerHeight < 720 ? .5 : .54 }
const fonts = Promise.all([document.fonts.load('600 16px Inter'), document.fonts.load('400 16px Inter')]).catch(() => {})
const gl = () => { try { return !!document.createElement('canvas').getContext('webgl2') } catch { return false } }

if (gl()) {
  section.classList.add('live')
  Promise.all([import('./stage.js'), fonts]).then(([{ makeStage }]) => {
    const stage = makeStage(canvas, { small, still: quiet }), last = words.length - 1; stage.setLayout(layout()); canvas.classList.add('on'); globalThis.macdeckStage = stage
    const follow = () => {
      const r = section.getBoundingClientRect(), n = Math.min(1, Math.max(0, -r.top / (r.height - innerHeight))) * last
      stage.setScroll(n); stage.setVisible(r.bottom > 0)
      words.forEach((w, i) => { const o = Math.min(1, Math.max(0, 1.55 - Math.abs(n - i) * 3.4)); w.style.opacity = o; w.style.transform = `translateY(${(i - n) * 28}px)`; w.style.visibility = o ? 'visible' : 'hidden' })
      section.style.setProperty('--hint', Math.max(0, 1 - n * 6))
    }
    addEventListener('scroll', follow, { passive: true }); let was = ''
    addEventListener('resize', () => { const now = innerWidth + 'x' + (small ? 0 : innerHeight); if (now !== was) { was = now; stage.setLayout(layout()); stage.resize() } follow() }); follow()
    if (matchMedia('(hover: hover)').matches && !quiet) section.addEventListener('pointermove', e => stage.steer(e.clientX / innerWidth, (e.clientY / innerHeight - .1) / .9), { passive: true })
    section.addEventListener('click', e => { if (!e.target.closest('a')) stage.tap() })
  }).catch(e => { console.error(e); section.classList.remove('live') })
}
fonts.then(() => startTry(document.querySelector('.try'), quiet))
// Sections rise into place once.
if (!quiet) { const io = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target) } }), { rootMargin: '0px 0px -12% 0px' }); document.querySelectorAll('[data-rise]').forEach(e => { e.classList.add('rise'); io.observe(e) }) }
