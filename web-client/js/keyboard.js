import { haptic } from './trackpad.js';

const FN_MEDIA_ROW = [
  { label: 'esc', code: 'Escape', cls: 'kb-fn kb-w-15' },
  { label: '☀︎-', fn: 'F1', media: 'brightness_down', code: 'F1', cls: 'kb-fn' },
  { label: '☀︎+', fn: 'F2', media: 'brightness_up', code: 'F2', cls: 'kb-fn' },
  { label: '⊞', fn: 'F3', gesture: 'mission_control', code: 'F3', cls: 'kb-fn' },
  { label: '⌕', fn: 'F4', shortcut: 'spotlight', code: 'F4', cls: 'kb-fn' },
  { label: '⏮', fn: 'F7', media: 'prev', code: 'F7', cls: 'kb-fn' },
  { label: '⏯', fn: 'F8', media: 'play_pause', code: 'F8', cls: 'kb-fn' },
  { label: '⏭', fn: 'F9', media: 'next', code: 'F9', cls: 'kb-fn' },
  { label: '🔇', fn: 'F10', media: 'mute', code: 'F10', cls: 'kb-fn' },
  { label: '🔉', fn: 'F11', media: 'vol_down', code: 'F11', cls: 'kb-fn' },
  { label: '🔊', fn: 'F12', media: 'vol_up', code: 'F12', cls: 'kb-fn' },
  { label: '⌦', code: 'Delete', cls: 'kb-fn' }
];

const ROWS = [
  [
    { label: '`', shift: '~', code: 'Backquote' },
    { label: '1', shift: '!', code: 'Digit1' },
    { label: '2', shift: '@', code: 'Digit2' },
    { label: '3', shift: '#', code: 'Digit3' },
    { label: '4', shift: '$', code: 'Digit4' },
    { label: '5', shift: '%', code: 'Digit5' },
    { label: '6', shift: '^', code: 'Digit6' },
    { label: '7', shift: '&', code: 'Digit7' },
    { label: '8', shift: '*', code: 'Digit8' },
    { label: '9', shift: '(', code: 'Digit9' },
    { label: '0', shift: ')', code: 'Digit0' },
    { label: '-', shift: '_', code: 'Minus' },
    { label: '=', shift: '+', code: 'Equal' },
    { label: '⌫', code: 'Backspace', cls: 'kb-fn kb-w-18' }
  ],
  [
    { label: '⇥', code: 'Tab', cls: 'kb-fn kb-w-15' },
    { label: 'Q', code: 'KeyQ' }, { label: 'W', code: 'KeyW' }, { label: 'E', code: 'KeyE' },
    { label: 'R', code: 'KeyR' }, { label: 'T', code: 'KeyT' }, { label: 'Y', code: 'KeyY' },
    { label: 'U', code: 'KeyU' }, { label: 'I', code: 'KeyI' }, { label: 'O', code: 'KeyO' },
    { label: 'P', code: 'KeyP' },
    { label: '[', shift: '{', code: 'BracketLeft' },
    { label: ']', shift: '}', code: 'BracketRight' },
    { label: '\\', shift: '|', code: 'Backslash' }
  ],
  [
    { label: '⇪', code: 'CapsLock', cls: 'kb-fn kb-w-18' },
    { label: 'A', code: 'KeyA' }, { label: 'S', code: 'KeyS' }, { label: 'D', code: 'KeyD' },
    { label: 'F', code: 'KeyF' }, { label: 'G', code: 'KeyG' }, { label: 'H', code: 'KeyH' },
    { label: 'J', code: 'KeyJ' }, { label: 'K', code: 'KeyK' }, { label: 'L', code: 'KeyL' },
    { label: ';', shift: ':', code: 'Semicolon' },
    { label: '\'', shift: '"', code: 'Quote' },
    { label: 'return', code: 'Enter', cls: 'kb-fn kb-w-20' }
  ],
  [
    { label: '⇧', mod: 'shift', cls: 'kb-fn kb-mod kb-w-20' },
    { label: 'Z', code: 'KeyZ' }, { label: 'X', code: 'KeyX' }, { label: 'C', code: 'KeyC' },
    { label: 'V', code: 'KeyV' }, { label: 'B', code: 'KeyB' }, { label: 'N', code: 'KeyN' },
    { label: 'M', code: 'KeyM' },
    { label: ',', shift: '<', code: 'Comma' },
    { label: '.', shift: '>', code: 'Period' },
    { label: '/', shift: '?', code: 'Slash' },
    { label: '▲', code: 'ArrowUp', cls: 'kb-fn' },
    { label: '⇧', mod: 'shift', cls: 'kb-fn kb-mod kb-w-15' }
  ],
  [
    { label: 'fn', mod: 'fn', cls: 'kb-fn kb-mod' },
    { label: '⌃', mod: 'ctrl', cls: 'kb-fn kb-mod' },
    { label: '⌥', mod: 'opt', cls: 'kb-fn kb-mod' },
    { label: '⌘', mod: 'cmd', cls: 'kb-fn kb-mod kb-w-15' },
    { label: 'space', code: 'Space', cls: 'kb-w-45' },
    { label: '⌘', mod: 'cmd', cls: 'kb-fn kb-mod kb-w-15' },
    { label: '◀', code: 'ArrowLeft', cls: 'kb-fn' },
    { label: '▼', code: 'ArrowDown', cls: 'kb-fn' },
    { label: '▶', code: 'ArrowRight', cls: 'kb-fn' }
  ]
];

