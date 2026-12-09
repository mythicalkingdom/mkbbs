// SPDX-License-Identifier: GPL-3.0-or-later
// MKTerm: the terminal as a whole: a canvas in a container, a Screen, a Parser, a Renderer, the web socket and the keyboard.
//
//   import { MKTerm } from './js/mkterm.js';
//   const term = new MKTerm(document.getElementById('term'), { avatar: true });
//   await term.ready;                       // the fonts are loaded
//   term.connect('wss://bbs.example.org:2325');
//
// options: cols (80), rows (25), cellWidth (9), cellHeight (16), avatar (false), charset ('utf8' by default: mklisten's web socket port sends UTF-8 (CP437 translated) when its "charset" is "auto" or "utf8"; 'cp437' for a port with "charset": "cp437"), fit (true: scale to the width of the container, whole numbers first),
//          musicWaveform ('square', 'triangle', 'sine' or 'soft'), music (false: ANSI music is played only when switched on, with setMusic(true) from a click), scrollback (2000 lines; 0 = none), copyOnSelect (false), ice (false: the iCE colors default for each connection; the BBS can switch with ESC[?33h / l), font (the CSS font stack), onOpen, onClose, onError, onMusic(text, background)

import { Screen } from './screen.js';
import { Parser } from './parser.js';
import { Renderer, DEFAULT_FONT } from './renderer.js';
import { keyToBytes, pasteToBytes } from './keys.js';
import { Scrollback, thumbGeometry, offsetFromThumb } from './scrollback.js';
import { Selection } from './selection.js';
import { MusicPlayer } from './music.js';

export class MKTerm {
  constructor(container, options = {}) {
    this.options = options;
    this.container = container;
    this.screen = new Screen(options.cols || 80, options.rows || 25);
    this.parser = new Parser(this.screen, { avatar: !!options.avatar, charset: options.charset || 'utf8' });
    this.wrap = document.createElement('div');                 // the canvas and its scroll bar, as wide as the canvas
    this.wrap.className = 'mkterm-wrap';
    this.canvas = document.createElement('canvas');
    this.canvas.className = 'mkterm-canvas';
    this.canvas.tabIndex = 0;
    this.bar = document.createElement('div');
    this.bar.className = 'mkterm-bar';
    this.thumb = document.createElement('div');
    this.thumb.className = 'mkterm-thumb';
    this.bar.appendChild(this.thumb);
    this.wrap.append(this.canvas, this.bar);
    container.appendChild(this.wrap);
    this.scrollback = new Scrollback(this.screen.cols, options.scrollback === undefined ? 2000 : options.scrollback);
    this.selection = new Selection();
    this.screen.onScrollOut = (y, n) => {
      this.scrollback.push(this.screen, y, n);
      if (this.renderer.offset > 0) this.renderer.setOffset(this.renderer.offset + n);    // a view that is scrolled back stays on the same text
      this.updateBar();
    };
    this.renderer = new Renderer(this.screen, this.canvas, { cellWidth: options.cellWidth, cellHeight: options.cellHeight, font: options.font || DEFAULT_FONT, scrollback: this.scrollback, selection: this.selection });
    this.socket = null;
    this.screen.setIce(!!options.ice);
    this.parser.onReply = bytes => this.send(bytes);
    this.music = new MusicPlayer({ waveform: options.musicWaveform });                           // off until setMusic(true)
    if (options.music) this.music.enable(true);
    this.parser.onMusic = (text, bg) => { this.music.play(text); if (options.onMusic) options.onMusic(text, bg); };
    this.parser.onBell = () => {};
    this.canvas.addEventListener('keydown', ev => this.keydown(ev));
    this.canvas.addEventListener('paste', ev => this.paste(ev));
    this.canvas.addEventListener('wheel', ev => this.wheel(ev), { passive: false });
    this.canvas.addEventListener('mousedown', ev => this.mouseDown(ev));
    this.canvas.addEventListener('contextmenu', ev => { if (!this.selection.empty) { ev.preventDefault(); this.copy(); } });   // right click copies a selection
    this.bar.addEventListener('mousedown', ev => this.barDown(ev));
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
    this.updateBar();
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
    this.music.stop();
    this.running = false;
    clearInterval(this.blinkTimer);
    clearInterval(this.cursorTimer);
  }

