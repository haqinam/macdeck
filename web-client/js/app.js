import { MacDeckClient, detectDeviceName } from './protocol.js';
import { MagicTrackpad, haptic } from './trackpad.js';
import { ScreenCanvasController } from './canvas-input.js';
import { MacKeyboard } from './keyboard.js';

const $ = (id) => document.getElementById(id);

const client = new MacDeckClient();
let latestState = null;
let currentFilesPath = '~';
let parentFilesPath = null;
let pendingConfirmAction = null;
let wakeLock = null;

// Sticky modifiers: 0 = off, 1 = armed (single shot), 2 = locked
const modifierState = { cmd: 0, opt: 0, ctrl: 0, shift: 0, fn: 0 };

// ============================================================================
// TOASTS & WAKE LOCK
// ============================================================================

function showToast(message, level = 'info') {
  const container = $('toast-container');
  if (!container || !message) return;
  const el = document.createElement('div');
  el.className = `toast ${level}`;
  el.textContent = message;
  container.appendChild(el);
  setTimeout(() => {
    el.style.opacity = '0';
    el.style.transition = 'opacity 0.2s ease';
    setTimeout(() => el.remove(), 220);
  }, 2400);
}

async function requestWakeLock() {
  if ('wakeLock' in navigator && document.visibilityState === 'visible') {
    try {
      wakeLock = await navigator.wakeLock.request('screen');
    } catch {}
  }
}

document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible' && client.token) {
    requestWakeLock();
  }
});

// ============================================================================
// ADAPTIVE FOLDABLE LAYOUT ENGINE (iPhone, iPhone Duo, Galaxy Z Fold 7)
// ============================================================================

function applyLayout(mode, persist = true) {
  const valid = ['canvas', 'flex', 'studio', 'trackpad'];
  const next = valid.includes(mode) ? mode : 'canvas';
  document.body.classList.remove('layout-flex', 'layout-studio', 'layout-canvas', 'layout-trackpad', 'deck-drawer-open', 'drawer-bottom-mode');
  document.body.classList.add(`layout-${next}`);

  document.querySelectorAll('#layout-switcher .seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.layout === next);
  });

  if (next === 'trackpad') {
    activateDeckTab('trackpad');
  }
  if (persist) {
    localStorage.setItem('macdeck_layout_v2', next);
  }
}

function chooseSmartInitialLayout() {
  const saved = localStorage.getItem('macdeck_layout_v2');
  if (saved) return saved;
  // Half-folded Galaxy Z Fold 7 automatically enters Flex laptop split
  if (navigator.devicePosture && navigator.devicePosture.type === 'folded') {
    return 'flex';
  }
  if (window.matchMedia('(vertical-viewport-segments: 2)').matches) {
    return 'flex';
  }
  // Default everywhere else: Full-screen immersive Mac display with floating glass dock!
  return 'canvas';
}

if (navigator.devicePosture && typeof navigator.devicePosture.addEventListener === 'function') {
  navigator.devicePosture.addEventListener('change', () => {
    if (navigator.devicePosture.type === 'folded') {
      applyLayout('flex', false);
      showToast('Flex Mode detected — Split Laptop Layout', 'info');
    } else {
      applyLayout('canvas', false);
    }
  });
}

// ============================================================================
// STICKY MODIFIERS & KEYBOARD DISPATCH
// ============================================================================

function activeModifiersList() {
  return Object.entries(modifierState)
    .filter(([, state]) => state > 0)
    .map(([mod]) => mod);
}

function syncModifierUI() {
  document.querySelectorAll('.mod-chip').forEach((btn) => {
    const mod = btn.dataset.mod;
    const st = modifierState[mod] || 0;
    btn.classList.toggle('armed', st === 1);
    btn.classList.toggle('locked', st === 2);
    btn.setAttribute('aria-pressed', String(st > 0));
  });
  macKeyboard.syncModifiers();
}

function toggleModifier(mod) {
  modifierState[mod] = ((modifierState[mod] || 0) + 1) % 3;
  syncModifierUI();
}

function consumeSingleShotModifiers() {
  let changed = false;
  for (const mod of Object.keys(modifierState)) {
    if (modifierState[mod] === 1) {
      modifierState[mod] = 0;
      changed = true;
    }
  }
  if (changed) syncModifierUI();
}

function sendKeyPress(code) {
  const mods = activeModifiersList();
  client.send({ t: 'key.tap', code, modifiers: mods });
  consumeSingleShotModifiers();
}

