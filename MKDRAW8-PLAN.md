# UTF-8 drawing program: `mkdraw8` (plan, 2026-12-09)

`mkdraw` draws the screens of the DOS days: one CP437 character and one 16 colour attribute per cell, saved as `.ans` / `.avt`.  `mkdraw8` draws the
other kind: `name.utf` screens (`MKBBS.md`, "Screens" and "Making .utf screens") with any Unicode character, 24 bit colour and the sub-cell blocks
(half blocks, sextants, octants, Braille) that make a terminal cell hold several "pixels".  It is a **separate program** (see `MAINTENANCE-PLAN.md`,
terminal graphics 7): `MKDraw` is built on one byte of character and one byte of attribute in every routine, and stays the editor for authentic ANSI art.

**Nothing of this is started.**  Rules for all phases: file and folder calls through `MKFile` (`tests/filecalls.py`); every phase ends with its tests
(a `tests/mkdraw8*.pas` unit test, and a script test where a terminal is needed) and a note here; Linux first, warn when code would hurt a Windows port;
the full `build.sh` is run only when asked; no code of other BBS software is copied.

## Before phase 1: is it needed?

Try `tools/img2utf.sh` (chafa) on a few pictures and `mkcat -u` on the results, and edit the text files by hand.  If that is enough for the screens
that are wanted, stop here.  If hand editing of sextant art and colour is what hurts, go on.

## Phase 0: design (a page, no code)

Decide, and write the answers into this file:

1. **The cell:** code point (32 bit), foreground and background (24 bit, with "default colour" as a value of its own), flags (bold, blink, underline,
   reverse), the width (1 or 2; the second half of a wide character is a filler cell).  Combining marks: stored with the cell before them (a short list
   per cell), or dropped (as `MKFold` drops them for CP437)?  **Decided 2026-12-09: kept**, stored with the base cell (a short list per cell; the
   CP437 export and the fold drop them, as `MKFold` does).
2. **The screen:** **Decided 2026-12-09: 80 x 23**, the BBS callers' screen.  The width and height are fields of the grid, never constants in the tools,
   the file code or the screen output, so that other sizes (a `-s WxH` option) can be added later without a redesign.
3. **The file:** `.utf` as `img2utf.sh` writes it (UTF-8, `ESC[38;2;r;g;bm` / `48;2`, `ESC[0m` and CR LF at each line end).  Load must also take a
   `.utf` that other tools wrote (`;`-separated and `:`-separated colour forms, 256 colour `38;5`, 16 colour SGR, `?33`, no colour at all).  Is a second,
   structured save (keeps cells exactly, comments, SAUCE-like information) wanted?  Proposed: no, the `.utf` file is the one format; SAUCE is not used.
4. **The terminal:** what the editor needs: UTF-8 and 24 bit colour (`COLORTERM=truecolor`; `TermColors` of `MKExtColor`).  With less colour the
   editor still runs (colours drawn as the nearest 256 / 16 colour, the file keeps the 24 bit value).  A CP437 / non-UTF-8 terminal: refused with a message.
5. **The screen output:** Free Vision's buffer is byte based (CP437 in, UTF-8 out for terminals), so `mkdraw8` writes its own screen: a cell grid
   compared with the last one written, only changes sent, in one write per key.  Keyboard and mouse: `MKKbd` as `MKDraw` (the terminal's key and mouse
   reports), or Free Vision's `Drivers`?  Decide after reading what `MKKbd` gives (UTF-8 input, bracketed paste, mouse with sub-cell position?).
6. **The name and place:** `mkdraw8` in this repository, `src/MKDraw8*.pas`, **part of the `mkdraw` packages** (decided 2026-12-09: the `mkdraw` package and the
   `mkbbs` package that has the same programs), a manual page.

## Phase 1: the cell grid, the file and a viewer

* `MKU8Cell.pas`: the cell, the grid (`Resize`, `Get`, `Put`, `Clear`), the width handling (a wide character fills two cells; overwriting half of one
  clears the other).
* `MKU8File.pas`: **load** a `.utf` (a state machine over `MKExtColor`'s SGR parsing: the colour forms of phase 0, `ESC[0m`, the cursor positions
  `ESC[r;cH` and `ESC[nC` that some tools use, line ends), **save** (the same file as `img2utf.sh`: a colour change only where the colour changes, `ESC[0m` at the
  end of each line).  A file that is loaded and saved again must give the same screen (a round trip test).
* A program that shows the loaded file on the screen and leaves on a key (no editing yet): this proves the screen output (phase 0, item 5), the
  colour depths and the wide characters.
* Tests: round trip of the sample screens (including one from `img2utf.sh` output, the stub `chafa` of the earlier test is enough), wide and
  combining characters, a file with no colour.

## Phase 2: the editor core

* The cursor, typing characters (UTF-8 from the keyboard and from a paste), the arrow, Home, End, PageUp, Tab keys, Delete, Backspace, insert and
  overwrite, the mouse for moving the cursor.