  // ---- ANSI music (off by default: a BBS must not make noise on its own)

  // Call from a click or a key press (browsers allow sound only after one).  Returns whether music is on.
  setMusic(on) {
    this.music.enable(on);
    return this.music.enabled;
  }

  // ---- data in and out

  write(data) {
    this.parser.write(data);
    const sel = this.selection;
    if (!sel.empty && !sel.dragging && sel.range()[1].line >= this.scrollback.first + this.scrollback.length && this.screen.dirty.some(d => d)) {
      sel.clear();                                  // the text under a selection on the live screen changed
      this.renderer.invalidate();
    }
  }

  send(bytes) {
    if (this.socket && this.socket.readyState === 1) this.socket.send(bytes);
  }

  connect(url) {
    this.disconnect();
    this.screen.setIce(!!this.options.ice);            // each connection starts with the default
    this.music.reset();
    this.music.unlock();                                // the click that connects also allows sound, when it is on
    const ws = new WebSocket(url, ['binary']);
    ws.binaryType = 'arraybuffer';
    ws.onopen = () => { this.canvas.focus(); if (this.options.onOpen) this.options.onOpen(); };
    ws.onmessage = ev => this.write(typeof ev.data === 'string' ? new TextEncoder().encode(ev.data) : new Uint8Array(ev.data));
    ws.onclose = ev => { if (this.options.onClose) this.options.onClose(ev); };
    ws.onerror = ev => { if (this.options.onError) this.options.onError(ev); };
    this.socket = ws;
  }

  disconnect() {
    this.music.stop();
    if (this.socket) {
      this.socket.onclose = null;
      this.socket.close();
      this.socket = null;
    }
  }

  // ---- keyboard

  keydown(ev) {
    this.music.unlock();
    const r = this.renderer;
    const rows = this.screen.rows;
    if (ev.shiftKey && !ev.ctrlKey && !ev.altKey && ['PageUp', 'PageDown', 'Home', 'End'].includes(ev.key)) {      // Shift-PageUp ...: through the scrollback
      ev.preventDefault();
      if (ev.key === 'PageUp') this.scrollTo(r.offset + rows - 1);
      else if (ev.key === 'PageDown') this.scrollTo(r.offset - (rows - 1));
      else if (ev.key === 'Home') this.scrollTo(this.scrollback.length);
      else this.scrollTo(0);
      return;
    }
    if (ev.ctrlKey && !ev.altKey && (ev.key === 'c' || ev.key === 'C') && (ev.shiftKey || !this.selection.empty)) {   // Ctrl-C copies a selection, else it is ^C
      ev.preventDefault();
      this.copy();
      return;
    }
    if (ev.ctrlKey && ev.key === 'Insert') { ev.preventDefault(); this.copy(); return; }
    const bytes = keyToBytes(ev, this.parser.charset);
    if (!bytes) return;
    ev.preventDefault();
    if (r.offset > 0) this.scrollTo(0);               // typing goes back to the live screen
    if (!this.selection.empty) this.clearSelection();
    this.send(bytes);
  }

  paste(ev) {
    const text = ev.clipboardData && ev.clipboardData.getData('text');
    if (!text) return;
    ev.preventDefault();
    this.pasteText(text);
  }

  pasteText(text) {
    if (this.renderer.offset > 0) this.scrollTo(0);
    this.send(pasteToBytes(text, this.parser.charset));
  }

  // ---- scrollback

  scrollTo(offset) {
    if (this.renderer.setOffset(offset)) this.updateBar();
  }

  wheel(ev) {
    if (this.scrollback.length === 0 && this.renderer.offset === 0) return;
    ev.preventDefault();
    const lines = ev.deltaMode === 1 ? Math.abs(ev.deltaY) : Math.abs(ev.deltaY) / 40;      // a notch of the wheel = 3 lines
    this.scrollTo(this.renderer.offset - Math.sign(ev.deltaY) * 3 * Math.max(1, Math.round(lines)));
  }