function handleSpecialFnKey(spec) {
  if (spec.gesture) {
    client.send({ t: 'gesture', name: spec.gesture });
    return;
  }
  if (spec.shortcut) {
    client.send({ t: 'shortcut', name: spec.shortcut });
    return;
  }
  if (spec.media === 'prev' || spec.media === 'play_pause' || spec.media === 'next') {
    client.send({ t: 'sys.media', action: spec.media });
  } else if (spec.media === 'mute') {
    const nextMuted = !(latestState?.muted ?? false);
    client.send({ t: 'sys.mute', muted: nextMuted });
  } else if (spec.media === 'vol_up') {
    const next = Math.min(100, (latestState?.volume ?? 50) + 6);
    client.send({ t: 'sys.volume', value: next });
  } else if (spec.media === 'vol_down') {
    const next = Math.max(0, (latestState?.volume ?? 50) - 6);
    client.send({ t: 'sys.volume', value: next });
  } else if (spec.media === 'brightness_up') {
    const next = Math.min(100, (latestState?.brightness ?? 75) + 8);
    client.send({ t: 'sys.brightness', value: next });
  } else if (spec.media === 'brightness_down') {
    const next = Math.max(0, (latestState?.brightness ?? 75) - 8);
    client.send({ t: 'sys.brightness', value: next });
  }
}

// Physical / Bluetooth keyboard passthrough when not focused on a form field
window.addEventListener('keydown', (e) => {
  if (!client.token) return;
  const tag = document.activeElement?.tagName;
  if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return;
  if (!$('settings-modal').hidden || !$('confirm-modal').hidden) return;

  const mods = [];
  if (e.metaKey || modifierState.cmd > 0) mods.push('cmd');
  if (e.altKey || modifierState.opt > 0) mods.push('opt');
  if (e.ctrlKey || modifierState.ctrl > 0) mods.push('ctrl');
  if (e.shiftKey || modifierState.shift > 0) mods.push('shift');
  if (modifierState.fn > 0) mods.push('fn');

  if (['Meta', 'Control', 'Alt', 'Shift'].includes(e.key)) return;

  e.preventDefault();
  client.send({ t: 'key.tap', code: e.code, key: e.key, modifiers: mods });
  consumeSingleShotModifiers();
});

// ============================================================================
// SUBSYSTEM INSTANCES
// ============================================================================

const screenCanvas = new ScreenCanvasController({
  canvas: $('mac-screen-canvas'),
  stage: $('screen-stage'),
  rippleEl: $('touch-ripple'),
  zoomPill: $('zoom-pill'),
  zoomValEl: $('zoom-pill-value'),
  resetZoomBtn: $('btn-reset-zoom'),
  client
});

const trackpad = new MagicTrackpad({
  surfaceEl: $('trackpad-surface'),
  scrollRailEl: $('scroll-rail'),
  telemetryEl: $('trackpad-telemetry'),
  dragLockBtn: $('btn-drag-lock'),
  leftBtn: $('btn-left-click'),
  rightBtn: $('btn-right-click'),
  middleBtn: $('btn-middle-click'),
  client
});

const macKeyboard = new MacKeyboard({
  container: $('mac-keyboard-root'),
  modifierState,
  onModifierToggle: toggleModifier,
  onKeyPress: sendKeyPress,
  onSpecialFn: handleSpecialFnKey
});

// ============================================================================
// DECK TABS, FLOATING DOCK & UI BINDINGS
// ============================================================================

let activeDeckTab = 'trackpad';

function activateDeckTab(tabName) {
  activeDeckTab = tabName;
  document.querySelectorAll('#deck-tabs .deck-tab').forEach((btn) => {
    const isActive = btn.dataset.tab === tabName;
    btn.classList.toggle('active', isActive);
    btn.setAttribute('aria-selected', String(isActive));
  });
  document.querySelectorAll('.deck-panel').forEach((panel) => {
    panel.classList.toggle('active', panel.id === `panel-${tabName}`);
  });

  const titles = {
    trackpad: 'Magic Trackpad',
    keyboard: 'Mac Keyboard',
    controls: 'System & Window Controls',
    apps: 'Mac Apps',
    files: 'Clipboard & Mac Files',
    terminal: 'Remote Mac Terminal'
  };
  if ($('drawer-title')) $('drawer-title').textContent = titles[tabName] || 'Mac Control Deck';
  document.body.classList.toggle('drawer-bottom-mode', tabName === 'keyboard');

  syncFloatingDockHighlights();

  if (tabName === 'files' && client.token) {
    loadDirectory(currentFilesPath);
    client.send({ t: 'clipboard.get' });
  }
}

