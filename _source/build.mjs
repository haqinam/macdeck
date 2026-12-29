// Writes the finished site to dist/. Run: node build.mjs
import { cpSync, mkdirSync, readFileSync, writeFileSync, rmSync, existsSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { basename, dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
const root = dirname(fileURLToPath(import.meta.url)), out = join(root, 'dist')
rmSync(out, { recursive: true, force: true }); mkdirSync(out)
cpSync(join(root, 'public'), out, { recursive: true })
// Names carry a hash of the contents, so a browser never pairs a new page with an old saved style or script.
const look = readFileSync(join(root, 'src/style.css')), css = `/style-${createHash('sha256').update(look).digest('hex').slice(0, 10)}.css`
writeFileSync(join(out, css), look)
import { build } from 'esbuild'
const { metafile } = await build({ entryPoints: [join(root, 'app/main.js'), join(root, 'app/land.js')], bundle: true, splitting: true, minify: true, format: 'esm', target: 'es2022', outdir: join(out, 'js'), entryNames: '[name]-[hash]', chunkNames: '[name]-[hash]', metafile: true })
const js = n => { const [f] = Object.entries(metafile.outputs).find(([, o]) => o.entryPoint?.endsWith(`app/${n}.js`)); return '/js/' + basename(f) }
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
<meta property="og:site_name" content="MacDeck">
<meta name="robots" content="${path === '/404' ? 'noindex' : 'max-image-preview:large, max-snippet:-1'}">
${existsSync(join(root, 'public/img/share.jpg')) ? '<meta property="og:image" content="https://macdeck.net/img/share.jpg">\n<meta property="og:image:width" content="1200">\n<meta property="og:image:height" content="630">\n<meta property="og:image:alt" content="A half-open iPhone Duo over a mountain lake at dawn, showing a Mac’s desktop">\n<meta name="twitter:card" content="summary_large_image">' : ''}
<link rel="icon" href="/favicon.png">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="preload" href="/fonts/instrument.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${css}">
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
<nav aria-label="Footer"><a href="/download">Mac app</a><a href="https://play.google.com/store/apps/details?id=com.roamresilient.macdeck">Android app</a><a href="/support">Support</a><a href="/control-mac-from-iphone">Control your Mac from a phone</a><a href="/keep-your-mac-reachable">Keep your Mac reachable</a><a href="/privacy">Privacy</a><a href="/terms">Terms</a><a href="https://github.com/haqinam/macdeck">Source code</a><a href="mailto:support@macdeck.net">support@macdeck.net</a></nav></div>
<p>MacDeck is an independent app. It isn’t made or endorsed by Apple, Google, Tailscale or NVIDIA. Mac, macOS, iPhone, iPhone Duo, iPad, Face ID, Mission Control and Spotlight are trademarks of Apple Inc. App Store is a service mark of Apple Inc. Android, Google Play and the Google Play logo are trademarks of Google LLC.</p>
</footer>
${foot}</body>
</html>
`
const day = '2026-12-28', site = 'https://macdeck.net', pages = [
  ['privacy', 'MacDeck Privacy Policy', 'MacDeck has no accounts, ads, analytics or tracking. Your screen goes straight between your devices.'],
  ['terms', 'MacDeck Terms of Use', 'The terms for using the MacDeck apps and this website.'],
  ['support', 'MacDeck Support: fixes for common problems', 'What to do if MacDeck can’t find your Mac, shows a black screen, or stops after a restart, and how to reach us.'],
  ['download', 'Get MacDeck for Mac: free app and setup', 'Set up the free MacDeck app for macOS 13 or later, then pair your iPhone, iPad or Android device by scanning a code.'],
  ['ask', 'Ask Your Mac: describe a task, approve each step', 'Describe a task and watch your Mac do it, one approved action at a time. What it needs and what to know first.'],
  ['control-mac-from-iphone', 'How to control your Mac from your iPhone or Android phone', 'The main ways to see and control a Mac from an iPhone, iPad or Android device, at home or away, with setup steps and what each one needs.'],
  ['keep-your-mac-reachable', 'How to keep your Mac reachable when you’re away', 'Stop your Mac from sleeping, restarting or signing out while you’re away, and get back in after a FileVault restart.'],
  ['404', 'Page not found', 'This page doesn’t exist.'],
]
const plain = h => h.replace(/<[^>]+>/g, '').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim()
const read = n => readFileSync(join(root, `src/${n}.html`), 'utf8')
// Facts for search engines. Only what the pages themselves say.
const ld = (...graph) => `<script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replace(/</g, '\\u003c')}</script>\n`
const maker = { '@type': 'Organization', '@id': site + '/#org', name: 'MacDeck', url: site + '/', logo: site + '/icon.png', email: 'support@macdeck.net', sameAs: ['https://github.com/haqinam/macdeck'] }
const crumbs = (name, path) => ({ '@type': 'BreadcrumbList', itemListElement: [{ '@type': 'ListItem', position: 1, name: 'MacDeck', item: site + '/' }, { '@type': 'ListItem', position: 2, name, item: site + path }] })
const play = 'https://play.google.com/store/apps/details?id=com.roamresilient.macdeck'
const about = 'See and control your Mac from Android phones, foldables and tablets, iPhone, iPhone Duo and iPad, at home or away. Trackpad, Mac keyboard, files and saved commands. 3 days free, then $4.99 once.'
const guides = ['control-mac-from-iphone', 'keep-your-mac-reachable']
for (const [name, title, description] of pages) {
  const path = '/' + name, body = read(name)
  const facts = name === '404' ? [] : [crumbs(title, path), ...guides.includes(name) ? [{ '@type': 'TechArticle', headline: title, description, url: site + path, datePublished: day, dateModified: day, author: { '@id': site + '/#org' }, publisher: maker, image: site + '/img/share.jpg' }] : []]
  writeFileSync(join(out, name + '.html'), layout({ title, description, path, body, head: facts.length ? ld(...facts) : '' }))
}
const home = read('home'), faq = [...home.matchAll(/<summary>(.*?)<\/summary>(.*?)<\/details>/gs)].map(m => [plain(m[1]), plain(m[2])])
writeFileSync(join(out, 'index.html'), layout({ home: true, title: 'MacDeck: control your Mac from Android, iPhone and iPad', description: about, path: '/', body: pictures(home), foot: `<script type="module" src="${js('main')}" data-land="${js('land')}"></script>\n`, head: ld(maker,
  { '@type': 'WebSite', '@id': site + '/#site', name: 'MacDeck', alternateName: ['MacDeck Remote', 'macdeck.net'], url: site + '/', publisher: { '@id': site + '/#org' } },
  { '@type': 'MobileApplication', '@id': site + '/#app', name: 'MacDeck Remote', alternateName: 'MacDeck', url: site + '/', description: about, applicationCategory: 'UtilitiesApplication', operatingSystem: 'iOS 26 or later, iPadOS 26 or later', publisher: { '@id': site + '/#org' }, image: site + '/img/share.jpg', offers: { '@type': 'Offer', price: '4.99', priceCurrency: 'USD', description: 'One payment after 3 free days. No subscription.' }, featureList: ['Live view of the Mac’s screen', 'Trackpad and full Mac keyboard', 'Half-open laptop view on foldable phones', 'Browse, open and send files', 'Saved Terminal commands', 'All the Mac’s apps, opened and switched with a tap', 'Windows, volume and brightness'] },
  { '@type': 'MobileApplication', '@id': site + '/#android', name: 'MacDeck Remote', alternateName: 'MacDeck', url: play, installUrl: play, sameAs: play, description: about, applicationCategory: 'UtilitiesApplication', operatingSystem: 'Android 9 or later', publisher: { '@id': site + '/#org' }, image: site + '/img/share.jpg', offers: { '@type': 'Offer', price: '4.99', priceCurrency: 'USD', availability: 'https://schema.org/InStock', url: play, description: 'One payment after 3 free days. No subscription.' } },
  { '@type': 'SoftwareApplication', '@id': site + '/#mac', name: 'MacDeck for Mac', url: site + '/download', downloadUrl: 'https://github.com/haqinam/macdeck/releases/latest/download/MacDeck.zip', softwareVersion: '2.0', applicationCategory: 'UtilitiesApplication', operatingSystem: 'macOS 13 or later', publisher: { '@id': site + '/#org' }, offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' } },
  { '@type': 'FAQPage', mainEntity: faq.map(([q, a]) => ({ '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a } })) }) }))
// Plain-text versions for assistants: /llms.txt is the short one, /llms-full.txt has every page.
const link = u => u.startsWith('/') ? site + u : u
const md = h => h.replace(/<img [^>]*alt="([^"]*)"[^>]*>/g, '$1').replace(/<!--.*?-->/gs, '').replace(/<(figure|svg|canvas)\b.*?<\/\1>/gs, '').replace(/<a [^>]*href="([^"]+)"[^>]*>(.*?)<\/a>/gs, (_, u, t) => `[${plain(t)}](${link(u)})`)
  .replace(/<h([1-3])[^>]*>(.*?)<\/h\1>/gs, (_, n, t) => `\n\n${'#'.repeat(+n + 1)} ${plain(t)}\n\n`).replace(/<summary>(.*?)<\/summary>/gs, '\n\n### $1\n\n').replace(/<dt>(.*?)<\/dt>\s*<dd>(.*?)<\/dd>/gs, '\n- $1: $2')
  .replace(/<thead>.*?<\/thead>/gs, t => `\n| ${[...t.matchAll(/<th[^>]*>(.*?)<\/th>/gs)].map(m => m[1]).join(' | ')} |\n|${' --- |'.repeat((t.match(/<th /g) || []).length)}`).replace(/<tr>(.*?)<\/tr>/gs, (_, t) => `\n| ${[...t.matchAll(/<t[hd][^>]*>(.*?)<\/t[hd]>/gs)].map(m => m[1]).join(' | ')} |`)
  .replace(/<ol>(.*?)<\/ol>/gs, (_, t) => { let n = 0; return '\n' + t.replace(/<li>/g, () => `\n${++n}. `) + '\n\n' }).replace(/<li>/g, '\n- ').replace(/<\/(p|ul|dl|table|section)>/g, '\n\n').replace(/<b>(.*?)<\/b>/gs, '**$1**').replace(/<[^>]+>/g, '').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim()
const listed = pages.filter(([n]) => n !== '404'), line = n => { const [, t, d] = pages.find(p => p[0] === n); return `- [${t}](${site}/${n}): ${d}` }
const facts = `# MacDeck

> MacDeck lets you see and control your Mac from an Android phone, foldable or tablet, or an iPhone, iPhone Duo or iPad, at home or away. The phone and tablet app is called MacDeck Remote. A free Mac app runs in the menu bar.

- Status: MacDeck Remote for Android is out now on Google Play: ${play}. MacDeck Remote for iPhone and iPad is on its way to the App Store. The free Mac app is out now: ${site}/download
- Price: free for 3 days with everything included, then $4.99 (US) once. No subscription. The Mac app is free.
- Needs: a Mac with macOS 13 or later, an iPhone or iPad with iOS or iPadOS 26 or later, or a phone or tablet with Android 9 or later, and Tailscale (a separate app) on both.
- iPhone Duo: half open, the Mac's screen is above the fold and a trackpad or Mac keyboard below. Open flat it shows the whole desktop. Closed, it works on the outer screen. An iPhone Duo is not required.
- Android foldables: half open, they get the same laptop view, with the Mac's screen above the fold and the controls below.
- Features: live screen, trackpad, full Mac keyboard, a grid of the Mac's own apps to open or switch to with a tap, window arranging, volume and brightness, copy and paste between devices, Mac sound, file browsing and transfer, saved Terminal commands, quick replies, and a sample Mac to try without a Mac.
- Privacy: no accounts, ads, analytics or tracking. The connection goes between the user's own devices, encrypted by Tailscale.
- Limits: the Mac has to be on, awake and signed in. After a restart someone has to enter the password at the Mac before MacDeck can open.
- MacDeck is independent. It isn't made or endorsed by Apple, Google, Tailscale or NVIDIA.
`
writeFileSync(join(out, 'llms.txt'), `${facts}
## Guides

${guides.map(line).join('\n')}

## Product

- [Home](${site}/): ${about}
${['download', 'support', 'ask'].map(line).join('\n')}

## Policies

${['privacy', 'terms'].map(line).join('\n')}

## Optional

- [Every page as text](${site}/llms-full.txt)
- [Source code](https://github.com/haqinam/macdeck)
`)
writeFileSync(join(out, 'llms-full.txt'), `${facts}\n${[['', home], ...listed.map(([n]) => [n, read(n)])].map(([n, h]) => `---\n\nPage: ${site}/${n}\n\n${md(h)}`).join('\n\n')}\n`)
// The old address of the support page.
writeFileSync(join(out, 'help.html'), '<!doctype html><meta charset="utf-8"><title>MacDeck Support</title><link rel="canonical" href="https://macdeck.net/support"><meta http-equiv="refresh" content="0;url=/support"><a href="/support">MacDeck Support</a>')
writeFileSync(join(out, 'CNAME'), 'macdeck.net\n'); writeFileSync(join(out, '.nojekyll'), '')
writeFileSync(join(out, 'robots.txt'), `# Everyone is welcome, search engines and AI assistants included.\n# A short text version of this site: ${site}/llms.txt\nUser-agent: *\nAllow: /\n\nSitemap: ${site}/sitemap.xml\n`)
const shots = [...home.matchAll(/\{\{(\w+)\|/g)].map(m => m[1]).filter(n => existsSync(join(root, `public/img/${n}-1600.jpg`)))
writeFileSync(join(out, 'sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">\n${['', ...listed.map(p => p[0])].map(p => `<url><loc>${site}/${p}</loc><lastmod>${day}</lastmod>${p ? '' : shots.map(n => `<image:image><image:loc>${site}/img/${n}-1600.jpg</image:loc></image:image>`).join('')}</url>`).join('\n')}\n</urlset>\n`)
