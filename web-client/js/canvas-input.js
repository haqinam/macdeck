import { haptic } from './trackpad.js';

export class ScreenCanvasController {
  constructor({ canvas, stage, rippleEl, zoomPill, zoomValEl, resetZoomBtn, client }) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d', { alpha: false });
    this.stage = stage;
    this.rippleEl = rippleEl;
    this.zoomPill = zoomPill;
    this.zoomValEl = zoomValEl;
    this.client = client;

    // 'trackpad' = drag anywhere on screen to glide Mac cursor smoothly (recommended on phones/foldables)
    // 'direct'   = tap exact pixel on Mac screen to click there
    this.pointerMode = localStorage.getItem('macdeck_pointer_mode') || 'trackpad';
    this.sensitivity = Number(localStorage.getItem('macdeck_sensitivity') || 1.6);

    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
    this.fillMode = false;

    this.touches = new Map();
    this.maxFingers = 0;
    this.touchStartTs = 0;
    this.totalMove = 0;
    this.gestureFired = false;
    this.threeFingerOrigin = null;
    this.pinchStartDist = 0;
    this.pinchStartZoom = 1;
    this.longPressTimer = null;
    this.touchStartPt = null;
    this.lastTapTs = 0;
    this.tapDragging = false;
    this.pendingMoveX = 0;
    this.pendingMoveY = 0;
    this.pendingScrollX = 0;
    this.pendingScrollY = 0;
    this.rafScheduled = false;