function toggleDrawerForTab(tabName) {
  const isOpen = document.body.classList.contains('deck-drawer-open');
  if (isOpen && activeDeckTab === tabName) {
    document.body.classList.remove('deck-drawer-open');
  } else {
    activateDeckTab(tabName);
    document.body.classList.add('deck-drawer-open');
  }
  syncFloatingDockHighlights();
}

function syncFloatingDockHighlights() {
  const isOpen = document.body.classList.contains('deck-drawer-open');
  const map = {
    keyboard: 'dock-btn-keyboard',
    controls: 'dock-btn-controls',
    apps: 'dock-btn-apps',
    files: 'dock-btn-files',
    terminal: 'dock-btn-terminal'
  };
  for (const [tab, id] of Object.entries(map)) {
    const el = $(id);
    if (el) el.classList.toggle('active', isOpen && activeDeckTab === tab);
  }
}

document.querySelectorAll('#deck-tabs .deck-tab').forEach((btn) => {
  btn.addEventListener('click', () => activateDeckTab(btn.dataset.tab));
});

$('btn-close-deck')?.addEventListener('click', () => {
  document.body.classList.remove('deck-drawer-open');
  syncFloatingDockHighlights();
});

$('dock-btn-keyboard')?.addEventListener('click', () => toggleDrawerForTab('keyboard'));
$('dock-btn-controls')?.addEventListener('click', () => toggleDrawerForTab('controls'));
$('dock-btn-apps')?.addEventListener('click', () => toggleDrawerForTab('apps'));
$('dock-btn-files')?.addEventListener('click', () => toggleDrawerForTab('files'));
$('dock-btn-terminal')?.addEventListener('click', () => toggleDrawerForTab('terminal'));

$('dock-btn-mods')?.addEventListener('click', (e) => {
  const bar = $('floating-mod-bar');
  bar.hidden = !bar.hidden;
  e.currentTarget.classList.toggle('active', !bar.hidden);
});

document.querySelectorAll('#layout-switcher .seg-btn').forEach((btn) => {
  btn.addEventListener('click', () => applyLayout(btn.dataset.layout));
});

// Touch Bar & Floating Mod Bar modifiers + quick shortcuts
document.querySelectorAll('.mod-chip').forEach((btn) => {
  btn.addEventListener('click', () => {
    haptic(10);
    toggleModifier(btn.dataset.mod);
  });
});

document.querySelectorAll('[data-key]').forEach((btn) => {
  btn.addEventListener('click', () => {
    haptic(6);
    sendKeyPress(btn.dataset.key);
  });
});

document.querySelectorAll('[data-shortcut]').forEach((btn) => {
  btn.addEventListener('click', () => {
    haptic(8);
    client.send({ t: 'shortcut', name: btn.dataset.shortcut });
  });
});

document.querySelectorAll('[data-gesture]').forEach((btn) => {
  btn.addEventListener('click', () => {
    haptic(10);
    client.send({ t: 'gesture', name: btn.dataset.gesture });
  });
});

// Canvas zoom & Fit/Fill buttons
$('fab-zoom-in').addEventListener('click', () => screenCanvas.adjustZoom(0.35));
$('fab-zoom-out').addEventListener('click', () => screenCanvas.adjustZoom(-0.35));
$('fab-fit-mode').addEventListener('click', (e) => {
  const fill = screenCanvas.toggleFillMode();
  e.currentTarget.textContent = fill ? 'Fill' : 'Fit';
});

// Pointer mode toggle (Trackpad-on-Screen vs Direct Tap)
function syncPointerModeUI() {
  const isTrackpad = screenCanvas.pointerMode === 'trackpad';
  const lbl = $('pointer-mode-label');
  if (lbl) lbl.textContent = isTrackpad ? 'Trackpad' : 'Direct Tap';
  $('btn-touch-mode').classList.toggle('active', isTrackpad);
}
syncPointerModeUI();

$('btn-touch-mode').addEventListener('click', () => {
  const next = screenCanvas.pointerMode === 'trackpad' ? 'direct' : 'trackpad';
  screenCanvas.setPointerMode(next);
  syncPointerModeUI();
  showToast(
    next === 'trackpad'
      ? 'Trackpad-on-Screen: glide anywhere to move cursor, 2-finger scroll'
      : 'Direct Tap: tap exact spot on Mac screen to click',
    'info'
  );
});

