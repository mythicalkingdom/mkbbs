// SPDX-License-Identifier: GPL-3.0-or-later
// node --test web/mkterm/test/
import test from 'node:test';
import assert from 'node:assert/strict';
import { Screen, COLOR_RGB, FL_BLINK, FL_INVERSE, FL_CONCEAL } from '../js/screen.js';
import { Parser } from '../js/parser.js';
import { cp437ToUnicode, unicodeToCp437 } from '../js/cp437.js';

function term(opts = {}, cols = 80, rows = 25) {
  const screen = new Screen(cols, rows);
  const parser = new Parser(screen, opts);
  const out = { replies: [], music: [], bells: 0 };
  parser.onReply = b => out.replies.push(Buffer.from(b).toString('latin1'));
  parser.onMusic = (t, bg) => out.music.push([t, bg]);
  parser.onBell = () => out.bells++;
  return { screen, parser, out, w: s => parser.write(s) };
}

const cell = (screen, x, y) => {
  const i = screen.index(x, y);
  return { ch: String.fromCodePoint(screen.ch[i] || 32), fg: screen.fg[i], bg: screen.bg[i], fl: screen.fl[i] };
};

test('cp437 table: 256 distinct code points, box drawing and blocks where a PC has them', () => {
  assert.equal(cp437ToUnicode.length, 256);
  assert.equal(new Set(cp437ToUnicode).size, 256);
  assert.equal(cp437ToUnicode[0xB0], 0x2591);   // light shade
  assert.equal(cp437ToUnicode[0xDB], 0x2588);   // full block
  assert.equal(cp437ToUnicode[0xC4], 0x2500);   // horizontal line
  assert.equal(cp437ToUnicode[0x01], 0x263A);   // smiley
  assert.equal(cp437ToUnicode[0xFF], 0x00A0);   // no-break space
  assert.equal(unicodeToCp437(0x2588), 0xDB);
  assert.equal(unicodeToCp437(0x4E00), undefined);
});

test('plain text, CR LF, backspace, tab stops every 8 columns', () => {
  const t = term();
  t.w('Hello\r\nWorld');
  assert.equal(t.screen.rowText(0).trimEnd(), 'Hello');
  assert.equal(t.screen.rowText(1).trimEnd(), 'World');
  t.w('\r\nA\tB\tC');
  assert.equal(t.screen.rowText(2).trimEnd(), 'A       B       C');
  t.w('\b\bX');
  assert.equal(t.screen.rowText(2).trimEnd(), 'A       B      XC');
});

test('CP437 bytes are shown as their PC glyphs', () => {
  const t = term();
  t.w(Uint8Array.from([0xC9, 0xCD, 0xBB, 0xDB, 0xB1, 0x03]));
  assert.equal(t.screen.rowText(0).slice(0, 6), '╔═╗█▒♥');
});

test('a long line wraps; an 80 column line followed by CR LF does not skip a row', () => {
  const t = term();
  t.w('x'.repeat(80) + '\r\ny');
  assert.equal(t.screen.rowText(0), 'x'.repeat(80));
  assert.equal(t.screen.rowText(1).trimEnd(), 'y');
  const u = term();
  u.w('a'.repeat(85));
  assert.equal(u.screen.rowText(1).trimEnd(), 'aaaaa');
});

test('writing at the end of the last row scrolls (the old sample overwrote the row)', () => {
  const t = term({}, 10, 3);
  t.w('aaaaaaaaaa' + 'bbbbbbbbbb' + 'cccccccccc' + 'd');
  assert.equal(t.screen.rowText(0), 'bbbbbbbbbb');
  assert.equal(t.screen.rowText(1), 'cccccccccc');
  assert.equal(t.screen.rowText(2).trimEnd(), 'd');
});

test('LF on the last row scrolls the screen and fills the new row with the current background', () => {
  const t = term({}, 5, 2);
  t.w('\x1b[44mab\r\ncd\r\n');
  assert.equal(t.screen.rowText(0).trimEnd(), 'cd');
  assert.equal(cell(t.screen, 0, 1).bg, 1);
});

