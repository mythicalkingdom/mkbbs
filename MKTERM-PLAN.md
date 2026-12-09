# MKTerm: a browser terminal for the web socket port (plan, 2026-12-09)

A finished version of the sample in `original/mkterm/` (the sample stays there as a reference), kept in **`web/mkterm/`**.  Not built yet.

## Decisions (user, 2026-12-09)

* `mklisten` keeps serving **ws / wss** only (with a helper for TLS, as today).  It does **not** serve the page.  MKTerm is a set of static files that a sysop adds to an existing web site.
  Whether MK should ever include a web server is a separate question to look at later; nothing here depends on it.
* Scrollback and copy / paste are in (phase 5).
* None of Patrick Meade's code (`telnetInput.js`, `telnetOutput.js`, `telnetSocket.js`, `telnetStream.js`, AGPL-3.0) is used.  The `ws` port of `mklisten` speaks raw bytes (binary frames, sub-protocol `binary`, no Telnet negotiation), so the client needs no Telnet parser.
* Fonts (see `MAINTENANCE-PLAN.md`, terminal graphics to-do, item 6): Px437 IBM VGA9 (CC BY-SA 4.0, notice file) for text, the current UNSCII 16 (public domain) as the fallback, and block elements, sextants, octants and Braille drawn in code.  No Google tag, no hard-coded hosts.
* New files carry `SPDX-License-Identifier: GPL-3.0-or-later`.

## Problems of the sample to fix on the way

`avAttr` for `avatarReset` / SGR 7 (reverse video throws), `this.avReset()` (does not exist), a missing `break` in the ESC state, no scrolling when a character is written in the last column of the last row, `this.telnet.iac` typos, `"00A)"` in the CP437 table,
the ANSI music state machine plays nothing, cells filled with the measured glyph width (gaps between 8 px and 9 px glyphs), blinking repaints all 2000 cells, fixed 80 x 25, global variable leaks.

## Phases

1. **Core and tests.**  The parser (ANSI, AVATAR, music strings) as pure JavaScript with no DOM, separate from the renderer; a screen buffer of cells (code point, foreground, background, flags); tests run with `node` (sample ANSI / AVATAR screens against expected buffers; wired into `build.sh` when node is there).  The bugs above.
2. **Renderer and fonts.**  Canvas renderer with a cell size that does not depend on the glyph (8 px or 9 px, the VGA 9th-column rule for box characters), whole-cell fills, block / sextant / octant / Braille drawn in code, fonts loaded before the first paint, dirty-cell redraw, blink by flag, scaling to the window, notice file for the fonts.
3. **Colors.**  iCE colors (`ESC[?33h` / `ESC[?33l`, a default per connection), SGR 90-97 / 100-107, 256 colors (`38;5;n`, `48;5;n`), truecolor (`38;2;r;g;b`, `48;2;r;g;b`).
4. **UTF-8.**  A streaming UTF-8 decoder when the connection is UTF-8 (CP437 stays the default; cells hold code points either way).  The browser knows its own capability, so no detection is needed there: the page chooses the port (an `mklisten` `ws` port with a UTF-8 `"charset"`).  **Decided 2026-12-09:** no request path is needed.  mklisten already sends UTF-8 to a web socket caller (terminal type `WEBSOCKET`, CP437 translated by the BBS) unless the port says `"charset": "cp437"`, so MKTerm defaults to `utf8`; callers of unknown terminal types are probed (`DoorUser.DetectCharset`, `ESC[6n` after a test character).
   Wide characters (CJK, emoji) are optional.
5. **Scrollback and copy / paste.**  A scrollback buffer with a scroll bar, wheel and page keys; selection with the mouse and copy as text (CP437 mapped to Unicode); paste.
6. **ANSI music and extras.**  (Built 2026-12-09: `js/music.js`; **off by default**, switched on with `term.setMusic(true)` from a click; the touch keyboard and the SyncTERM extras are not built.)  The `ESC[M ... ^N` music strings (tempo, octave, length, notes, pause) played with Web Audio square-wave oscillators (the Connect click unlocks sound; a mute button); cursor save / restore, scroll regions if needed, touch keyboard; later SyncTERM extras (palette, font switch) if wanted.
7. **Packaging.**  (Built 2026-12-09: `tools/bundle.js` makes `dist/` (one script, fonts, example page, committed; a test fails when it is stale); `data-mkterm` attributes; README for sysops; `make install` copies it to `share/mkbbs/mkterm`; checked end to end in Chrome against a real `mklisten` + `mk`.)  A page and one script, `data-` attributes or a small config for the URL, a README for sysops (how to add it to an existing site, `wss` with a certificate), the font notice, `make` / `build.sh` step.

## Related

UTF-8 and the other graphics items on the BBS side (screen variants `NAME.UTF`, detection of CP437 against UTF-8 for Telnet and SSH callers with the `ESC[6n` cursor report, iCE / 256-color in the screens, pipe codes, ANSI music check) are in `MAINTENANCE-PLAN.md`, "To do (decided 2026-12-08): terminal graphics".
