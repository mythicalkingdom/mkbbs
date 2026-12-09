// SPDX-License-Identifier: GPL-3.0-or-later
// node --test web/mkterm/test/   (palette, glyphs, keys, renderer with a recording stand-in for the canvas context)
import test from 'node:test';
import assert from 'node:assert/strict';
import { Screen, COLOR_RGB, FL_BLINK, FL_INVERSE, FL_CONCEAL } from '../js/screen.js';
import { Parser } from '../js/parser.js';
import { PALETTE, VGA16, colorToCss } from '../js/palette.js';
import { glyphRects, isProcedural } from '../js/glyphs.js';
import { SEXTANT_MASKS, OCTANT_MASKS } from '../js/glyph-tables.js';
import { keyToBytes } from '../js/keys.js';
import { Renderer } from '../js/renderer.js';

// ---- palette

test('palette: 16 VGA colours (brown is #AA5500), the 6x6x6 cube, 24 greys, RGB', () => {
  assert.equal(PALETTE.length, 256);
  assert.equal(VGA16[6], '#AA5500');
  assert.equal(PALETTE[16], '#000000');
  assert.equal(PALETTE[196], '#ff0000');
  assert.equal(PALETTE[21], '#0000ff');
  assert.equal(PALETTE[231], '#ffffff');
  assert.equal(PALETTE[232], '#080808');
  assert.equal(PALETTE[255], '#eeeeee');
  assert.equal(colorToCss(COLOR_RGB | 0x12ab3c), '#12ab3c');
  assert.equal(colorToCss(COLOR_RGB | 0x0000ff), '#0000ff');
  assert.equal(colorToCss(14), '#FFFF55');
});

// ---- glyphs

const area = rects => rects.reduce((a, [, , w, h]) => a + w * h, 0);
function covered(rects, w, h) {              // the pixels covered, as a set (also proves no rectangle leaves the cell and none overlaps another)
  const px = new Uint8Array(w * h);
  for (const [x, y, rw, rh] of rects) {
    assert.ok(x >= 0 && y >= 0 && rw > 0 && rh > 0 && x + rw <= w && y + rh <= h, `rect ${[x, y, rw, rh]} outside ${w}x${h}`);
    for (let j = y; j < y + rh; j++) for (let i = x; i < x + rw; i++) { assert.equal(px[j * w + i], 0, 'overlap'); px[j * w + i] = 1; }
  }
  return px;
}

test('glyphs: block elements cover the right part of the cell', () => {
  for (const [w, h] of [[8, 16], [9, 16], [10, 20], [7, 13]]) {
    assert.equal(area(glyphRects(0x2588, w, h)), w * h);                       // full block
    assert.equal(area(glyphRects(0x2580, w, h)), w * Math.round(h / 2));       // upper half
    assert.equal(glyphRects(0x2584, w, h)[0][1], Math.round(h / 2));           // lower half starts in the middle
    assert.equal(area(glyphRects(0x258C, w, h)), Math.round(w / 2) * h);       // left half
    assert.equal(area(glyphRects(0x2590, w, h)), (w - Math.round(w / 2)) * h);
    // a left half and a right half together are the full block, no gap and no overlap
    covered([...glyphRects(0x258C, w, h), ...glyphRects(0x2590, w, h)], w, h);
    assert.equal(area([...glyphRects(0x258C, w, h), ...glyphRects(0x2590, w, h)]), w * h);
    // upper half + lower half
    assert.equal(area([...glyphRects(0x2580, w, h), ...glyphRects(0x2584, w, h)]), w * h);
    // the four quadrants
    const q = [0x2598, 0x259D, 0x2596, 0x2597].flatMap(c => glyphRects(c, w, h));
    assert.equal(area(q), w * h);
    covered(q, w, h);
  }
  assert.equal(glyphRects(0x2591, 9, 16), null);       // shades: the font
  assert.equal(glyphRects(0x2593, 9, 16), null);
  assert.equal(glyphRects(0x41, 9, 16), null);
  assert.equal(glyphRects(0x2500, 9, 16), null);
});

