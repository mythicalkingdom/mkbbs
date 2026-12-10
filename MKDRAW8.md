# mkdraw8

`mkdraw8` is the editor for **UTF-8 screens** (`.utf` files): 80 x 23 cells, each with any Unicode character (wide ones and combining marks too), a foreground
and a background colour (terminal default, palette index or 24 bit RGB), and bold / underline.  `mkdraw` stays the editor for CP437 screens; the two are in
the same package (`mkdraw`, and so in `mkbbs`).  `man mkdraw8` has the keys; this page is the short version.

```
mkdraw8 [-c 16|256|24] [-f] [-v] [file.utf]
mkdraw8 -o out.utf file.utf          # read and write again (no terminal)
```

The terminal must show UTF-8 and be at least 80 x 25.  Esc opens the menu with every command, in groups (File, Edit, Colours, Draw, Selection, Rows and columns, Help: the groups on the left, their items and keys on the right); F1 shows the keys.  On Windows it needs Windows 10 version 1809 or later (Windows Terminal or the console
host): the console is switched to UTF-8 with virtual terminal output and input, and the program says so and ends on an older one.  It has been run on a real Windows machine and worked (reported by the author, 2026-12-10;
which Windows version and terminal, and which features were tried, were not recorded).

## What it is for

* **Block drawing.**  F8 (or Alt-1 .. Alt-6) switches between text and drawing in the pixels of a cell: half blocks (1 x 2), quadrants (2 x 2), sextants (2 x 3),
  octants (2 x 4, Unicode 16) and Braille (2 x 4 dots).  The cursor moves by pixels; Space, `b` and `e` draw with the first ink, the second ink and erase; lines,
  rectangles, ellipses and flood fill; the mouse draws (by pixel on a terminal with mode 1016).  A cell has two colours; a third one makes the new colour its
  background and the status line says so.  F9 shows which of these characters your font has.
* **Characters and lines.**  Alt-C is a picker with groups (box drawing, blocks, sextants, octants, Braille, arrows, shapes, Latin, Greek, Cyrillic ...) and a recent list; `U` asks for a
  code point.  Alt-L makes the arrows draw box characters that join (light, heavy, double, rounded): the cell you leave is drawn from the direction you leave in and the lines that point at it (so a turn is a corner, as in `mkdraw`), and Space draws the cell you are on (a line's end, the last corner of a box).  Alt-G changes how the cursor shows (reversed cell, with the row and column shaded, yellow, or blinking black and white: the default, without the shading).
* **Selections.**  Shift and the arrows (or drag): copy, cut, paste, move, fill, frame, flip; centre a row; insert and delete rows and columns; text in a box.
* **Pictures.**  Alt-P imports a picture through [chafa](https://hpjansson.github.io/chafa/) (the same as `tools/img2utf.sh`, but into the picture you are editing); you choose it from a list of the pictures in a folder, or type a name.

## For callers without UTF-8

A BBS keeps a `.ans` of a screen for them (see `MKBBS.md`, "Screens").  Alt-W previews what such a caller sees: **1** a CP437 terminal with 16 colours (each character
folded to its nearest CP437 one, as the BBS does), **2** UTF-8 with 16 colours, **3** UTF-8 with 256.  Alt-X writes the CP437 `.ans`.  Opening a `.ans` or `.avt` converts it
(it is saved as `.utf`).  Old `.ans` files that move the cursor (`ESC[nC`) are not followed.

## Files

* `.utf`: UTF-8 text with SGR colour sequences; a line that ends ends with `ESC[0m` and CR LF; trailing empty cells and rows are not written.  Saving keeps the old file as `.bak`.
* `~/.config/mkdraw8` (or `$MKDRAW8_CONFIG`): the pen and the recent characters.

## Not done

iCE colours and blink are kept as they are loaded but cannot be set; no search by Unicode name (the program has no name table); no RIPscrip, no animation, no images
in the file.  Hand tests on real terminals (kitty, WezTerm, foot, SyncTERM, MKTerm) have not been made: the tests use a model terminal.