// Fullscreen & Pure Full-Bleed Chrome toggle
$('btn-fullscreen')?.addEventListener('click', () => {
  if (!document.fullscreenElement) {
    document.documentElement.requestFullscreen?.().catch(() => {
      showToast('Tip: Use Share → Add to Home Screen for native iOS fullscreen', 'info');
    });
  } else {
    document.exitFullscreen?.().catch(() => {});
  }
});

$('btn-hide-chrome')?.addEventListener('click', () => {
  document.body.classList.add('chrome-hidden');
  document.body.classList.remove('deck-drawer-open');
  $('btn-restore-chrome').hidden = false;
});

$('btn-restore-chrome')?.addEventListener('click', () => {
  document.body.classList.remove('chrome-hidden');
  $('btn-restore-chrome').hidden = true;
});

// Top bar controls
$('display-select').addEventListener('change', (e) => {
  client.send({ t: 'sys.display', index: Number(e.target.value) });
});

$('btn-audio-toggle').addEventListener('click', (e) => {
  const next = !client.audioEnabled;
  client.setAudioEnabled(next);
  e.currentTarget.classList.toggle('active', next);
  client.send({ t: 'stream.config', audio: next });
  showToast(next ? 'Mac system audio streaming ON' : 'Mac audio muted', 'info');
});

// Native keyboard text / dictation bridge
$('native-text-form').addEventListener('submit', (e) => {
  e.preventDefault();
  const input = $('native-text-input');
  const text = input.value;
  if (!text) return;
  client.send({ t: 'key.text', text });
  input.value = '';
  haptic(6);
});

$('btn-send-enter').addEventListener('click', () => {
  const input = $('native-text-input');
  if (input.value) {
    client.send({ t: 'key.text', text: input.value });
    input.value = '';
  }
  client.send({ t: 'key.tap', code: 'Enter', modifiers: [] });
  haptic(8);
});

$('btn-fn-row-mode').addEventListener('click', (e) => {
  const next = !macKeyboard.fnMode;
  macKeyboard.setFnMode(next);
  e.currentTarget.setAttribute('aria-pressed', String(next));
  e.currentTarget.textContent = next ? 'Media' : 'F1–F12';
});

// ============================================================================
// SYSTEM, MEDIA, WINDOW MANAGER & POWER
// ============================================================================

let volDebounce = null;
$('slider-volume').addEventListener('input', (e) => {
  const val = Number(e.target.value);
  $('val-volume').textContent = `${val}%`;
  clearTimeout(volDebounce);
  volDebounce = setTimeout(() => client.send({ t: 'sys.volume', value: val }), 60);
});

$('btn-mute').addEventListener('click', () => {
  const nextMuted = !(latestState?.muted ?? false);
  client.send({ t: 'sys.mute', muted: nextMuted });
  haptic(8);
});

let brightDebounce = null;
$('slider-brightness').addEventListener('input', (e) => {
  const val = Number(e.target.value);
  $('val-brightness').textContent = `${val}%`;
  clearTimeout(brightDebounce);
  brightDebounce = setTimeout(() => client.send({ t: 'sys.brightness', value: val }), 80);
});

document.querySelectorAll('[data-media]').forEach((btn) => {
  btn.addEventListener('click', () => {
    client.send({ t: 'sys.media', action: btn.dataset.media });
    haptic(10);
  });
});

document.querySelectorAll('[data-tile]').forEach((btn) => {
  btn.addEventListener('click', () => {
    client.send({ t: 'window.tile', layout: btn.dataset.tile });
    haptic(8);
  });
});

$('toggle-dark-mode').addEventListener('click', () => {
  client.send({ t: 'sys.toggle', name: 'dark_mode', value: !(latestState?.darkMode ?? true) });
  haptic(10);
});

$('toggle-caffeinate').addEventListener('click', () => {
  client.send({ t: 'sys.toggle', name: 'caffeinate', value: !(latestState?.caffeinate ?? false) });
  haptic(10);
});

document.querySelectorAll('[data-power]').forEach((btn) => {
  btn.addEventListener('click', () => {
    const action = btn.dataset.power;
    if (action === 'restart' || action === 'shutdown') {
      pendingConfirmAction = action;
      $('confirm-title').textContent = action === 'restart' ? 'Restart Your Mac?' : 'Shut Down Your Mac?';
      $('confirm-message').textContent =
        action === 'restart'
          ? 'Your Mac will restart immediately and disconnect MacDeck until it boots back up.'
          : 'Your Mac will power off completely. You will need physical access to turn it back on.';
      $('confirm-modal').hidden = false;
    } else {
      client.send({ t: 'sys.power', action, confirm: true });
      showToast(`Sent "${action.replace('_', ' ')}" to Mac`, 'info');
    }
  });
});

