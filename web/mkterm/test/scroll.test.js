// SPDX-License-Identifier: GPL-3.0-or-later
// scrollback, selection, scroll bar geometry, the renderer's scrolled-back view and the paste / typing conversions
import test from 'node:test';
import assert from 'node:assert/strict';
import { Screen } from '../js/screen.js';
import { Parser } from '../js/parser.js';
import { Scrollback, thumbGeometry, offsetFromThumb } from '../js/scrollback.js';
import { Selection } from '../js/selection.js';
import { Renderer } from '../js/renderer.js';
import { keyToBytes, textToBytes, pasteToBytes } from '../js/keys.js';

function rig(cols = 10, rows = 4, max = 5) {
  const screen = new Screen(cols, rows);
  const sb = new Scrollback(cols, max);
  screen.onScrollOut = (y, n) => sb.push(screen, y, n);
  const parser = new Parser(screen);
  return { screen, sb, parser };
}
const lines = n => Array.from({ length: n }, (_, i) => 'L' + i).join('\r\n');
const sbText = sb => sb.rows.map(r => String.fromCharCode(...r.ch).replace(/[ \0]+$/, ''));

test('scrollback: rows that scroll off are kept, oldest first, and the oldest are dropped at the limit', () => {
  const { screen, sb, parser } = rig(10, 4, 5);
  parser.write(lines(6));                         // L0..L5 on a 4-row screen: L0, L1 scrolled off
  assert.deepEqual(sbText(sb), ['L0', 'L1']);
  assert.equal(screen.rowText(0).trimEnd(), 'L2');
  parser.write('\r\n' + lines(10).replace(/L/g, 'M'));
  assert.equal(sb.length, 5);
  assert.equal(sb.first + sb.length, 12);              // 2 + 10 more line feeds: nothing is lost from the numbering
  assert.deepEqual(sbText(sb).slice(-1), ['M5']);
  assert.ok(sb.first > 0);
});

test('scrollback: clearing the screen or scrolling inside a region adds nothing; max 0 keeps nothing', () => {
  const { sb, parser } = rig(10, 4, 5);
  parser.write('a\r\nb\r\nc\x1b[2J\x1b[H');
  assert.equal(sb.length, 0);
  const z = rig(10, 4, 0);
  z.parser.write(lines(20));
  assert.equal(z.sb.length, 0);
});

test('scrollback: line numbers stay put: the text of a line is the same before and after it scrolls off', () => {
  const { screen, sb, parser } = rig(10, 4, 50);
  const r = new Renderer(screen, { width: 0, height: 0, style: {}, getContext: () => ({}) }, { scrollback: sb, ctx: {} });
  parser.write(lines(3));
  const line = r.lineAt(1);                       // the row that has L1
  assert.equal(r.lineText(line).trimEnd(), 'L1');
  parser.write('\r\n' + lines(20));               // L1 scrolls off
  assert.equal(r.lineText(line).trimEnd(), 'L1');
  assert.equal(r.lineText(-5), null);
  assert.equal(r.lineText(1e6), null);
});

test('scroll bar geometry: thumb size and position, and back', () => {
  assert.deepEqual(thumbGeometry(0, 25, 0, 400), { top: 0, height: 400 });
  const live = thumbGeometry(75, 25, 0, 400);
  assert.equal(live.height, 100);                 // 25 of 100 lines
  assert.equal(live.top, 300);                    // at the bottom
  assert.equal(thumbGeometry(75, 25, 75, 400).top, 0);
  assert.equal(thumbGeometry(10000, 25, 0, 400).height, 16);           // not smaller than the minimum
  for (const off of [0, 1, 20, 74, 75]) assert.ok(Math.abs(offsetFromThumb(75, 25, thumbGeometry(75, 25, off, 400).top, 400) - off) <= 1);
  assert.equal(offsetFromThumb(75, 25, -50, 400), 75);                  // dragged above: the top
  assert.equal(offsetFromThumb(75, 25, 9999, 400), 0);
});

test('selection: stream order, contains, text with trailing blanks dropped', () => {
  const rows = ['hello     ', 'world     ', 'abc       '];
  const get = n => rows[n] ?? null;
  const s = new Selection();
  s.start(0, 2); s.extend(2, 1); s.finish();
  assert.equal(s.text(get), 'llo\nworld\nab');
  assert.ok(s.contains(1, 9) && s.contains(0, 2) && s.contains(2, 1));
  assert.ok(!s.contains(0, 1) && !s.contains(2, 2) && !s.contains(3, 0));
  const back = new Selection();                  // dragged backwards
  back.start(2, 1); back.extend(0, 2); back.finish();
  assert.equal(back.text(get), 'llo\nworld\nab');
  const one = new Selection();
  one.start(1, 3); one.finish();                  // a click selects nothing
  assert.ok(one.empty);
  assert.equal(one.text(get), '');
});