test('glyphs: every lower and left eighth block has the right size', () => {
  for (let i = 1; i <= 8; i++) {
    const r = glyphRects(0x2580 + i, 8, 16)[0];
    assert.deepEqual([r[2], r[3]], [8, 2 * i]);
  }
  for (let i = 1; i <= 7; i++) {
    const r = glyphRects(0x2588 + i, 8, 16)[0];
    assert.deepEqual([r[2], r[3]], [8 - i, 16]);
  }
});

test('glyphs: sextants and octants draw exactly the cells of their pattern; neighbours share edges (no seams)', () => {
  for (const [w, h] of [[8, 16], [9, 16], [11, 19]]) {
    for (let i = 0; i < 60; i++) {
      const r = glyphRects(0x1FB00 + i, w, h);
      covered(r, w, h);
      assert.equal(r.length, [...Array(6).keys()].filter(b => SEXTANT_MASKS[i] & (1 << b)).length);
    }
    for (let i = 0; i < 230; i++) {
      const r = glyphRects(0x1CD00 + i, w, h);
      covered(r, w, h);
      assert.equal(r.length, [...Array(8).keys()].filter(b => OCTANT_MASKS[i] & (1 << b)).length);
    }
    // the sextant masks that are not characters (blank, both halves, full) are left out of the table, the rest are all there and distinct
    assert.equal(new Set(SEXTANT_MASKS).size, 60);
    assert.equal(new Set(OCTANT_MASKS).size, 230);
    // all six cells of a sextant grid together: the cell
    const six = [0x1FB00, 0x1FB01, 0x1FB03, 0x1FB07, 0x1FB0F, 0x1FB1E].map(c => glyphRects(c, w, h));   // patterns 1,2,4,8,16,32 are cells 1..6 one by one
    assert.equal(SEXTANT_MASKS[0x1FB00 - 0x1FB00], 1);
    assert.equal(area(six.flat()), w * h);
  }
  assert.equal(SEXTANT_MASKS.includes(0x15), false);    // left half is U+258C
  assert.equal(SEXTANT_MASKS.includes(0x3F), false);    // full block is U+2588
});

test('glyphs: Braille dots (one rectangle per set dot), none for the empty pattern, all eight for U+28FF', () => {
  for (let m = 0; m < 256; m++) {
    const r = glyphRects(0x2800 + m, 9, 16);
    const bits = m.toString(2).split('1').length - 1;
    assert.equal(r.length, bits);
    covered(r, 9, 16);
  }
  const dots = glyphRects(0x28FF, 8, 16);
  assert.equal(dots.length, 8);
  // dot 1 top left, dot 4 top right, dot 7 bottom left, dot 8 bottom right
  const one = glyphRects(0x2801, 8, 16)[0], four = glyphRects(0x2808, 8, 16)[0], seven = glyphRects(0x2840, 8, 16)[0], eight = glyphRects(0x2880, 8, 16)[0];
  assert.ok(one[0] < four[0] && one[1] === four[1]);
  assert.ok(seven[1] > one[1] && seven[0] === one[0] && eight[0] === four[0] && eight[1] === seven[1]);
  assert.ok(isProcedural(0x2800) && isProcedural(0x2588) && !isProcedural(0x41));
});

// ---- keys

