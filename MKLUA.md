# Lua programs in MK (menu command 177, extensions, `mk -x`)

A Lua 5.4 program of the sysop can run for a caller (menu command **177**), as an extension or a hook (`.lua` in `extensions.cfg`, command 175, `EXTENSIONS.md`), and with no caller as `mk -x script.lua`.  The interpreter is **MKLua**, a separate project
(`../mklua`, found by `build.sh` like `mkbasic` and `mkpascal`; set `MKLUA` to name its `src` folder; without it command 177 only says "Lua is not available in this version of MK").  It is the same kind of sandbox as the BASIC and Pascal interpreters.

## Command 177

The data of the menu item is the path of the program (a relative one is looked for in the BBS directory, `\` or `/`), then parameters:

```
games\hangman.lua easy 10
```

The parameters are `arg[1]`, `arg[2]` ... and `...`.  The program ends with its last line, `os.exit`, an error (the message with the line is shown, then Press Enter), a limit, Ctrl-C (also while it computes), or when the caller is gone (quietly).

`games/wordguess.lua` is an example: a five-letter word guessing game (`games\wordguess.lua` for the word of the day, `games\wordguess.lua random` for a new word each time) that uses `io.read`, `term.color` and its two word lists (`wordguess-guesses.txt`: the 8636 five-letter words of the public-domain ENABLE list; `wordguess-answers.txt`: 2062 common ones among them, from SCOWL's common-word list; the notice is in `wordguess-NOTICE.txt`) read from its own folder.

## What a program can use

* the language and the libraries of Lua 5.4: `string` (patterns, `format`, `pack`), `utf8`, `table`, `math`, `os` (time, date, clock, exit), `io` (files in the program's own folder only; `io.read` reads a line from the caller), `load`, `require` (files next to the program)
* **`term`** for full-screen programs and door games: `term.clear()`, `term.gotoxy(x, y)`, `term.getxy()`, `term.color(fg [, bg])`, `term.size()` (80 x 25), `term.readkey()` (an arrow key is 0, then its scan code with the next call, as in Turbo Pascal), `term.keypressed()`, `term.getkey(ms)`, `term.sleep(ms)`, `term.endsession()` (hangs up the caller, as `bbs.hangup` does)
* **`host.call(cmd)`** asks the BBS, as `HOST$` does in BASIC and `HostCall` in Pascal: text, or `nil` and an error text.  The commands are those of `EXTENSIONS.md`, with the capabilities of the extension's entry; command 177 has none.  `ext/mkbbs.lua` wraps them (`local bbs = require "mkbbs"`; `bbs.query`, `bbs.field`, `bbs.records`, ...), `ext/who.lua` is an example.  Text is CP437 for a caller (in `mk -x`: UTF-8).
* **Not there:** `os.execute`, `io.popen`, `os.getenv` (gives nil), files outside the program's folder, `debug.sethook` and `debug.getlocal`.

## Limits

Set by MK (`MKLuaRun.pas`): live heap 48 MB, a file the program writes or opens 4 MB, 8 files open at once, **1000 nested calls** (a Lua error "stack overflow", which `pcall` can catch), and for an extension or `mk -x` the run time of its entry (`timeout`, `-T`; command 177: none, Ctrl-C stops it).  A limit ends the program and cannot be caught.

## Safety

`build.sh` compiles the MKLua units with range checks and stack checks (`-Cr -Ct`), so a bug of the interpreter or a hostile script ends as an error ("internal error ...", the program stops, the menu goes on) and not as a corrupted heap or a
segfault of the node.  A review done for MK (see "Safety review" in `../mklua/CLAUDE.md`) fixed a heap overflow in `io.lines()`, an unbounded parser recursion (`load` of deeply nested source crashed the process), and `table.move` / pattern matching
that ignored the time limit.  The cost is about 2x on arithmetic-heavy scripts (`fib(30)` 0.32 s -> 0.63 s), 30..60% on string work.
Still true: every native function that can loop long must call `CheckLimits` (the interpreter does it every 2048 steps); the memory limit is 48 MB per program; a program is stopped only by what the limits and Ctrl-C reach, so
command 177 (no run-time limit) relies on the caller's Ctrl-C or hanging up.

## No coroutines (the build without threads)

MK builds MKLua with `-dMKLUA_NOTHREADS`: the program runs on the thread of `mk`, which therefore needs no `cthreads` (nothing changes for `mklisten`, the doors or the DOS door).  The price: `coroutine.create` and `coroutine.wrap` raise "coroutines are not available in this build" (`coroutine.isyieldable()` is false), and the recursion limit is 1000 instead of 12000.
Use a loop with a state table instead.  The limit of 1000 keeps the program within the 8 MB main stack (MKLua measured up to about 4 MB for 2000 levels that go through `pcall`, `gsub` callbacks or metamethods); on Windows the stack is 16 MB.

## Windows

MKLua uses `MKFile` / `MKPlat` only and compiles for win64 (checked with and without threads).  It is built into the Windows installer's `mk.exe` when `../mklua` is present (`WINDOWS.md`).

## Tests

`tests/exttest.py` (a Lua extension: arguments, `host.call`, no coroutines, a file outside the folder refused, timeout, an error, `term.endsession`; command 177: parameters, `io.read`, `term.readkey`, runaway recursion), `tests/hosttest.py` (`mk -x` with Lua: arguments, exit codes, `-T`, capabilities, `ext/who.lua`), `tests/checktest.py` (`mkcheck`).
The interpreter has its own tests in `../mklua` (`make test`: the cases against real Lua 5.4.7, limits, break, the terminal library, file confinement).
