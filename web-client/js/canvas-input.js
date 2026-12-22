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

    this.directTouchEnabled = true;
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
    this.fillMode = false;

    this.pinchStartDist = 0;
    this.pinchStartZoom = 1;
    this.longPressTimer = null;
    this.touchStartPt = null;
    this.touchMoved = false;
    this.lastTapTs = 0;

    resetZoomBtn?.addEventListener('click', () => this.resetZoom());
    this.bindInteractions();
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
    if (kind === 'bitmap' && typeof image.close === 'function') {
      image.close();
    } else if (kind === 'videoFrame' && typeof image.close === 'function') {
      image.close();
    }
  }

  setDirectTouch(enabled) {
    this.directTouchEnabled = Boolean(enabled);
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

  clientToNormalized(clientX, clientY) {
    const rect = this.canvas.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return null;
    const x = (clientX - rect.left) / rect.width;
    const y = (clientY - rect.top) / rect.height;
    return {
      x: Math.max(0, Math.min(1, x)),
      y: Math.max(0, Math.min(1, y))
    };
  }

  showRipple(clientX, clientY) {
    if (!this.rippleEl) return;
    const rect = this.stage.getBoundingClientRect();
    this.rippleEl.style.left = `${clientX - rect.left}px`;
    this.rippleEl.style.top = `${clientY - rect.top}px`;
    this.rippleEl.hidden = false;
    this.rippleEl.style.animation = 'none';
    // Force reflow to restart animation
    void this.rippleEl.offsetWidth;
    this.rippleEl.style.animation = '';
    setTimeout(() => { this.rippleEl.hidden = true; }, 380);
  }

  bindInteractions() {
    const st = this.stage;

    // Touch controls on the live Mac canvas
    st.addEventListener('touchstart', (e) => {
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
        return;
      }

      if (e.touches.length === 1 && this.directTouchEnabled) {
        const t = e.touches[0];
        this.touchStartPt = { x: t.clientX, y: t.clientY };
        this.touchMoved = false;

        this.longPressTimer = setTimeout(() => {
          if (!this.touchMoved && this.touchStartPt) {
            const norm = this.clientToNormalized(this.touchStartPt.x, this.touchStartPt.y);
            if (norm) {
              this.client.send({ t: 'mouse.click', button: 'right', count: 1, x: norm.x, y: norm.y });
              this.showRipple(this.touchStartPt.x, this.touchStartPt.y);
              haptic(18);
              this.touchMoved = true;
            }
          }
        }, 480);
      }
    }, { passive: true });

    st.addEventListener('touchmove', (e) => {
      if (e.touches.length === 2 && this.pinchStartDist > 0) {
        e.preventDefault();
        const dist = Math.hypot(
          e.touches[0].clientX - e.touches[1].clientX,
          e.touches[0].clientY - e.touches[1].clientY
        );
        const ratio = dist / this.pinchStartDist;
        this.setZoom(this.pinchStartZoom * ratio);

        const midX = (e.touches[0].clientX + e.touches[1].clientX) / 2;
        const midY = (e.touches[0].clientY + e.touches[1].clientY) / 2;
        if (this.touchStartPt && this.zoom > 1.02) {
          this.panX += (midX - this.touchStartPt.x);
          this.panY += (midY - this.touchStartPt.y);
          this.applyTransform();
        }
        this.touchStartPt = { x: midX, y: midY };
        return;
      }

      if (e.touches.length === 1 && this.touchStartPt) {
        const t = e.touches[0];
        const dx = t.clientX - this.touchStartPt.x;
        const dy = t.clientY - this.touchStartPt.y;
        if (Math.hypot(dx, dy) > 8) {
          clearTimeout(this.longPressTimer);
          this.touchMoved = true;
        }
        if (this.zoom > 1.02) {
          e.preventDefault();
          this.panX += dx;
          this.panY += dy;
          this.touchStartPt = { x: t.clientX, y: t.clientY };
          this.applyTransform();
        } else if (this.directTouchEnabled && this.touchMoved) {
          e.preventDefault();
          const norm = this.clientToNormalized(t.clientX, t.clientY);
          if (norm) this.client.send({ t: 'mouse.abs', x: norm.x, y: norm.y });
        }
      }
    }, { passive: false });

    st.addEventListener('touchend', (e) => {
      clearTimeout(this.longPressTimer);
      if (e.touches.length === 0 && this.directTouchEnabled && !this.touchMoved && this.touchStartPt) {
        const norm = this.clientToNormalized(this.touchStartPt.x, this.touchStartPt.y);
        if (norm) {
          const now = performance.now();
          const isDouble = now - this.lastTapTs < 280;
          this.lastTapTs = now;
          this.client.send({ t: 'mouse.click', button: 'left', count: isDouble ? 2 : 1, x: norm.x, y: norm.y });
          this.showRipple(this.touchStartPt.x, this.touchStartPt.y);
          haptic(8);
        }
      }
      if (e.touches.length < 2) this.pinchStartDist = 0;
    });

    // Direct mouse pointer interaction (for desktop / Fold DeX / Bluetooth mouse)
    let pointerActive = false;
    this.canvas.addEventListener('mousedown', (e) => {
      if (!this.directTouchEnabled) return;
      e.preventDefault();
      pointerActive = true;
      const norm = this.clientToNormalized(e.clientX, e.clientY);
      if (!norm) return;
      const btn = e.button === 2 ? 'right' : e.button === 1 ? 'middle' : 'left';
      this.client.send({ t: 'mouse.down', button: btn, x: norm.x, y: norm.y });
      this.showRipple(e.clientX, e.clientY);
    });

    this.canvas.addEventListener('mousemove', (e) => {
      if (!this.directTouchEnabled) return;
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