test('selection: word and line', () => {
  const get = n => ['say hello there '][n] ?? null;
  const s = new Selection();
  s.selectWord(0, 6, get);
  assert.equal(s.text(get), 'hello');
  s.selectWord(0, 3, get);                         // on a blank: the blanks
  assert.equal(s.contains(0, 3), true);
  s.selectLine(0, 16);
  assert.equal(s.text(get), 'say hello there');
});

// ---- the renderer's scrolled-back view

function fake() {
  const calls = [];
  const ctx = new Proxy({}, { get: (t, n) => (n === 'calls' ? calls : (...a) => calls.push([n, ...a])), set: (t, n, v) => { calls.push(['set ' + n, v]); return true; } });
  return { canvas: { width: 0, height: 0, style: {}, getContext: () => ctx }, calls };
}

test('renderer: scrolled back it shows older lines, no cursor, and the selection inverted', () => {
  const { screen, sb, parser } = rig(10, 4, 50);
  const { canvas, calls } = fake();
  const sel = new Selection();
  const r = new Renderer(screen, canvas, { scrollback: sb, selection: sel });
  parser.write(lines(8));                          // L0..L3 scrolled off (4 of them), L4..L7 on the screen
  r.render();
  assert.equal(sb.length, 4);
  calls.length = 0;
  assert.equal(r.setOffset(2), true);
  r.render();
  const text = calls.filter(c => c[0] === 'fillText').map(c => c[1]).join('');
  assert.ok(text.startsWith('L2L3L4L5'), text);   // rows: L2 L3 (scrollback), L4 L5 (screen)
  assert.equal(calls.some(c => c[0] === 'fillRect' && c[2] === 3 * 16 + 14 && c[4] === 2), false);   // no cursor
  assert.equal(r.setOffset(99), true);
  assert.equal(r.offset, 4);                       // clamped
  assert.equal(r.setOffset(4), false);
  // a selection of line 'L5' shows with swapped colours
  sel.start(r.lineAt(3), 0); sel.extend(r.lineAt(3), 1); sel.finish();
  r.setOffset(2); r.invalidate();
  calls.length = 0;
  r.render();
  const fills = calls.filter(c => c[0] === 'set fillStyle').map(c => c[1]);
  assert.ok(fills.includes('#AAAAAA'), 'a selected cell has the light grey as its background');
});

test('renderer: back at offset 0 the cursor returns and the live screen is drawn again', () => {
  const { screen, sb, parser } = rig(10, 4, 50);
  const { canvas, calls } = fake();
  const r = new Renderer(screen, canvas, { scrollback: sb });
  parser.write(lines(8));
  r.render();
  r.setOffset(3); r.render();
  r.setOffset(0);
  calls.length = 0;
  r.render();
  assert.ok(calls.some(c => c[0] === 'fillText' && c[1] === 'L'));
  assert.ok(calls.some(c => c[0] === 'fillRect' && c[4] === 2));     // the cursor
});

test('renderer: output while scrolled back off the visible area costs no drawing', () => {
  const { screen, sb, parser } = rig(10, 4, 50);
  const { canvas, calls } = fake();
  const r = new Renderer(screen, canvas, { scrollback: sb });
  parser.write(lines(30));
  r.render();
  r.setOffset(10); r.render();
  calls.length = 0;
  parser.write('x');                               // only the live screen changes, and it is off view
  assert.equal(r.render(), 0);
  assert.equal(calls.length, 0);
});

// ---- typing and pasting

test('keys: typing in a CP437 connection sends CP437 bytes; Ctrl-V and Ctrl-Shift-C are left to the page', () => {
  assert.deepEqual([...keyToBytes({ key: 'é' }, 'cp437')], [0x82]);
  assert.deepEqual([...keyToBytes({ key: 'é' }, 'utf8')], [0xC3, 0xA9]);
  assert.deepEqual([...keyToBytes({ key: '€' }, 'cp437')], [63]);
  assert.equal(keyToBytes({ key: 'v', ctrlKey: true }), null);
  assert.equal(keyToBytes({ key: 'C', ctrlKey: true, shiftKey: true }), null);
  assert.deepEqual([...keyToBytes({ key: 'c', ctrlKey: true })], [3]);
});

test('paste: line ends become CR, control characters are dropped, the charset is respected', () => {
  assert.deepEqual([...pasteToBytes('a\r\nb\nc\td', 'utf8')], [97, 13, 98, 13, 99, 9, 100]);
  assert.deepEqual([...pasteToBytes('x\x1b[31m\x03y\x7f', 'utf8')], [120, 91, 51, 49, 109, 121]);
  assert.deepEqual([...pasteToBytes('é€', 'cp437')], [0x82, 63]);
  assert.deepEqual([...pasteToBytes('é', 'utf8')], [0xC3, 0xA9]);
  assert.deepEqual([...textToBytes('ab', 'cp437')], [97, 98]);
});
