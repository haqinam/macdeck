export const PACKET_JPEG = 0x01;
export const PACKET_H264 = 0x02;
export const PACKET_PCM_AUDIO = 0x03;

export class MacDeckClient {
  constructor() {
    this.token = localStorage.getItem('macdeck_token') || '';
    this.deviceName = localStorage.getItem('macdeck_device') || detectDeviceName();
    this.ws = null;
    this.reconnectTimer = null;
    this.pingTimer = null;
    this.shouldReconnect = false;

    this.fpsCount = 0;
    this.currentFps = 0;
    this.rttMs = null;
    this.lastFpsTick = performance.now();

    this.videoDecoder = null;
    this.h264Configured = false;
    this.audioCtx = null;
    this.audioNextTime = 0;
    this.audioEnabled = false;
    this.rpcSeq = 0;
    this.pendingRpc = new Map();

    this.listeners = {
      status: [],
      state: [],
      frame: [],
      clipboard: [],
      toast: [],
      metrics: [],
      unpaired: []
    };
  }

  on(event, fn) {
    if (this.listeners[event]) this.listeners[event].push(fn);
  }

  emit(event, payload) {
    for (const fn of this.listeners[event] || []) {
      try { fn(payload); } catch (err) { console.error('[MacDeck listener]', err); }
    }
  }

  async checkHealth() {
    const res = await fetch('/api/health', { cache: 'no-store' });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    return res.json();
  }

