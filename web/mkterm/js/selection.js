// SPDX-License-Identifier: GPL-3.0-or-later
// Selection of text: a stream from one cell to another (as in a terminal: from the start cell to the end of its row, whole rows, then to the end cell),
// in line numbers of the scrollback (see scrollback.js) and columns, both ends included.

const cmp = (a, b) => (a.line - b.line) || (a.col - b.col);

export class Selection {
  constructor() {
    this.anchor = null;
    this.head = null;
    this.dragging = false;
  }

  get empty() { return !this.anchor || !this.head; }

  start(line, col) {
    this.anchor = { line, col };
    this.head = { line, col };
    this.dragging = true;
  }

  extend(line, col) {
    if (this.anchor) this.head = { line, col };
  }

  finish() {
    this.dragging = false;
    if (!this.empty && cmp(this.anchor, this.head) === 0) this.clear();      // a click without moving selects nothing
  }

  clear() {
    this.anchor = this.head = null;
    this.dragging = false;
  }

  // [from, to] in reading order, or null
  range() {
    if (this.empty) return null;
    return cmp(this.anchor, this.head) <= 0 ? [this.anchor, this.head] : [this.head, this.anchor];
  }

  contains(line, col) {
    const r = this.range();
    if (!r) return false;
    const [a, b] = r;
    if (line < a.line || line > b.line) return false;
    if (line === a.line && col < a.col) return false;
    if (line === b.line && col > b.col) return false;
    return true;
  }

  // the word (a run of cells that are not blanks) at the cell: getLine(line) gives the row's text, a string of cols characters
  selectWord(line, col, getLine) {
    const t = getLine(line);
    if (!t) return;
    const chars = [...t];
    if (col >= chars.length) col = chars.length - 1;
    const blank = c => c === ' ' || c === '\u0000';
    let a = col, b = col;
    const kind = blank(chars[col]);
    while (a > 0 && blank(chars[a - 1]) === kind) a--;
    while (b < chars.length - 1 && blank(chars[b + 1]) === kind) b++;
    this.anchor = { line, col: a };
    this.head = { line, col: b };
    this.dragging = false;
  }

  selectLine(line, cols) {
    this.anchor = { line, col: 0 };
    this.head = { line, col: cols - 1 };
    this.dragging = false;
  }

  // the selected text: rows joined with \n, the blanks at the end of every row dropped.  getLine(line) gives the text of a row (null: not there).
  text(getLine) {
    const r = this.range();
    if (!r) return '';
    const [a, b] = r;
    const out = [];
    for (let line = a.line; line <= b.line; line++) {
      const t = getLine(line);
      if (t === null || t === undefined) continue;
      const chars = [...t];
      const from = line === a.line ? a.col : 0;
      const to = line === b.line ? Math.min(b.col, chars.length - 1) : chars.length - 1;
      out.push(chars.slice(from, to + 1).join('').replace(/[ \u0000]+$/, ''));
    }
    return out.join('\n');
  }
}