test('cursor movement: A B C D E F G d H f, clamped to the screen', () => {
  const t = term();
  t.w('\x1b[5;10Hx');
  assert.equal(t.screen.ch[t.screen.index(9, 4)], 'x'.charCodeAt(0));
  t.w('\x1b[2A\x1b[3D');
  assert.deepEqual([t.screen.x, t.screen.y], [7, 2]);
  t.w('\x1b[B\x1b[2C');
  assert.deepEqual([t.screen.x, t.screen.y], [9, 3]);
  t.w('\x1b[999;999H');
  assert.deepEqual([t.screen.x, t.screen.y], [79, 24]);
  t.w('\x1b[99A\x1b[99D');
  assert.deepEqual([t.screen.x, t.screen.y], [0, 0]);
  t.w('\x1b[3E');
  assert.deepEqual([t.screen.x, t.screen.y], [0, 3]);
  t.w('\x1b[2F');
  assert.deepEqual([t.screen.x, t.screen.y], [0, 1]);
  t.w('\x1b[20G');
  assert.equal(t.screen.x, 19);
  t.w('\x1b[7d');
  assert.equal(t.screen.y, 6);
  t.w('\x1b[;5H');
  assert.deepEqual([t.screen.x, t.screen.y], [4, 0]);
  t.w('\x1b[3;H');
  assert.deepEqual([t.screen.x, t.screen.y], [0, 2]);
});

test('save and restore the cursor: ESC[s ESC[u and ESC 7 ESC 8 (which also keep the colours)', () => {
  const t = term();
  t.w('\x1b[3;4H\x1b[s\x1b[10;10H\x1b[u');
  assert.deepEqual([t.screen.x, t.screen.y], [3, 2]);
  t.w('\x1b[31m\x1b7\x1b[0m\x1b[9;9H\x1b8x');
  assert.equal(cell(t.screen, 3, 2).fg, 4);   // red
});

test('erase in line and in display, with the current colours', () => {
  const t = term({}, 10, 4);
  t.w('1234567890\r\n1234567890\r\n1234567890\r\n1234567890');
  t.w('\x1b[2;5H\x1b[K');
  assert.equal(t.screen.rowText(1).trimEnd(), '1234');
  t.w('\x1b[3;5H\x1b[1K');
  assert.equal(t.screen.rowText(2), '     67890');
  t.w('\x1b[4;1H\x1b[2K');
  assert.equal(t.screen.rowText(3).trim(), '');
  t.w('\x1b[2;3H\x1b[0J');
  assert.equal(t.screen.rowText(1).trimEnd(), '12');
  assert.equal(t.screen.rowText(2).trim(), '');
  t.w('\x1b[1;3H\x1b[1J');
  assert.equal(t.screen.rowText(0).trimEnd(), '   4567890');
  t.w('\x1b[41m\x1b[2J');
  assert.equal(t.screen.text().replace(/\n/g, ''), '');
  assert.equal(cell(t.screen, 5, 2).bg, 4);
});

test('insert and delete lines and characters, erase characters', () => {
  const t = term({}, 6, 4);
  t.w('aaaaaa\r\nbbbbbb\r\ncccccc\r\ndddddd');
  t.w('\x1b[2;1H\x1b[L');
  assert.deepEqual([0, 1, 2, 3].map(y => t.screen.rowText(y).trim()), ['aaaaaa', '', 'bbbbbb', 'cccccc']);
  t.w('\x1b[1M');
  assert.deepEqual([0, 1, 2, 3].map(y => t.screen.rowText(y).trim()), ['aaaaaa', 'bbbbbb', 'cccccc', '']);
  t.w('\x1b[1;2H\x1b[2P');
  assert.equal(t.screen.rowText(0), 'aaaa  ');
  t.w('\x1b[1;2H\x1b[2@');
  assert.equal(t.screen.rowText(0), 'a  aaa');
  t.w('\x1b[2;1H\x1b[3X');
  assert.equal(t.screen.rowText(1), '   bbb');
});

test('scroll up and down: ESC[nS and ESC[nT', () => {
  const t = term({}, 3, 3);
  t.w('aaa\r\nbbb\r\nccc');
  t.w('\x1b[S');
  assert.deepEqual([0, 1, 2].map(y => t.screen.rowText(y).trim()), ['bbb', 'ccc', '']);
  t.w('\x1b[2T');
  assert.deepEqual([0, 1, 2].map(y => t.screen.rowText(y).trim()), ['', '', 'bbb']);
});