test('keys: letters, UTF-8, control keys, cursor keys, Alt', () => {
  const k = (key, mods = {}) => { const b = keyToBytes({ key, ...mods }); return b && [...b]; };
  assert.deepEqual(k('a'), [97]);
  assert.deepEqual(k('A', { shiftKey: true }), [65]);
  assert.deepEqual(k('é'), [0xC3, 0xA9]);
  assert.deepEqual(k('€'), [0xE2, 0x82, 0xAC]);
  assert.deepEqual(k('😀'), [0xF0, 0x9F, 0x98, 0x80]);
  assert.deepEqual(k('c', { ctrlKey: true }), [3]);
  assert.deepEqual(k('z', { ctrlKey: true }), [26]);
  assert.deepEqual(k(' ', { ctrlKey: true }), [0]);
  assert.deepEqual(k('Enter'), [13]);
  assert.deepEqual(k('Backspace'), [8]);
  assert.deepEqual(k('Escape'), [27]);
  assert.deepEqual(k('ArrowUp'), [27, 91, 65]);
  assert.deepEqual(k('ArrowLeft'), [27, 91, 68]);
  assert.deepEqual(k('Home'), [27, 91, 72]);
  assert.deepEqual(k('End'), [27, 91, 75]);
  assert.deepEqual(k('Delete'), [127]);
  assert.deepEqual(k('x', { altKey: true }), [27, 120]);
  assert.equal(k('Shift'), null);
  assert.equal(k('Control', { ctrlKey: true }), null);
  assert.equal(k('c', { metaKey: true }), null);
  assert.deepEqual(k('F5'), [27, 79, 116]);
});

// ---- renderer with a recording context

function fakeCanvas() {
  const calls = [];
  const ctx = new Proxy({}, {
    get: (t, name) => (name === 'calls' ? calls : (...args) => calls.push([name, ...args])),
    set: (t, name, value) => { calls.push(['set ' + name, value]); return true; },
  });
  return { canvas: { width: 0, height: 0, style: {}, getContext: () => ctx }, calls };
}

function rig(opts = {}, cols = 80, rows = 25) {
  const screen = new Screen(cols, rows);
  const parser = new Parser(screen, opts);
  const { canvas, calls } = fakeCanvas();
  const r = new Renderer(screen, canvas, { cellWidth: 9, cellHeight: 16, ...opts.renderer });
  return { screen, parser, canvas, calls, r };
}
const fills = calls => calls.filter(c => c[0] === 'fillRect');
const texts = calls => calls.filter(c => c[0] === 'fillText');

test('renderer: canvas size is cells x cell size; the first render draws every row once, the second nothing', () => {
  const t = rig();
  assert.deepEqual([t.canvas.width, t.canvas.height], [720, 400]);
  assert.equal(t.r.render(), 25 + 1);            // 25 rows and the cursor
  t.calls.length = 0;
  assert.equal(t.r.render(), 0);
  assert.equal(t.calls.length, 0);
});

test('renderer: only the rows that changed are redrawn', () => {
  const t = rig();
  t.r.render();
  t.calls.length = 0;
  t.parser.write('\x1b[5;1Hhello');
  const n = t.r.render();
  assert.ok(n >= 1 && n <= 3, 'rows ' + n);
  assert.equal(texts(t.calls).map(c => c[1]).join(''), 'hello');
  // all cells of the redrawn row got a background rectangle of the whole cell
  assert.ok(fills(t.calls).some(c => c[1] === 0 && c[2] === 4 * 16 && c[3] === 9 && c[4] === 16));
});

test('renderer: block characters are rectangles, text goes through fillText in its own cell', () => {
  const t = rig();
  t.parser.write('\x1b[1;1H\xdb');                    // full block (CP437)
  t.r.render();
  assert.equal(texts(t.calls).length, 0);
  const big = fills(t.calls).filter(c => c[3] === 9 && c[4] === 16);
  assert.ok(big.length >= 80);                        // 80 backgrounds, one more for the block itself
  const u = rig({ charset: 'unicode' });
  u.parser.write([0x1FB00, 0x2800, 0x41]);
  u.r.render();
  assert.deepEqual(texts(u.calls).map(c => [c[1], c[2], c[3]]), [['A', 18, 0]]);   // only the letter is text, at x = 2 * 9
});

