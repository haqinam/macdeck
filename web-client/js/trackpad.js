export function haptic(ms = 8) {
  if (typeof navigator.vibrate === 'function') {
    try { navigator.vibrate(ms); } catch {}
  }
}

export class MagicTrackpad {
  constructor({ surfaceEl, scrollRailEl, telemetryEl, dragLockBtn, leftBtn, rightBtn, middleBtn, client }) {
    this.surfaceEl = surfaceEl;
    this.scrollRailEl = scrollRailEl;
    this.telemetryEl = telemetryEl;
    this.dragLockBtn = dragLockBtn;
    this.client = client;

    this.sensitivity = Number(localStorage.getItem('macdeck_sensitivity') || 1.6);
    this.dragLocked = false;

    this.touches = new Map();
    this.maxFingers = 0;
    this.startTime = 0;
    this.totalMove = 0;
    this.gestureFired = false;
    this.lastTapTime = 0;
    this.tapDragging = false;
    this.threeFingerOrigin = null;

    this.bindSurface();
    this.bindScrollRail();
    this.bindButtons(leftBtn, rightBtn, middleBtn);
  }

  setSensitivity(val) {
    this.sensitivity = Math.max(0.5, Math.min(4, Number(val) || 1.6));
    localStorage.setItem('macdeck_sensitivity', String(this.sensitivity));
  }

  setStatus(text) {
    if (this.telemetryEl) this.telemetryEl.textContent = text;
  }

  accelerate(delta) {
    const mag = Math.abs(delta);
    const boost = 1 + Math.min(2.1, mag * 0.045);
    return delta * this.sensitivity * boost;
  }

