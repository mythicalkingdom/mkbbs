// SPDX-License-Identifier: GPL-3.0-or-later
// MKTerm parser: turns the byte stream of a BBS (CP437 text, ANSI escape sequences, AVATAR codes, ANSI music) into drawing on a Screen.
// No DOM.  Written from the behaviour of src/MKAvatar.pas (the server's own ANSI / AVATAR reader) and the FSC-0025 AVATAR/0+ specification.
//
//   const screen = new Screen(80, 25);
//   const parser = new Parser(screen, { avatar: true });
//   parser.onReply = bytes => socket.send(bytes);        // answers to ESC[6n and ESC[5n
//   parser.onMusic = (text, background) => ...;          // an ANSI music string (played by music.js, phase 6)
//   parser.onBell = () => ...;
//   parser.write(bytesOrString);
//
// Input is bytes (a Uint8Array, an array of numbers, or a string whose char codes are the bytes).  charset 'cp437' (the default) maps bytes through cp437.js;
// charset 'unicode' takes the numbers as code points, charset 'utf8' takes UTF-8 bytes (a streaming decoder: a character may be split between two write calls; bad bytes show U+FFFD);
// ( AVATAR and music are byte oriented and only work in cp437 mode).
//
// Where this differs from the old sample or from MKAvatar.pas on purpose:
//   * a character in the last column does not wrap until the next one comes (xterm style): an 80-column line followed by CR LF does not skip a line; options.wrap = false turns wrapping off
//   * ^V^E is cursor LEFT and ^V^F cursor RIGHT as FSC-0025 says (MKAvatar.pas has them the other way round)
//   * tab stops are every 8 columns (1, 9, 17, ...), the old code stopped one column early
//   * SGR 7 (reverse) is a flag the renderer applies, so 27 can undo it

import { cp437ToUnicode } from './cp437.js';
import { COLOR_RGB, FL_BLINK, FL_INVERSE, FL_CONCEAL, DEFAULT_FG, DEFAULT_BG } from './screen.js';

const NORMAL = 0, ESC = 1, CSI = 2, AV_ATTR = 3, AV_ROW = 4, AV_COL = 5, AV_CMD = 6, AV_REP_CHAR = 7, AV_REP_COUNT = 8, AV_ARGS = 9, AV_PATTERN = 10, MUSIC = 11;

const ESC_CH = 27;
const MAX_PARAMS = 16;
const MUSIC_CHARS = new Set([...'ABCDEFG#+-O><NLPTS0123456789. '].map(c => c.charCodeAt(0)));

// the colour of SGR 30..37 / 40..47 counted in the PC order (black, blue, green, cyan, red, magenta, brown, light grey)
const ANSI_TO_PC = [0, 4, 2, 6, 1, 5, 3, 7];

export class Parser {
  constructor(screen, options = {}) {
    this.screen = screen;
    this.charset = options.charset || 'cp437';
    this.avatar = !!options.avatar;
    if (options.wrap === false) screen.autowrap = false;
    this.onReply = null;
    this.onMusic = null;
    this.onBell = null;
    this.reset();
  }

  reset() {
    this.state = NORMAL;
    this.fg = DEFAULT_FG;
    this.bg = DEFAULT_BG;
    this.fl = 0;
    this.insert = false;            // AVATAR insert mode (^V^I)
    this.params = [];
    this.cur = -1;                  // the number being read, -1 = none yet
    this.marker = '';               // ? > = ! before the parameters
    this.inter = '';                // intermediate bytes (0x20..0x2F)
    this.avArgs = [];
    this.avNeed = 0;
    this.avCmd = 0;
    this.repChar = 0;
    this.pattern = [];
    this.musicText = '';
    this.musicBg = false;
    this.musicFirst = true;
    this.u8need = 0;                // UTF-8 decoder: continuation bytes still expected
    this.u8cp = 0;                  // the code point so far
    this.u8min = 0;                 // the smallest code point this length may encode (rejects overlong forms)
  }

