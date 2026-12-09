# MKTerm

A browser terminal for the web socket port of `mklisten` (`"type": "ws"`).  A set of static files that a sysop adds to an existing web site; `mklisten` serves only the web socket.
Plan and phases: `../../MKTERM-PLAN.md`.  The sample it grew from is kept in `../../original/mkterm/`.

**Status: phase 1 (core and tests).**  The parser and the screen exist and are tested; there is no renderer and no page yet.

* `js/cp437.js`: code page 437 as Unicode.
* `js/screen.js`: the screen: cells (code point, foreground, background, flags), the cursor, scrolling, erasing, iCE flag.  No DOM.
* `js/parser.js`: bytes in, drawing out: text, ANSI escape sequences (cursor, erase, scroll, insert / delete, colours, device status, `?7` `?25` `?33`), AVATAR (FSC-0025 AVATAR/0+), ANSI music strings (handed to `onMusic`, played in phase 6).
* `test/parser.test.js`: `node --test "test/*.test.js"` (run by `build.sh` when node is installed).  The screens of the sample BBS (`bbs/`, not in git) are parsed too when they are there.

Where the parser deliberately differs from the old sample and from `src/MKAvatar.pas` is listed at the top of `js/parser.js`
(deferred wrap in the last column, `^V^E` left and `^V^F` right as FSC-0025 says, tab stops at 1, 9, 17 ..., reverse video as a flag).

Fonts and licences (phase 2): see `MAINTENANCE-PLAN.md`, terminal graphics to-do, item 6.  None of Patrick Meade's `telnet-stream` code is used.
