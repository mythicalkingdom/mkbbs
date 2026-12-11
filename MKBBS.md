# MK BBS

MK is a bulletin board system (BBS) written by Mark May for DOS (Mythical Kingdom Tech BBS) and now running on
Linux, built with Free Pascal.  This document describes the BBS itself: what a caller sees, how it is put together,
the files it uses, the programs of the toolkit, and how to run it.  For setting up networking see `NETWORKING.md`, for
the listener `MKLISTEN.md`, and for the Fido tosser `TOSSER.md`.  `GETTING-STARTED.md` shows how the pieces fit.

**Versions.**  The DOS / Turbo Pascal versions were numbered 0.01.  **0.2 is the first version of the Free Pascal / Linux port** (`BbsVersion` in `src/MKGlobT.pas`, shown by menu command 8, by `GET /v1/status` of the API
and in the tear line of the messages the BBS writes: `--- MK Bbs v0.4.1`); the Debian package takes its version from it (`packaging/mkdeb.sh`, `0.4+git<date>.<commit>`).

## What a caller gets

* **Logon and users.**  Login by name and password (kept plain, as in the DOS days, or as a hash: `PASSWORDS.md`), new user
  questionnaire, per-user security level and flags, time limits, and a user record with the settings a caller can change.
* **Menus and screens.**  Every menu is a text file (`*.mnu`) of commands, each with a key, a security requirement and
  an argument.  Screens are ANSI, AVATAR or plain ASCII files, and for callers whose terminal shows UTF-8 a `name.utf` next to them
  (see below).  The text of every prompt comes from a language file (`*.lc`), so a BBS can have several languages.
* **Message areas.**  Read, scan, reply, post, quote, search; private and public areas; netmail, echomail and QWK
  conferences.  Message bases of many kinds are supported side by side: Hudson, Squish, JAM, Fido `*.MSG`, Merlin,
  Ezycom, PCBoard, Synchronet (SMB), Wildcat 3.x (WILDCAT.md), and a QWK message file.
* **File areas and transfers.**  File lists and searches, upload and download with built-in Zmodem, Ymodem,
  Ymodem-G and Xmodem (no external program needed), and external protocol command lines if you want them.
* **Offline mail.**  A user can take new mail with them as a QWK packet (also QWKE with long names, Bluewave, text)
  and upload replies.
* **Doors.**  Menu command 7 runs a program with the caller's connection and writes the drop files (`DOOR.SYS`,
  `DORINFO1.DEF`, `CALLINFO.BBS`); on Linux a program can run on a pseudo terminal (with a terminal type and size that
  match the caller) or get the connection directly.  Menu command 7 writes `DOOR32.SYS` too with `*3` in its data.  Command 172 runs a door described in `doors.cfg` (a DOS door in dosemu2, or a native one), by default in a bubblewrap sandbox (no network, a private `/tmp`, only its own directories).  Command 173 takes uploads into a file area, with tests, a virus scanner, `FILE_ID.DIZ` and a quarantine set in `uploads.cfg` (`UPLOADS.md`).  Commands 169, 170 and 177 run a BASIC, a Pascal or a Lua program inside the
  BBS for the caller, locked to its own directory.
* **Chat, paging, bulletins, questionnaires.**  As the menus are set up.
* **Events.**  `mkconfig` > Events: a time, the days, and what it does (a command, a poll / hold / free of the mailer, a hub pass), what
  to do when it was missed, and whether it needs the BBS quiet (exclusive).  `mklisten` runs them (`MKLISTEN.md`), and `mkmon` shows them
  (E).  The old errorlevel runs the script `events.sh` in the BBS directory.  Details and the file (`events.mk`): `EVENTS-PLAN.md`.
* **Terminals.**  ANSI and AVATAR; text is CP437 and is shown as UTF-8 to terminals that want it (decided by the terminal
  type, or set on the port).  Callers can come by Telnet, plain TCP or a web socket.