* The **colour of the pen**: a foreground and background (24 bit), a colour picker (the 16 classic colours, the 256 colour cube and grey ramp, a
  hex or R,G,B entry), "default" colour, the colour under the cursor (as `Alt-U` of `MKDraw`), swap foreground and background.
* **Undo and redo** (the grid is small: a list of changed cells per action), because drawing with sub-cell tools is by trial.
* Save, save as, load, new, leave with a question when there are changes.  A backup `.bak` of the old file is made when saving over one (as `mkedit` does).
* Tests: the editor is driven by a key script through a pseudo terminal (`tests/mkdraw8test.py`), the file compared with the expected one.

## Phase 3: the block tools (the reason for the program)

* **Half blocks** (`▀ ▄`), **sextants** (2 x 3) and **octants** (2 x 4): the cursor moves in "pixels" of the sub-cell grid, a key or the mouse sets or
  clears a pixel, and the program picks the character and the two colours of the cell.  A cell has two colours only: when a third is drawn into it the
  tool says so (flash) and keeps the last two.  The character table is the one of `MKFold` / `tools/gen-fold-table.py` (masks 0..63 and 0..255, with the
  blocks that are not in the sextant range, `▌ ▐ █`, taken in); Braille (2 x 4 dots, one colour) as a mode of its own.
* Pen shapes: pixel, line, rectangle (outline, filled), ellipse, flood fill, in the sub-cell grid.
* The tools must give the same characters as `MKFold`'s table reads in reverse (a test: every mask gives a character whose fold is the nearest block).
* Tests: a pixel pattern drawn by script gives the expected characters and colours; the two-colour limit.

## Phase 4: characters, and the usual tools

* The **character picker**: a window with groups (box drawing, block elements, shades, sextants, octants, Braille, arrows, geometric shapes,
  symbols, Latin, Greek, Cyrillic, user list), search by name or code point (`U+2580`), a recent list, a favourite list kept in the settings file.
* The line / box drawing modes of `MKDraw` (single, double, heavy, rounded line sets with joins that follow the neighbours: the arms that
  `MKFold` uses to fold the box characters give the table).
* Select an area (the keys and the mouse), copy, cut, paste, move, fill with a colour or a character, flip, text boxes, a frame (as `Alt-E`).
* A text tool that types in a colour; centre a line; shifting rows and columns; insert and delete a line.
* Tests: the join of a box set, copy / paste of an area with wide characters.

## Phase 5: import, export and the CP437 fallback

* **Import** a picture through `chafa` (when it is installed: the program asks `chafa` for an 80 x 23 `.utf` in the wanted symbol set, as
  `tools/img2utf.sh` does, and loads it).
* **Export a CP437 `.ans`** for the callers who have no UTF-8: each character through `MKFold`, the colours cut to 16 (`MKExtColor`'s nearest
  colour), with the colour guard (`MKSgr`) as `MKDraw` writes it.  A **preview of what a CP437 caller sees**: the screen folded, shown beside (or instead of) the real one,
  so the picture can be adjusted where the fold loses detail.  A preview of 256 and 16 colour terminals the same way.
* Open an `.ans` / `.avt` (CP437) and convert it to a `.utf` (the UTF-8 of each CP437 character, colours kept) to continue it with the block tools.
* Tests: a `.ans` export of a screen of every character group matches `MKFold`; the import with a stub `chafa`.

## Phase 6: finish

* The settings file (`~/.config/mkdraw8`: pen colours, recent colours, favourite characters, the key set) read with `MKFile`.
* Help screen and the fast menu with all commands (as `Esc` in `MKDraw`), `MKDRAW8.md`, the manual page `man/mkdraw8.1`, a section in `MKBBS.md`
  ("Making .utf screens") and in `MKDRAW.md`.
* Packaging: the program in `PROGRAMS` of the `Makefile`, `tools/cross-arm64.sh` and `tools/mkwininstall.sh`; in the `mkdraw` package (`packaging/mkdeb-draw.sh`, `install-draw`) and so in `mkbbs`.
* **Windows:** needs a console in UTF-8 and 24 bit colour mode (Windows Terminal has both; the old console host has neither): the program checks and says
  so.  Keyboard and mouse input differ on Windows (the console API instead of the terminal's reports): keep it behind the keyboard unit, as `MKDraw`
  does, so that the Windows port only has to supply that unit.
* The full `build.sh` and a hand test on a real terminal each of: a truecolour one (kitty / WezTerm / foot), a 256 colour one, SyncTERM, MKTerm (web).

## What this does not do

No RIPscrip, no SyncTERM fonts or palette (they were skipped, see `MAINTENANCE-PLAN.md`), no animation, no images in the file, no sixel, no editing of
`.avt`.  Screens with more than 16 colours are only for callers whose terminal can show them (`TermColors`); the CP437 export is the way for the rest.

## Decisions (2026-12-09)

1. Screen size 80 x 23, with the size kept as data so that others can be added later.
2. Combining characters are kept.
3. `mkdraw8` is part of the `mkdraw` packages (and so of `mkbbs`), not a package of its own.
4. Whether phases 1 to 3 ship as a first release is decided after seeing how the phases go.