test('colours: 16 colours, bold, bright, blink, reverse (a flag), conceal, reset, defaults', () => {
  const t = term();
  t.w('\x1b[31;42mA\x1b[1mB\x1b[22mC\x1b[0mD\x1b[91;104mE\x1b[5mF\x1b[25;7mG\x1b[27;8mH\x1b[28;39;49mI');
  const c = x => cell(t.screen, x, 0);
  assert.deepEqual([c(0).fg, c(0).bg], [4, 2]);              // red on green (PC colour numbers)
  assert.equal(c(1).fg, 12);                                  // bold: light red
  assert.equal(c(2).fg, 4);                                   // 22: normal intensity
  assert.deepEqual([c(3).fg, c(3).bg, c(3).fl], [7, 0, 0]);
  assert.deepEqual([c(4).fg, c(4).bg], [12, 9]);              // 91 and 104: bright red on bright blue
  assert.equal(c(5).fl & FL_BLINK, FL_BLINK);
  assert.equal(c(6).fl, FL_INVERSE);
  assert.equal(c(7).fl, FL_CONCEAL);
  assert.deepEqual([c(8).fg, c(8).bg, c(8).fl], [7, 0, 0]);
});

test('SGR colour numbers follow the PC order (ANSI blue is PC colour 1, ANSI cyan is 3)', () => {
  const t = term();
  t.w('\x1b[30mA\x1b[34mB\x1b[32mC\x1b[36mD\x1b[31mE\x1b[35mF\x1b[33mG\x1b[37mH');
  assert.deepEqual([0, 1, 2, 3, 4, 5, 6, 7].map(x => cell(t.screen, x, 0).fg), [0, 1, 2, 3, 4, 5, 6, 7]);
  t.w('\x1b[4mU');
  assert.equal(cell(t.screen, 8, 0).fg, 1);                   // underline = blue, as ANSI.SYS and MKAvatar.pas
});

test('an SGR with no parameter is a reset; ESC[;m too', () => {
  const t = term();
  t.w('\x1b[31m\x1b[mA\x1b[1;31m\x1b[;mB');
  assert.equal(cell(t.screen, 0, 0).fg, 7);
  assert.equal(cell(t.screen, 1, 0).fg, 7);
});

test('iCE colors and private modes: ESC[?33h / l, ESC[?7l (no wrap), ESC[?25l', () => {
  const t = term({}, 5, 2);
  assert.equal(t.screen.ice, false);
  t.w('\x1b[?33h');
  assert.equal(t.screen.ice, true);
  t.w('\x1b[?33l');
  assert.equal(t.screen.ice, false);
  t.w('\x1b[?7lABCDEFG');
  assert.equal(t.screen.rowText(0), 'ABCDG');
  t.w('\x1b[?25l');
  assert.equal(t.screen.cursorVisible, false);
});

test('device status: ESC[6n answers with the cursor position, ESC[5n with OK', () => {
  const t = term();
  t.w('\x1b[7;12H\x1b[6n\x1b[5n');
  assert.deepEqual(t.out.replies, ['\x1b[7;12R', '\x1b[0n']);
});

test('unknown sequences are swallowed, not drawn; a new ESC restarts a sequence', () => {
  const t = term();
  t.w('a\x1b[?9999zb\x1b[3\x1b[31mc\x1b#x\x1b[1;2;3;4;5;6;7;8;9;10;11;12;13;14;15;16;17;18;19;20;21;22;23;24zd');
  assert.equal(t.screen.rowText(0).trimEnd(), 'abcxd');
  assert.equal(cell(t.screen, 2, 0).fg, 4);
});

test('a sequence split over several writes works; so does one byte at a time', () => {
  const t = term();
  const s = '\x1b[1;33;44mhi\x1b[2;3Hx';
  for (const ch of s) t.w(ch);
  assert.deepEqual([cell(t.screen, 0, 0).fg, cell(t.screen, 0, 0).bg], [14, 1]);
  assert.equal(t.screen.ch[t.screen.index(2, 1)], 'x'.charCodeAt(0));
});

test('control characters inside a sequence act at once and the sequence goes on', () => {
  const t = term();
  t.w('\x1b[3\r;4Hx');
  assert.equal(t.screen.ch[t.screen.index(3, 2)], 'x'.charCodeAt(0));
});

