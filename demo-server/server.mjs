#!/usr/bin/env node
/**
 * MacDeck Interactive macOS Simulator Server (Zero External Dependencies)
 * Speaks the MacDeck protocol. docs/PROTOCOL.md lists where it differs from mac-agent.
 * Terminal commands run for real, so use it only on a network you trust.
 */
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { spawn, exec } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const WEB_ROOT = path.resolve(__dirname, '../web-client');
const PORT = Number(process.env.PORT || process.argv.find((a) => a.startsWith('--port='))?.split('=')[1] || 9455);
const PAIRING_PIN = process.env.MACDECK_PIN || '246810';
const SANDBOX_FILES = path.resolve(__dirname, 'sandbox-home');

fs.mkdirSync(path.join(SANDBOX_FILES, 'Desktop'), { recursive: true });
fs.mkdirSync(path.join(SANDBOX_FILES, 'Downloads'), { recursive: true });
fs.mkdirSync(path.join(SANDBOX_FILES, 'Documents'), { recursive: true });
if (!fs.existsSync(path.join(SANDBOX_FILES, 'Desktop', 'Welcome-MacDeck.txt'))) {
  fs.writeFileSync(
    path.join(SANDBOX_FILES, 'Desktop', 'Welcome-MacDeck.txt'),
    'MacDeck File Transfer Ready!\nYou can download files to your iPhone or Galaxy Z Fold 7 or upload files straight to your Mac.\n'
  );
}

// ============================================================================
// SIMULATED MAC STATE
// ============================================================================

const sessions = new Map();
const failedPins = new Map();
const wsClients = new Set();

const sim = {
  hostname: "MacBook Pro (Simulator)",
  paused: false,
  activeDisplayIndex: 0,
  displays: [
    { index: 0, id: 1, name: "Built-in Liquid Retina XDR", width: 1280, height: 800, scale: 2.0, isPrimary: true },
    { index: 1, id: 2, name: "Studio Display 5K", width: 1280, height: 800, scale: 2.0, isPrimary: false }
  ],
  volume: 65,
  muted: false,
  brightness: 82,
  darkMode: true,
  caffeinate: false,
  activeApp: "Notes",
  runningApps: [
    { name: "Notes", bundleId: "com.apple.Notes", pid: 410, isActive: true, isHidden: false },
    { name: "Safari", bundleId: "com.apple.Safari", pid: 512, isActive: false, isHidden: false },
    { name: "Terminal", bundleId: "com.apple.Terminal", pid: 620, isActive: false, isHidden: false },
    { name: "VS Code", bundleId: "com.microsoft.VSCode", pid: 788, isActive: false, isHidden: false },
    { name: "Music", bundleId: "com.apple.Music", pid: 901, isActive: false, isHidden: false }
  ],
  installedApps: [
    { name: "Finder", path: "/System/Library/CoreServices/Finder.app" },
    { name: "Safari", path: "/Applications/Safari.app" },
    { name: "Notes", path: "/System/Applications/Notes.app" },
    { name: "Terminal", path: "/System/Applications/Utilities/Terminal.app" },
    { name: "Messages", path: "/System/Applications/Messages.app" },
    { name: "Music", path: "/System/Applications/Music.app" },
    { name: "System Settings", path: "/System/Applications/System Settings.app" },
    { name: "VS Code", path: "/Applications/Visual Studio Code.app" }
  ],
  clipboard: "https://macbook-pro.tailnet.ts.net — Synced from MacDeck",
  stream: { displayIndex: 0, fps: 20, quality: 72, scale: 0.85, codec: "auto", audio: false },
  cursorX: 640,
  cursorY: 360,
  window: { x: 140, y: 82, w: 960, h: 570 },
  spaceIndex: 1,
  missionControl: false,
  spotlight: false,
  spotlightQuery: "",
  typedBuffer: "MacDeck Remote Control ready over Tailscale.\nTry trackpad gestures, Mac shortcuts, window tiling, or typing!",
  recentEvents: ["Connected to MacDeck simulator"],
  hud: null,
  hudUntil: 0
};

function logEvent(msg) {
  sim.recentEvents.push(msg);
  if (sim.recentEvents.length > 20) sim.recentEvents.shift();
}

function showHud(label, percent = null) {
  sim.hud = { label, percent };
  sim.hudUntil = Date.now() + 2000;
}

