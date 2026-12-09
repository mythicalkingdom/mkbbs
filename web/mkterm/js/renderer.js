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
    this.scrollback = options.scrollback || null;   // a Scrollback (scrollback.js)
    this.selection = options.selection || null;     // a Selection (selection.js)
    this.offset = 0;                 // the view is this many lines back in the scrollback (0 = the live screen)
    this.viewDirty = false;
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
    return this.resolveCell(this.screen, i, false, blinkOn);
  }

  // src: the Screen or a row of the scrollback (they have the same arrays); i: the index in its arrays; selected: shown inverted
  resolveCell(src, i, selected, blinkOn = this.blinkOn) {
    const ice = this.screen.ice;
    let fg = src.fg[i], bg = src.bg[i];
    const fl = src.fl[i];
    if ((fl & FL_BLINK) && ice && bg < 8) bg |= 8;             // iCE colors: the blink bit is a bright background
    if ((fl & FL_INVERSE) !== 0 !== selected) { const t = fg; fg = bg; bg = t; }
    let visible = !(fl & FL_CONCEAL);
    if ((fl & FL_BLINK) && !ice && !blinkOn) visible = false;
    return [colorToCss(fg), colorToCss(bg), visible];
  }

  // ---- the view: which line of the scrollback + screen is shown in a row of the canvas

  // scrolls the view to `offset` lines back (clamped); returns true when it moved
  setOffset(offset) {
    const max = this.scrollback ? this.scrollback.length : 0;
    offset = Math.max(0, Math.min(max, Math.round(offset)));
    if (offset === this.offset) return false;
    this.offset = offset;
    this.viewDirty = true;
    return true;
  }

  // the line number (see scrollback.js) shown in canvas row y
  lineAt(y) {
    const sb = this.scrollback;
    return (sb ? sb.first + sb.length : 0) - this.offset + y;
  }

  // the source of a line number: { src, base } (cell x is src.ch[base + x]), or null
  lineSource(line) {
    const sb = this.scrollback;
    const live = sb ? sb.first + sb.length : 0;
    if (line >= live) {
      const y = line - live;
      return y < this.screen.rows ? { src: this.screen, base: this.screen.index(0, y) } : null;
    }
    if (!sb || line < sb.first) return null;
    return { src: sb.rows[line - sb.first], base: 0 };
  }

  // the text of a line as a string of cols characters (for Selection)
  lineText(line) {
    const l = this.lineSource(line);
    if (!l) return null;
    let t = '';
    for (let x = 0; x < this.screen.cols; x++) { const c = l.src.ch[l.base + x]; t += c === 0 ? ' ' : String.fromCodePoint(c); }
    return t;
  }

  // the selection or the scroll position changed
  invalidate() {
    this.viewDirty = true;
  }

  // ---- drawing

  drawCell(src, base, x, y, selected) {
    const ctx = this.ctx;
    const i = base + x;
    const [fg, bg, visible] = this.resolveCell(src, i, selected, src === this.screen ? this.blinkOn : true);
    const px = x * this.cw, py = y * this.ch;
    ctx.fillStyle = bg;
    ctx.fillRect(px, py, this.cw, this.ch);
    const cp = src.ch[i];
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
    const line = this.lineAt(y);
    const l = this.lineSource(line);
    const sel = this.selection && !this.selection.empty ? this.selection : null;
    let blink = 0;
    for (let x = 0; x < s.cols; x++) {
      if (!l) { this.ctx.fillStyle = '#000'; this.ctx.fillRect(x * this.cw, y * this.ch, this.cw, this.ch); continue; }
      this.drawCell(l.src, l.base, x, y, sel !== null && sel.contains(line, x));
      if (l.src.fl[l.base + x] & FL_BLINK) blink = 1;
    }
    this.rowBlink[y] = blink;
  }

  // Redraw what changed.  Returns the number of rows drawn (0: nothing to do).
  render() {
    const s = this.screen;
    let all = false;
    if (this.viewDirty) { all = true; this.viewDirty = false; this.cursorDrawn = null; }
    if (this.offset > 0) {                       // scrolled back: the live screen is only on view in the last rows, no cursor
      if (!all) {
        let any = 0;
        for (let y = 0; y < s.rows; y++) any |= s.dirty[y];
        if (!any || this.offset >= s.rows) { s.dirty.fill(0); return 0; }
        this.cursorDrawn = null;
      }
      all = true;
    }
    if (all) s.dirty.fill(1);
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
    if (this.offset === 0 && s.cursorVisible && this.cursorOn && !this.cursorDrawn) {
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