$('btn-confirm-cancel').addEventListener('click', () => {
  pendingConfirmAction = null;
  $('confirm-modal').hidden = true;
});

$('btn-confirm-ok').addEventListener('click', () => {
  if (pendingConfirmAction) {
    client.send({ t: 'sys.power', action: pendingConfirmAction, confirm: true });
    showToast(`Executed ${pendingConfirmAction}`, 'warn');
  }
  pendingConfirmAction = null;
  $('confirm-modal').hidden = true;
});

// ============================================================================
// APPS SWITCHER & LAUNCHER
// ============================================================================

function renderApps(state) {
  if (!state) return;
  const query = ($('apps-search').value || '').trim().toLowerCase();

  const runningRoot = $('running-apps-list');
  runningRoot.innerHTML = '';
  const running = (state.runningApps || []).filter((a) => !query || a.name.toLowerCase().includes(query));

  for (const app of running) {
    const row = document.createElement('div');
    row.className = `list-row ${app.isActive ? 'active-item' : ''}`;
    row.innerHTML = `
      <div class="list-row-main">
        <span class="list-row-title">${escapeHtml(app.name)}</span>
        <span class="list-row-sub">${app.isActive ? 'Active frontmost' : (app.isHidden ? 'Hidden' : app.bundleId)}</span>
      </div>
      <div class="list-row-actions">
        <button type="button" class="btn btn-surface btn-xs" data-act="focus">Focus</button>
        <button type="button" class="btn btn-ghost btn-xs" data-act="hide">Hide</button>
        <button type="button" class="btn btn-danger-subtle btn-xs" data-act="quit">Quit</button>
      </div>
    `;
    row.querySelector('[data-act="focus"]').addEventListener('click', () => client.send({ t: 'app.activate', bundleId: app.bundleId }));
    row.querySelector('[data-act="hide"]').addEventListener('click', () => client.send({ t: 'app.hide', bundleId: app.bundleId }));
    row.querySelector('[data-act="quit"]').addEventListener('click', () => client.send({ t: 'app.quit', bundleId: app.bundleId }));
    runningRoot.appendChild(row);
  }

  const installedRoot = $('installed-apps-list');
  installedRoot.innerHTML = '';
  const installed = (state.installedApps || [])
    .filter((a) => !query || a.name.toLowerCase().includes(query))
    .slice(0, 40);

  for (const app of installed) {
    const row = document.createElement('div');
    row.className = 'list-row';
    row.innerHTML = `
      <div class="list-row-main">
        <span class="list-row-title">${escapeHtml(app.name)}</span>
        <span class="list-row-sub">${escapeHtml(app.path)}</span>
      </div>
      <div class="list-row-actions">
        <button type="button" class="btn btn-primary btn-xs">Open</button>
      </div>
    `;
    row.querySelector('button').addEventListener('click', () => {
      client.send({ t: 'app.launch', nameOrPath: app.path || app.name });
      showToast(`Opening ${app.name}`, 'info');
    });
    installedRoot.appendChild(row);
  }
}

$('apps-search').addEventListener('input', () => renderApps(latestState));
$('btn-refresh-apps').addEventListener('click', async () => {
  try {
    const res = await client.apiFetch('/api/state');
    const data = await res.json();
    applyHostState(data);
  } catch {}
});

// ============================================================================
// CLIPBOARD SYNC & MAC FILE TRANSFER
// ============================================================================

$('btn-clip-pull').addEventListener('click', () => {
  client.send({ t: 'clipboard.get' });
  showToast('Pulled Mac clipboard', 'info');
});

$('btn-clip-push').addEventListener('click', () => {
  client.send({ t: 'clipboard.set', text: $('clipboard-textarea').value, paste: false });
});

$('btn-clip-paste').addEventListener('click', () => {
  client.send({ t: 'clipboard.set', text: $('clipboard-textarea').value, paste: true });
});

$('btn-clip-copy-local').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText($('clipboard-textarea').value);
    showToast('Copied to phone clipboard', 'success');
  } catch {
    showToast('Tap inside the text box to copy manually', 'warn');
  }
});

client.on('clipboard', (text) => {
  $('clipboard-textarea').value = text;
});