export class MacKeyboard {
  constructor({ container, modifierState, onModifierToggle, onKeyPress, onSpecialFn }) {
    this.container = container;
    this.modifierState = modifierState;
    this.onModifierToggle = onModifierToggle;
    this.onKeyPress = onKeyPress;
    this.onSpecialFn = onSpecialFn;
    this.fnMode = false;
    this.render();
  }

  setFnMode(enabled) {
    this.fnMode = Boolean(enabled);
    this.render();
  }

  syncModifiers() {
    const buttons = this.container.querySelectorAll('[data-mod]');
    for (const btn of buttons) {
      const m = btn.dataset.mod;
      const st = this.modifierState[m] || 0;
      btn.classList.toggle('armed', st === 1);
      btn.classList.toggle('locked', st === 2);
      btn.setAttribute('aria-pressed', String(st > 0));
    }
  }

  render() {
    this.container.innerHTML = '';
    const allRows = [FN_MEDIA_ROW, ...ROWS];

    for (let rIdx = 0; rIdx < allRows.length; rIdx++) {
      const rowEl = document.createElement('div');
      rowEl.className = 'kb-row';

      for (const spec of allRows[rIdx]) {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = `kb-key ${spec.cls || ''}`.trim();

        if (rIdx === 0 && spec.fn) {
          btn.innerHTML = this.fnMode
            ? `<span>${spec.fn}</span>`
            : `<span>${spec.label}</span><span class="sub">${spec.fn}</span>`;
        } else if (spec.shift) {
          btn.innerHTML = `<span class="sub">${spec.shift}</span><span>${spec.label}</span>`;
        } else {
          btn.textContent = spec.label;
        }

        if (spec.mod) {
          btn.dataset.mod = spec.mod;
          btn.addEventListener('click', () => {
            haptic(10);
            this.onModifierToggle(spec.mod);
          });
        } else {
          btn.addEventListener('click', () => {
            haptic(6);
            if (rIdx === 0 && !this.fnMode && (spec.media || spec.gesture || spec.shortcut)) {
              this.onSpecialFn(spec);
            } else if (spec.code) {
              this.onKeyPress(spec.code);
            }
          });
        }
        rowEl.appendChild(btn);
      }

      this.container.appendChild(rowEl);
    }

    this.syncModifiers();
  }
}