    resetZoomBtn?.addEventListener('click', () => this.resetZoom());
    this.bindInteractions();
  }

  flushPendingInput() {
    this.rafScheduled = false;
    if (Math.abs(this.pendingMoveX) > 0.05 || Math.abs(this.pendingMoveY) > 0.05) {
      this.client.send({
        t: 'mouse.move',
        dx: Number(this.pendingMoveX.toFixed(2)),
        dy: Number(this.pendingMoveY.toFixed(2))
      });
      this.pendingMoveX = 0;
      this.pendingMoveY = 0;
    }
    if (Math.abs(this.pendingScrollX) > 0.4 || Math.abs(this.pendingScrollY) > 0.4) {
      this.client.send({
        t: 'mouse.scroll',
        dx: Math.round(this.pendingScrollX),
        dy: Math.round(this.pendingScrollY)
      });
      this.pendingScrollX = 0;
      this.pendingScrollY = 0;
    }
  }

  queueMove(dx, dy) {
    this.pendingMoveX += dx;
    this.pendingMoveY += dy;
    if (!this.rafScheduled) {
      this.rafScheduled = true;
      requestAnimationFrame(() => this.flushPendingInput());
    }
  }

  queueScroll(dx, dy) {
    this.pendingScrollX += dx;
    this.pendingScrollY += dy;
    if (!this.rafScheduled) {
      this.rafScheduled = true;
      requestAnimationFrame(() => this.flushPendingInput());
    }
  }

  drawFrame(frame) {
    const { image, width, height, kind } = frame;
    if (!image) return;
    const w = width || image.width || 1280;
    const h = height || image.height || 720;
    if (this.canvas.width !== w || this.canvas.height !== h) {
      this.canvas.width = w;
      this.canvas.height = h;
    }
    this.ctx.drawImage(image, 0, 0, w, h);
    if ((kind === 'bitmap' || kind === 'videoFrame') && typeof image.close === 'function') {
      image.close();
    }
  }

  setPointerMode(mode) {
    this.pointerMode = mode === 'direct' ? 'direct' : 'trackpad';
    localStorage.setItem('macdeck_pointer_mode', this.pointerMode);
    return this.pointerMode;
  }

  setSensitivity(val) {
    this.sensitivity = Math.max(0.5, Math.min(4, Number(val) || 1.6));
  }

  accelerate(delta) {
    const boost = 1 + Math.min(2.1, Math.abs(delta) * 0.045);
    return delta * this.sensitivity * boost;
  }

  toggleFillMode() {
    this.fillMode = !this.fillMode;
    this.canvas.classList.toggle('fill-mode', this.fillMode);
    return this.fillMode;
  }

  adjustZoom(delta) {
    this.setZoom(this.zoom + delta);
  }

  setZoom(next) {
    this.zoom = Math.max(1, Math.min(4, Number(next.toFixed(2))));
    if (this.zoom <= 1.01) {
      this.zoom = 1;
      this.panX = 0;
      this.panY = 0;
    }
    this.applyTransform();
  }

  resetZoom() {
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
    this.applyTransform();
  }

  applyTransform() {
    this.canvas.style.transform = `translate(${this.panX}px, ${this.panY}px) scale(${this.zoom})`;
    if (this.zoomPill && this.zoomValEl) {
      this.zoomPill.hidden = this.zoom <= 1.01;
      this.zoomValEl.textContent = `${Math.round(this.zoom * 100)}%`;
    }
  }

  // Computes exact rendered bitmap rect inside canvas when object-fit: contain is active
  getRenderedVideoRect() {
    const rect = this.canvas.getBoundingClientRect();
    const cw = this.canvas.width || 1280;
    const ch = this.canvas.height || 800;
    if (this.fillMode) return rect;
    const scale = Math.min(rect.width / cw, rect.height / ch);
    const rw = cw * scale;
    const rh = ch * scale;
    return {
      left: rect.left + (rect.width - rw) / 2,
      top: rect.top + (rect.height - rh) / 2,
      width: rw,
      height: rh
    };
  }

  clientToNormalized(clientX, clientY) {
    const r = this.getRenderedVideoRect();
    if (r.width <= 0 || r.height <= 0) return null;
    return {
      x: Math.max(0, Math.min(1, (clientX - r.left) / r.width)),
      y: Math.max(0, Math.min(1, (clientY - r.top) / r.height))
    };
  }

  showRipple(clientX, clientY) {
    if (!this.rippleEl) return;
    const rect = this.stage.getBoundingClientRect();
    this.rippleEl.style.left = `${clientX - rect.left}px`;
    this.rippleEl.style.top = `${clientY - rect.top}px`;
    this.rippleEl.hidden = false;
    this.rippleEl.style.animation = 'none';
    void this.rippleEl.offsetWidth;
    this.rippleEl.style.animation = '';
    setTimeout(() => { this.rippleEl.hidden = true; }, 350);
  }

  getCentroid() {
    let x = 0, y = 0, n = 0;
    for (const pt of this.touches.values()) { x += pt.x; y += pt.y; n += 1; }
    return n > 0 ? { x: x / n, y: y / n } : { x: 0, y: 0 };
  }

  bindInteractions() {
    const st = this.stage;

    st.addEventListener('touchstart', (e) => {
      e.preventDefault();
      const now = performance.now();

      if (this.touches.size === 0) {
        this.touchStartTs = now;
        this.totalMove = 0;
        this.maxFingers = 0;
        this.gestureFired = false;
        this.threeFingerOrigin = null;

        if (this.pointerMode === 'trackpad' && e.touches.length === 1 && now - this.lastTapTs < 220) {
          this.tapDragging = true;
          this.client.send({ t: 'mouse.down', button: 'left' });
          haptic(10);
        }
      }

      for (const t of e.changedTouches) {
        this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });
      }
      this.maxFingers = Math.max(this.maxFingers, this.touches.size);

      if (e.touches.length === 2) {
        clearTimeout(this.longPressTimer);
        this.pinchStartDist = Math.hypot(
          e.touches[0].clientX - e.touches[1].clientX,
          e.touches[0].clientY - e.touches[1].clientY
        );
        this.pinchStartZoom = this.zoom;
        this.touchStartPt = {
          x: (e.touches[0].clientX + e.touches[1].clientX) / 2,
          y: (e.touches[0].clientY + e.touches[1].clientY) / 2
        };
      } else if (e.touches.length === 3) {
        clearTimeout(this.longPressTimer);
        this.threeFingerOrigin = this.getCentroid();
      } else if (e.touches.length === 1) {
        const t = e.touches[0];
        this.touchStartPt = { x: t.clientX, y: t.clientY };
        if (this.pointerMode === 'direct') {
          this.longPressTimer = setTimeout(() => {
            if (this.totalMove < 10 && this.touchStartPt) {
              const norm = this.clientToNormalized(this.touchStartPt.x, this.touchStartPt.y);
              if (norm) {
                this.client.send({ t: 'mouse.click', button: 'right', count: 1, x: norm.x, y: norm.y });
                this.showRipple(this.touchStartPt.x, this.touchStartPt.y);
                haptic(18);
                this.gestureFired = true;
              }
            }
          }, 480);
        }
      }
    }, { passive: false });

    st.addEventListener('touchmove', (e) => {
      e.preventDefault();
      const count = e.touches.length;

      if (count === 1) {
        const t = e.touches[0];
        const prev = this.touches.get(t.identifier);
        if (prev) {
          const rawDx = t.clientX - prev.x;
          const rawDy = t.clientY - prev.y;
          this.totalMove += Math.hypot(rawDx, rawDy);
          this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });
          if (this.totalMove > 10) clearTimeout(this.longPressTimer);

          if (this.pointerMode === 'trackpad') {
            if (Math.abs(rawDx) > 0.1 || Math.abs(rawDy) > 0.1) {
              this.queueMove(this.accelerate(rawDx), this.accelerate(rawDy));
            }
          } else if (this.zoom > 1.02) {
            this.panX += rawDx;
            this.panY += rawDy;
            this.applyTransform();
          } else {
            const norm = this.clientToNormalized(t.clientX, t.clientY);
            if (norm) this.client.send({ t: 'mouse.abs', x: norm.x, y: norm.y });
          }
        }
      } else if (count === 2) {
        const dist = Math.hypot(
          e.touches[0].clientX - e.touches[1].clientX,
          e.touches[0].clientY - e.touches[1].clientY
        );
        const midX = (e.touches[0].clientX + e.touches[1].clientX) / 2;
        const midY = (e.touches[0].clientY + e.touches[1].clientY) / 2;
        const prevMid = this.touchStartPt || { x: midX, y: midY };
        const dx = midX - prevMid.x;
        const dy = midY - prevMid.y;
        this.totalMove += Math.hypot(dx, dy);

        for (const t of e.touches) this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });

        // Pinch changes zoom; parallel 2-finger drag scrolls Mac!
        const distDelta = Math.abs(dist - this.pinchStartDist);
        if (this.pinchStartDist > 0 && distDelta > 28) {
          this.setZoom(this.pinchStartZoom * (dist / this.pinchStartDist));
          if (this.zoom > 1.02) {
            this.panX += dx;
            this.panY += dy;
            this.applyTransform();
          }
        } else if (Math.abs(dx) > 0.4 || Math.abs(dy) > 0.4) {
          this.queueScroll(dx * 2.8, dy * 2.8);
        }
        this.touchStartPt = { x: midX, y: midY };
      } else if (count >= 3) {
        for (const t of e.touches) this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });
        if (this.threeFingerOrigin && !this.gestureFired) {
          const cur = this.getCentroid();
          const dx = cur.x - this.threeFingerOrigin.x;
          const dy = cur.y - this.threeFingerOrigin.y;
          if (Math.hypot(dx, dy) > 48) {
            this.gestureFired = true;
            const name = Math.abs(dx) > Math.abs(dy)
              ? (dx > 0 ? 'space_left' : 'space_right')
              : (dy < 0 ? 'mission_control' : 'app_expose');
            this.client.send({ t: 'gesture', name });
            haptic(18);
          }
        }
      }
    }, { passive: false });

    const endTouch = (e) => {
      e.preventDefault();
      clearTimeout(this.longPressTimer);
      for (const t of e.changedTouches) this.touches.delete(t.identifier);

      if (this.touches.size === 0) {
        const elapsed = performance.now() - this.touchStartTs;
        if (this.tapDragging) {
          this.tapDragging = false;
          this.client.send({ t: 'mouse.up', button: 'left' });
          return;
        }
        if (elapsed < 280 && this.totalMove < 14 && !this.gestureFired) {
          if (this.maxFingers === 2) {
            this.client.send({ t: 'mouse.click', button: 'right', count: 1 });
            haptic(14);
          } else if (this.maxFingers === 1) {
            if (this.pointerMode === 'direct' && this.touchStartPt) {
              const norm = this.clientToNormalized(this.touchStartPt.x, this.touchStartPt.y);
              if (norm) {
                const now = performance.now();
                const isDouble = now - this.lastTapTs < 280;
                this.lastTapTs = now;
                this.client.send({ t: 'mouse.click', button: 'left', count: isDouble ? 2 : 1, x: norm.x, y: norm.y });
                this.showRipple(this.touchStartPt.x, this.touchStartPt.y);
                haptic(8);
              }
            } else {
              this.client.send({ t: 'mouse.click', button: 'left', count: 1 });
              this.lastTapTs = performance.now();
              haptic(8);
            }
          }
        }
      }
      if (e.touches.length < 2) this.pinchStartDist = 0;
    };

    st.addEventListener('touchend', endTouch, { passive: false });
    st.addEventListener('touchcancel', endTouch, { passive: false });

    // Hardware mouse / trackpad pointer support (iPad Magic Keyboard / Fold DeX / Desktop)
    let pointerActive = false;
    this.canvas.addEventListener('mousedown', (e) => {
      e.preventDefault();
      pointerActive = true;
      const norm = this.clientToNormalized(e.clientX, e.clientY);
      if (!norm) return;
      const btn = e.button === 2 ? 'right' : e.button === 1 ? 'middle' : 'left';
      this.client.send({ t: 'mouse.down', button: btn, x: norm.x, y: norm.y });
      this.showRipple(e.clientX, e.clientY);
    });

    this.canvas.addEventListener('mousemove', (e) => {
      const norm = this.clientToNormalized(e.clientX, e.clientY);
      if (norm) this.client.send({ t: 'mouse.abs', x: norm.x, y: norm.y });
    });

    window.addEventListener('mouseup', (e) => {
      if (!pointerActive) return;
      pointerActive = false;
      const norm = this.clientToNormalized(e.clientX, e.clientY);
      const btn = e.button === 2 ? 'right' : e.button === 1 ? 'middle' : 'left';
      this.client.send({ t: 'mouse.up', button: btn, x: norm?.x, y: norm?.y });
    });

    this.canvas.addEventListener('contextmenu', (e) => e.preventDefault());
    this.canvas.addEventListener('wheel', (e) => {
      e.preventDefault();
      this.client.send({ t: 'mouse.scroll', dx: Math.round(-e.deltaX), dy: Math.round(-e.deltaY) });
    }, { passive: false });
  }
}
