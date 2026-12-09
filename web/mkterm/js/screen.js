// SPDX-License-Identifier: GPL-3.0-or-later
// MKTerm screen: a grid of cells and a cursor.  No DOM, no escape sequences: the parser (parser.js) draws into it and the renderer reads it.
//
// A cell is four parallel arrays, so a renderer can walk them without objects:
//   ch[i]  code point to show (0 = blank); the parser stores Unicode, a CP437 byte has already been mapped through cp437.js
//   fg[i]  foreground colour, bg[i] background colour: see the colour encoding below
//   fl[i]  flags: FL_BLINK, FL_INVERSE, FL_CONCEAL (more later)
//
// Colour encoding (a Uint32): 0..255 = palette index (0..15 the 16 PC colours, 16..255 the xterm palette);
//                             COLOR_RGB | 0xRRGGBB = a 24-bit colour (truecolor).
// Positions in this file are 0-based (x = column, y = row); the parser converts from the 1-based numbers of escape sequences.

export const COLOR_RGB = 0x01000000;
export const FL_BLINK = 1;      // blinks, or (iCE colors) is a bright background
export const FL_INVERSE = 2;    // foreground and background swapped when drawn
export const FL_CONCEAL = 4;    // not drawn (SGR 8)

export const DEFAULT_FG = 7;
export const DEFAULT_BG = 0;

export class Screen {
  constructor(cols = 80, rows = 25) {
    this.cols = cols;
    this.rows = rows;
    this.ch = new Uint32Array(cols * rows);
    this.fg = new Uint32Array(cols * rows).fill(DEFAULT_FG);
    this.bg = new Uint32Array(cols * rows).fill(DEFAULT_BG);
    this.fl = new Uint8Array(cols * rows);
    this.dirty = new Uint8Array(rows).fill(1);   // rows changed since the renderer last cleared them
    this.x = 0;
    this.y = 0;
    this.pending = false;       // the last character went in the last column: the next one wraps (xterm style); any cursor movement cancels it
    this.autowrap = true;       // false: characters pile up in the last column
    this.cursorVisible = true;
    this.ice = false;           // iCE colors: FL_BLINK means a bright background (ESC[?33h)
    this.onScrollOut = null;    // function(y, count): called with the screen about to lose its top rows (scrollback, phase 5); optional
    this.saved = { x: 0, y: 0 };
  }

  // iCE colors on or off: rows that have blinking cells look different now, so everything is redrawn
  setIce(on) {
    if (this.ice !== on) {
      this.ice = on;
      this.dirty.fill(1);
    }
  }

  index(x, y) {
    return y * this.cols + x;
  }

  touch(y) {
    this.dirty[y] = 1;
  }

  // ---- cursor

  moveTo(x, y) {
    this.x = Math.min(Math.max(x, 0), this.cols - 1);
    this.y = Math.min(Math.max(y, 0), this.rows - 1);
    this.pending = false;
  }

  moveBy(dx, dy) {
    this.moveTo(this.x + dx, this.y + dy);
  }

  carriageReturn() {
    this.x = 0;
    this.pending = false;
  }

  backspace() {
    if (this.x > 0) this.x--;
    this.pending = false;
  }

  tab() {
    // next tab stop (every 8 columns); at the last column it stays there
    this.x = Math.min((this.x >> 3) * 8 + 8, this.cols - 1);
    this.pending = false;
  }

  lineFeed(fg = DEFAULT_FG, bg = DEFAULT_BG) {
    this.pending = false;
    if (this.y === this.rows - 1) this.scrollUp(1, 0, 0, this.rows - 1, this.cols - 1, fg, bg);
    else this.y++;
  }

  reverseIndex(fg = DEFAULT_FG, bg = DEFAULT_BG) {
    this.pending = false;
    if (this.y === 0) this.scrollDown(1, 0, 0, this.rows - 1, this.cols - 1, fg, bg);
    else this.y--;
  }

  save() {
    this.saved = { x: this.x, y: this.y };
  }

  restore() {
    this.moveTo(this.saved.x, this.saved.y);
  }

  // ---- writing

  // Put a character at the cursor and move on.  insert: push the rest of the line right first (AVATAR insert mode).
  put(cp, fg, bg, fl, insert = false, wrapFg = fg, wrapBg = bg) {
    if (this.pending) {
      this.x = 0;
      this.pending = false;
      this.lineFeed(wrapFg, wrapBg);
    }
    if (insert) this.insertChars(1, fg, bg);
    const i = this.index(this.x, this.y);
    this.ch[i] = cp;
    this.fg[i] = fg;
    this.bg[i] = bg;
    this.fl[i] = fl;
    this.touch(this.y);
    if (this.x === this.cols - 1) this.pending = this.autowrap;
    else this.x++;
  }

  setCell(x, y, cp, fg, bg, fl) {
    const i = this.index(x, y);
    this.ch[i] = cp;
    this.fg[i] = fg;
    this.bg[i] = bg;
    this.fl[i] = fl;
    this.touch(y);
  }

  // ---- erasing (blank cells take the given colours, no flags)

