// SPDX-License-Identifier: GPL-3.0-or-later
// MKTerm: the terminal as a whole: a canvas in a container, a Screen, a Parser, a Renderer, the web socket and the keyboard.
//
//   import { MKTerm } from './js/mkterm.js';
//   const term = new MKTerm(document.getElementById('term'), { avatar: true });
//   await term.ready;                       // the fonts are loaded
//   term.connect('wss://bbs.example.org:2325');
//
// options: cols (80), rows (25), cellWidth (9), cellHeight (16), avatar (false), charset ('utf8' by default: mklisten's web socket port sends UTF-8 (CP437 translated) when its "charset" is "auto" or "utf8"; 'cp437' for a port with "charset": "cp437"), fit (true: scale to the width of the container, whole numbers first),
//          ice (false: the iCE colors default for each connection; the BBS can switch with ESC[?33h / l), font (the CSS font stack), onOpen, onClose, onError, onMusic(text, background)

import { Screen } from './screen.js';
import { Parser } from './parser.js';
import { Renderer, DEFAULT_FONT } from './renderer.js';
import { keyToBytes } from './keys.js';

export class MKTerm {
  constructor(container, options = {}) {
    this.options = options;
    this.container = container;
    this.screen = new Screen(options.cols || 80, options.rows || 25);
    this.parser = new Parser(this.screen, { avatar: !!options.avatar, charset: options.charset || 'utf8' });
    this.canvas = document.createElement('canvas');
    this.canvas.className = 'mkterm-canvas';
    this.canvas.tabIndex = 0;
    container.appendChild(this.canvas);
    this.renderer = new Renderer(this.screen, this.canvas, { cellWidth: options.cellWidth, cellHeight: options.cellHeight, font: options.font || DEFAULT_FONT });
    this.socket = null;
    this.screen.setIce(!!options.ice);
    this.parser.onReply = bytes => this.send(bytes);
    this.parser.onMusic = (text, bg) => { if (options.onMusic) options.onMusic(text, bg); };
    this.parser.onBell = () => {};
    this.canvas.addEventListener('keydown', ev => this.keydown(ev));
    this.canvas.addEventListener('paste', ev => this.paste(ev));
    this.fit = options.fit !== false;
    if (typeof ResizeObserver !== 'undefined') new ResizeObserver(() => this.refit()).observe(container);
    this.ready = this.loadFonts().then(() => { this.screen.dirty.fill(1); this.refit(); this.start(); });
  }

  loadFonts() {
    if (typeof document === 'undefined' || !document.fonts) return Promise.resolve();
    const h = this.renderer.ch + 'px';
    return Promise.all([
      document.fonts.load(h + ' "Px437 IBM VGA9"', 'A█'),
      document.fonts.load(h + ' "UNSCII"', '⠀'),
    ]).catch(() => {});
  }

  refit() {
    if (this.fit) this.renderer.fitTo(this.container.clientWidth || this.canvas.width);
    else this.renderer.setScale(1);
  }

  // ---- drawing loop

  start() {
    if (this.running) return;
    this.running = true;
    const frame = () => {
      if (!this.running) return;
      this.renderer.render();
      requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
    this.blinkTimer = setInterval(() => this.renderer.tickBlink(), 500);
    this.cursorTimer = setInterval(() => this.renderer.tickCursor(), 500);
  }

  stop() {
    this.running = false;
    clearInterval(this.blinkTimer);
    clearInterval(this.cursorTimer);
  }

  // ---- data in and out

  write(data) {
    this.parser.write(data);
  }

  send(bytes) {
    if (this.socket && this.socket.readyState === 1) this.socket.send(bytes);
  }

  connect(url) {
    this.disconnect();
    this.screen.setIce(!!this.options.ice);            // each connection starts with the default
    const ws = new WebSocket(url, ['binary']);
    ws.binaryType = 'arraybuffer';
    ws.onopen = () => { this.canvas.focus(); if (this.options.onOpen) this.options.onOpen(); };
    ws.onmessage = ev => this.write(typeof ev.data === 'string' ? new TextEncoder().encode(ev.data) : new Uint8Array(ev.data));
    ws.onclose = ev => { if (this.options.onClose) this.options.onClose(ev); };
    ws.onerror = ev => { if (this.options.onError) this.options.onError(ev); };
    this.socket = ws;
  }

  disconnect() {
    if (this.socket) {
      this.socket.onclose = null;
      this.socket.close();
      this.socket = null;
    }
  }

  // ---- keyboard

  keydown(ev) {
    const bytes = keyToBytes(ev);
    if (!bytes) return;
    ev.preventDefault();
    this.send(bytes);
  }

  paste(ev) {
    const text = ev.clipboardData && ev.clipboardData.getData('text');
    if (!text) return;
    ev.preventDefault();
    this.send(new TextEncoder().encode(text.replace(/\r?\n/g, '\r')));
  }
}