test('BEL calls onBell; FF clears the screen and the colours', () => {
  const t = term();
  t.w('\x07\x07');
  assert.equal(t.out.bells, 2);
  t.w('\x1b[31mabc\x0cd');
  assert.equal(t.screen.rowText(0).trimEnd(), 'd');
  assert.equal(cell(t.screen, 0, 0).fg, 7);
});

test('ESC M, ESC D, ESC E, ESC c', () => {
  const t = term({}, 4, 3);
  t.w('aaaa\r\nbbbb\r\ncccc\x1b[1;1H\x1bM');
  assert.deepEqual([0, 1, 2].map(y => t.screen.rowText(y).trim()), ['', 'aaaa', 'bbbb']);
  t.w('\x1bE');
  assert.deepEqual([t.screen.x, t.screen.y], [0, 1]);
  t.w('\x1bD');
  assert.equal(t.screen.y, 2);
  t.w('\x1b[31m\x1bc');
  assert.equal(t.screen.text().replace(/\n/g, ''), '');
  t.w('z');
  assert.equal(cell(t.screen, 0, 0).fg, 7);
});

// ---- ANSI music

test('ANSI music: ESC[M then notes up to ^N goes to onMusic, upper-cased; F or B first chooses the mode; nothing is drawn', () => {
  const t = term();
  t.w('x\x1b[MFt120o3l8cdefg\x0ey');
  assert.deepEqual(t.out.music, [['T120O3L8CDEFG', false]]);
  assert.equal(t.screen.rowText(0).trimEnd(), 'xy');
  t.w('\x1b[MBabc\x0e');
  assert.deepEqual(t.out.music[1], ['ABC', true]);
  t.w('\x1b[0MFcd\x0e');
  assert.equal(t.out.music[2][0], 'CD');
});

test('ESC[nM with n >= 1 deletes lines, it is not music', () => {
  const t = term({}, 4, 3);
  t.w('aaaa\r\nbbbb\r\ncccc\x1b[1;1H\x1b[2M');
  assert.deepEqual([0, 1, 2].map(y => t.screen.rowText(y).trim()), ['cccc', '', '']);
  assert.equal(t.out.music.length, 0);
});

test('music ends at a byte that is no music character (the byte is dropped); ESC and a very long string end or split it', () => {
  const t = term();
  t.w('\x1b[MFabc!def');
  assert.deepEqual(t.out.music, [['ABC', false]]);
  assert.equal(t.screen.rowText(0).trimEnd(), 'def');
  const u = term();
  u.w('\x1b[MF' + 'c'.repeat(300) + '\x0e');
  assert.ok(u.out.music.length >= 3);
  assert.equal(u.out.music.map(m => m[0]).join('').length, 300);
  const v = term();
  v.w('\x1b[MFcde\x1b[1;3Hx');
  assert.deepEqual(v.out.music, [['CDE', false]]);
  assert.equal(v.screen.ch[v.screen.index(2, 0)], 'x'.charCodeAt(0));
});

// ---- AVATAR

const V = String.fromCharCode(22);
const avatar = (o = {}, cols = 80, rows = 25) => term({ avatar: true, ...o }, cols, rows);

test('AVATAR is off unless asked for: ^V and ^Y are pictures', () => {
  const t = term();
  t.w(V + '\x19');
  assert.equal(t.screen.rowText(0).slice(0, 2), '▬↓');
});

test('AVATAR ^V^A sets the attribute (PC text attribute), ^V^B turns blink on', () => {
  const t = avatar();
  t.w(V + '\x01\x1e' + 'a' + V + '\x02' + 'b');
  assert.deepEqual([cell(t.screen, 0, 0).fg, cell(t.screen, 0, 0).bg, cell(t.screen, 0, 0).fl], [14, 1, 0]);   // 0x1E = yellow on blue
  assert.equal(cell(t.screen, 1, 0).fl & FL_BLINK, FL_BLINK);
  t.w(V + '\x01\x9f' + 'c');
  assert.equal(cell(t.screen, 2, 0).fl, FL_BLINK);
  assert.equal(cell(t.screen, 2, 0).fg, 15);
});