async function loadDirectory(path) {
  try {
    let data;
    try {
      data = await client.rpc('files.list', { path: path || '~' });
    } catch {
      const res = await client.apiFetch(`/api/files?path=${encodeURIComponent(path || '~')}`);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      data = await res.json();
    }
    currentFilesPath = data.path;
    parentFilesPath = data.parent || null;
    $('files-current-path').textContent = data.path;
    renderFilesList(data.entries || []);
  } catch (err) {
    showToast(`File browse error: ${err.message}`, 'error');
  }
}

function renderFilesList(entries) {
  const root = $('files-list');
  root.innerHTML = '';
  if (entries.length === 0) {
    root.innerHTML = '<div class="list-row"><span class="list-row-sub">Empty folder</span></div>';
    return;
  }

  for (const item of entries) {
    const row = document.createElement('div');
    row.className = 'list-row';
    const icon = item.isDirectory ? '📁' : '📄';
    const sizeText = item.isDirectory ? 'Folder' : formatBytes(item.size);
    row.innerHTML = `
      <div class="list-row-main">
        <span class="list-row-title">${icon} ${escapeHtml(item.name)}</span>
        <span class="list-row-sub">${sizeText}</span>
      </div>
      <div class="list-row-actions">
        ${item.isDirectory
          ? '<button type="button" class="btn btn-surface btn-xs" data-act="open">Open</button>'
          : '<button type="button" class="btn btn-primary btn-xs" data-act="dl">Download</button>'}
        <button type="button" class="btn btn-ghost btn-xs" data-act="reveal">Finder</button>
      </div>
    `;
    if (item.isDirectory) {
      row.querySelector('[data-act="open"]').addEventListener('click', () => loadDirectory(item.path));
    } else {
      row.querySelector('[data-act="dl"]').addEventListener('click', () => {
        const dlUrl = `/api/files/download?path=${encodeURIComponent(item.path)}&token=${encodeURIComponent(client.token)}`;
        window.open(dlUrl, '_blank');
      });
    }
    row.querySelector('[data-act="reveal"]').addEventListener('click', async () => {
      try {
        await client.rpc('files.reveal', { path: item.path });
      } catch {
        await client.apiFetch('/api/files/reveal', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ path: item.path })
        });
      }
      showToast(`Revealed ${item.name} in Finder`, 'info');
    });
    root.appendChild(row);
  }
}

document.querySelectorAll('.quick-paths [data-path]').forEach((btn) => {
  btn.addEventListener('click', () => loadDirectory(btn.dataset.path));
});

$('btn-files-up').addEventListener('click', () => {
  if (parentFilesPath) loadDirectory(parentFilesPath);
});

$('file-upload-input').addEventListener('change', async (e) => {
  const files = Array.from(e.target.files || []);
  for (const file of files) {
    try {
      const targetDir = currentFilesPath || '~/Downloads';
      const url = `/api/files/upload?dir=${encodeURIComponent(targetDir)}&name=${encodeURIComponent(file.name)}`;
      const res = await client.apiFetch(url, { method: 'POST', body: file });
      if (res.ok) {
        showToast(`Uploaded ${file.name} to Mac`, 'success');
      } else {
        showToast(`Failed to upload ${file.name}`, 'error');
      }
    } catch (err) {
      showToast(err.message, 'error');
    }
  }
  e.target.value = '';
  loadDirectory(currentFilesPath);
});

// ============================================================================
// REMOTE TERMINAL
// ============================================================================

async function runTerminalCommand(cmd) {
  const trimmed = cmd.trim();
  if (!trimmed) return;
  const outEl = $('terminal-output');
  outEl.textContent += `\n$ ${trimmed}\n`;
  outEl.scrollTop = outEl.scrollHeight;

  try {
    let data;
    try {
      data = await client.rpc('terminal.exec', { command: trimmed });
    } catch {
      const res = await client.apiFetch('/api/terminal/exec', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ command: trimmed })
      });
      data = await res.json();
    }
    if (data.stdout) outEl.textContent += data.stdout;
    if (data.stderr) outEl.textContent += `[stderr] ${data.stderr}`;
    if (!data.stdout && !data.stderr) outEl.textContent += `(exit ${data.exitCode ?? 0})\n`;
  } catch (err) {
    outEl.textContent += `[error] ${err.message}\n`;
  }
  outEl.scrollTop = outEl.scrollHeight;
}

$('terminal-form').addEventListener('submit', (e) => {
  e.preventDefault();
  const input = $('terminal-input');
  const cmd = input.value;
  input.value = '';
  runTerminalCommand(cmd);
});