function buildStateSnapshot() {
  const memTotal = Number((os.totalmem() / 1073741824).toFixed(1));
  const memUsed = Number(((os.totalmem() - os.freemem()) / 1073741824).toFixed(1));
  return {
    app: "MacDeck",
    version: "2.0.0",
    mode: "simulator",
    hostname: sim.hostname,
    osVersion: "macOS 15.4 (Simulator)",
    paused: sim.paused,
    activeDisplayIndex: sim.activeDisplayIndex,
    displays: sim.displays,
    volume: sim.volume,
    muted: sim.muted,
    brightness: sim.brightness,
    darkMode: sim.darkMode,
    caffeinate: sim.caffeinate,
    battery: { present: true, percent: 91, charging: true, source: "AC Power" },
    telemetry: { cpuPercent: 14.2, memoryUsedGB: memUsed, memoryTotalGB: memTotal, uptimeSec: Math.floor(os.uptime()) },
    activeApp: sim.activeApp,
    runningApps: sim.runningApps,
    installedApps: sim.installedApps,
    clipboardPreview: sim.clipboard.slice(0, 240),
    network: {
      hostname: sim.hostname,
      port: PORT,
      lanIP: "127.0.0.1",
      lanUrl: `http://127.0.0.1:${PORT}`,
      tailscaleIP: "100.64.0.42",
      tailscaleDNS: "macbook-pro.tailnet.ts.net",
      tailscaleUrl: "https://macbook-pro.tailnet.ts.net",
      tailscaleServeActive: true,
      preferredUrl: `http://127.0.0.1:${PORT}`
    },
    permissions: { screenRecording: true, accessibility: true },
    stream: sim.stream
  };
}

// ============================================================================
// PERSISTENT PYTHON JPEG FRAME WORKER
// ============================================================================

const renderer = spawn('python3', [path.join(__dirname, 'frame_renderer.py')], { stdio: ['pipe', 'pipe', 'inherit'] });
let renderBuffer = Buffer.alloc(0);
let pendingRenderResolve = null;

renderer.stdout.on('data', (chunk) => {
  renderBuffer = Buffer.concat([renderBuffer, chunk]);
  while (renderBuffer.length >= 4 && pendingRenderResolve) {
    const len = renderBuffer.readUInt32BE(0);
    if (renderBuffer.length < 4 + len) break;
    const jpeg = renderBuffer.subarray(4, 4 + len);
    renderBuffer = renderBuffer.subarray(4 + len);
    const resolve = pendingRenderResolve;
    pendingRenderResolve = null;
    resolve(Buffer.from(jpeg));
  }
});

function renderFrameAsync() {
  if (pendingRenderResolve) return Promise.resolve(null);
  return new Promise((resolve) => {
    pendingRenderResolve = resolve;
    const now = new Date();
    const clock = now.toTimeString().slice(0, 5);
    const payload = {
      darkMode: sim.darkMode,
      activeDisplayIndex: sim.activeDisplayIndex,
      quality: sim.stream.quality,
      scale: sim.stream.scale,
      activeApp: sim.activeApp,
      battery: { percent: 91 },
      volume: sim.volume,
      muted: sim.muted,
      brightness: sim.brightness,
      clock,
      window: sim.window,
      spaceIndex: sim.spaceIndex,
      missionControl: sim.missionControl,
      spotlight: sim.spotlight,
      spotlightQuery: sim.spotlightQuery,
      typedBuffer: sim.typedBuffer,
      recentEvents: sim.recentEvents,
      cursorX: sim.cursorX,
      cursorY: sim.cursorY,
      // Native apps draw the pointer themselves.
      showsCursor: !wsClients.size || [...wsClients].some((c) => !c.drawsCursor),
      hud: Date.now() < sim.hudUntil ? sim.hud : null
    };
    renderer.stdin.write(JSON.stringify(payload) + '\n');
  });
}

let savedLists = null;
let frameSeq = 0;
function encodePacket(type, flags, displayId, width, height, seq, payload) {
  const header = Buffer.alloc(16);
  header.writeUInt8(type, 0);
  header.writeUInt8(flags, 1);
  header.writeUInt16BE(displayId, 2);
  header.writeUInt16BE(width, 4);
  header.writeUInt16BE(height, 6);
  header.writeUInt32BE(seq >>> 0, 8);
  header.writeUInt32BE((Date.now() >>> 0), 12);
  return Buffer.concat([header, payload]);
}

let streamTimer = null;
function startStreamingLoop() {
  if (streamTimer) return;
  const tick = async () => {
    if (wsClients.size === 0) {
      streamTimer = null;
      return;
    }
    const jpeg = await renderFrameAsync();
    if (jpeg && jpeg.length > 0) {
      frameSeq = (frameSeq + 1) >>> 0;
      const w = Math.max(320, Math.floor(1280 * sim.stream.scale) & ~1);
      const h = Math.max(200, Math.floor(800 * sim.stream.scale) & ~1);
      const packet = encodePacket(0x01, 0x03, sim.activeDisplayIndex, w, h, frameSeq, jpeg);
      for (const client of wsClients) {
        client.sendBinary(packet);
      }
    }
    const intervalMs = Math.max(50, Math.round(1000 / Math.min(24, sim.stream.fps || 15)));
    streamTimer = setTimeout(tick, intervalMs);
  };
  tick();
}

