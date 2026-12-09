// SPDX-License-Identifier: GPL-3.0-or-later
// MKTerm renderer: draws a Screen on a canvas.  Only rows that changed are redrawn (screen.dirty); blinking and the cursor redraw only their own rows.
// Every cell is drawn on its own in a cell of cellWidth x cellHeight pixels (no text runs), so glyphs of different fonts can never push the grid out of line:
//   * the block elements, sextants, octants and Braille are filled rectangles (glyphs.js), exact at any size;
//   * everything else is text in the font stack (Px437 IBM VGA9 first, UNSCII for what it lacks).
// The canvas keeps its own pixel size; scaling to the page is done by CSS (setScale / fitTo) with image-rendering: pixelated, so pixels stay sharp.
//
// The drawing context is looked up from the canvas, or given in options.ctx (tests use a recording stand-in).

import { FL_BLINK, FL_INVERSE, FL_CONCEAL } from './screen.js';
import { colorToCss } from './palette.js';
import { glyphRects } from './glyphs.js';

export const DEFAULT_FONT = '"Px437 IBM VGA9", "UNSCII", monospace';

export class Renderer {
  constructor(screen, canvas, options = {}) {
    this.screen = screen;
    this.canvas = canvas;
    this.cw = options.cellWidth || 9;
    this.ch = options.cellHeight || 16;
    this.font = options.font || DEFAULT_FONT;
    this.ctx = options.ctx || canvas.getContext('2d');
    this.blinkOn = true;             // the phase of blinking text
    this.cursorOn = true;            // the phase of the blinking cursor
    this.cursorStyle = options.cursorStyle || 'underline';   // 'underline' (two lines at the bottom, as a PC) or 'block'
    this.rowBlink = new Uint8Array(screen.rows);   // rows that have blinking cells (found while drawing)
    this.cursorDrawn = null;         // {x, y} where the cursor was last painted
    this.resize();
  }

  // call after the screen size changed or when the cell size is set
  resize() {
    const s = this.screen;
    this.canvas.width = s.cols * this.cw;
    this.canvas.height = s.rows * this.ch;
    this.rowBlink = new Uint8Array(s.rows);
    this.cursorDrawn = null;
    s.dirty.fill(1);
  }

  // ---- scaling (CSS only)

  setScale(factor) {
    this.canvas.style.width = Math.round(this.canvas.width * factor) + 'px';
    this.canvas.style.height = Math.round(this.canvas.height * factor) + 'px';
    this.canvas.style.imageRendering = 'pixelated';
    this.scale = factor;
  }

  // the biggest whole-number scale that fits widthPx (at least 1), or when even that does not fit, the exact fraction
  fitTo(widthPx) {
    const natural = this.screen.cols * this.cw;
    const f = widthPx >= natural ? Math.floor(widthPx / natural) : widthPx / natural;
    this.setScale(f);
    return f;
  }

  // ---- colours of one cell: [foreground css, background css, glyph visible]

  resolve(i, blinkOn = this.blinkOn) {
    const s = this.screen;
    let fg = s.fg[i], bg = s.bg[i];
    const fl = s.fl[i];
    if ((fl & FL_BLINK) && s.ice && bg < 8) bg |= 8;           // iCE colors: the blink bit is a bright background
    if (fl & FL_INVERSE) { const t = fg; fg = bg; bg = t; }
    let visible = !(fl & FL_CONCEAL);
    if ((fl & FL_BLINK) && !s.ice && !blinkOn) visible = false;
    return [colorToCss(fg), colorToCss(bg), visible];
  }

  // ---- drawing

  drawCell(x, y) {
    const s = this.screen, ctx = this.ctx;
    const i = s.index(x, y);
    const [fg, bg, visible] = this.resolve(i);
    const px = x * this.cw, py = y * this.ch;
    ctx.fillStyle = bg;
    ctx.fillRect(px, py, this.cw, this.ch);
    const cp = s.ch[i];
    if (!visible || cp === 0 || cp === 32) return;
    ctx.fillStyle = fg;
    const rects = glyphRects(cp, this.cw, this.ch);
    if (rects) {
      for (const [rx, ry, rw, rh] of rects) ctx.fillRect(px + rx, py + ry, rw, rh);
    } else {
      ctx.fillText(String.fromCodePoint(cp), px, py);
    }
  }

  drawRow(y) {
    const s = this.screen;
    this.ctx.font = this.ch + 'px ' + this.font;
    this.ctx.textBaseline = 'top';
    let blink = 0;
    for (let x = 0; x < s.cols; x++) {
      this.drawCell(x, y);
      if (s.fl[s.index(x, y)] & FL_BLINK) blink = 1;
    }
    this.rowBlink[y] = blink;
  }

  // Redraw what changed.  Returns the number of rows drawn (0: nothing to do).
  render() {
    const s = this.screen;
    // the cursor moved or went out: the row it was on is repainted; a row that is repainted anyway loses the cursor drawn in it
    if (this.cursorDrawn && (this.cursorDrawn.x !== s.x || this.cursorDrawn.y !== s.y || !s.cursorVisible)) s.dirty[this.cursorDrawn.y] = 1;
    if (this.cursorDrawn && s.dirty[this.cursorDrawn.y]) this.cursorDrawn = null;
    let n = 0;
    for (let y = 0; y < s.rows; y++) {
      if (s.dirty[y]) {
        this.drawRow(y);
        s.dirty[y] = 0;
        n++;
      }
    }
    if (s.cursorVisible && this.cursorOn && !this.cursorDrawn) {
      this.drawCursor();
      n++;
    }
    return n;
  }

  drawCursor() {
    const s = this.screen, ctx = this.ctx;
    const i = s.index(s.x, s.y);
    const [fg] = this.resolve(i, true);
    const px = s.x * this.cw, py = s.y * this.ch;
    ctx.fillStyle = fg;
    if (this.cursorStyle === 'block') ctx.fillRect(px, py, this.cw, this.ch);
    else ctx.fillRect(px, py + this.ch - 2, this.cw, 2);
    this.cursorDrawn = { x: s.x, y: s.y };
  }

  // ---- timers (the page calls these every ~500 ms; nothing here uses the clock)

  tickBlink() {
    this.blinkOn = !this.blinkOn;
    if (this.screen.ice) return;                // iCE colors do not blink
    for (let y = 0; y < this.screen.rows; y++) if (this.rowBlink[y]) this.screen.dirty[y] = 1;
  }

  tickCursor() {
    this.cursorOn = !this.cursorOn;
    if (this.cursorDrawn) this.screen.dirty[this.cursorDrawn.y] = 1;
    else this.screen.dirty[this.screen.y] = 1;
  }
}