  updateBar() {
    const sb = this.scrollback, r = this.renderer;
    this.bar.style.display = sb.length > 0 ? 'block' : 'none';
    if (sb.length === 0) return;
    const track = this.bar.clientHeight || this.canvas.clientHeight;
    const g = thumbGeometry(sb.length, this.screen.rows, r.offset, track);
    this.thumb.style.top = g.top + 'px';
    this.thumb.style.height = g.height + 'px';
  }

  barDown(ev) {
    ev.preventDefault();
    const sb = this.scrollback, track = this.bar.clientHeight;
    if (sb.length === 0) return;
    const rect = this.bar.getBoundingClientRect();
    const g = thumbGeometry(sb.length, this.screen.rows, this.renderer.offset, track);
    const grab = ev.target === this.thumb ? ev.clientY - rect.top - g.top : g.height / 2;   // where in the thumb it is held (the middle when the track is clicked)
    const move = e => this.scrollTo(offsetFromThumb(sb.length, this.screen.rows, e.clientY - rect.top - grab, track));
    move(ev);
    const up = () => { document.removeEventListener('mousemove', move); document.removeEventListener('mouseup', up); };
    document.addEventListener('mousemove', move);
    document.addEventListener('mouseup', up);
  }

  // ---- selection and copy

  // canvas pixel position of a mouse event to [row, column] of the view (the scale of the canvas is taken into account), clamped to the screen
  cellAt(ev) {
    const rect = this.canvas.getBoundingClientRect();
    const col = Math.floor((ev.clientX - rect.left) / rect.width * this.screen.cols);
    const row = Math.floor((ev.clientY - rect.top) / rect.height * this.screen.rows);
    return [Math.max(0, Math.min(this.screen.rows - 1, row)), Math.max(0, Math.min(this.screen.cols - 1, col))];
  }

  mouseDown(ev) {
    if (ev.button !== 0) return;
    this.canvas.focus();
    const r = this.renderer, sel = this.selection;
    const [row, col] = this.cellAt(ev);
    const line = r.lineAt(row);
    if (ev.detail === 2) sel.selectWord(line, col, l => r.lineText(l));
    else if (ev.detail >= 3) sel.selectLine(line, this.screen.cols);
    else sel.start(line, col);
    r.invalidate();
    if (ev.detail > 1) { if (this.options.copyOnSelect) this.copy(); return; }
    ev.preventDefault();
    const rect = this.canvas.getBoundingClientRect();
    const move = e => {
      const [y, x] = this.cellAt(e);
      if (e.clientY < rect.top) this.scrollTo(r.offset + 1);          // dragging above or below the screen scrolls
      else if (e.clientY > rect.bottom) this.scrollTo(r.offset - 1);
      sel.extend(r.lineAt(e.clientY < rect.top ? 0 : e.clientY > rect.bottom ? this.screen.rows - 1 : y), x);
      r.invalidate();
    };
    const up = () => {
      document.removeEventListener('mousemove', move);
      document.removeEventListener('mouseup', up);
      sel.finish();
      r.invalidate();
      if (!sel.empty && this.options.copyOnSelect) this.copy();
    };
    document.addEventListener('mousemove', move);
    document.addEventListener('mouseup', up);
  }

  clearSelection() {
    this.selection.clear();
    this.renderer.invalidate();
  }

  selectedText() {
    return this.selection.text(l => this.renderer.lineText(l));
  }

  copy() {
    const text = this.selectedText();
    if (text === '') return false;
    copyToClipboard(text);
    return true;
  }
}

function copyToClipboard(text) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text).catch(() => legacyCopy(text));
  } else {
    legacyCopy(text);
  }
}

function legacyCopy(text) {
  const area = document.createElement('textarea');
  area.value = text;
  area.style.position = 'fixed';
  area.style.opacity = '0';
  document.body.appendChild(area);
  area.select();
  try { document.execCommand('copy'); } catch (e) { /* no clipboard */ }
  area.remove();
}