  fillRect(x1, y1, x2, y2, cp, fg, bg, fl = 0) {
    x1 = Math.max(x1, 0); y1 = Math.max(y1, 0);
    x2 = Math.min(x2, this.cols - 1); y2 = Math.min(y2, this.rows - 1);
    for (let y = y1; y <= y2; y++) {
      for (let x = x1; x <= x2; x++) {
        const i = this.index(x, y);
        this.ch[i] = cp; this.fg[i] = fg; this.bg[i] = bg; this.fl[i] = fl;
      }
      this.touch(y);
    }
  }

  eraseRect(x1, y1, x2, y2, fg, bg) {
    this.fillRect(x1, y1, x2, y2, 0, fg, bg);
  }

  // ESC[nK: 0 cursor to end of line, 1 start of line to cursor, 2 whole line
  eraseInLine(mode, fg, bg) {
    if (mode === 0) this.eraseRect(this.x, this.y, this.cols - 1, this.y, fg, bg);
    else if (mode === 1) this.eraseRect(0, this.y, this.x, this.y, fg, bg);
    else if (mode === 2) this.eraseRect(0, this.y, this.cols - 1, this.y, fg, bg);
  }

  // ESC[nJ: 0 cursor to end of screen, 1 start of screen to cursor, 2 whole screen
  eraseInDisplay(mode, fg, bg) {
    if (mode === 0) {
      this.eraseRect(this.x, this.y, this.cols - 1, this.y, fg, bg);
      this.eraseRect(0, this.y + 1, this.cols - 1, this.rows - 1, fg, bg);
    } else if (mode === 1) {
      this.eraseRect(0, 0, this.cols - 1, this.y - 1, fg, bg);
      this.eraseRect(0, this.y, this.x, this.y, fg, bg);
    } else if (mode === 2) {
      this.eraseRect(0, 0, this.cols - 1, this.rows - 1, fg, bg);
    }
  }

  clear(fg, bg) {
    this.eraseRect(0, 0, this.cols - 1, this.rows - 1, fg, bg);
    this.moveTo(0, 0);
  }

  // ---- scrolling inside a rectangle (all coordinates inclusive)

  scrollUp(n, top, left, bottom, right, fg, bg) {
    n = Math.min(n, bottom - top + 1);
    if (n <= 0) return;
    if (top === 0 && left === 0 && right === this.cols - 1 && this.onScrollOut) this.onScrollOut(0, n);
    for (let y = top; y <= bottom - n; y++) this.copyRow(y + n, y, left, right);
    this.eraseRect(left, bottom - n + 1, right, bottom, fg, bg);
  }

  scrollDown(n, top, left, bottom, right, fg, bg) {
    n = Math.min(n, bottom - top + 1);
    if (n <= 0) return;
    for (let y = bottom; y >= top + n; y--) this.copyRow(y - n, y, left, right);
    this.eraseRect(left, top, right, top + n - 1, fg, bg);
  }

  copyRow(from, to, left, right) {
    const a = this.index(left, from), b = this.index(left, to), len = right - left + 1;
    this.ch.copyWithin(b, a, a + len);
    this.fg.copyWithin(b, a, a + len);
    this.bg.copyWithin(b, a, a + len);
    this.fl.copyWithin(b, a, a + len);
    this.touch(to);
  }

  // ---- lines and characters at the cursor

  insertLines(n, fg, bg) {
    this.scrollDown(n, this.y, 0, this.rows - 1, this.cols - 1, fg, bg);
    this.pending = false;
  }

  deleteLines(n, fg, bg) {
    this.scrollUp(n, this.y, 0, this.rows - 1, this.cols - 1, fg, bg);
    this.pending = false;
  }

  insertChars(n, fg, bg) {
    n = Math.min(n, this.cols - this.x);
    const row = this.index(0, this.y);
    for (let x = this.cols - 1; x >= this.x + n; x--) this.copyCell(row + x - n, row + x);
    this.eraseRect(this.x, this.y, this.x + n - 1, this.y, fg, bg);
  }

  deleteChars(n, fg, bg) {
    n = Math.min(n, this.cols - this.x);
    const row = this.index(0, this.y);
    for (let x = this.x; x < this.cols - n; x++) this.copyCell(row + x + n, row + x);
    this.eraseRect(this.cols - n, this.y, this.cols - 1, this.y, fg, bg);
    this.pending = false;
  }

  copyCell(from, to) {
    this.ch[to] = this.ch[from];
    this.fg[to] = this.fg[from];
    this.bg[to] = this.bg[from];
    this.fl[to] = this.fl[from];
  }

  // ---- for tests and for copying text out

  rowText(y, blank = ' ') {
    let s = '';
    for (let x = 0; x < this.cols; x++) {
      const cp = this.ch[this.index(x, y)];
      s += cp === 0 ? blank : String.fromCodePoint(cp);
    }
    return s;
  }

  text(trim = true) {
    const lines = [];
    for (let y = 0; y < this.rows; y++) lines.push(trim ? this.rowText(y).replace(/ +$/, '') : this.rowText(y));
    return lines.join('\n');
  }
}