test('AVATAR cursor: ^V^C up, ^V^D down, ^V^E left, ^V^F right (FSC-0025), ^V^H row col', () => {
  const t = avatar();
  t.w(V + '\x08\x05\x0a');            // row 5, column 10
  assert.deepEqual([t.screen.x, t.screen.y], [9, 4]);
  t.w(V + '\x03');
  assert.deepEqual([t.screen.x, t.screen.y], [9, 3]);
  t.w(V + '\x04' + V + '\x04');
  assert.deepEqual([t.screen.x, t.screen.y], [9, 5]);
  t.w(V + '\x05');
  assert.deepEqual([t.screen.x, t.screen.y], [8, 5]);
  t.w(V + '\x06' + V + '\x06');
  assert.deepEqual([t.screen.x, t.screen.y], [10, 5]);
});

test('AVATAR ^V^G clears to the end of the line; ^V^N deletes a character', () => {
  const t = avatar({}, 10, 2);
  t.w('abcdefgh' + V + '\x08\x01\x03' + V + '\x07');
  assert.equal(t.screen.rowText(0).trimEnd(), 'ab');
  t.w(V + '\x08\x01\x01' + V + '\x0e');
  assert.equal(t.screen.rowText(0).trimEnd(), 'b');
});

test('AVATAR ^Y repeats a character, ^V^Y a pattern', () => {
  const t = avatar();
  t.w('\x19' + '=' + '\x0a');
  assert.equal(t.screen.rowText(0).trimEnd(), '='.repeat(10));
  t.w('\r\n' + V + '\x19' + '\x03' + 'abc' + '\x02');
  assert.equal(t.screen.rowText(1).trimEnd(), 'abcabc');
});

test('AVATAR ^V^I insert mode: characters push the rest of the line right until another command', () => {
  const t = avatar();
  t.w('world' + V + '\x08\x01\x01' + V + '\x09' + 'hello ' + V + '\x01\x07' + 'X');
  assert.equal(t.screen.rowText(0).trimEnd(), 'hello Xorld');
});

test('AVATAR ^V^L clears an area and ^V^M fills one, in the attribute given; ^V^J / ^V^K scroll an area', () => {
  const t = avatar({}, 10, 6);
  t.w(V + '\x08\x02\x02' + V + '\x0d\x1f\x2a\x02\x03');    // fill 2 lines x 3 columns with '*', attribute white on blue
  assert.equal(t.screen.rowText(1).slice(0, 5), ' *** ');
  assert.equal(t.screen.rowText(2).slice(0, 5), ' *** ');
  assert.deepEqual([cell(t.screen, 1, 1).fg, cell(t.screen, 1, 1).bg], [15, 1]);
  t.w(V + '\x08\x02\x02' + V + '\x0c\x07\x02\x03');         // clear it
  assert.equal(t.screen.text().replace(/\n/g, ''), '');
  const u = avatar({}, 6, 4);
  u.w('aaaaaa\r\nbbbbbb\r\ncccccc\r\ndddddd');
  u.w(V + '\x0a\x01\x02\x02\x03\x05');                        // scroll rows 2..3, columns 2..5, up by 1
  assert.deepEqual([0, 1, 2, 3].map(y => u.screen.rowText(y)), ['aaaaaa', 'bccccb', 'c    c', 'dddddd']);
  u.w(V + '\x0b\x01\x01\x01\x04\x06');                        // rows 1..4, columns 1..6, down by 1
  assert.deepEqual([0, 1, 2, 3].map(y => u.screen.rowText(y)), ['      ', 'aaaaaa', 'bccccb', 'c    c']);
});

test('feeding a Uint8Array, an array and a string give the same screen', () => {
  const a = term(), b = term(), c = term();
  a.w('\x1b[1;31mred\r\n');
  b.w(Uint8Array.from([27, 91, 49, 59, 51, 49, 109, 114, 101, 100, 13, 10]));
  c.w([27, 91, 49, 59, 51, 49, 109, 114, 101, 100, 13, 10]);
  assert.deepEqual(a.screen.ch, b.screen.ch);
  assert.deepEqual(a.screen.fg, c.screen.fg);
});

test('unicode charset: code points go straight to the screen, other control characters do nothing', () => {
  const t = term({ charset: 'unicode' });
  t.w([0x2588, 0x1FB00, 0x2800, 0x01, 0x41, 0x1F600]);
  assert.deepEqual([0, 1, 2, 3, 4].map(x => t.screen.ch[x]), [0x2588, 0x1FB00, 0x2800, 0x41, 0x1F600]);
  assert.equal(t.screen.x, 5);
});

// ---- robustness