// ============================================================================
// MINIMAL RFC 6455 WEBSOCKET CONNECTION
// ============================================================================

class SimpleWSClient {
  constructor(socket, token, deviceName) {
    this.socket = socket;
    this.token = token;
    this.deviceName = deviceName;
    this.buffer = Buffer.alloc(0);
    this.closed = false;

    socket.on('data', (chunk) => {
      this.buffer = Buffer.concat([this.buffer, chunk]);
      this.parseFrames();
    });
    socket.on('close', () => this.cleanup());
    socket.on('error', () => this.cleanup());
  }

  cleanup() {
    if (this.closed) return;
    this.closed = true;
    wsClients.delete(this);
  }

  sendFrame(opcode, payload) {
    if (this.closed || this.socket.destroyed) return;
    const len = payload.length;
    let header;
    if (len < 126) {
      header = Buffer.from([0x80 | opcode, len]);
    } else if (len <= 65535) {
      header = Buffer.alloc(4);
      header[0] = 0x80 | opcode;
      header[1] = 126;
      header.writeUInt16BE(len, 2);
    } else {
      header = Buffer.alloc(10);
      header[0] = 0x80 | opcode;
      header[1] = 127;
      header.writeBigUInt64BE(BigInt(len), 2);
    }
    this.socket.write(Buffer.concat([header, payload]));
  }

  sendJSON(obj) {
    this.sendFrame(0x01, Buffer.from(JSON.stringify(obj), 'utf8'));
  }

  sendBinary(buf) {
    this.sendFrame(0x02, buf);
  }

  parseFrames() {
    while (this.buffer.length >= 2) {
      const b0 = this.buffer[0];
      const b1 = this.buffer[1];
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let len = b1 & 0x7f;
      let offset = 2;

      if (len === 126) {
        if (this.buffer.length < 4) return;
        len = this.buffer.readUInt16BE(2);
        offset = 4;
      } else if (len === 127) {
        if (this.buffer.length < 10) return;
        len = Number(this.buffer.readBigUInt64BE(2));
        offset = 10;
      }

      const maskLen = masked ? 4 : 0;
      const total = offset + maskLen + len;
      if (this.buffer.length < total) return;

      const payload = Buffer.from(this.buffer.subarray(offset + maskLen, total));
      if (masked) {
        const mask = this.buffer.subarray(offset, offset + 4);
        for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
      }
      this.buffer = this.buffer.subarray(total);

      if (opcode === 0x01) {
        handleWSMessage(this, payload.toString('utf8'));
      } else if (opcode === 0x08) {
        this.socket.end();
        this.cleanup();
        return;
      } else if (opcode === 0x09) {
        this.sendFrame(0x0a, payload);
      }
    }
  }
}

// A pretend task, so "Ask Your Mac" can be tried without NOCA. It does nothing to this computer.
const TASK_STEPS = ['Look at the desktop', 'Make a folder called Screenshots', 'Move the screenshots into it', 'Check that nothing was missed'];
const demoPlace = { id: 'demo', name: 'This Mac', isThisMac: true };

function isTaskOver() { return ['done', 'failed', 'stopped'].includes(sim.task?.state); }

function assistantStatus() {
  if (!sim.task) return { places: [demoPlace] };
  const { at, wasAllowed, ask, ...task } = sim.task;
  const steps = TASK_STEPS.map((title, i) => ({
    id: String(i + 1), title, state: i < at ? 'done' : i === at && !isTaskOver() ? 'working' : 'waiting'
  }));
  return { places: [demoPlace], task: { ...task, steps: task.state === 'starting' ? [] : steps, ...(ask ? { ask } : {}) } };
}

function sendAssistant() {
  for (const c of wsClients) if (c.drawsCursor) c.sendJSON({ t: 'assistant', data: assistantStatus() });
}

function changeTask(fields) {
  Object.assign(sim.task, fields);
  sendAssistant();
}

function beginTask(request) {
  sim.task = {
    id: `demo-${Date.now()}`, request, place: demoPlace, state: 'starting', doing: 'Making a plan',
    ask: null, answer: '', unmet: [], problem: '', isLost: false, at: 0, wasAllowed: false
  };
  sendAssistant();
}

setInterval(() => {
  const task = sim.task;
  if (task?.state === 'starting') changeTask({ state: 'working', doing: 'Looking at the screen' });
  else if (task?.state !== 'working') return;
  else if (task.at === 2 && !task.wasAllowed) {
    changeTask({ state: 'asking', ask: { id: `ask-${task.id}`, question: 'Approve this action?', actions: [
      { title: 'Run a command', detail: 'mv ~/Desktop/Screenshot*.png ~/Desktop/Screenshots/' }
    ] } });
  } else if (task.at === TASK_STEPS.length - 1) {
    changeTask({ state: 'done', at: TASK_STEPS.length, answer: 'Your screenshots are in a new folder on the desktop.' });
  } else {
    changeTask({ at: task.at + 1, doing: task.at === 0 ? 'Click' : 'Thinking' });
  }
}, 1500);