  async pair(pin, deviceName) {
    const cleanDevice = (deviceName || this.deviceName || 'Mobile Device').trim();
    const res = await fetch('/api/pair', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ pin: String(pin).trim(), deviceName: cleanDevice })
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new Error(data.error || `Pairing failed (${res.status})`);
    }
    this.token = data.token;
    this.deviceName = data.deviceName || cleanDevice;
    localStorage.setItem('macdeck_token', this.token);
    localStorage.setItem('macdeck_device', this.deviceName);
    return data;
  }

  unpair() {
    this.shouldReconnect = false;
    clearTimeout(this.reconnectTimer);
    clearInterval(this.pingTimer);
    if (this.ws) {
      try { this.ws.close(); } catch {}
      this.ws = null;
    }
    this.token = '';
    localStorage.removeItem('macdeck_token');
    this.emit('unpaired');
  }

  async apiFetch(path, options = {}) {
    const headers = new Headers(options.headers || {});
    if (this.token) headers.set('Authorization', `Bearer ${this.token}`);
    const res = await fetch(path, { ...options, headers });
    if (res.status === 401) {
      this.unpair();
      throw new Error('Session expired or revoked');
    }
    return res;
  }

  rpc(type, payload = {}, timeoutMs = 15000) {
    return new Promise((resolve, reject) => {
      if (!this.ws || this.ws.readyState !== WebSocket.OPEN) {
        reject(new Error('WebSocket not connected'));
        return;
      }
      const reqId = `r${++this.rpcSeq}`;
      const timer = setTimeout(() => {
        this.pendingRpc.delete(reqId);
        reject(new Error(`RPC ${type} timed out`));
      }, timeoutMs);
      this.pendingRpc.set(reqId, { resolve, reject, timer });
      this.send({ t: type, reqId, ...payload });
    });
  }

  connect() {
    if (!this.token) return;
    this.shouldReconnect = true;
    clearTimeout(this.reconnectTimer);

    const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const url = `${proto}//${location.host}/ws?token=${encodeURIComponent(this.token)}&device=${encodeURIComponent(this.deviceName)}`;

    this.emit('status', 'connecting');
    const ws = new WebSocket(url);
    ws.binaryType = 'arraybuffer';
    this.ws = ws;

    ws.onopen = () => {
      this.emit('status', 'connected');
      clearInterval(this.pingTimer);
      this.pingTimer = setInterval(() => {
        this.send({ t: 'ping', ts: Math.round(performance.now()) });
      }, 2000);
      this.send({ t: 'ping', ts: Math.round(performance.now()) });
      this.negotiateOptimalStream();
    };

    ws.onmessage = (ev) => {
      if (typeof ev.data === 'string') {
        this.handleText(ev.data);
      } else if (ev.data instanceof ArrayBuffer) {
        this.handleBinary(ev.data);
      }
    };

    ws.onerror = () => {
      this.emit('status', 'disconnected');
    };

    ws.onclose = (ev) => {
      clearInterval(this.pingTimer);
      this.emit('status', 'disconnected');
      if (ev.code === 1008 || ev.code === 4001) {
        this.unpair();
        return;
      }
      if (this.shouldReconnect) {
        this.reconnectTimer = setTimeout(() => this.connect(), 1800);
      }
    };
  }

  async negotiateOptimalStream() {
    let codec = 'jpeg';
    if (typeof VideoDecoder !== 'undefined' && typeof VideoDecoder.isConfigSupported === 'function') {
      try {
        const support = await VideoDecoder.isConfigSupported({
          codec: 'avc1.4D0033',
          optimizeForLatency: true,
          hardwareAcceleration: 'prefer-hardware'
        });
        if (support && support.supported) codec = 'h264';
      } catch {}
    }
    this.send({
      t: 'stream.config',
      codec,
      fps: codec === 'h264' ? 60 : 30,
      quality: 82,
      scale: codec === 'h264' ? 1.35 : 1.15
    });
  }

  send(msg) {
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify(msg));
    }
  }

  setAudioEnabled(enabled) {
    this.audioEnabled = Boolean(enabled);
    if (this.audioEnabled) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (AC && !this.audioCtx) {
        this.audioCtx = new AC({ sampleRate: 48000 });
      }
      if (this.audioCtx && this.audioCtx.state === 'suspended') {
        this.audioCtx.resume().catch(() => {});
      }
      this.audioNextTime = 0;
    }
  }

  handleText(raw) {
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }

    switch (msg.t) {
      case 'state':
        this.emit('state', msg.data);
        break;
      case 'rpc.res': {
        const entry = this.pendingRpc.get(msg.reqId);
        if (entry) {
          clearTimeout(entry.timer);
          this.pendingRpc.delete(msg.reqId);
          if (msg.ok !== false) entry.resolve(msg.data);
          else entry.reject(new Error(msg.error || 'RPC failed'));
        }
        break;
      }
      case 'pong':
        if (typeof msg.ts === 'number') {
          this.rttMs = Math.max(1, Math.round(performance.now() - msg.ts));
          this.emit('metrics', { fps: this.currentFps, rttMs: this.rttMs });
        }
        break;
      case 'clipboard':
        this.emit('clipboard', msg.text || '');
        break;
      case 'toast':
        this.emit('toast', { level: msg.level || 'info', message: msg.message || '' });
        break;
      case 'error':
        this.emit('toast', { level: 'error', message: msg.message || 'Host error' });
        break;
    }
  }

  async handleBinary(buffer) {
    if (buffer.byteLength < 16) return;
    const view = new DataView(buffer);
    const type = view.getUint8(0);
    const flags = view.getUint8(1);
    const displayId = view.getUint16(2, false);
    const width = view.getUint16(4, false);
    const height = view.getUint16(6, false);
    const seq = view.getUint32(8, false);
    const timestampMs = view.getUint32(12, false);
    const payload = buffer.slice(16);

    if (type === PACKET_JPEG) {
      this.send({ t: 'stream.ack', seq, clientTs: Date.now() });
      const blob = new Blob([payload], { type: 'image/jpeg' });
      try {
        const bitmap = await createImageBitmap(blob);
        this.recordFrame();
        this.emit('frame', { kind: 'bitmap', image: bitmap, width, height, displayId, seq });
      } catch {
        const url = URL.createObjectURL(blob);
        const img = new Image();
        img.onload = () => {
          URL.revokeObjectURL(url);
          this.recordFrame();
          this.emit('frame', { kind: 'img', image: img, width, height, displayId, seq });
        };
        img.onerror = () => URL.revokeObjectURL(url);
        img.src = url;
      }
      return;
    }

    if (type === PACKET_H264) {
      this.decodeH264(new Uint8Array(payload), (flags & 0x01) !== 0, width, height, timestampMs, displayId, seq);
      return;
    }

    if (type === PACKET_PCM_AUDIO && this.audioEnabled) {
      this.playPCM(payload, width || 48000, height || 2);
    }
  }

  extractAnnexBSpsCodec(bytes) {
    for (let i = 0; i + 7 < bytes.length; i++) {
      if (bytes[i] === 0 && bytes[i + 1] === 0 && bytes[i + 2] === 0 && bytes[i + 3] === 1) {
        const nalType = bytes[i + 4] & 0x1f;
        if (nalType === 7) {
          const hex = (n) => n.toString(16).padStart(2, '0');
          return `avc1.${hex(bytes[i + 5])}${hex(bytes[i + 6])}${hex(bytes[i + 7])}`;
        }
      }
    }
    return 'avc1.4d0033';
  }

  decodeH264(bytes, isKey, width, height, timestampMs, displayId, seq) {
    if (typeof VideoDecoder === 'undefined') {
      this.send({ t: 'stream.config', codec: 'jpeg', fps: 30, quality: 82, scale: 1.25 });
      return;
    }
    if (!this.h264Watchdog && !this.h264FirstFrameDecoded) {
      this.h264Watchdog = setTimeout(() => {
        this.h264Watchdog = null;
        if (!this.h264FirstFrameDecoded) {
          this.send({ t: 'stream.config', codec: 'jpeg', fps: 30, quality: 82, scale: 1.25 });
        }
      }, 2500);
    }
    if (!this.videoDecoder) {
      this.h264ErrorCount = 0;
      this.videoDecoder = new VideoDecoder({
        output: (videoFrame) => {
          this.h264ErrorCount = 0;
          this.h264FirstFrameDecoded = true;
          if (this.h264Watchdog) { clearTimeout(this.h264Watchdog); this.h264Watchdog = null; }
          this.recordFrame();
          this.emit('frame', {
            kind: 'videoFrame',
            image: videoFrame,
            width: videoFrame.displayWidth,
            height: videoFrame.displayHeight,
            displayId,
            seq
          });
        },
        error: () => {
          this.h264Configured = false;
          this.videoDecoder = null;
          this.h264ErrorCount = (this.h264ErrorCount || 0) + 1;
          if (this.h264ErrorCount >= 2) {
            this.send({ t: 'stream.config', codec: 'jpeg', fps: 30, quality: 82, scale: 1.25 });
          }
        }
      });
    }
    if (!this.h264Configured) {
      if (!isKey) return;
      const exactCodec = this.extractAnnexBSpsCodec(bytes);
      this.videoDecoder.configure({
        codec: exactCodec,
        optimizeForLatency: true,
        hardwareAcceleration: 'prefer-hardware'
      });
      this.h264Configured = true;
    }
    try {
      const chunk = new EncodedVideoChunk({
        type: isKey ? 'key' : 'delta',
        timestamp: timestampMs * 1000,
        data: bytes
      });
      this.videoDecoder.decode(chunk);
    } catch {
      this.h264Configured = false;
    }
  }

  playPCM(buffer, sampleRate, channels) {
    if (!this.audioCtx || this.audioCtx.state !== 'running') return;
    const int16 = new Int16Array(buffer);
    const frameCount = Math.floor(int16.length / channels);
    if (frameCount <= 0) return;

    const audioBuf = this.audioCtx.createBuffer(channels, frameCount, sampleRate);
    for (let ch = 0; ch < channels; ch++) {
      const channelData = audioBuf.getChannelData(ch);
      for (let i = 0; i < frameCount; i++) {
        channelData[i] = int16[i * channels + ch] / 32768;
      }
    }
    const src = this.audioCtx.createBufferSource();
    src.buffer = audioBuf;
    src.connect(this.audioCtx.destination);
    const now = this.audioCtx.currentTime;
    if (this.audioNextTime < now || this.audioNextTime > now + 0.25) {
      this.audioNextTime = now + 0.025;
    }
    src.start(this.audioNextTime);
    this.audioNextTime += audioBuf.duration;
  }

  recordFrame() {
    this.fpsCount += 1;
    const now = performance.now();
    if (now - this.lastFpsTick >= 1000) {
      this.currentFps = Math.round((this.fpsCount * 1000) / (now - this.lastFpsTick));
      this.fpsCount = 0;
      this.lastFpsTick = now;
      this.emit('metrics', { fps: this.currentFps, rttMs: this.rttMs });
    }
  }
}

export function detectDeviceName() {
  const ua = navigator.userAgent || '';
  if (/SM-F9|Fold/i.test(ua)) return 'Galaxy Z Fold 7';
  if (/iPhone/i.test(ua)) return 'iPhone';
  if (/iPad/i.test(ua)) return 'iPad';
  if (/Android/i.test(ua)) return 'Android Device';
  if (/Macintosh/i.test(ua)) return 'Mac Browser';
  return 'Remote Client';
}