  // ---- entry point

  write(data) {
    if (typeof data === 'string') {
      for (let i = 0; i < data.length; i++) this.feed(data.charCodeAt(i));
    } else {
      for (let i = 0; i < data.length; i++) this.feed(data[i]);
    }
  }

  feed(c) {
    if (c >= 0x80 && this.charset === 'utf8' && (this.state === ESC || this.state === CSI)) this.state = NORMAL;   // a UTF-8 character ends a cut-off sequence and is shown
    switch (this.state) {
      case NORMAL: return this.normal(c);
      case ESC: return this.escape(c);
      case CSI: return this.csi(c);
      case MUSIC: return this.music(c);
      default: return this.avatarByte(c);
    }
  }

  // ---- drawing

  glyph(c) {
    if (this.charset !== 'cp437') return c;
    return cp437ToUnicode[c & 255];
  }

  print(c) {
    this.screen.put(this.glyph(c), this.fg, this.bg, this.fl, this.insert, this.fg, this.bg);
  }

  // blank cells made by erasing and scrolling take the colours of the pen, without the flags
  blankFg() { return this.fg; }
  blankBg() { return this.bg; }

  // UTF-8: returns true when the byte was taken as part of a multi-byte character (or was a bad one and has been shown as U+FFFD)
  utf8(c) {
    if (this.u8need > 0) {
      if ((c & 0xC0) === 0x80) {
        this.u8cp = (this.u8cp << 6) | (c & 0x3F);
        if (--this.u8need === 0) {
          const cp = this.u8cp;
          this.print(cp < this.u8min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) ? 0xFFFD : cp);
        }
        return true;
      }
      this.u8need = 0;                                           // cut short: show the replacement character, then the byte is looked at again
      this.print(0xFFFD);
    }
    if (c < 0x80) return false;
    if (c >= 0xC2 && c <= 0xDF) { this.u8need = 1; this.u8cp = c & 0x1F; this.u8min = 0x80; }
    else if (c >= 0xE0 && c <= 0xEF) { this.u8need = 2; this.u8cp = c & 0x0F; this.u8min = 0x800; }
    else if (c >= 0xF0 && c <= 0xF4) { this.u8need = 3; this.u8cp = c & 0x07; this.u8min = 0x10000; }
    else this.print(0xFFFD);                                     // a stray continuation byte, C0, C1, F5..FF
    return true;
  }

  normal(c) {
    const s = this.screen;
    if (this.charset === 'utf8' && this.utf8(c)) return;
    switch (c) {
      case 7: if (this.onBell) this.onBell(); return;
      case 8: s.backspace(); return;
      case 9: s.tab(); return;
      case 10: s.lineFeed(this.fg, this.bg); return;
      case 12: this.clearScreen(); return;                       // ^L: clear and reset the colours (AVATAR and MKAvatar.pas do the same)
      case 13: s.carriageReturn(); return;
      case ESC_CH: this.state = ESC; return;
      case 22: if (this.avatar) { this.state = AV_CMD; return; } break;       // ^V
      case 25: if (this.avatar) { this.state = AV_REP_CHAR; return; } break;  // ^Y
      default: break;
    }
    if (this.charset !== 'cp437' && c < 32) return;              // other control characters do nothing in a Unicode stream
    this.print(c);
  }

  clearScreen() {
    this.fg = DEFAULT_FG;
    this.bg = DEFAULT_BG;
    this.fl = 0;
    this.insert = false;
    this.screen.clear(this.fg, this.bg);
    this.state = NORMAL;
  }

  // ---- ESC

  escape(c) {
    const s = this.screen;
    this.state = NORMAL;
    switch (c) {
      case 91: this.beginCsi(); return;                          // [
      case 55: s.save(); this.savedPen = [this.fg, this.bg, this.fl]; return;   // ESC 7
      case 56:                                                   // ESC 8
        s.restore();
        if (this.savedPen) [this.fg, this.bg, this.fl] = this.savedPen;
        return;
      case 77: s.reverseIndex(this.fg, this.bg); return;         // ESC M
      case 68: s.lineFeed(this.fg, this.bg); return;             // ESC D
      case 69: s.carriageReturn(); s.lineFeed(this.fg, this.bg); return;   // ESC E
      case 99: this.reset(); this.screen.clear(this.fg, this.bg); return;  // ESC c
      case ESC_CH: this.state = ESC; return;
      case 12: this.clearScreen(); return;
      default: return;                                           // unknown: the ESC and the byte are dropped
    }
  }

  // ---- CSI

  beginCsi() {
    this.state = CSI;
    this.params = [];
    this.colon = [];                                             // colon[i]: parameter i followed a ':' (sub-parameter) instead of a ';'
    this.cur = -1;
    this.sep = false;
    this.marker = '';
    this.inter = '';
  }

  csi(c) {
    if (c >= 48 && c <= 57) {                                    // digit
      this.cur = (this.cur < 0 ? 0 : this.cur) * 10 + (c - 48);
      if (this.cur > 65535) this.cur = 65535;
    } else if (c === 59 || c === 58) {                           // ; and : separate parameters
      this.pushParam();
      this.sep = c === 58;
    } else if (c >= 60 && c <= 63) {                             // < = > ? private marker
      this.marker = String.fromCharCode(c);
    } else if (c >= 32 && c <= 47) {                             // intermediate bytes
      this.inter += String.fromCharCode(c);
    } else if (c >= 64 && c <= 126) {                            // final byte
      this.pushParam(true);
      this.state = NORMAL;
      this.execute(String.fromCharCode(c));
    } else if (c === ESC_CH) {                                   // a new sequence starts
      this.state = ESC;
    } else if (c < 32) {                                         // a control character inside a sequence acts at once
      const keep = this.state;
      this.normalControl(c);
      this.state = keep;
    } else {
      this.state = NORMAL;                                       // anything else ends it
    }
  }

  normalControl(c) {
    const s = this.screen;
    switch (c) {
      case 7: if (this.onBell) this.onBell(); break;
      case 8: s.backspace(); break;
      case 9: s.tab(); break;
      case 10: s.lineFeed(this.fg, this.bg); break;
      case 13: s.carriageReturn(); break;
      default: break;
    }
  }

  pushParam(last = false) {
    if (last && this.cur < 0 && this.params.length === 0) return;   // no parameters at all
    if (this.params.length < MAX_PARAMS) { this.params.push(this.cur < 0 ? 0 : this.cur); this.colon.push(this.sep); }
    this.cur = -1;
    this.sep = false;
  }

  // parameter i, or def when it is missing or 0
  p(i, def = 1) {
    const v = this.params[i];
    return v === undefined || v === 0 ? def : v;
  }

  execute(f) {
    const s = this.screen;
    if (this.inter !== '') return;                               // sequences with intermediate bytes (ESC[ q and so on) are not used here
    if (this.marker === '?') {
      this.privateMode(f);
      return;
    }
    if (this.marker !== '') return;
    switch (f) {
      case 'A': s.moveBy(0, -this.p(0)); break;
      case 'B': s.moveBy(0, this.p(0)); break;
      case 'C': s.moveBy(this.p(0), 0); break;
      case 'D': s.moveBy(-this.p(0), 0); break;
      case 'E': s.moveTo(0, s.y + this.p(0)); break;
      case 'F': s.moveTo(0, s.y - this.p(0)); break;
      case 'G': s.moveTo(this.p(0) - 1, s.y); break;
      case 'd': s.moveTo(s.x, this.p(0) - 1); break;
      case 'H': case 'f': s.moveTo(this.p(1) - 1, this.p(0) - 1); break;
      case 'J': s.eraseInDisplay(this.params[0] || 0, this.fg, this.bg); break;
      case 'K': s.eraseInLine(this.params[0] || 0, this.fg, this.bg); break;
      case 'L': s.insertLines(this.p(0), this.fg, this.bg); break;
      case 'M':
        // MKAvatar.pas: ESC[M and ESC[0M start an ANSI music string; ESC[nM (n >= 1) deletes lines
        if ((this.params.length === 0 || (this.params.length === 1 && this.params[0] === 0))) this.startMusic();
        else s.deleteLines(this.p(0), this.fg, this.bg);
        break;
      case 'P': s.deleteChars(this.p(0), this.fg, this.bg); break;
      case '@': s.insertChars(this.p(0), this.fg, this.bg); break;
      case 'X': s.eraseRect(s.x, s.y, s.x + this.p(0) - 1, s.y, this.fg, this.bg); break;
      case 'S': s.scrollUp(this.p(0), 0, 0, s.rows - 1, s.cols - 1, this.fg, this.bg); break;
      case 'T': s.scrollDown(this.p(0), 0, 0, s.rows - 1, s.cols - 1, this.fg, this.bg); break;
      case 's': s.save(); break;
      case 'u': s.restore(); break;
      case 'm': this.sgr(); break;
      case 'n': this.deviceStatus(); break;
      default: break;
    }
  }

  deviceStatus() {
    const what = this.params[0] || 0;
    if (what === 6) this.reply(`\x1b[${this.screen.y + 1};${this.screen.x + 1}R`);
    else if (what === 5) this.reply('\x1b[0n');
  }

  reply(text) {
    if (this.onReply) this.onReply(Uint8Array.from(text, ch => ch.charCodeAt(0)));
  }

  privateMode(f) {
    if (f !== 'h' && f !== 'l') return;
    const on = f === 'h';
    for (const n of this.params) {
      if (n === 7) this.screen.autowrap = on;
      else if (n === 25) this.screen.cursorVisible = on;
      else if (n === 33) this.screen.setIce(on);                  // iCE colors (SyncTERM): the blink bit is a bright background
    }
  }

  // ---- colours (ESC[...m)

  sgr() {
    const list = this.params.length ? this.params : [0];
    for (let i = 0; i < list.length; i++) {
      const n = list[i];
      if (n === 38 || n === 48) { i = this.extendedColor(n === 38, list, i); continue; }
      if (n === 0) { this.fg = DEFAULT_FG; this.bg = DEFAULT_BG; this.fl = 0; }
      else if (n === 1) this.fg = this.isBasic(this.fg) ? (this.fg | 8) : this.fg;       // bold = high intensity
      else if (n === 4) { if (this.isBasic(this.fg)) this.fg = (this.fg & 8) | 1; }        // underline shows as blue on a PC (ANSI.SYS, MKAvatar.pas)
      else if (n === 5 || n === 6) this.fl |= FL_BLINK;
      else if (n === 7) this.fl |= FL_INVERSE;
      else if (n === 8) this.fl |= FL_CONCEAL;
      else if (n === 22) this.fg = this.isBasic(this.fg) ? (this.fg & 7) : this.fg;
      else if (n === 25) this.fl &= ~FL_BLINK;
      else if (n === 27) this.fl &= ~FL_INVERSE;
      else if (n === 28) this.fl &= ~FL_CONCEAL;
      else if (n >= 30 && n <= 37) this.fg = (this.isBasic(this.fg) ? (this.fg & 8) : 0) | ANSI_TO_PC[n - 30];
      else if (n === 39) this.fg = DEFAULT_FG;
      else if (n >= 40 && n <= 47) this.bg = ANSI_TO_PC[n - 40];
      else if (n === 49) this.bg = DEFAULT_BG;
      else if (n >= 90 && n <= 97) this.fg = 8 | ANSI_TO_PC[n - 90];
      else if (n >= 100 && n <= 107) this.bg = 8 | ANSI_TO_PC[n - 100];
    }
  }

  // 38 / 48: ;5;n  ;2;r;g;b  and the colon forms :5:n  :2:r:g:b  :2:colour-space:r:g:b.  Returns the index of the last parameter used.
  // A bad or cut-off sequence changes no colour (xterm does the same); values over 255 are clamped.
  extendedColor(isFg, list, i) {
    const colon = this.colon;
    const sub = i + 1 < list.length && colon[i + 1];              // the colon form: all that follow are sub-parameters
    let end = i + 1;
    if (sub) while (end + 1 < list.length && colon[end + 1]) end++;
    const mode = list[i + 1];
    const clamp = v => (v > 255 ? 255 : v);
    let color = -1, last = i + 1;
    if (mode === 5 && i + 2 < list.length) {
      color = clamp(list[i + 2]);
      last = i + 2;
    } else if (mode === 2) {
      let first = i + 2;
      if (sub && end - (i + 1) >= 4) first++;                     // 38:2:colour-space:r:g:b
      if (first + 2 <= (sub ? end : list.length - 1)) {
        color = (COLOR_RGB | (clamp(list[first]) << 16) | (clamp(list[first + 1]) << 8) | clamp(list[first + 2])) >>> 0;
        last = first + 2;
      } else last = sub ? end : list.length - 1;
    } else last = sub ? end : list.length - 1;                    // an unknown mode: the rest of the sequence is dropped (xterm)
    if (sub && last < end) last = end;
    if (color >= 0) { if (isFg) this.fg = color; else this.bg = color; }
    return last;
  }

  // one of the 16 PC colours (an xterm palette index 16..255 or an RGB colour has no intensity bit)
  isBasic(color) {
    return color < 16;
  }

  // ---- ANSI music: ESC [ M [F|B] notes ^N   (MKAvatar.pas MusicChar)

  startMusic() {
    this.state = MUSIC;
    this.musicText = '';
    this.musicBg = false;
    this.musicFirst = true;
  }

  flushMusic() {
    if (this.musicText !== '' && this.onMusic) this.onMusic(this.musicText, this.musicBg);
    this.musicText = '';
  }

  music(c) {
    if (this.musicFirst) {                       // F = play in the foreground, B = in the background; anything else is already part of the music
      this.musicFirst = false;
      if (c === 70 || c === 66) { this.musicBg = c === 66; return; }
    }
    if (c === 14) {                              // ^N ends the string
      this.flushMusic();
      this.state = NORMAL;
    } else if (c === ESC_CH) {
      this.flushMusic();
      this.state = ESC;
    } else if (c === 13) {
      this.flushMusic();
    } else if (c === 10) {
      // ignored
    } else {
      const up = c >= 97 && c <= 122 ? c - 32 : c;
      if (MUSIC_CHARS.has(up)) {
        if (this.musicText.length > 400) this.flushMusic();
        if (this.musicText.length > 120 && 'ABCDEFGLMNOPT<>'.includes(String.fromCharCode(up)) && !this.musicText.endsWith('M')) this.flushMusic();   // long: cut before a command, not inside one
        this.musicText += String.fromCharCode(up);
      } else {
        this.flushMusic();                       // not a music character: the string is over and the byte is dropped
        this.state = NORMAL;
      }
    }
  }

  // ---- AVATAR (FSC-0025 AVATAR/0+)

  avatarByte(c) {
    const s = this.screen;
    switch (this.state) {
      case AV_CMD: this.avatarCommand(c); return;
      case AV_ATTR:                                              // ^V^A attr
        this.setAttr(c);
        this.insert = false;
        this.state = NORMAL;
        return;
      case AV_ROW:                                               // ^V^H row col
        this.avRow = c;
        this.state = AV_COL;
        return;
      case AV_COL:
        s.moveTo(c - 1, this.avRow - 1);
        this.insert = false;
        this.state = NORMAL;
        return;
      case AV_REP_CHAR:                                          // ^Y char count
        this.repChar = c;
        this.state = AV_REP_COUNT;
        return;
      case AV_REP_COUNT:
        for (let i = 0; i < c; i++) this.print(this.repChar);
        this.state = NORMAL;
        return;
      case AV_ARGS:                                              // the arguments of ^V^J ^V^K ^V^L ^V^M
        this.avArgs.push(c);
        if (this.avArgs.length === this.avNeed) this.avatarArgsDone();
        return;
      case AV_PATTERN:                                           // ^V^Y len bytes... count
        this.avArgs.push(c);
        if (this.avArgs.length === 1) this.avNeed = c + 2;
        if (this.avArgs.length === this.avNeed) this.patternDone();
        return;
      default: this.state = NORMAL;
    }
  }

  // an AVATAR attribute byte: low 4 bits foreground, bits 4-6 background, bit 7 blink (the PC text attribute)
  setAttr(a) {
    this.fg = a & 15;
    this.bg = (a >> 4) & 7;
    this.fl = (a & 128) ? FL_BLINK : 0;
  }

  avatarCommand(c) {
    const s = this.screen;
    this.state = NORMAL;
    switch (c) {
      case 1: this.state = AV_ATTR; return;                      // ^V^A attr
      case 2: this.fl |= FL_BLINK; break;                        // ^V^B blink on
      case 3: s.moveBy(0, -1); break;                            // ^V^C up
      case 4: s.moveBy(0, 1); break;                             // ^V^D down
      case 5: s.moveBy(-1, 0); break;                            // ^V^E left
      case 6: s.moveBy(1, 0); break;                             // ^V^F right
      case 7: s.eraseInLine(0, this.fg, this.bg); break;         // ^V^G clear to end of line
      case 8: this.state = AV_ROW; return;                       // ^V^H row col
      case 9: this.insert = true; return;                        // ^V^I insert mode on
      case 10: this.startArgs(10, 5); return;                    // ^V^J scroll up: lines, upper, left, lower, right
      case 11: this.startArgs(11, 5); return;                    // ^V^K scroll down
      case 12: this.startArgs(12, 3); return;                    // ^V^L clear area: attr, lines, columns
      case 13: this.startArgs(13, 4); return;                    // ^V^M fill area: attr, char, lines, columns
      case 14: s.deleteChars(1, this.fg, this.bg); break;        // ^V^N delete a character
      case 25: this.avArgs = []; this.avNeed = 1; this.state = AV_PATTERN; return;   // ^V^Y pattern, count
      default: break;
    }
    this.insert = false;                                         // every AVATAR command but ^V^I switches insert mode off
  }

  startArgs(cmd, n) {
    this.avCmd = cmd;
    this.avNeed = n;
    this.avArgs = [];
    this.insert = false;
    this.state = AV_ARGS;
  }

  avatarArgsDone() {
    const s = this.screen;
    const a = this.avArgs;
    this.state = NORMAL;
    if (this.avCmd === 10) s.scrollUp(a[0], a[1] - 1, a[2] - 1, a[3] - 1, a[4] - 1, this.fg, this.bg);
    else if (this.avCmd === 11) s.scrollDown(a[0], a[1] - 1, a[2] - 1, a[3] - 1, a[4] - 1, this.fg, this.bg);
    else if (this.avCmd === 12) {
      this.fillArea(a[0], 0, a[1], a[2]);
    } else if (this.avCmd === 13) {
      this.fillArea(a[0], a[1], a[2], a[3]);
    }
  }

  // clear / fill an area with its top left corner at the cursor, in the colours of the attribute byte
  fillArea(attr, cp, lines, cols) {
    const s = this.screen;
    const fl = (attr & 128) ? FL_BLINK : 0;
    s.fillRect(s.x, s.y, s.x + cols - 1, s.y + lines - 1, cp === 0 ? 0 : this.glyph(cp), attr & 15, (attr >> 4) & 7, fl);
  }

  patternDone() {
    const a = this.avArgs;
    const len = a[0];
    const count = a[len + 1];
    this.state = NORMAL;
    for (let r = 0; r < count; r++) for (let i = 1; i <= len; i++) this.print(a[i]);
  }
}