function broadcastState() {
  const snap = buildStateSnapshot();
  for (const c of wsClients) {
    c.sendJSON({ t: 'state', data: snap });
  }
}

// A 1x arrow pointer, as the Mac app sends it.
const CURSOR_IMAGE = {
  t: 'cursor.image', w: 17, h: 23, hx: 4, hy: 4,
  png: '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'
};

function reportPointer(client, number) {
  if (client.drawsCursor) client.sendJSON({ t: 'cursor', x: sim.cursorX / 1280, y: sim.cursorY / 800, n: number });
}

function handleWSMessage(client, text) {
  let msg;
  try { msg = JSON.parse(text); } catch { return; }
  // As on a real Mac, touching the desktop takes it back from the assistant.
  if (/^(mouse|key)\.|^(gesture|shortcut)$/.test(msg.t) && sim.task?.state === 'working') changeTask({ state: 'paused' });
  dispatch(client, msg);
  if (msg.t?.startsWith('mouse.') && msg.n) reportPointer(client, msg.n);
}

function dispatch(client, msg) {

  switch (msg.t) {
    case 'ping':
      client.sendJSON({ t: 'pong', ts: msg.ts, hostTs: Date.now() });
      return;
    case 'stream.ack':
      return;
    case 'assistant.start':
      if (typeof msg.text === 'string' && msg.text.trim() && (!sim.task || isTaskOver())) beginTask(msg.text.trim());
      return;
    case 'assistant.pause':
      if (sim.task?.state === 'working') changeTask({ state: 'paused' });
      return;
    case 'assistant.resume':
      if (sim.task?.state === 'paused') changeTask({ state: 'working' });
      return;
    case 'assistant.guide':
      logEvent('Note added to the task');
      return;
    case 'assistant.stop':
      if (sim.task && !isTaskOver()) changeTask({ state: 'stopped', ask: null });
      return;
    case 'assistant.clear':
      if (isTaskOver()) { sim.task = null; sendAssistant(); }
      return;
    case 'assistant.decide':
      if (!msg.id || sim.task?.ask?.id !== msg.id) return;
      if (msg.allow === true) changeTask({ state: 'working', ask: null, wasAllowed: true });
      else changeTask({ state: 'failed', ask: null, answer: 'Nothing was moved.', unmet: ['You didn\u2019t allow the files to be moved.'] });
      return;
    case 'stream.config':
      if (typeof msg.displayIndex === 'number') {
        sim.stream.displayIndex = msg.displayIndex;
        sim.activeDisplayIndex = msg.displayIndex;
      }
      if (typeof msg.fps === 'number') sim.stream.fps = msg.fps;
      if (typeof msg.quality === 'number') sim.stream.quality = msg.quality;
      if (typeof msg.scale === 'number') sim.stream.scale = msg.scale;
      if (typeof msg.codec === 'string') sim.stream.codec = msg.codec;
      if (typeof msg.audio === 'boolean') sim.stream.audio = msg.audio;
      logEvent(`Stream config: ${sim.stream.fps}fps Q${sim.stream.quality}`);
      broadcastState();
      return;
    case 'mouse.move':
      sim.cursorX = Math.max(0, Math.min(1279, sim.cursorX + (msg.dx || 0)));
      sim.cursorY = Math.max(0, Math.min(799, sim.cursorY + (msg.dy || 0)));
      return;
    case 'mouse.abs':
      sim.cursorX = Math.round(Math.max(0, Math.min(1, msg.x || 0)) * 1279);
      sim.cursorY = Math.round(Math.max(0, Math.min(1, msg.y || 0)) * 799);
      return;
    case 'mouse.click':
    case 'mouse.down':
      if (typeof msg.x === 'number' && typeof msg.y === 'number') {
        sim.cursorX = Math.round(msg.x * 1279);
        sim.cursorY = Math.round(msg.y * 799);
      }
      sim.missionControl = false;
      sim.spotlight = false;
      logEvent(`Mouse ${msg.button || 'left'} click @ (${Math.round(sim.cursorX)}, ${Math.round(sim.cursorY)})`);
      return;
    case 'mouse.scroll':
      logEvent(`Scroll dx=${msg.dx || 0} dy=${msg.dy || 0}`);
      return;
    case 'gesture':
      if (msg.name === 'mission_control') sim.missionControl = !sim.missionControl;
      else if (msg.name === 'space_left') sim.spaceIndex = Math.max(1, sim.spaceIndex - 1);
      else if (msg.name === 'space_right') sim.spaceIndex = Math.min(4, sim.spaceIndex + 1);
      logEvent(`Gesture: ${msg.name}`);
      showHud(`Gesture: ${msg.name.replace('_', ' ')}`);
      return;
    case 'key.tap': {
      const mods = (msg.modifiers || []).join('+');
      logEvent(`Key: ${mods ? mods + '+' : ''}${msg.code}`);
      if (msg.code === 'Backspace') {
        sim.typedBuffer = sim.typedBuffer.slice(0, -1);
      } else if (msg.code === 'Enter') {
        sim.typedBuffer += '\n';
      } else if (msg.code === 'Space') {
        sim.typedBuffer += ' ';
      } else if (msg.code === 'Escape') {
        sim.spotlight = false;
        sim.missionControl = false;
      } else if (/^Key[A-Z]$/.test(msg.code) && !(msg.modifiers || []).includes('cmd')) {
        const ch = msg.code.slice(3);
        sim.typedBuffer += (msg.modifiers || []).includes('shift') ? ch : ch.toLowerCase();
      } else if (/^Digit[0-9]$/.test(msg.code) && !(msg.modifiers || []).includes('cmd')) {
        sim.typedBuffer += msg.code.slice(5);
      }
      return;
    }
    case 'key.text':
      if (msg.text) {
        sim.typedBuffer += msg.text;
        logEvent(`Typed text: "${msg.text.slice(0, 32)}"`);
      }
      return;
    case 'shortcut':
      if (msg.name === 'spotlight') sim.spotlight = !sim.spotlight;
      logEvent(`Shortcut: ${msg.name}`);
      showHud(`Shortcut: ${msg.name}`);
      return;
    case 'sys.volume':
      sim.volume = Math.max(0, Math.min(100, Number(msg.value) || 0));
      showHud(`Volume ${sim.volume}%`, sim.volume);
      logEvent(`Volume -> ${sim.volume}%`);
      broadcastState();
      return;
    case 'sys.mute':
      sim.muted = Boolean(msg.muted);
      showHud(sim.muted ? 'Audio Muted' : `Volume ${sim.volume}%`, sim.muted ? 0 : sim.volume);
      broadcastState();
      return;
    case 'sys.brightness':
      sim.brightness = Math.max(0, Math.min(100, Number(msg.value) || 0));
      showHud(`Brightness ${sim.brightness}%`, sim.brightness);
      broadcastState();
      return;
    case 'sys.media':
      showHud(`Media: ${msg.action}`);
      logEvent(`Media: ${msg.action}`);
      return;
    case 'sys.toggle':
      if (msg.name === 'dark_mode') sim.darkMode = typeof msg.value === 'boolean' ? msg.value : !sim.darkMode;
      if (msg.name === 'caffeinate') sim.caffeinate = typeof msg.value === 'boolean' ? msg.value : !sim.caffeinate;
      logEvent(`Toggle ${msg.name}`);
      broadcastState();
      return;
    case 'sys.display':
      sim.activeDisplayIndex = Math.max(0, Math.min(sim.displays.length - 1, Number(msg.index) || 0));
      sim.stream.displayIndex = sim.activeDisplayIndex;
      showHud(sim.displays[sim.activeDisplayIndex].name);
      broadcastState();
      return;
    case 'sys.power':
      showHud(`Power: ${msg.action}`);
      logEvent(`Power action: ${msg.action}`);
      return;
    case 'app.activate': {
      for (const a of sim.runningApps) {
        a.isActive = a.bundleId === msg.bundleId;
        if (a.isActive) { a.isHidden = false; sim.activeApp = a.name; }
      }
      logEvent(`Focused ${sim.activeApp}`);
      broadcastState();
      return;
    }
    case 'app.hide': {
      const app = sim.runningApps.find((a) => a.bundleId === msg.bundleId);
      if (app) app.isHidden = true;
      broadcastState();
      return;
    }
    case 'app.quit':
      sim.runningApps = sim.runningApps.filter((a) => a.bundleId !== msg.bundleId);
      broadcastState();
      return;
    case 'app.launch': {
      const name = path.basename(String(msg.nameOrPath || 'App'), '.app');
      if (!sim.runningApps.some((a) => a.name === name)) {
        sim.runningApps.push({ name, bundleId: `com.macdeck.${name.toLowerCase()}`, pid: 1000 + sim.runningApps.length, isActive: true, isHidden: false });
      }
      for (const a of sim.runningApps) a.isActive = a.name === name;
      sim.activeApp = name;
      logEvent(`Launched ${name}`);
      broadcastState();
      return;
    }
    case 'window.tile': {
      const layouts = {
        left: { x: 16, y: 44, w: 616, h: 668 },
        right: { x: 648, y: 44, w: 616, h: 668 },
        top: { x: 16, y: 44, w: 1248, h: 326 },
        bottom: { x: 16, y: 386, w: 1248, h: 326 },
        maximize: { x: 16, y: 44, w: 1248, h: 668 },
        fullscreen: { x: 0, y: 32, w: 1280, h: 768 },
        center: { x: 180, y: 92, w: 920, h: 560 }
      };
      if (layouts[msg.layout]) sim.window = layouts[msg.layout];
      logEvent(`Window tiled: ${msg.layout}`);
      showHud(`Window: ${msg.layout}`);
      return;
    }
    case 'clipboard.get':
      client.sendJSON({ t: 'clipboard', text: sim.clipboard, updatedAt: Date.now() });
      return;
    case 'clipboard.set':
      sim.clipboard = String(msg.text || '');
      if (msg.paste) sim.typedBuffer += sim.clipboard;
      client.sendJSON({ t: 'toast', level: 'success', message: msg.paste ? 'Pasted to Mac' : 'Copied to Mac clipboard' });
      broadcastState();
      return;
    case 'files.list': {
      const target = resolveSafePath(msg.path);
      const items = fs.existsSync(target) ? fs.readdirSync(target, { withFileTypes: true }) : [];
      const entries = items.map((d) => {
        const full = path.join(target, d.name);
        const st = fs.statSync(full);
        return { name: d.name, path: full, isDirectory: d.isDirectory(), size: st.size, modifiedAt: st.mtime.toISOString() };
      }).sort((a, b) => (a.isDirectory === b.isDirectory ? a.name.localeCompare(b.name) : a.isDirectory ? -1 : 1));
      const parent = target === SANDBOX_FILES ? null : path.dirname(target);
      client.sendJSON({ t: 'rpc.res', reqId: msg.reqId || '', ok: true, data: { path: target, parent, home: SANDBOX_FILES, entries } });
      return;
    }
    case 'files.reveal':
      logEvent('Revealed item in Finder');
      client.sendJSON({ t: 'rpc.res', reqId: msg.reqId || '', ok: true, data: { ok: true } });
      return;
    case 'terminal.exec': {
      const cmd = String(msg.command || '').trim();
      const reqId = msg.reqId || '';
      if (cmd === 'tailscale status') {
        client.sendJSON({
          t: 'rpc.res',
          reqId,
          ok: true,
          data: {
            exitCode: 0,
            stdout: "100.64.0.42   macbook-pro       user@   macOS   active; direct\n100.64.0.77   galaxy-z-fold-7   user@   android active; direct\n100.64.0.88   iphone-duo        user@   iOS     active; direct\n",
            stderr: "",
            cwd: SANDBOX_FILES
          }
        });
        return;
      }
      if (cmd === 'pmset -g batt') {
        client.sendJSON({
          t: 'rpc.res',
          reqId,
          ok: true,
          data: { exitCode: 0, stdout: "Now drawing from 'AC Power'\n -InternalBattery-0\t91%; charging; 0:24 remaining\n", stderr: "", cwd: SANDBOX_FILES }
        });
        return;
      }
      exec(cmd, { cwd: SANDBOX_FILES, timeout: 6000 }, (err, stdout, stderr) => {
        client.sendJSON({
          t: 'rpc.res',
          reqId,
          ok: true,
          data: { exitCode: err ? (err.code || 1) : 0, stdout, stderr, cwd: SANDBOX_FILES }
        });
      });
      return;
    }
  }
}

