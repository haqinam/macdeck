// Writes the finished site to dist/. Run: node build.mjs
import { cpSync, mkdirSync, readFileSync, writeFileSync, rmSync, existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
const root = dirname(fileURLToPath(import.meta.url)), out = join(root, 'dist')
rmSync(out, { recursive: true, force: true }); mkdirSync(out)
cpSync(join(root, 'public'), out, { recursive: true })
cpSync(join(root, 'src/style.css'), join(out, 'style.css'))
import { build } from 'esbuild'
if (existsSync(join(root, 'app'))) await build({ entryPoints: [join(root, 'app/main.js')], bundle: true, splitting: true, minify: true, format: 'esm', target: 'es2022', outdir: join(out, 'js'), entryNames: '[name]', chunkNames: '[name]-[hash]' })
// Pictures appear once they are rendered. Until then their section shows words only.
const pictures = html => html.replace(/<figure>\{\{(\w+)\|(.*?)\}\}<\/figure>/g, (_, n, alt) => existsSync(join(root, `public/img/${n}-2400.avif`)) ? `<figure><picture><source type="image/avif" srcset="/img/${n}-1200.avif 1200w, /img/${n}-2400.avif 2400w" sizes="100vw"><img src="/img/${n}-1600.jpg" width="1600" height="1000" loading="lazy" decoding="async" alt="${alt}"></picture></figure>` : '')
const mark = '<svg viewBox="0 0 32 32" width="26" height="26" aria-hidden="true"><path d="M7.5 17 8.6 5.6h14.8L24.500 17z" fill="url(#mk)" stroke="#fff" stroke-opacity=".7"/><path d="M7.500 18h17l3.200 8.400H4.300z" fill="#fff" fill-opacity=".16" stroke="#fff" stroke-opacity=".45"/><path d="M6.500 17.500h19" stroke="#fff" stroke-width="1.800" stroke-linecap="round"/><defs><linearGradient id="mk" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#8f9bff"/><stop offset=".5" stop-color="#b06be0"/><stop offset="1" stop-color="#ff9a6a"/></linearGradient></defs></svg>'
const layout = ({ title, description, path, body, home, head = '', foot = '' }) => `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>${title}</title>
<meta name="description" content="${description}">
<meta name="theme-color" content="#0a0b1c">
<link rel="canonical" href="https://macdeck.net${path}">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${description}">
<meta property="og:url" content="https://macdeck.net${path}">
<meta property="og:type" content="website">
${existsSync(join(root, 'public/img/share.jpg')) ? '<meta property="og:image" content="https://macdeck.net/img/share.jpg">\n<meta name="twitter:card" content="summary_large_image">' : ''}
<link rel="icon" href="/favicon.png">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="preload" href="/fonts/instrument.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/style.css">
${head}</head>
<body${home ? ' class="home"' : ''}>
<a class="skip" href="#main">Skip to content</a>
<header class="bar"><nav aria-label="Main">
<a class="brand" href="/">${mark}MacDeck</a>
<a class="wide" href="/#features">Features</a>
<a class="wide" href="/#price">Price</a>
<a href="/support">Support</a>
<a class="pill" href="/download"><span>Get the </span>Mac app</a>
</nav></header>
<main id="main"${home ? '' : ' class="text"'}>
${body}
</main>
<footer class="foot">
<div class="footrow"><a class="brand" href="/">${mark}MacDeck</a>
<nav aria-label="Footer"><a href="/download">Mac app</a><a href="/support">Support</a><a href="/privacy">Privacy</a><a href="/terms">Terms</a><a href="https://github.com/haqinam/macdeck">Source code</a><a href="mailto:support@macdeck.net">support@macdeck.net</a></nav></div>
<p>MacDeck is an independent app. It isn’t made or endorsed by Apple, Tailscale or NVIDIA. Mac, macOS, iPhone, iPhone Duo, iPad, Face ID, Mission Control and Spotlight are trademarks of Apple Inc.</p>
</footer>
${foot}</body>
</html>
`
const pages = [
  ['privacy', 'MacDeck Privacy Policy', 'MacDeck has no accounts, ads, analytics or tracking. Your screen goes straight between your devices.'],
  ['terms', 'MacDeck Terms of Use', 'The terms for using the MacDeck apps and this website.'],
  ['support', 'MacDeck Support', 'Fixes for common problems, and how to reach us.'],
  ['download', 'Get MacDeck for Mac', 'Install the free Mac app and pair your iPhone or iPad.'],
  ['ask', 'Ask Your Mac', 'Describe a task and watch your Mac do it, one approved action at a time.'],
  ['404', 'Page not found', 'This page doesn’t exist.'],
]
for (const [name, title, description] of pages) writeFileSync(join(out, name + '.html'), layout({ title, description, path: '/' + name, body: readFileSync(join(root, `src/${name}.html`), 'utf8') }))
if (existsSync(join(root, 'src/home.html'))) writeFileSync(join(out, 'index.html'), layout({ home: true, title: 'MacDeck: your Mac, in your hand', description: 'See and control your Mac from iPhone, iPhone Duo and iPad, at home or away.', path: '/', body: pictures(readFileSync(join(root, 'src/home.html'), 'utf8')), foot: '<script type="module" src="/js/main.js"></script>\n' }))
else writeFileSync(join(out, 'index.html'), readFileSync(join(out, 'download.html')))
// The old address of the support page.
writeFileSync(join(out, 'help.html'), '<!doctype html><meta charset="utf-8"><title>MacDeck Support</title><link rel="canonical" href="https://macdeck.net/support"><meta http-equiv="refresh" content="0;url=/support"><a href="/support">MacDeck Support</a>')
writeFileSync(join(out, 'CNAME'), 'macdeck.net\n'); writeFileSync(join(out, '.nojekyll'), '')
writeFileSync(join(out, 'robots.txt'), 'User-agent: *\nAllow: /\nSitemap: https://macdeck.net/sitemap.xml\n')
writeFileSync(join(out, 'sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${['', 'download', 'support', 'ask', 'privacy', 'terms'].map(p => `<url><loc>https://macdeck.net/${p}</loc></url>`).join('')}</urlset>`)