function invariants(screen) {
  assert.ok(screen.x >= 0 && screen.x < screen.cols, 'x ' + screen.x);
  assert.ok(screen.y >= 0 && screen.y < screen.rows, 'y ' + screen.y);
}

test('random bytes (with and without AVATAR) never throw and never leave the cursor off the screen', () => {
  let seed = 12345;
  const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) >>> 8;
  for (const opts of [{}, { avatar: true }, { charset: 'unicode' }, { wrap: false }]) {
    const t = term(opts, 80, 25);
    for (let round = 0; round < 40; round++) {
      const bytes = new Uint8Array(2000);
      for (let i = 0; i < bytes.length; i++) {
        const r = rnd() % 10;
        bytes[i] = r < 3 ? [27, 91, 22, 25, 14, 59][rnd() % 6] : r < 5 ? 48 + (rnd() % 10) : rnd() % 256;
      }
      t.w(bytes);
      invariants(t.screen);
    }
  }
});

test('tiny screens work too (1 x 1, 2 x 1)', () => {
  for (const [c, r] of [[1, 1], [2, 1], [1, 3]]) {
    const t = term({ avatar: true }, c, r);
    t.w('abc\r\n\x1b[5;5H\x1b[2J\x1b[L\x1b[M\x1b[P\x1b[@\x1b[S\x1b[T' + V + '\x08\x09\x09' + 'xyz');
    invariants(t.screen);
  }
});

// the screens of the sample BBS (the bbs/ folder is not in git: skipped when it is not there)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

function findScreens(dir, out = []) {
  let list = [];
  try { list = fs.readdirSync(dir, { withFileTypes: true }); } catch { return out; }
  for (const e of list) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) findScreens(p, out);
    else if (/\.(ans|avt)$/i.test(e.name)) out.push(p);
  }
  return out;
}

test('the ANSI and AVATAR screens of the sample BBS parse without trouble', { skip: false }, t => {
  const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..', 'bbs');
  const files = findScreens(root);
  if (files.length === 0) { t.skip('no sample BBS'); return; }
  let n = 0;
  for (const f of files) {
    const data = fs.readFileSync(f);
    const x = term({ avatar: /\.avt$/i.test(f) });
    x.w(data);
    invariants(x.screen);
    n++;
  }
  assert.ok(n > 0);
});

// ---- phase 3: 256 colours and truecolor

test('SGR 38/48: 256 colours (;5;n and :5:n), truecolor (;2;r;g;b, :2:r:g:b, :2::r:g:b)', () => {
  const colors = seq => { const s = new Screen(10, 2); new Parser(s).write(seq + 'X'); return [s.fg[0], s.bg[0]]; };
  assert.deepEqual(colors('\x1b[38;5;196;48;5;21m'), [196, 21]);
  assert.deepEqual(colors('\x1b[38:5:200m'), [200, 0]);
  assert.deepEqual(colors('\x1b[38;2;18;171;60m'), [(COLOR_RGB | 0x12ab3c) >>> 0, 0]);
  assert.deepEqual(colors('\x1b[48;2;1;2;3m'), [7, (COLOR_RGB | 0x010203) >>> 0]);
  assert.deepEqual(colors('\x1b[38:2:18:171:60m')[0], (COLOR_RGB | 0x12ab3c) >>> 0);
  assert.deepEqual(colors('\x1b[38:2::18:171:60m')[0], (COLOR_RGB | 0x12ab3c) >>> 0);
  assert.deepEqual(colors('\x1b[48:2:0:1:2:3m')[1], (COLOR_RGB | 0x010203) >>> 0);
  assert.deepEqual(colors('\x1b[38;5;300m')[0], 255);                      // clamped
  // other attributes before and after in the same sequence still work
  assert.deepEqual(colors('\x1b[1;38;5;100;44m'), [100, 1]);
  assert.deepEqual(colors('\x1b[38;2;255;0;0;1m')[0], (COLOR_RGB | 0xff0000) >>> 0); // bold leaves an RGB colour alone
});

test('SGR 38/48: cut-off or bad sequences change nothing and do not swallow the next ones', () => {
  const colors = seq => { const s = new Screen(10, 2); new Parser(s).write(seq + 'X'); return [s.fg[0], s.bg[0], s.fl[0]]; };
  assert.deepEqual(colors('\x1b[38;5m'), [7, 0, 0]);
  assert.deepEqual(colors('\x1b[38;2;1;2m'), [7, 0, 0]);
  assert.deepEqual(colors('\x1b[38m'), [7, 0, 0]);
  assert.deepEqual(colors('\x1b[38;9;5m')[2], 0);
  assert.deepEqual(colors('\x1b[38:9m\x1b[44m'), [7, 1, 0]);
});