// ============================================================================
// HTTP & REST SERVER
// ============================================================================

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.webmanifest': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png'
};

function resolveSafePath(rawPath) {
  let rel = (rawPath || '~').replace(/^~\/?/, '');
  const resolved = path.resolve(SANDBOX_FILES, rel.startsWith(SANDBOX_FILES) ? path.relative(SANDBOX_FILES, rel) : rel);
  if (!resolved.startsWith(SANDBOX_FILES)) return SANDBOX_FILES;
  return resolved;
}

function readBody(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => resolve(Buffer.concat(chunks)));
  });
}

function sendJSON(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Access-Control-Allow-Origin': '*' });
  res.end(body);
}

function extractToken(req, urlObj) {
  const auth = req.headers.authorization || '';
  if (auth.toLowerCase().startsWith('bearer ')) return auth.slice(7).trim();
  return urlObj.searchParams.get('token') || '';
}

const server = http.createServer(async (req, res) => {
  const urlObj = new URL(req.url || '/', `http://127.0.0.1:${PORT}`);
  const pathname = urlObj.pathname;

  if (req.method === 'OPTIONS') {
    res.writeHead(204, { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'Authorization, Content-Type', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' });
    return res.end();
  }

  if (req.method === 'GET' && pathname === '/api/health') {
    return sendJSON(res, 200, {
      ok: true,
      app: 'MacDeck',
      version: '2.0.0',
      mode: 'simulator',
      hostname: sim.hostname,
      tailscaleUrl: 'https://macbook-pro.tailnet.ts.net',
      lanUrl: `http://127.0.0.1:${PORT}`,
      requiresPairing: true,
      protocol: 2,
      port: PORT
    });
  }

  if (req.method === 'POST' && pathname === '/api/pair') {
    const body = await readBody(req);
    let parsed;
    try { parsed = JSON.parse(body.toString('utf8')); } catch { return sendJSON(res, 400, { error: 'Invalid JSON' }); }
    const ip = req.socket.remoteAddress || 'local';
    const fail = failedPins.get(ip) || { count: 0, until: 0 };
    if (fail.count >= 8 && Date.now() < fail.until) {
      return sendJSON(res, 429, { error: 'Too many PIN attempts' });
    }
    if (String(parsed.pin || '').trim() !== PAIRING_PIN) {
      failedPins.set(ip, { count: fail.count + 1, until: Date.now() + 300000 });
      return sendJSON(res, 401, { error: 'Incorrect pairing PIN' });
    }
    failedPins.delete(ip);
    const token = crypto.randomBytes(24).toString('hex');
    const session = { id: crypto.randomUUID(), token, deviceName: parsed.deviceName || 'Mobile Device' };
    sessions.set(token, session);
    return sendJSON(res, 200, { token, sessionId: session.id, deviceName: session.deviceName, hostname: sim.hostname });
  }

  if (pathname.startsWith('/api/')) {
    const token = extractToken(req, urlObj);
    if (!sessions.has(token)) {
      return sendJSON(res, 401, { error: 'Unauthorized' });
    }

    if (req.method === 'GET' && pathname === '/api/reachability') {
      return sendJSON(res, 200, { items: [
        { id: 'login', level: 'good', title: 'Opens by itself', detail: 'At login, and again if it ever crashes or freezes.' },
        { id: 'restart', level: 'warning', title: 'A restart needs you at the Mac', detail: 'FileVault keeps your Mac locked, and off Tailscale, until someone enters the password on it.' },
        { id: 'updates', level: 'warning', title: 'macOS can restart to update', detail: 'On your Mac, open System Settings, then General, Software Update, Automatic Updates, and turn off installing macOS updates.' },
        { id: 'tailscale', level: 'good', title: 'Tailscale is on', detail: 'Signed in until Jun 11, 2027.' },
        { id: 'power', level: 'good', title: 'Stays awake', detail: "While it's plugged in and the lid is open." }
      ] });
    }

    if (req.method === 'GET' && pathname === '/api/state') {
      return sendJSON(res, 200, buildStateSnapshot());
    }

    if (req.method === 'GET' && pathname === '/api/icon') {
      return sendJSON(res, 404, { error: 'No icon' });
    }

    if (pathname === '/api/lists' && req.method === 'GET') {
      return sendJSON(res, 200, savedLists ? { lists: savedLists } : {});
    }

    if (pathname === '/api/lists' && req.method === 'POST') {
      try {
        const { replies, commands } = JSON.parse((await readBody(req)).toString('utf8'));
        savedLists = {
          replies: replies.map(String),
          commands: commands.map((c) => ({ name: String(c.name), command: String(c.command) }))
        };
      } catch { return sendJSON(res, 400, { error: 'Invalid JSON' }); }
      return sendJSON(res, 200, { ok: true });
    }

    if (req.method === 'GET' && pathname === '/api/files') {
      const target = resolveSafePath(urlObj.searchParams.get('path'));
      const items = fs.existsSync(target) ? fs.readdirSync(target, { withFileTypes: true }) : [];
      const entries = items.map((d) => {
        const full = path.join(target, d.name);
        const st = fs.statSync(full);
        return { name: d.name, path: full, isDirectory: d.isDirectory(), size: st.size, modifiedAt: st.mtime.toISOString() };
      }).sort((a, b) => (a.isDirectory === b.isDirectory ? a.name.localeCompare(b.name) : a.isDirectory ? -1 : 1));
      const parent = target === SANDBOX_FILES ? null : path.dirname(target);
      return sendJSON(res, 200, { path: target, parent, home: SANDBOX_FILES, entries });
    }

    if (req.method === 'GET' && pathname === '/api/files/download') {
      const target = resolveSafePath(urlObj.searchParams.get('path'));
      if (!fs.existsSync(target) || fs.statSync(target).isDirectory()) {
        return sendJSON(res, 404, { error: 'File not found' });
      }
      const data = fs.readFileSync(target);
      res.writeHead(200, {
        'Content-Type': 'application/octet-stream',
        'Content-Disposition': `attachment; filename="${path.basename(target)}"`
      });
      return res.end(data);
    }

    if (req.method === 'POST' && pathname === '/api/files/upload') {
      const dir = resolveSafePath(urlObj.searchParams.get('dir') || '~/Downloads');
      const name = path.basename(urlObj.searchParams.get('name') || 'upload.bin');
      const data = await readBody(req);
      const dest = path.join(dir, name);
      fs.writeFileSync(dest, data);
      logEvent(`Uploaded file: ${name}`);
      return sendJSON(res, 200, { ok: true, path: dest, size: data.length });
    }

    if (req.method === 'POST' && pathname === '/api/files/reveal') {
      logEvent('Revealed item in Finder');
      return sendJSON(res, 200, { ok: true });
    }

    if (req.method === 'POST' && pathname === '/api/terminal/exec') {
      const body = await readBody(req);
      let parsed;
      try { parsed = JSON.parse(body.toString('utf8')); } catch { return sendJSON(res, 400, { error: 'Invalid JSON' }); }
      const cmd = String(parsed.command || '').trim();
      if (cmd === 'tailscale status') {
        return sendJSON(res, 200, {
          exitCode: 0,
          stdout: "100.64.0.42   macbook-pro       user@   macOS   active; direct\n100.64.0.77   galaxy-z-fold-7   user@   android active; direct\n100.64.0.88   iphone-duo        user@   iOS     active; direct\n",
          stderr: "",
          cwd: SANDBOX_FILES
        });
      }
      if (cmd === 'pmset -g batt') {
        return sendJSON(res, 200, { exitCode: 0, stdout: "Now drawing from 'AC Power'\n -InternalBattery-0\t91%; charging; 0:24 remaining\n", stderr: "", cwd: SANDBOX_FILES });
      }
      return exec(cmd, { cwd: SANDBOX_FILES, timeout: 6000 }, (err, stdout, stderr) => {
        sendJSON(res, 200, { exitCode: err ? (err.code || 1) : 0, stdout, stderr, cwd: SANDBOX_FILES });
      });
    }

    return sendJSON(res, 404, { error: 'Not found' });
  }

  // Static PWA assets
  let rel = pathname === '/' ? '/index.html' : pathname;
  if (rel.includes('..')) { res.writeHead(403); return res.end('Forbidden'); }
  let filePath = path.join(WEB_ROOT, rel);
  if (!fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
    filePath = path.join(WEB_ROOT, 'index.html');
  }
  const ext = path.extname(filePath).toLowerCase();
  res.writeHead(200, { 'Content-Type': MIME[ext] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
  fs.createReadStream(filePath).pipe(res);
});

server.on('upgrade', (req, socket) => {
  const urlObj = new URL(req.url || '/', `http://127.0.0.1:${PORT}`);
  if (urlObj.pathname !== '/ws') {
    socket.destroy();
    return;
  }
  const token = extractToken(req, urlObj);
  const session = sessions.get(token);
  if (!session) {
    socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
    socket.destroy();
    return;
  }
  const key = req.headers['sec-websocket-key'];
  if (!key) { socket.destroy(); return; }

  const accept = crypto.createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  socket.write([
    'HTTP/1.1 101 Switching Protocols',
    'Upgrade: websocket',
    'Connection: Upgrade',
    `Sec-WebSocket-Accept: ${accept}`,
    '', ''
  ].join('\r\n'));

  const client = new SimpleWSClient(socket, token, urlObj.searchParams.get('device') || session.deviceName);
  // Native clients draw the pointer themselves and take the Mac's colors for their controls.
  client.drawsCursor = urlObj.searchParams.get('cursor') === 'client';
  wsClients.add(client);
  if (client.drawsCursor) {
    client.sendJSON(CURSOR_IMAGE);
    client.sendJSON({ t: 'glow', c: [0x3a2f8f, 0x5b46b8, 0x8a4fb0, 0xb0568f, 0x2f6fd0, 0x7a5cd6, 0xd0609a, 0xe08a5c] });
    client.sendJSON({ t: 'route', direct: true, relay: '' });
    client.sendJSON({ t: 'assistant', data: assistantStatus() });
    reportPointer(client, 0);
  }
  client.sendJSON({ t: 'state', data: buildStateSnapshot() });
  startStreamingLoop();
});

// The terminal here runs real commands and the PIN is public, so only this computer can connect unless HOST says otherwise.
server.listen(PORT, process.env.HOST ?? '127.0.0.1', () => {
  console.log(`==================================================`);
  console.log(`  MacDeck Interactive Simulator running on :${PORT}`);
  console.log(`  Pairing PIN : ${PAIRING_PIN}`);
  console.log(`  Quick URL   : http://127.0.0.1:${PORT}/?pin=${PAIRING_PIN}`);
  console.log(`==================================================`);
});

process.on('SIGINT', () => { renderer.kill(); process.exit(0); });
process.on('SIGTERM', () => { renderer.kill(); process.exit(0); });