  bindSurface() {
    const el = this.surfaceEl;

    // Touch events for true multi-touch on iPhone & Galaxy Z Fold 7
    el.addEventListener('touchstart', (e) => {
      e.preventDefault();
      el.classList.add('active-touch');
      const now = performance.now();

      if (this.touches.size === 0) {
        this.startTime = now;
        this.totalMove = 0;
        this.maxFingers = 0;
        this.gestureFired = false;
        this.threeFingerOrigin = null;

        // Tap-and-a-half drag (classic macOS trackpad tap-to-drag)
        if (e.touches.length === 1 && now - this.lastTapTime < 220 && !this.dragLocked) {
          this.tapDragging = true;
          this.client.send({ t: 'mouse.down', button: 'left' });
          this.setStatus('Dragging…');
          haptic(10);
        }
      }

      for (const t of e.changedTouches) {
        this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });
      }
      this.maxFingers = Math.max(this.maxFingers, this.touches.size);

      if (this.touches.size === 3) {
        const centroid = this.getCentroid();
        this.threeFingerOrigin = centroid;
        this.setStatus('3-Finger Gesture');
      } else if (this.touches.size === 2) {
        this.setStatus('2-Finger Scroll');
      }
    }, { passive: false });

    el.addEventListener('touchmove', (e) => {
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
          if (Math.abs(rawDx) > 0.1 || Math.abs(rawDy) > 0.1) {
            this.client.send({
              t: 'mouse.move',
              dx: Number(this.accelerate(rawDx).toFixed(2)),
              dy: Number(this.accelerate(rawDy).toFixed(2))
            });
          }
        }
      } else if (count === 2) {
        let sumDx = 0;
        let sumDy = 0;
        let matched = 0;
        for (const t of e.touches) {
          const prev = this.touches.get(t.identifier);
          if (prev) {
            sumDx += t.clientX - prev.x;
            sumDy += t.clientY - prev.y;
            matched += 1;
          }
          this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });
        }
        if (matched > 0) {
          const dx = sumDx / matched;
          const dy = sumDy / matched;
          this.totalMove += Math.hypot(dx, dy);
          this.client.send({
            t: 'mouse.scroll',
            dx: Math.round(dx * 2.4),
            dy: Math.round(dy * 2.4)
          });
        }
      } else if (count >= 3) {
        for (const t of e.touches) {
          this.touches.set(t.identifier, { x: t.clientX, y: t.clientY });
        }
        if (this.threeFingerOrigin && !this.gestureFired) {
          const cur = this.getCentroid();
          const dx = cur.x - this.threeFingerOrigin.x;
          const dy = cur.y - this.threeFingerOrigin.y;
          if (Math.hypot(dx, dy) > 46) {
            this.gestureFired = true;
            let name = 'mission_control';
            if (Math.abs(dx) > Math.abs(dy)) {
              name = dx > 0 ? 'space_left' : 'space_right';
            } else {
              name = dy < 0 ? 'mission_control' : 'app_expose';
            }
            this.client.send({ t: 'gesture', name });
            this.setStatus(name.replace('_', ' '));
            haptic(18);
          }
        }
      }
    }, { passive: false });

    const endHandler = (e) => {
      e.preventDefault();
      for (const t of e.changedTouches) {
        this.touches.delete(t.identifier);
      }

      if (this.touches.size === 0) {
        el.classList.remove('active-touch');
        const elapsed = performance.now() - this.startTime;

        if (this.tapDragging) {
          this.tapDragging = false;
          this.client.send({ t: 'mouse.up', button: 'left' });
          this.setStatus('Magic Trackpad');
          return;
        }

        if (elapsed < 260 && this.totalMove < 14 && !this.gestureFired) {
          if (this.maxFingers === 1) {
            this.client.send({ t: 'mouse.click', button: 'left', count: 1 });
            this.lastTapTime = performance.now();
            this.setStatus('Left Click');
            haptic(8);
          } else if (this.maxFingers === 2) {
            this.client.send({ t: 'mouse.click', button: 'right', count: 1 });
            this.setStatus('Right Click');
            haptic(14);
          } else if (this.maxFingers >= 3) {
            this.client.send({ t: 'mouse.click', button: 'middle', count: 1 });
            this.setStatus('Middle Click');
            haptic(16);
          }
        } else {
          this.setStatus('Magic Trackpad');
        }
      }
    };

    el.addEventListener('touchend', endHandler, { passive: false });
    el.addEventListener('touchcancel', endHandler, { passive: false });

    // Pointer fallback for mouse/desktop testing
    let mouseDown = false;
    let lastX = 0;
    let lastY = 0;
    let moved = 0;

    el.addEventListener('mousedown', (e) => {
      if (e.button !== 0) return;
      mouseDown = true;
      lastX = e.clientX;
      lastY = e.clientY;
      moved = 0;
      el.classList.add('active-touch');
    });

    window.addEventListener('mousemove', (e) => {
      if (!mouseDown) return;
      const dx = e.clientX - lastX;
      const dy = e.clientY - lastY;
      lastX = e.clientX;
      lastY = e.clientY;
      moved += Math.hypot(dx, dy);
      this.client.send({
        t: 'mouse.move',
        dx: Number(this.accelerate(dx).toFixed(2)),
        dy: Number(this.accelerate(dy).toFixed(2))
      });
    });

    window.addEventListener('mouseup', () => {
      if (!mouseDown) return;
      mouseDown = false;
      el.classList.remove('active-touch');
      if (moved < 5) {
        this.client.send({ t: 'mouse.click', button: 'left', count: 1 });
        this.setStatus('Left Click');
      }
    });

    el.addEventListener('wheel', (e) => {
      e.preventDefault();
      this.client.send({ t: 'mouse.scroll', dx: Math.round(-e.deltaX), dy: Math.round(-e.deltaY) });
    }, { passive: false });
  }

  bindScrollRail() {
    if (!this.scrollRailEl) return;
    let lastY = null;

    this.scrollRailEl.addEventListener('touchstart', (e) => {
      e.preventDefault();
      lastY = e.touches[0].clientY;
    }, { passive: false });

    this.scrollRailEl.addEventListener('touchmove', (e) => {
      e.preventDefault();
      const y = e.touches[0].clientY;
      if (lastY !== null) {
        const dy = (y - lastY) * 3.2;
        this.client.send({ t: 'mouse.scroll', dx: 0, dy: Math.round(dy) });
      }
      lastY = y;
    }, { passive: false });

    this.scrollRailEl.addEventListener('touchend', () => { lastY = null; });

    let railDrag = false;
    this.scrollRailEl.addEventListener('mousedown', (e) => { railDrag = true; lastY = e.clientY; });
    window.addEventListener('mousemove', (e) => {
      if (!railDrag || lastY === null) return;
      const dy = (e.clientY - lastY) * 3.2;
      lastY = e.clientY;
      this.client.send({ t: 'mouse.scroll', dx: 0, dy: Math.round(dy) });
    });
    window.addEventListener('mouseup', () => { railDrag = false; lastY = null; });
  }

  bindButtons(leftBtn, rightBtn, middleBtn) {
    leftBtn?.addEventListener('click', () => {
      this.client.send({ t: 'mouse.click', button: 'left', count: 1 });
      haptic(8);
    });
    rightBtn?.addEventListener('click', () => {
      this.client.send({ t: 'mouse.click', button: 'right', count: 1 });
      haptic(14);
    });
    middleBtn?.addEventListener('click', () => {
      this.client.send({ t: 'mouse.click', button: 'middle', count: 1 });
      haptic(12);
    });
    this.dragLockBtn?.addEventListener('click', () => {
      this.dragLocked = !this.dragLocked;
      this.dragLockBtn.setAttribute('aria-pressed', String(this.dragLocked));
      this.client.send({ t: this.dragLocked ? 'mouse.down' : 'mouse.up', button: 'left' });
      this.setStatus(this.dragLocked ? 'Drag Locked' : 'Magic Trackpad');
      haptic(14);
    });
  }

  getCentroid() {
    let x = 0;
    let y = 0;
    let n = 0;
    for (const pt of this.touches.values()) {
      x += pt.x;
      y += pt.y;
      n += 1;
    }
    return n > 0 ? { x: x / n, y: y / n } : { x: 0, y: 0 };
  }
}