test('renderer: colours, inverse, conceal and blink', () => {
  const t = rig();
  t.screen.setCell(0, 0, 0x41, 4, 1, 0);                              // red on blue
  assert.deepEqual(t.r.resolve(0), ['#AA0000', '#0000AA', true]);
  t.screen.setCell(0, 0, 0x41, 4, 1, FL_INVERSE);
  assert.deepEqual(t.r.resolve(0), ['#0000AA', '#AA0000', true]);
  t.screen.setCell(0, 0, 0x41, 4, 1, FL_CONCEAL);
  assert.equal(t.r.resolve(0)[2], false);
  t.screen.setCell(0, 0, 0x41, 14, 0, FL_BLINK);
  assert.equal(t.r.resolve(0, true)[2], true);
  assert.equal(t.r.resolve(0, false)[2], false);
  t.screen.setCell(0, 0, 0x41, COLOR_RGB | 0x336699, 255, 0);
  assert.deepEqual(t.r.resolve(0).slice(0, 2), ['#336699', '#eeeeee']);
});

test('renderer: iCE colors turn the blink flag into a bright background and stop the blinking', () => {
  const t = rig();
  t.parser.write('\x1b[5;37;44mX');                                   // blink, white on blue
  assert.deepEqual(t.r.resolve(0, false), ['#AAAAAA', '#0000AA', false]);   // without iCE it blinks (invisible in the off phase)
  t.parser.write('\x1b[?33h');
  assert.deepEqual(t.r.resolve(0, false), ['#AAAAAA', '#5555FF', true]);    // with iCE: bright blue background, always visible
  t.r.render();
  t.calls.length = 0;
  t.r.tickBlink();
  assert.equal(t.r.render() <= 1, true);                              // no row redrawn for blinking
});

test('renderer: blinking redraws only the rows with blinking cells; the cursor blinks on its own row', () => {
  const t = rig();
  t.parser.write('\x1b[3;1H\x1b[5mblink\x1b[0m\x1b[10;1Hsteady');
  t.r.render();
  t.calls.length = 0;
  t.r.tickBlink();
  const n = t.r.render();
  assert.ok(n >= 1 && n <= 2, 'rows ' + n);
  assert.equal(texts(t.calls).map(c => c[1]).join('').includes('steady'), false);
  t.r.tickCursor();
  t.calls.length = 0;
  t.r.render();
  assert.ok(fills(t.calls).length > 0);
});

test('renderer: the cursor is two lines at the bottom of its cell and follows the text', () => {
  const t = rig();
  t.parser.write('ab');
  t.r.render();
  const cur = fills(t.calls).filter(c => c[4] === 2);
  assert.deepEqual(cur[cur.length - 1].slice(1), [18, 14, 9, 2]);
  t.calls.length = 0;
  t.parser.write('c');
  t.r.render();
  const cur2 = fills(t.calls).filter(c => c[4] === 2);
  assert.deepEqual(cur2[cur2.length - 1].slice(1), [27, 14, 9, 2]);
  t.screen.cursorVisible = false;
  t.calls.length = 0;
  t.r.render();
  assert.equal(fills(t.calls).filter(c => c[4] === 2).length, 0);
});

test('renderer: scale to the width: whole numbers first, a fraction when it does not fit', () => {
  const t = rig();
  assert.equal(t.r.fitTo(1500), 2);
  assert.equal(t.canvas.style.width, '1440px');
  assert.equal(t.r.fitTo(720), 1);
  assert.equal(t.r.fitTo(360), 0.5);
  assert.equal(t.canvas.style.width, '360px');
  assert.equal(t.canvas.style.imageRendering, 'pixelated');
});

test('renderer: 256-colour and truecolor cells reach the canvas as the right CSS colours', () => {
  const t = rig();
  t.parser.write('\x1b[38;5;196;48;2;1;2;3mX');
  assert.deepEqual(t.r.resolve(0).slice(0, 2), ['#ff0000', '#010203']);
  t.parser.write('\x1b[7mY');
  assert.deepEqual(t.r.resolve(1).slice(0, 2), ['#010203', '#ff0000']);
  t.parser.write('\x1b[?33h\x1b[0;5;48;5;100mZ');                 // iCE only brightens the 16 PC colours
  assert.equal(t.r.resolve(2, false)[1], PALETTE[100]);
});