document.querySelectorAll('.terminal-presets [data-cmd]').forEach((btn) => {
  btn.addEventListener('click', () => runTerminalCommand(btn.dataset.cmd));
});

$('btn-term-clear').addEventListener('click', () => {
  $('terminal-output').textContent = 'MacDeck Remote Shell cleared.';
});

// ============================================================================
// SETTINGS MODAL
// ============================================================================

$('btn-stream-settings').addEventListener('click', () => {
  $('cfg-sensitivity').value = String(trackpad.sensitivity);
  $('cfg-sens-val').textContent = `${trackpad.sensitivity.toFixed(1)}×`;
  $('settings-modal').hidden = false;
});

$('btn-close-settings').addEventListener('click', () => {
  $('settings-modal').hidden = true;
});

$('cfg-fps').addEventListener('input', (e) => { $('cfg-fps-val').textContent = `${e.target.value} fps`; });
$('cfg-quality').addEventListener('input', (e) => { $('cfg-quality-val').textContent = `${e.target.value}%`; });
$('cfg-scale').addEventListener('input', (e) => { $('cfg-scale-val').textContent = `${e.target.value}%`; });
$('cfg-sensitivity').addEventListener('input', (e) => {
  const v = Number(e.target.value);
  $('cfg-sens-val').textContent = `${v.toFixed(1)}×`;
  trackpad.setSensitivity(v);
  screenCanvas.setSensitivity(v);
});

$('btn-apply-settings').addEventListener('click', () => {
  const cfg = {
    t: 'stream.config',
    codec: $('cfg-codec').value,
    fps: Number($('cfg-fps').value),
    quality: Number($('cfg-quality').value),
    scale: Number($('cfg-scale').value) / 100,
    displayIndex: Number($('display-select').value),
    audio: client.audioEnabled
  };
  client.send(cfg);
  $('settings-modal').hidden = true;
  showToast('Stream settings applied', 'success');
});

$('btn-unpair').addEventListener('click', () => {
  $('settings-modal').hidden = true;
  client.unpair();
});

$('btn-update-macdeck')?.addEventListener('click', () => {
  $('settings-modal').hidden = true;
  client.send({ t: 'sys.update' });
  showToast('Updating MacDeck on your Mac (~15s)…', 'info');
  // Auto-reload once the restarted host comes back up
  let sawDisconnect = false;
  const onStatus = (st) => {
    if (st === 'disconnected') sawDisconnect = true;
    if (st === 'connected' && sawDisconnect) {
      location.reload();
    }
  };
  client.on('status', onStatus);
});

// ============================================================================
// STATE SYNCHRONIZATION & PAIRING LIFECYCLE
// ============================================================================

function applyHostState(state) {
  latestState = state;
  $('top-host-name').textContent = state.hostname || 'Mac';
  $('paused-banner').hidden = !state.paused;

  // Displays dropdown (updates immediately whenever displays are added, closed, or renamed)
  const sel = $('display-select');
  const displays = state.displays || [];
  const dispSig = displays.map((d) => `${d.index}:${d.id}:${d.name}:${d.width}x${d.height}`).join('|');
  if (displays.length > 0 && sel.dataset.sig !== dispSig) {
    sel.dataset.sig = dispSig;
    sel.innerHTML = '';
    for (const d of displays) {
      const opt = document.createElement('option');
      opt.value = String(d.index);
      opt.textContent = d.name || `Display ${d.index + 1}`;
      sel.appendChild(opt);
    }
  }
  sel.value = String(state.activeDisplayIndex ?? 0);

  // Sliders & toggles
  $('slider-volume').value = String(state.volume ?? 50);
  $('val-volume').textContent = `${state.volume ?? 50}%`;
  $('btn-mute').setAttribute('aria-pressed', String(Boolean(state.muted)));
  $('btn-mute').textContent = state.muted ? 'Muted' : 'Vol';

  $('slider-brightness').value = String(state.brightness ?? 75);
  $('val-brightness').textContent = `${state.brightness ?? 75}%`;

  $('toggle-dark-mode').setAttribute('aria-pressed', String(Boolean(state.darkMode)));
  $('state-dark-mode').textContent = state.darkMode ? 'On' : 'Off';

  $('toggle-caffeinate').setAttribute('aria-pressed', String(Boolean(state.caffeinate)));
  $('state-caffeinate').textContent = state.caffeinate ? 'Active' : 'Off';

  $('sys-active-app').textContent = state.activeApp || 'Finder';
  if (state.battery) {
    $('sys-battery-badge').textContent = state.battery.present
      ? `${state.battery.percent}% ${state.battery.charging ? '⚡' : ''}`
      : state.battery.source || 'AC';
  }
  if (state.telemetry) {
    $('sys-telemetry-badge').textContent = `CPU ${state.telemetry.cpuPercent}% · ${state.telemetry.memoryUsedGB}/${state.telemetry.memoryTotalGB} GB`;
  }

  // Settings network details
  if (state.network) {
    $('info-hostname').textContent = `${state.hostname} (${state.mode})`;
    $('info-tailscale').textContent = state.network.tailscaleUrl || 'Not active';
    $('info-lan').textContent = state.network.lanUrl || 'Local';
  }
  if (state.permissions) {
    $('info-perms').textContent = `Screen=${state.permissions.screenRecording ? 'OK' : 'Needed'}, Access=${state.permissions.accessibility ? 'OK' : 'Needed'}`;
  }

  renderApps(state);
}