test('256 colour and truecolor: bold, underline, 39/49 and 0 return to the PC colours', () => {
  const s = new Screen(10, 2), p = new Parser(s);
  p.write('\x1b[38;5;100;1;4mA');
  assert.equal(s.fg[0], 100);                                // no intensity or underline change on a palette colour
  p.write('\x1b[39;49mB');
  assert.deepEqual([s.fg[1], s.bg[1]], [7, 0]);
  p.write('\x1b[38;2;9;9;9m\x1b[0mC');
  assert.deepEqual([s.fg[2], s.bg[2]], [7, 0]);
  p.write('\x1b[90;100mD');
  assert.deepEqual([s.fg[3], s.bg[3]], [8, 8]);
});

// ---- phase 4: UTF-8

test('utf8: 1 to 4 byte characters, including ones split between write calls', () => {
  const s = new Screen(20, 2), p = new Parser(s, { charset: 'utf8' });
  p.write(Buffer.from('aé€😀▄⣿🬀'));
  assert.equal(s.rowText(0).trimEnd(), 'aé€😀▄⣿🬀');
  const s2 = new Screen(20, 2), p2 = new Parser(s2, { charset: 'utf8' });
  for (const b of Buffer.from('é€😀')) p2.write([b]);           // one byte at a time
  assert.equal(s2.rowText(0).trimEnd(), 'é€😀');
});

test('utf8: bad input shows U+FFFD and recovers (stray continuation, overlong, surrogate, too big, cut short, F5..FF)', () => {
  const row = bytes => { const s = new Screen(30, 2), p = new Parser(s, { charset: 'utf8' }); p.write(bytes); return s.rowText(0).trimEnd(); };
  assert.equal(row([0x80, 0x41]), '�A');
  assert.equal(row([0xC0, 0x80]), '��');                 // C0 is never valid, its continuation is stray
  assert.equal(row([0xE0, 0x80, 0x80]), '�');                 // overlong NUL
  assert.equal(row([0xC1, 0xBF]), '��');
  assert.equal(row([0xED, 0xA0, 0x80]), '�');                 // a surrogate
  assert.equal(row([0xF4, 0x90, 0x80, 0x80]), '�');           // above U+10FFFF
  assert.equal(row([0xE2, 0x82, 0x41]), '�A');                // cut short by an ASCII byte
  assert.equal(row([0xE2, 0xC3, 0xA9]), '�é');                // cut short by a new lead byte
  assert.equal(row([0xF5, 0xFF, 0x41]), '��A');
});

test('utf8: escape sequences and controls work as usual; a character after a cut-off sequence is shown', () => {
  const s = new Screen(20, 3), p = new Parser(s, { charset: 'utf8' });
  p.write(Buffer.from('\x1b[1;31mé\x1b[0m\r\n€\x07\x01x'));
  assert.equal(s.rowText(0).trimEnd(), 'é');
  assert.equal(s.fg[0], 12);
  assert.equal(s.rowText(1).trimEnd(), '€x');
  p.write(Buffer.from('\x1b[é'));
  p.write(Buffer.from('\x1bé'));
  assert.equal(s.rowText(1).trimEnd(), '€xéé');
});

test('utf8: random bytes never throw and keep the cursor on the screen', () => {
  let seed = 7;
  const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) >> 8;
  const s = new Screen(10, 4), p = new Parser(s, { charset: 'utf8' });
  for (let i = 0; i < 20000; i++) p.write([rnd() & 255]);
  assert.ok(s.x >= 0 && s.x < 10 && s.y >= 0 && s.y < 4);
});

test('utf8: the box-drawing and block art of an UTF-8 screen lands in the cells', () => {
  const s = new Screen(10, 3), p = new Parser(s, { charset: 'utf8' });
  p.write(Buffer.from('╔══╗\r\n║▀▄║\r\n╚══╝'));
  assert.equal(s.rowText(1).trimEnd(), '║▀▄║');
  assert.equal(s.ch[s.index(0, 0)], 0x2554);
});