**Offline mail extras.**  A packet of the offline mail door (`mkqwk`) or of the offline menu of `mk` can carry the BBS **screens** (welcome, news
and goodbye), **bulletins** (up to ten) and a **list of new files**, for the callers who ask for them (the user's offline settings) and as
the sysop allows.  The names are settings: `mkconfig` > Messages > Offline (Offline Mail Parameters: Allow / Force for each, the three screen names, ten bulletin
names and **New Files Head**, the screen above the new files list; this is all `mk` uses: it needs nothing of the door's `config.mko`) and, for the door (`mkqwkcfg`, which edits the door's own `config.mko`), *Screens* (the names and the heading screen of the new files list) and *Main Configuration* (*New Files / Screens / Bulletins* set to Never, Always or Ask).  A screen or bulletin is taken as the caller's terminal gets it online
(`.avt`, `.ans` or `.asc` in the text directory) and goes into every packet under its own name; `CONTROL.DAT` names the screen files that are
really there; bulletins are `BLT-1`, `BLT-2` ... (the readers' names); a name with no file is left out.  The new files list is `newfiles.dat`: the heading screen, then for each file area the caller may
list the files uploaded since the caller's new files date, laid out like the online list (name, date, size, description, long descriptions wrapped under
it), and a count (at most 1000 lines).  The caller's new files date moves to today only when the packet was made and kept.  A QWK network
node gets none of these, and a network pass never asks a hub for them.  (The file names of an area must be in upper case on disk: the list matches
the name in `files.bbs` in upper case.)  With QWKE long names the packet also has `TOREADER.EXT` (the QWKE file for the reader: the caller's alias, an `AREA` line with flags for each conference in the packet, a `BULL` line for each
bulletin).  A reader's reply packet may carry `TODOOR.EXT`: `AREA <conf> D` drops a conference, `a` / `p` / `g` take it (all, personal, personal and to All), and `RESET <conf> [n]` moves the last read pointer (no number: back to the start of the base).  The lines for things MK has no
such lists for (keywords, filters, twits) or takes no files for (attach, file, request) are ignored.  Details: `QWK-EXTRAS-PLAN.md`.

`mkusered` makes `users.bbs` when the BBS has none (the first user is saved, and a save that cannot write says so), and a new user gets the first
call, last call and new files date of today.

## How it is built

```
caller --- mklisten --- mk (one process per caller) --- files on disk
              |                  |
              |                  +-- message bases, user file, file lists, configuration
              +-- mkmon (sysop monitor), mkbink (mailer), mktoss (tosser)
```

* `mk` talks to the caller on its standard input and output.  There is no modem layer: the connection is a *session*
  (Telnet, raw, web socket, or the sysop's own terminal).  `mklisten` accepts the connections and starts `mk`; you can
  also start `mk -L` at the console for a local login.
* **One process per caller.**  Nothing is shared between callers except the files, which are locked while written.
* **Names are exact.**  File names the programs make themselves are lower case (`config.mk`, `users.bbs`, `top.mnu`,
  `welcome`, ...).  A name that comes from the configuration, a menu, the command line or the environment is used as
  written.  If a BBS from the DOS days has mixed-case references, `mklower` makes them lower case.
* **The BBS is found through the environment.**  `MK` is the directory of the configuration (`RA`, `QUICK` and `SBBS`
  name a Remote Access, QuickBBS or SuperBBS configuration instead, and are read the same way).  `MKJSON` points to a
  configuration kept in one JSON file.

### Configuration files (MK format)

| File | Holds |
|---|---|
| `config.mk` | the main configuration: names, paths, security, protocols, packers, languages, defaults |
| `messages.mk` | the message areas |
| `files.mk` | the file areas |
| `echocfg.mk` | Fido echo systems and echo areas |
| `fileecho.mk` | file echoes (TIC): the echoes, the systems' TIC and FileFix passwords, the check command and the pass-through spool |
| `mailer.mk` | mailer settings, links, routes |
| `apitokens.json`, `apitokens.use`, `qwkapi/<user>/` | the JSON API: the tokens (hashes; mode 600) and when each was last used; the QWK packets that wait for an acknowledgement, the ledgers of acknowledged packets and of reply packets (`API.md`, `MAINT.md`) |
| `<id>.ack` | next to a hub's map file: a packet was posted and the hub has not been told yet (`HUBS.md`, `transport https`) |
| `bbsconfig.json` | the whole configuration in one JSON file (optional; every setting has a place in it) |
| `users.bbs`, `extusers.bbs`, `lastread.bbs`, `useron.bbs` ... | users, their extended records (including a hashed password), last read pointers, who is online |
| `*.mnu`, `*.lc`, screens | menus, language files, display files |

`mkcfgcvt` converts a configuration between the formats: MK (1), Remote Access (2), QuickBBS (3), SuperBBS (4) and MK as
one JSON file (5).  Between 1 and 5 nothing is lost.

### Screens: `.utf`, `.avt`, `.ans`, `.asc`

A screen is looked for in the text directory of the caller's language, then in that of language 1, as the first of these that is there and that the caller
can use: `name.utf` (a caller whose terminal shows UTF-8 and who has ANSI on), `name.avt` (AVATAR on), `name.ans` (ANSI on), then, for a caller with ANSI, `name.utf` again
(shown in CP437, see below), and `name.asc`.
The CP437 screens stay the ones every caller can get, so a BBS can keep a `.ans` or `.asc` of every screen; `.utf` is an extra for callers who can show more, and a screen that
has only a `.utf` is still shown to every caller who has ANSI.

A `.utf` file is plain UTF-8 text with the same ANSI colour sequences (and the same `^F` / `^K` codes) as a `.ans`: box drawing, block elements, the
sextant and octant blocks, Braille and any other character the caller's font has.  Its bytes go to the caller as they are (they are not translated again).
The local screen of the sysop shows what CP437 has and `?` for the rest.  Draw them with `mkdraw8` (`MKDRAW8.md`: 24 bit colour, the sextant and octant blocks, a picture through `chafa`; it also writes the CP437 `.ans` of the same screen) or make them from a picture with `tools/img2utf.sh`.

**A `.utf` screen for a CP437 caller.**  When a screen has no `.avt` and no `.ans` that the caller can use, and a `.utf`, the `.utf` is shown with each character turned into
the nearest CP437 one (`MKFold`): box drawing by its arms (heavy and rounded lines become light ones), blocks, sextants, octants and Braille by how much of the cell they
fill (a space, a shade, a half or the full block), a letter with an accent as the plain letter, typographic quotes and dashes as ASCII.  A wide character (CJK, emoji) is two `?`,
any other character one `?`.  The colours stay.  A caller without ANSI gets the `.asc` as before, never the `.utf`.  The result is a fallback, not art: if the picture matters
on an old terminal, make a `.ans` for it.

**Making `.utf` screens.**  `mkcat -u old.ans > old.utf` turns an old screen into UTF-8 (the same picture).  A picture becomes a screen with `tools/img2utf.sh`
(it runs `chafa`, `apt install chafa`, and ends each line with CR LF):

```
tools/img2utf.sh -w 80 -h 23 logo.png > logo.utf            # 24 bit colour, block and box drawing characters
tools/img2utf.sh -s braille -c 256 photo.jpg > photo.utf     # finer, with Braille dots, 256 colours
mkcat logo.utf                                               # look at it on your terminal first
```

Any text editor can make a `.utf` by hand, but keep the ANSI colour sequences, end the lines with CR LF and keep to 80 columns; classic ANSI editors (Moebius, PabloDraw, TheDraw) make
`.ans` files, which `mkcat -u` converts.

Whether a caller shows UTF-8 is known from the Telnet terminal type, from the web socket port (always UTF-8) or, for a terminal that says nothing, from a probe
(`ESC[6n` after a test character: `mk` reads where the cursor went); `mk -UUTF8` and `mk -UCP437` (the `charset` of a `mklisten` port) fix it.

### 256 colours, truecolour and iCE

A screen may use the colour sequences of today's terminals: `ESC[38;5;nm` / `ESC[48;5;nm` (256 colours), `ESC[38;2;r;g;bm` / `ESC[48;2;r;g;bm` (24 bit; the colon forms
`38:2::r:g:b` and `38:5:n` too).  What a caller gets depends on his terminal type: `WEBSOCKET` (MKTerm), `xterm-direct`, `*truecolor`, `kitty`, `alacritty`, `wezterm`, `foot` and
`syncterm` are 24 bit, a type with `256` in its name (`xterm-256color`) has 256 colours, everything else (`ansi`, `xterm`, `linux`, an unknown type) has 16.  A colour the terminal has not is replaced by the
nearest one it has (16 colours as `30-37`, `90-97` and `40-47`, `100-107`), so one screen is good for every caller.  Put such art in a `.utf` or `.ans` screen as you like; the CP437 callers
of old terminals see the 16 colour version.  For a SyncTERM caller the BBS sends `ESC[=2M` before ANSI music in a screen (SyncTERM takes `ESC[M` for Delete Line otherwise) and `ESC[=0M` after the screen.  `ESC[?33h` (iCE: the blink bit is a bright background) is passed on and switched off again (`ESC[?33l`) at the end of the screen.

### Pipe codes

With the switch "Pipe Codes" on (mkconfig, or `GfxFlags` = 1 in `bbsconfig.json`; off by default) a bar and two digits in a screen or in a prompt of the language file
set the colour of a caller who has ANSI (or AVATAR): `|00`..`|15` the foreground (0 black, 1 blue, 2 green, 3 cyan, 4 red, 5 magenta, 6 brown, 7 light gray, 8..15 the bright
ones), `|16`..`|23` the background (black .. light gray).  A code changes only the part it names.  A bar that is not followed by two digits of 00..23 is an ordinary bar
(`||14` is a bar and a colour); a caller without colours gets the text only.  Pipe codes are not looked for in messages, chat or anything a caller wrote.

## The programs

| Program | Purpose |
|---|---|
| `mk` | the BBS itself; also the QWK network pass (`-G`) and the QWK login (`-Q`) |
| `mklisten` | accepts callers, starts `mk`; runs the sysop monitor and the mailer (`MKLISTEN.md`) |
| `mkmon` | sysop monitor: nodes, who is on, watch, type into, disconnect, add or take time |
| `mkconfig` | the configuration editor (full screen) |
| `mkmenu` | menu editor for `*.mnu` files |
| `mkusered` | user editor |
| `mkread` | the message reader for the sysop, local |
| `mkdraw` | screen editor for ANSI, AVATAR and ASCII screens (`man mkdraw`, `MKDRAW.md`; also a package of its own) |
| `mkdraw8` | the same for UTF-8 screens (`.utf`): 24 bit colour, any Unicode character, block drawing (`man mkdraw8`, `MKDRAW8.md`) |
| `mklc` | language compiler: `mklc english.txt` makes `english.lc` |
| `mkcat` | show a CP437 screen or log on a terminal (`man mkcat`) |
| `mklistmsgarea` | list the message areas to a text file |
| `mknodeidx`, `mknodelist` | build the nodelist index, look an address up |
| `mkcfgcvt`, `mklower` | convert a configuration, make references lower case |
| `mkbinkcfg`, `mktoss` | the Fido mailer settings and the tosser (`NETWORKING.md`, `TOSSER.md`) |
| `mkuserpurge` | marks users deleted who have not called for a long time (keep file, security level, a warning list) (`MAINT.md`) |
| `mkcheck` | looks at a BBS and says what would stop `mk` from running it (or running it well): folders, language, menus, areas, users, listener configuration; changes nothing (`SETUP.md`) |
| `mksetup` | makes a new BBS that `mk` can run: folder, configuration, two message areas, a file area, a sample door, the menu and screens (`SETUP.md`) |
| `mkapi`, `mkapitoken` | the read only JSON API (a port of the type `api` in `mklisten`) and its tokens (`API-PLAN.md`) |
| `mkchatctl` | the sysop's hand on the multi-node chat (who, log, say, announce to every node, mute, kick, ban); chat is off unless turned on (`CHAT.md`) |
| `mkmsgconv` | converts a message area into a base of another kind, checks it, moves the last-read pointers, `-s` switches the configuration (`MAINT.md`) |
| `mkuserpack` | takes deleted users out of the user files (exclusive event), writes `usermap.txt` old→new numbers (`MAINT.md`) |
| `mkmcp` | an MCP server for the sysop's AI client: tools that look at the BBS (status, nodes, events, mailer, statistics, messages, files, users) through the JSON API, read only (`MCP.md`) |
| `mkban` | the ban lists: addresses and nets that `mklisten` turns away, names that `mk` does not let log on; end dates, reasons, no restart (`BANS.md`) |
| `mkfilelist` | the list of all files (or the new files) that a security level and flags may see and download: text, PCBoard DIR or JSON; the index of the file areas (`FILELIST.md`) |
| `mkfilecheck` | checks the file areas against their lists: files missing, not listed, listed twice, wrong case; can fix (`MAINT.md`) |
| `mkstats` | reports on the calls (totals, by day, hour, node, port, user), from the line that `mk` writes for each call (`STATS.md`) |
| `mkmaint` | purges the message areas by their limits (days kept, received days, messages kept); never unread private mail or a message waiting to be sent (`MAINT.md`) |
| `mkbackup` | a backup of the BBS in one `.tar.gz` (made while it runs), its list, test and restore (`BACKUP.md`) |
| `mkbbsssh` | the shell of the SSH account of the BBS: connects an SSH daemon to `mklisten` (`SSH.md`) |
| `mkhatch` | put files into a file echo (TIC): stored in the file area and sent to the systems the echo goes to |
| `mkqwk`, `mkqwkcfg` | the older offline mail door and its configuration (`config.mko`): kept for systems that do not run `mk`; nothing else in MK uses it |
| `mkfreq` | answers FTN file requests for `mkbink` (see `NETWORKING.md`) |
| `mkpwconv` | expands `extusers.bbs` (`-x`) and converts plain passwords to hashes (`-h`); see `PASSWORDS.md` |

The programs that edit (`mkconfig`, `mkmenu`, `mkusered`, `mkdraw`, `mkqwkcfg`) use a full screen text interface with a menu
bar (Alt-key shortcuts, `F1` for help, `Esc` to leave).

## mk command line

`mk` is normally started by `mklisten`, which gives each caller its own options.  By hand:

| Option | Meaning |
|---|---|
| `-L` | local login at the console |
| `-N<n>` | node number |
| `-S<type>` | session type (`telnet`, `raw`, `ws`, or none for standard I/O) |
| `-B<baud>` | emulate that line speed (0 = full speed) |
| `-A<address>` | the caller's address (for the log) |
| `-H` | a PROXY header comes first (behind `stunnel`) |
| `-U<set>` | character set of the caller: `AUTO`, `CP437`, `UTF8` |
| `-Q` | the QWK network login (`Login:`, `Password:`, `QWK:`) |
| `-G<id>` | a pass with the QWK network system `<id>`, no caller |
| `-D` | with `-G`: a dry run, it says what would be sent and changes nothing |
| `-C<port>`, `-E<level>`, `-P`, `-R`, `-T<min>`, `-V`, `-Z<baud>` | as in the DOS version: port, exit level, log to printer, reload, minutes to the next exclusive event (`mklisten` sets it: the call ends then), 80x25, forced baud |

### Files that `mk` cannot load: the log says so

When `mk` cannot load one of these, a line goes into the BBS log (the file named in `mkconfig`, `/var/log/mkbbs/mk.log` in the installed setup), with the full name of what it looked for:

```
Language file /bbs/ra/american.lc could not be loaded (not found)
Menu nomenuhere.mnu could not be loaded (not found; looked in /bbs/menus/ and /bbs/menus/)
Screen /bbs/txt/noscreenhere.ans could not be displayed (not found)
Questionnaire /bbs/ra/noquesthere.q-a could not be loaded (not found)
```

* The reason is `not found`, `cannot be opened` or `cannot be read`.  A language file that is missing leaves the prompts empty, a menu leaves the caller without items: this is where to look first.
* The same line is written **once in a call** (a missing menu is asked for each time its key is pressed).
* **Screens:** only the ones a sysop *names* are reported: a menu item that shows a screen (commands 5, 40, 45) or a questionnaire that does.  The screens that `mk` tries on its own (`welcome`, `news`,
  `goodbye`, `sec<level>`, `birthday` ... most of them optional) are not, or every call would write a line for each.
* The global menu (`global.mnu`) is optional: it is reported only when it is there and cannot be read.

## Menu items (`*.mnu`, edited with `mkmenu`)

A menu file has a **header** (item 0) and up to 50 **items**.  The header holds the menu **prompt**, the text at the bottom where the caller types a key (it is shown without a line break), and the colours:
the prompt's own and the **highlight** colour that `^` switches to.  Each item has:

| field | meaning |
|---|---|
| **Key** | the letter that runs the item (blank: none); `^A` makes it **automatic**: it runs every time the menu is shown, after the prompts of the items before it |
| **Type** | the command (`mkmenu`: F2 picks it from the groups), with its **Data** line (the menu name, a file, a program ...) |
| **Prompt** | the text of the item in the menu (below) |
| **Security**, flags A to D | who sees the item and may use it (an item the caller has no access to is neither shown nor run) |
| **Color** | the colour of the prompt as `bf` in hexadecimal: background, foreground (`07` light grey on black; a new item starts with `07`: colour `00` is black on black, an invisible prompt) |

**The prompt.**  When a menu is shown, the prompt of every item the caller may use is displayed, one line each, in the order of the file; then the menu prompt, and the program waits for a key.  In a prompt:

* `^` turns the highlight colour on and off: `(^R^)ead messages` shows the R highlighted;
* a **`;` at the end** keeps the cursor on the line, so the next prompt follows on the same line (without it every prompt ends its line);
* `@` is replaced by the name of the caller's current **file area**, `` ` `` (a backtick) by the name of the current **message area**;
* `~` is replaced by the number of **minutes left** in this call;
* `\t<p><i>` is a **statistics** code (`STATS.md`): `\tMC` the calls of this month, `\tMc` the caller's own calls this month (period `T W M Y A`, item `C M A D K P Q G U H`; lower case = the caller);
* **backslash codes**, because the prompt field of `mkmenu` takes no control characters: `\n` is a **line break**, `\\` is a backslash, `\f<c>` is the user display code **^F**`<c>` and `\k<c>` the system code
  **^K**`<c>` (the same codes a screen made with `mkdraw` can hold; they work in a prompt too).  Any other backslash is kept as it is.  The codes that are worth having in a menu:

  | `\f`… (the caller) | | `\k`… (the system and the call) | |
  |---|---|---|---|
  | `A` name, `W` first name, `B` city | | `I` time, `J` date, `G` / `S` day of the week | |
  | `O` security level, `P` calls, `M` messages entered | | `O` / `P` minutes / seconds left, `K` / `L` minutes / seconds on, `Q` time limit | |
  | `Q` / `R` files / K uploaded, `S` / `T` downloaded | | `Y` / `Z` current message / file area (`1` / `2` their numbers) | |
  | `F` / `G` date / time of the last call, `H`..`K` the flags | | `A` calls of the system, `B` last caller, `H` users, `C` messages, `V` the next event | |
  | `X` ANSI, `Y` more, `Z` clear screen, `0` full screen editor, `8` AVATAR (yes or no) | | `R` the caller's speed, `T` the download limit | |

  So `Message area: \kY\nFile area: \kZ` is two lines, and `(^R^)ead mail ;` stays one.  A heading made of type 0 items, one for each line, is still the way to show several lines in the colours of the item.

**Type 0 is no command**: the item only shows its prompt and does nothing when its key is pressed (a space or a blank key just shows the menu again).  Use it for a heading, a line of explanation, or a value
(`Message area: ` followed by the backtick code or `\kY`), above or between the choices; a type 0 item with an empty prompt is a blank line.  `mkmenu` lists such an item as "Prompt only (no command)" and offers it with the Menu Commands.  A small menu made of type 0 lines and
a few keyed items is a simple text interface: the lines say where the caller is, the keyed items do the work.

## Setting up a BBS in short

1. Build and install (`make`, `sudo make install`).  Needs Free Pascal 3.2.2.
2. **The quick way: `mksetup`** (`SETUP.md`) asks for the folder (`/opt/bbs`), the name of the BBS and of the sysop, and makes a BBS that `mk` can run at once; then go on with step 5 and change what you want
   with the editors.  The long way, by hand:  make a directory for the BBS and give it to the user the BBS runs as (the install makes a `mkbbs` user).
3. Run `mkconfig` with `MK` set to that directory (`MK=/bbs/ra mkconfig`) and set the names, paths, security levels, message
   areas, file areas, protocols and language files.
4. Edit the menus (`mkmenu`) and screens (`mkdraw`), or start from a sample BBS (they come as DOS-style data; `mklower`
   makes the references lower case).  Compile language text with `mklc`.
5. Set up `mklisten` and start it (`MKLISTEN.md`).
6. Log in at the console to check: `MK=/bbs/ra mk -L`.  The first user to register can be raised to sysop with `mkusered`.

## Doors and extensions

* **Programs:** menu command 7 (`*N` node, `*D` DOOR.SYS, `*F`/`*L` names, `*T` minutes left, `*S` give the program the
  caller's connection itself, and others).  Without `*S` the program runs on a pseudo terminal.  It runs in `node<N>` below the BBS
  directory, a directory of its own for each node, where the drop files and `EXITINFO.BBS` are written.
* **DOS doors:** menu command 172 runs a door of `doors.cfg` (a DOS door in dosemu2 with its COM port on the caller's terminal, or a native one) with no script; `tools/mkdosdoor` is the old way (`DOS-DOORS.md`).
* **BASIC, Pascal and Lua:** commands 169, 170 and 177 run a program for the caller inside a sandbox (`games/` has an example).  Lua (command 177, `MKLUA.md`) is built in when `../mklua` is there (`build.sh`); without threads, so no coroutines.
* **Network doors:** a port of type `qwk` (`MKLISTEN.md`) is the entrance for QWK network systems.

## Testing

`./build.sh` builds everything and runs the test suite (over 500 checks, about 11 minutes); `make test` does the same.
`./build.sh --build-only` builds without the tests.  Programs are tested through pseudo terminals and on private copies
of the sample BBS, never on the sample itself.

## Documents

| Document | About |
|---|---|
| `GETTING-STARTED.md` | how it all fits together, in what order to set things up |
| `MKBBS.md` | this document |
| `MKLISTEN.md` | the listener: ports, nodes, monitor, mailer, systemd |
| `NETWORKING.md` | QWK and Fido networking set-up |
| `PASSWORDS.md` | plain and hashed passwords: the setting, what changes, converting the user base |
| `TOSSER.md` | the Fido tosser in detail |
| `packaging/` | `mkdeb.sh` and the maintainer scripts of the Debian package (`make deb`), `mkdeb-draw.sh` for the package of `mkdraw` and `mkcat` alone (`make deb-mkdraw`) |
| `man/` | the manual pages of `mkdraw`, `mkdraw8`, `mkcat` and `mkconnect` |
| `contrib/mkdraw/` | the example list of BBS screen codes (`codes.mkd`) |
| `HUBS.md` | QWK hubs: every map file setting, switch and exit code, the transports (Telnet, FTP, FTPS, exec), what was checked against what |
| `hubs/*.scr` | QWK hub profiles (installed in `share/mkbbs/hubs`; `mk -G -P` lists them; NETWORKING.md) |
| `STATS.md` | the statistics: what `mk` writes for each call, the reports of `mkstats` |
| `MAINT.md` | message base maintenance: the purge rules, a dry run, what never goes |
| `BACKUP.md` | backing up and restoring the BBS: what is held, `mkbackup`, the `.bak` of the configuration files, an event for it |
| `SSH.md` | SSH for callers: OpenSSH or Dropbear in front, `mkbbsssh`, no password at the SSH level |
| `WINDOWS.md` | the Windows port: portable units, building with `wincheck.sh`, differences, what is untested |
| `UPLOADS.md` | Uploads: command 173 and `uploads.cfg` (tests, scanner, FILE_ID.DIZ, quarantine) |
| `DOS-DOORS.md` | Doors on Linux: command 172 and `doors.cfg`, DOS doors in dosemu2, the old `mkdosdoor` |
| `TIC-PLAN.md` | file echoes (TIC): how they work, what each part does, the decisions |