client.on('status', (st) => {
  const dot = $('conn-dot');
  dot.classList.remove('connected', 'disconnected');
  if (st === 'connected') dot.classList.add('connected');
  if (st === 'disconnected') dot.classList.add('disconnected');
});

client.on('metrics', ({ fps, rttMs }) => {
  const rtt = rttMs != null ? `${rttMs} ms` : '-- ms';
  $('top-host-meta').textContent = `${fps} fps · ${rtt}`;
});

client.on('frame', (frame) => screenCanvas.drawFrame(frame));
client.on('state', (state) => applyHostState(state));
client.on('toast', ({ level, message }) => showToast(message, level));

client.on('unpaired', () => {
  $('app-shell').hidden = true;
  $('pairing-overlay').hidden = false;
  showToast('Disconnected from Mac', 'warn');
});

function enterWorkspace() {
  $('pairing-overlay').hidden = true;
  $('app-shell').hidden = false;
  applyLayout(chooseSmartInitialLayout(), false);
  client.connect();
  requestWakeLock();
}

$('pair-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const errEl = $('pair-error');
  errEl.hidden = true;
  const pin = $('pair-pin-input').value;
  const dev = $('pair-device-input').value;

  try {
    $('pair-submit-btn').disabled = true;
    await client.pair(pin, dev);
    enterWorkspace();
  } catch (err) {
    errEl.textContent = err.message;
    errEl.hidden = false;
  } finally {
    $('pair-submit-btn').disabled = false;
  }
});

// ============================================================================
// BOOTSTRAP
// ============================================================================

async function bootstrap() {
  $('pair-device-input').value = client.deviceName || detectDeviceName();

  // Register PWA Service Worker
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js').catch(() => {});
  }

  // Check URL query ?pin=XXXXXX (from Mac Menu Bar QR code!)
  const params = new URLSearchParams(location.search);
  const qrPin = params.get('pin');
  if (qrPin) {
    $('pair-pin-input').value = qrPin;
    // Strip PIN from address bar history for hygiene
    history.replaceState({}, '', location.pathname);
  }

  // Check host health
  try {
    const health = await client.checkHealth();
    $('pair-status-dot').classList.add('online');
    $('pair-host-label').textContent = `${health.hostname || 'Mac'} · ${health.mode === 'simulator' ? 'Interactive Simulator' : 'macOS Native Host'}`;
    $('pair-network-text').textContent = health.tailscaleUrl
      ? `Tailscale ready: ${health.tailscaleUrl}`
      : (health.lanUrl ? `Local network: ${health.lanUrl}` : 'Host reachable');

    // Auto-pair if QR PIN was scanned and we aren't paired yet
    if (qrPin && !client.token) {
      await client.pair(qrPin, $('pair-device-input').value);
      enterWorkspace();
      return;
    }
  } catch {
    $('pair-host-label').textContent = 'Host unreachable — check MacDeck on your Mac';
    $('pair-network-text').textContent = 'Ensure Tailscale is connected on both Mac and phone.';
  }

  if (client.token) {
    enterWorkspace();
  }
}

function escapeHtml(str) {
  return String(str).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  }[c]));
}

function formatBytes(bytes) {
  if (!bytes || bytes < 1024) return `${bytes || 0} B`;
  const units = ['KB', 'MB', 'GB'];
  let val = bytes / 1024;
  let u = 0;
  while (val >= 1024 && u < units.length - 1) { val /= 1024; u += 1; }
  return `${val.toFixed(1)} ${units[u]}`;
}

bootstrap();
