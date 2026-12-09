# MKTerm

A terminal for your web site: callers use your BBS in the browser, over the web socket port of `mklisten`.  It shows CP437 ANSI art the way a PC did (9 x 16 cells,
the real VGA font, blinking, iCE colours, 256 colours and truecolor), AVATAR, UTF-8 art (blocks, sextants, octants, Braille), scrollback, copy and paste, and
ANSI music (off until the caller switches it on).  It is a few static files; `mklisten` serves only the web socket, not the page.

## Put it on your site

1. Copy the folder `dist/` (installed by `make install` as `<prefix>/share/mkbbs/mkterm/`) to your web server, for example as `/bbs/`.  It holds
   `mkterm.js`, the `fonts/` folder (they must stay next to the script) and `example.html`.
2. Add to a page:

   ```html
   <div data-mkterm="wss://bbs.example.org:2325" data-controls></div>
   <script src="/bbs/mkterm.js"></script>
   ```

   The terminal fills the width of the element (whole-number scales first, so the pixels stay sharp).  `example.html` is a complete page.

The address is the web socket port of `mklisten`.  A page that is served over `https://` must use `wss://` (a browser refuses `ws://` there).

## The BBS side

In `mklisten.json` (see `MKLISTEN.md`):

```json
{ "port": 2325, "type": "ws", "bind": "127.0.0.1", "proxy": true }
```

and a TLS front end for `wss://` (the page must be https): either `"tls": true` with a `"tls"` section (certificate and key) on the port, or `stunnel` in
front of it (`MKLISTEN.md`, "Encrypted connections").  The certificate should be for the host name in the address.  The web socket port sends UTF-8 (the BBS
translates its CP437 screens) unless the port says `"charset": "cp437"`; then set `data-charset="cp437"`.

## Options (attributes of the element, all optional)

| attribute | |
| --- | --- |
| `data-mkterm="wss://..."` | the web socket address (needed) |
| `data-controls` | a small bar: Connect / Disconnect and the ANSI music switch |
| `data-autoconnect="false"` | do not connect at once; connect with `element.mkterm.connect(url)` or the bar |
| `data-charset="utf8"` or `"cp437"` | what the port sends (default `utf8`) |
| `data-avatar` | decode AVATAR (`^V` sequences); leave off for ANSI-only boards |
| `data-ice` | iCE colours by default (the BBS can switch them with `ESC[?33h` / `l`) |
| `data-cols`, `data-rows` | the size, default 80 x 25 |
| `data-scrollback="2000"` | lines kept (0 = none) |
| `data-copy-on-select` | copy a selection at once |
| `data-music-waveform` | `square` (default), `triangle`, `sine` or `soft` |

From a script: `element.mkterm` is the terminal (`write(bytes)`, `send(bytes)`, `connect(url)`, `disconnect()`, `setMusic(true)`, `copy()`); `window.MKTerm` is the
class (`new MKTerm(element, options)`, the options are listed at the top of `js/mkterm.js`).

## Using it

* Mouse: drag selects, double click a word, triple click a line; Ctrl-C copies a selection (without one it is `^C` for the BBS), Ctrl-Shift-C and right click copy;
  Ctrl-V or Shift-Insert pastes (control characters are dropped).
* Scrollback: wheel, the bar at the right edge, Shift-PageUp / PageDown / Home / End.  Typing returns to the live screen.
* ANSI music is **off by default**: nothing sounds and the browser's audio is not touched until the caller ticks "ANSI music" (needs `data-controls`, or call `setMusic(true)` from a click).
* After a disconnect, Enter connects again.

## The files

* `dist/`: what you publish: one script (`mkterm.js`, no modules or build tools on the page), the fonts, an example page.  Made by `node tools/bundle.js`; the tests fail when it is out of date.
* `js/`: the sources as modules (`index.html` loads them directly, with a demo screen: serve this folder with any static server and open it).
  `screen.js` (cells, cursor, scrolling), `parser.js` (ANSI, AVATAR, music strings, UTF-8), `renderer.js` (canvas), `glyphs.js` / `glyph-tables.js` (blocks, sextants, octants and
  Braille drawn as rectangles), `palette.js`, `keys.js`, `scrollback.js`, `selection.js`, `music.js`, `mkterm.js` (the whole terminal), `embed.js` (the `data-` attributes).
* `test/`: `node --test "test/*.test.js"` (run by `build.sh` when node is installed).  `tools/gen-glyph-tables.py` makes `js/glyph-tables.js` from the Unicode names.
* Plan and decisions: `../../MKTERM-PLAN.md`.

## Licences

MKTerm is GPL-3.0-or-later like the BBS.  The fonts keep their own: **Px437 IBM VGA9** by VileR (CC BY-SA 4.0: keep `fonts/NOTICE.txt` with the fonts) and **UNSCII 16** (public domain);
see `fonts/NOTICE.txt`.  The sample it grew from (`../../original/mkterm/`) is a reference only; no code of Patrick Meade's `telnet-stream` is used.
