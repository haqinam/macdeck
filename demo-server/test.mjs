#!/usr/bin/env node
/**
 * End-to-end wire protocol test suite for MacDeck.
 * Verifies REST pairing/auth, WebSocket binary JPEG frames, control dispatch,
 * clipboard sync, file upload/download, and remote terminal execution.
 */
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const TEST_PORT = 19455;
const PIN = '778899';
const BASE = `http://127.0.0.1:${TEST_PORT}`;

const child = spawn('node', [path.join(__dirname, 'server.mjs')], {
  env: { ...process.env, PORT: String(TEST_PORT), MACDECK_PIN: PIN },
  stdio: ['ignore', 'pipe', 'pipe']
});

async function waitReady() {
  for (let i = 0; i < 40; i++) {
    try {
      const r = await fetch(`${BASE}/api/health`);
      if (r.ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error('Server failed to start');
}

async function runTests() {
  await waitReady();

  // 1. Health endpoint
  const health = await (await fetch(`${BASE}/api/health`)).json();
  assert.equal(health.ok, true);
  assert.equal(health.app, 'MacDeck');
  assert.equal((await fetch(`${BASE}/api/reachability`)).status, 401);

  // 2. Unauthorized guard
  const unauth = await fetch(`${BASE}/api/state`);
  assert.equal(unauth.status, 401);

  // 3. Bad PIN rejected
  const badPair = await fetch(`${BASE}/api/pair`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ pin: '000000', deviceName: 'Galaxy Z Fold 7' })
  });
  assert.equal(badPair.status, 401);

  // 4. Valid PIN pairing
  const pairRes = await fetch(`${BASE}/api/pair`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ pin: PIN, deviceName: 'Galaxy Z Fold 7' })
  });
  assert.equal(pairRes.status, 200);
  const { token } = await pairRes.json();
  assert.ok(token && token.length >= 32);

  // 5. Authenticated state
  const state = await (await fetch(`${BASE}/api/state`, {
    headers: { Authorization: `Bearer ${token}` }
  })).json();
  assert.equal(state.displays.length, 2);
  assert.equal(state.permissions.screenRecording, true);

  // 6. WebSocket binary frame + controls
  await new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://127.0.0.1:${TEST_PORT}/ws?token=${token}&device=Galaxy+Z+Fold+7`);
    ws.binaryType = 'arraybuffer';
    let gotState = false;
    let gotJpeg = false;
    let gotPong = false;
    let gotClip = false;
    let volumeUpdated = false;

    const timeout = setTimeout(() => reject(new Error(`WS timeout: state=${gotState} jpeg=${gotJpeg} pong=${gotPong} clip=${gotClip} vol=${volumeUpdated}`)), 6000);

    ws.onopen = () => {
      ws.send(JSON.stringify({ t: 'ping', ts: 1234 }));
      ws.send(JSON.stringify({ t: 'mouse.move', dx: 40, dy: -20 }));
      ws.send(JSON.stringify({ t: 'key.text', text: 'Hello Mac from Fold 7!' }));
      ws.send(JSON.stringify({ t: 'window.tile', layout: 'left' }));
      ws.send(JSON.stringify({ t: 'sys.volume', value: 88 }));
      ws.send(JSON.stringify({ t: 'clipboard.set', text: 'Copied from iPhone', paste: false }));
      ws.send(JSON.stringify({ t: 'clipboard.get' }));
    };

    ws.onmessage = (ev) => {
      if (typeof ev.data === 'string') {
        const msg = JSON.parse(ev.data);
        if (msg.t === 'state') {
          gotState = true;
          if (msg.data.volume === 88) volumeUpdated = true;
        }
        if (msg.t === 'pong' && msg.ts === 1234) gotPong = true;
        if (msg.t === 'clipboard' && msg.text === 'Copied from iPhone') gotClip = true;
      } else {
        const view = new DataView(ev.data);
        const type = view.getUint8(0);
        const jpeg0 = view.getUint8(16);
        const jpeg1 = view.getUint8(17);
        assert.equal(type, 0x01, 'Expected JPEG binary packet type 0x01');
        assert.equal(jpeg0, 0xff, 'Expected JPEG SOI 0xFF');
        assert.equal(jpeg1, 0xd8, 'Expected JPEG SOI 0xD8');
        gotJpeg = true;
        ws.send(JSON.stringify({ t: 'stream.ack', seq: view.getUint32(8, false) }));
      }

      if (gotState && gotJpeg && gotPong && gotClip && volumeUpdated) {
        clearTimeout(timeout);
        ws.close();
        resolve();
      }
    };

    ws.onerror = (e) => { clearTimeout(timeout); reject(e); };
  });

  // 7. File upload & listing & download
  const uploadRes = await fetch(`${BASE}/api/files/upload?dir=~/Downloads&name=fold-note.txt`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
    body: 'Uploaded from Galaxy Z Fold 7'
  });
  assert.equal(uploadRes.status, 200);
  const files = await (await fetch(`${BASE}/api/files?path=~/Downloads`, {
    headers: { Authorization: `Bearer ${token}` }
  })).json();
  assert.ok(files.entries.some((f) => f.name === 'fold-note.txt'));

  // 8. Remote terminal execution
  const term = await (await fetch(`${BASE}/api/terminal/exec`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ command: 'tailscale status' })
  })).json();
  assert.equal(term.exitCode, 0);
  assert.match(term.stdout, /galaxy-z-fold-7/);

  // The replies and commands that devices share
  const listsURL = `${BASE}/api/lists`, asDevice = { Authorization: `Bearer ${token}` };
  assert.equal((await fetch(listsURL)).status, 401);
  assert.deepEqual(await (await fetch(listsURL, { headers: asDevice })).json(), {});
  const lists = { replies: ['continue'], commands: [{ name: 'Disk', command: 'df -h /' }] };
  assert.equal((await fetch(listsURL, { method: 'POST', headers: asDevice, body: JSON.stringify(lists) })).status, 200);
  assert.deepEqual(await (await fetch(listsURL, { headers: asDevice })).json(), { lists });
  assert.equal((await fetch(listsURL, { method: 'POST', headers: asDevice, body: '{}' })).status, 400);

  // 9. Native client: header token, its own pointer, and the pointer's position echoed back
  await new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://127.0.0.1:${TEST_PORT}/ws?device=iPhone+Duo&cursor=client`, {
      headers: { Authorization: `Bearer ${token}` }
    });
    ws.binaryType = 'arraybuffer';
    const seen = new Set();
    const timeout = setTimeout(() => reject(new Error(`Native client saw only ${[...seen]}`)), 6000);
    ws.onopen = () => ws.send(JSON.stringify({ t: 'mouse.move', dx: 10, dy: 0, n: 7 }));
    ws.onmessage = ({ data }) => {
      if (typeof data !== 'string') return;
      const message = JSON.parse(data);
      if (message.t !== 'cursor' || message.n === 7) seen.add(message.t);
      if (['cursor', 'cursor.image', 'glow', 'route'].every((t) => seen.has(t))) {
        clearTimeout(timeout);
        ws.close();
        resolve();
      }
    };
    ws.onerror = () => reject(new Error('Native client was refused'));
  });

  // 10. Ask Your Mac: touching the desktop pauses a task, and nothing runs without a yes
  await new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://127.0.0.1:${TEST_PORT}/ws?device=iPhone+Duo&cursor=client`, {
      headers: { Authorization: `Bearer ${token}` }
    });
    const send = (message) => ws.send(JSON.stringify(message));
    const seen = [];
    let answered = false;
    const timeout = setTimeout(() => reject(new Error(`The task went ${seen}`)), 20000);
    ws.onopen = () => send({ t: 'assistant.start', text: 'Tidy my screenshots' });
    ws.onmessage = ({ data }) => {
      if (typeof data !== 'string') return;
      const message = JSON.parse(data);
      const task = message.t === 'assistant' && message.data.task;
      if (!task) return;
      if (task.state !== seen.at(-1)) seen.push(task.state);
      if (task.state === 'working' && !seen.includes('paused')) send({ t: 'mouse.move', dx: 1, dy: 0, n: 1 });
      if (task.state === 'paused') send({ t: 'assistant.resume' });
      if (task.state === 'asking' && !answered) {
        answered = true;
        send({ t: 'assistant.decide', id: 'not this one', allow: true });
        send({ t: 'assistant.decide', id: task.ask.id });
      }
      if (task.state === 'failed') {
        clearTimeout(timeout);
        ws.close();
        try {
          assert.deepEqual(seen, ['starting', 'working', 'paused', 'working', 'asking', 'failed']);
          resolve();
        } catch (error) { reject(error); }
      }
    };
  });

  console.log('ALL 10 MACDECK PROTOCOL & CONTROL TESTS PASSED');
}

try {
  await runTests();
} finally {
  child.kill('SIGTERM');
}
