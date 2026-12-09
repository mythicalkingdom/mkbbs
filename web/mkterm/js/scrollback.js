// SPDX-License-Identifier: GPL-3.0-or-later
// Scrollback: the rows that scrolled off the top of the screen (Screen.onScrollOut), oldest first, at most `max` of them.
// Lines are numbered for ever (`first` counts the ones dropped), so a selection keeps pointing at the same text while the buffer moves:
// line number n is row n - first of the buffer, and when the screen scrolls, row 0 of the screen becomes the newest row of the buffer under the same number.

export class Scrollback {
  constructor(cols, max = 2000) {
    this.cols = cols;
    this.max = Math.max(0, max | 0);
    this.rows = [];                  // {ch, fg, bg, fl}: typed arrays of one row
    this.first = 0;                  // the number of the oldest row held
  }

  get length() { return this.rows.length; }

  // keep n rows from the screen, starting at row y0 (the caller is about to scroll them away)
  push(screen, y0, n) {
    if (this.max === 0) return;
    for (let k = 0; k < n; k++) {
      let row;
      if (this.rows.length >= this.max) { row = this.rows.shift(); this.first++; }       // the oldest row's arrays are reused
      else row = { ch: new Uint32Array(this.cols), fg: new Uint32Array(this.cols), bg: new Uint32Array(this.cols), fl: new Uint8Array(this.cols) };
      const a = screen.index(0, y0 + k);
      row.ch.set(screen.ch.subarray(a, a + this.cols));
      row.fg.set(screen.fg.subarray(a, a + this.cols));
      row.bg.set(screen.bg.subarray(a, a + this.cols));
      row.fl.set(screen.fl.subarray(a, a + this.cols));
      this.rows.push(row);
    }
  }

  clear() {
    this.first += this.rows.length;
    this.rows = [];
  }
}

// The scroll bar's thumb for a view `offset` lines back, in a track of trackPx: { top, height } in px.
export function thumbGeometry(length, rows, offset, trackPx, minPx = 16) {
  if (length <= 0) return { top: 0, height: trackPx };
  const height = Math.min(trackPx, Math.max(minPx, Math.round(trackPx * rows / (length + rows))));
  const room = trackPx - height;
  return { top: Math.round(room * (length - offset) / length), height };
}

// ... and back: the offset for a thumb whose top is at topPx
export function offsetFromThumb(length, rows, topPx, trackPx, minPx = 16) {
  if (length <= 0) return 0;
  const { height } = thumbGeometry(length, rows, 0, trackPx, minPx);
  const room = trackPx - height;
  if (room <= 0) return 0;
  const f = Math.min(1, Math.max(0, topPx / room));
  return Math.min(length, Math.max(0, length - Math.round(length * f)));
}
