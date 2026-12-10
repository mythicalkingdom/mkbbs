# Housekeeping: plan (test fixture, message base maintenance, backup, statistics)

Status (2026-11-23): **1 (the test fixture) and 3 (backup) are built; 2 (`mkmaint`): the purge and the Hudson pack are built** (`MAINT.md`; JAM pack still to do); 4 (statistics) and the user and file housekeeping (`mkuserpurge`, `mkfilecheck`) are built; the statistics: the call record and `mkstats` (`STATS.md`); the `mkmon` screen (S) is built; the display codes for callers' screens are left.  Your answers to the questions: never purge unread private mail; Squish and `*.msg` bases get `DaysKept` / `RcvdDays` too; file areas only with a switch and backups in `<BBS dir>/backup/`; one `.bak` generation; statistics for the sysop only (later: display codes callers' screens can embed); backup first.

The four pieces, in the order they are done:

1. **The test fixture** *(done)*.
2. **Message base maintenance**: `mkmaint`, which applies what the areas already say (days and number of messages kept, days a read message is kept).
3. **Backup and restore**: `mkbackup`.
4. **Statistics**: calls, minutes, transfers, per day / month / node / port.

## 1. The test fixture (done)

* `tests/fixture.py make` (build.sh does it at its start) copies the parts of the sample BBS that tests use -- `bbs/bbsc/ra` (the configuration), the menus, the node list,
  the mkqwk configuration -- to `build/fixture/`, leaving out what belongs to the running system (`mkbink.conf`, and `events.mk` / `fileecho.mk`, which the tests start without).
  Every test copies from there (`cfgpatch.snapshot(path)`), never from the live directory, so a BBS that is in use (its mailer, a sysop saving something) cannot disturb a run.
* `fixture.py verify` ends a build: it says FAIL when the snapshot changed (a test wrote into it) or when the live sample's configuration files (`config.mk`, `messages.mk`,
  `files.mk`, `echocfg.mk`, `mailer.mk`, `events.mk`, `fileecho.mk`) are not what they were at the start.  Editing the live sample while a build runs is reported too (a build
  takes about 7 minutes).
* The mkconfig edit tests that were shell lines in `build.sh` are `tests/cfgedittest.py` now, on short private copies with their paths patched: a save cannot reach the sample.
* What this does **not** do: the paths inside `config.mk` still name the live sample, so a test that forgets to patch them still reaches it; the end of the build then says so.

## 2. Message base maintenance: `mkmaint`

What exists: each message area has `DaysKept`, `MsgsKept` and `RcvdDays` (mkconfig edits them, they are in `bbsconfig.json`), and Squish bases enforce a count when a message is
written.  Nothing purges Hudson, JAM, Synchronet or `*.msg` bases, and nothing packs them: deleted messages keep their room, the bases only grow.

Proposal:

```
mkmaint [-n] [-a <area>] [-p] [-v]     -n dry run (says what would go, changes nothing)  -a one area  -p pack too  -v each message
```

* **Purge** each area by its own settings: a message older than `DaysKept` goes, a read message older than `RcvdDays` goes, and the oldest go while there are more than `MsgsKept`.
  An area with 0 for a setting does not use it.  The purge goes through the common message object (`DeleteMsg`), so every format works the same way.
* **Safe by default**: a message that is not yet exported (echomail waiting to be scanned) or is a netmail that is not sent is never purged; private mail that is unread is kept;
  the Fido high-water mark and each user's last read pointer are left correct (a pointer behind the first message that is left moves up).  A dry run first, always.
* **Pack** (`-p`): Hudson (the real gain: `msgtxt.bbs`, `msghdr.bbs`, the indexes and `msginfo.bbs` rewritten without the deleted messages, in one pass with a backup of the old
  files until the new ones are in), then JAM; Squish packs itself, `*.msg` has nothing to pack.  Hudson is first because 104 of the 122 areas of the sample are Hudson.
* **Runs from an event** (an event with the command `mkmaint`) while the BBS is quiet; a lock keeps `mk`, `mktoss` and the others out of an area while it is packed.
* Report: a line per area (kept, purged, bytes returned), a total, the log.
* Phases: (a) purge with the dry run and the safety rules, tests on copies; (b) Hudson pack; (c) JAM pack; (d) event and docs.

## 3. Backup and restore: `mkbackup`

```
mkbackup [-c config] [-o directory] [-k N]     make a backup, keep the last N
mkbackup -l <file>                             list what a backup holds
mkbackup -r <file> [-n] [-f] [what]            restore (a dry run first; -f replaces files that are there)
```

* **What it holds**: the BBS configuration directory (every `.mk` file, `bbsconfig.json` made fresh from them, the user files, `mkbink.conf`, the maps and ledgers of the QWK
  networks, `taglines`, `*.lc`), the message bases and file lists of the areas named in the configuration, and optionally the file areas themselves (large: a switch).
  Not the logs, the spool, the temporary directories or the node files.
* **Consistent while the BBS runs**: it takes the same lock as `mkmaint` for each message base while it copies it; the configuration files are copied as they are (they are
  written whole).  A backup records what it copied and the sizes, so a restore can tell a damaged one.
* **Format**: one `tar.gz` per backup (`mkbbs-<id>-<date>.tar.gz` and a `.sha256`), readable with ordinary tools; a restore needs nothing but the archive.
* **Config history**: `mkconfig` and the tools that save the configuration keep the previous version of every `.mk` file they replace (`name.mk.bak`, one generation), so a wrong
  save can be undone by hand; this is the piece that would have saved the mailer settings.
* Restore is conservative: nothing is replaced without `-f`, a dry run lists what would change, and the restore refuses while `mklisten` runs for that BBS unless told to.
* Runs from an event; `-k` removes the older ones.
* Phases: (a) the `.bak` generation in the save routines; (b) the archive of configuration and users with list and verify; (c) the message bases with the lock; (d) restore; (e) events and docs.

## 4. Statistics

What exists: `mk.log` (lines such as `> 17-Nov 21:14:12 MKMK Mark May on-line at 38400 BPS`, `Offline Reason`), the system statistics record (`SysStats`), the `mklisten` log
(nodes, ports, addresses), the transfer lines of the file code.

Proposal: a **statistics file** the BBS writes itself (one line per call when it ends: start, end, node, port type, user, address, bytes up and down, files up and down, messages
posted and read, why it ended), so nothing has to be guessed from text logs; and a report tool.

```
mkstats [-d day | -m month | -y year] [-by node|port|user|hour|day] [-top N] [-csv]
```

* Reports: calls and minutes per day / month, per node and port type (telnet, raw, ws, ssh), busiest hours, top callers (calls, time, uploads, downloads), new users, failed log-ons
  (from the login guard), average call length.
* `mkmon` gets a statistics screen (today and this month).  Callers can see a short "system statistics" screen if the sysop wants (a display file made by `mkstats`).
* The file is plain text (tab separated, one file per month, `stats/YYYY-MM.tsv`), so other tools can read it; old months are kept.
* Phases: (a) the call record written by `mk` at the end of a call; (b) `mkstats` reports and CSV; (c) the `mkmon` screen; (d) the display file for callers; (e) docs.

## Questions

1. **Purge rules**: besides never touching unexported echomail and unsent netmail, should unread private mail ever be purged (after a long time)?  Proposal: never.
2. **Purge and Squish / `*.msg`**: they have their own counting (Squish enforces the count at write time); apply `DaysKept` / `RcvdDays` to them too through `DeleteMsg`?  Proposal: yes.
3. **Backup contents**: file areas included only with a switch (proposal), or never?  Where do backups go by default (`<BBS dir>/backup/`, or a path you name)?
4. **Config history**: one `.bak` generation per file (proposal), or a few (dated copies in a `history/` directory, the last 10)?
5. **Statistics for callers**: a statistics screen that callers see, or only for the sysop?  Which numbers are fine to show (calls, minutes, top uploaders)?
6. **Order**: 2 (mkmaint) before 3 (backup), so that backup can use the same lock?  Or backup first, since a purge is a good thing to have a backup before?  Proposal: **backup first**.

## Future ideas (not planned yet)

* **A setup wizard and a configuration checker** (asked for 2026-11-23): a first-run wizard (`mkconfig` or a `mksetup`) that makes a working BBS directory step by step -- paths, the sysop account, the
  language files and menus from `/usr/share/mkbbs`, a first message and file area, `mklisten.json` with the ports the sysop wants (plain, TLS, SSH), the systemd unit -- and a **checker**
  (`mkcheck`) that reads an existing configuration and reports what is wrong or missing before callers find it: paths that do not exist or that the listener user cannot write, language
  files, menus and screens named but not there, message bases that cannot be opened, areas with no `conf` line for a network, a mailer link without a password, ports that are already
  in use, a TLS certificate that is unreadable or about to expire, an expired or missing sysop password, a login guard that would block the sysop's own address.  The checker is the smaller piece
  and is useful alone (it can run from an event and from the package's `postinst`); the wizard can then use it for its last step.
  **Built (2026-11-24):** `mksetup` (`SETUP.md`, `SETUP-PLAN.md`) and a first `mkcheck` (`SETUP.md`: folders, language, menus item by item, the files a new caller needs, message bases opened, file area
  folders, user files in step, the sysop account, the listener with `mklisten -t`).  **Not yet in `mkcheck`:** network areas without a link, a mailer link without a password, ports already in use, a TLS
  certificate that cannot be read or is about to expire, the listener user's write access, the login guard against the sysop's own address, an event that runs a command that is not there.
* The JSON API is built (`API.md`).  Native packaging for other systems, Windows, ban lists remain (see the roadmap notes).
* **To do (added 2026-11-25, in the order of the list; none started):**
  1. **`DOOR32.SYS`**: the drop file that modern doors want (with the socket / handle of the caller's connection), next to `DOOR.SYS` and `DORINFO1.DEF` (`DOS-DOORS.md`, command 7).
  2. **IPv6** (`IPV6-PLAN.md`): built, with `mkbink` (the listener, the hub clients, the mailer and the nodelist lookup); full build still to run.
  3. **Upload handling** (built: `UPLOAD-PLAN.md`, `UPLOADS.md`): after an upload a test (`unzip -t`, an antivirus command), `FILE_ID.DIZ` as the description, reject or quarantine, a log line; settings per file area.
  4. **`/v1/metrics`** (built: `src/MKApiMetrics.pas`, scope `metrics`, `API.md`; `sd_notify` and the watchdog for `mklisten`: `src/MKSdNotify.pas`, `Type=notify`, `tests/sdnotifytest.py`) in the JSON API (Prometheus text: calls, nodes in use, failed log-ons, the mailer, events) and a systemd watchdog / `sd_notify` for `mklisten`.
  5. **Message base converter** (`mkmsgconv`, built: `MSGCONV-PLAN.md`): Hudson, JAM, Merlin, Squish and `*.msg` into one another (the DOS-era Hudson bases of the sample are the reason), numbers and dates kept, a dry run.
  6. **Door sandbox**: run command 7 programs (and `mkdosdoor`) in a restricted environment (for example `bubblewrap`: no network, a private `/tmp`, the node directory and the door directory only).
  7. **Optional multi-node chat** (built: `MCHAT-PLAN.md`, `CHAT.md`; off by default): a chat room across nodes and a message from the sysop to every node (`mkmon`), switched on per BBS.
* **To explore (added 2026-11-26; ideas only, nothing decided or started):**
  1. **`mkconnect`**: a QModem-like terminal / telnet program: a dialing directory, ANSI / CP437 and the other terminal types, the file-transfer protocols the BBS has (Zmodem, Ymodem, Xmodem), capture to a file, scripts.  It shares the session code that exists (`MKComClient`: TCP and Telnet in client mode, `MKProt`).  Questions: full-screen text interface (Free Vision, as `mkconfig` and `mkmon`) or plain terminal; which scripting language (the BASIC / Pascal interpreters?); is it only for callers or also the sysop's tool for hub scripts.
  2. **A `jsexec`-like way to run `mkbasic` and `mkpascal` programs on their own** (planned, not started: `MHOST-PLAN.md`: one host dispatcher, extensions in the BBS, hooks, `mk -x script` outside it), outside a caller's session: from an event, from a shell or from the listener, with access to the BBS (users, message bases, file areas, the node list, the chat room) the way Synchronet's `jsexec` and its JS object model give; this would also be the basis for BASIC / Pascal doors that keep running without a caller.  Questions: which of the BBS objects the interpreters get and with what permissions (the door sandbox applies), the run-time limits, how a script is started by `mklisten`'s events.
  3. **Packaging `mkdraw` and `mkcat` separately** (built 2026-11-26, kept in this repository: manual pages in `man/`, `MKDRAW.md`, `make deb-mkdraw` / `packaging/mkdeb-draw.sh` makes the package `mkdraw`, the package `mkbbs` has the same programs and Provides / Conflicts / Replaces `mkdraw`; `mkdraw` finds `codes.mkd` in the folder, `MK`, `~/.config/mkdraw`, `/usr/share/mkdraw`).  What was asked: the ANSI / CP437 drawing program and the file viewer are useful to people who run no BBS.  Their own packages (a `.deb` with only the program, its documentation and its own settings; no `mkbbs` user, no systemd unit), possibly their own repository and release numbers.  Questions: what of `MKDraw` / `MKCat` depends on the BBS units (the configuration, the language files), and how the shared code is kept in step with this repository.
* **To do (decided 2026-12-08): terminal graphics.**  CP437 ANSI stays the canonical format and is not disturbed.  RIPscrip is not planned (a `.RIP` screen variant at most).
  1. **UTF-8 screens (`name.utf`: done 2026-12-09, see "Screens" in `MKBBS.md`; `tests/utfscreentest.py`)** as separate files for callers whose terminal can show them (`NAME.UTF` looked for before `NAME.ANS`, by the caller's character set; Braille, sextant / octant blocks and so on); detection of CP437 against UTF-8 **done 2026-12-09**: `DoorUser.DetectCharset` (after `DetectAnsi` at the start of a call) sends CR, the bytes C3 A9 and `ESC[6n` to a caller whose terminal type says nothing (`TermCharset` = 0) and reads column 2 as UTF-8, column 3 as CP437; no answer in 1 s leaves CP437; not run when `mk -U` / the port's `charset` fixes it; the web socket port is UTF-8 by its terminal type.  The `NAME.UTF` screen lookup is done; **fallback done 2026-12-09**: a screen with only a `.utf` is shown to a CP437 caller who has ANSI with each character folded to the nearest CP437 one (`MKFold.pas`, `MKFoldTab.Inc` by `tools/gen-fold-table.py`, `tests/foldtest.pas`); `tools/img2utf.sh` (chafa) makes a `.utf` from a picture (tried 2026-12-09 with chafa 1.14.5: it works; `img2utf.sh` strips chafa's hide / show cursor sequences).
  2. **iCE colors and 256-color / truecolor (done 2026-12-09, "256 colours, truecolour and iCE" in `MKBBS.md`; `MKExtColor.pas`, `tests/extcolortest.pas`, `tests/pipescreentest.py`)**: screens may use `SGR 38;5;n`, `38;2;r;g;b` (also with colons) and `ESC[?33h`; the terminal type decides what a caller gets (`TermColors`): a terminal that has not the colours gets the nearest of 16 (`SGR 30-37 / 90-97 / 40-47 / 100-107`), a 256 colour one gets truecolour as the nearest of 256; iCE is switched off again at the end of each screen.  The colour guard for UTF-8 callers and the local screen understand the long colour forms.  Not done: iCE for a terminal that has no iCE mode (blinking stays), a per-caller setting of the colour depth (it is the terminal type; `mk -U` has no colour option).
  3. **Pipe codes (done 2026-12-09, "Pipe codes" in `MKBBS.md`; `tests/pipetest.pas`, `tests/pipescreentest.py`)** (`|00`..`|15` foreground, `|16`..`|23` background, as Renegade / Mystic) in screens and language prompts, not in what callers write; off unless the BBS configuration switch "Pipe Codes" (`GfxFlags` bit 1) is on.
  4. **SyncTERM extensions (checked and done 2026-12-09)**: read the CTerm reference (syncterm.net/cterm.html).  SyncTERM has 256 and 24 bit colour (`38;5`, `38;2`: the colour depth of `syncterm` stays 24 bit) and iCE (`?33`).  Its ANSI music is off for `ESC[M` unless `ESC[=2M` is sent (otherwise `ESC[M` is Delete Line): `MKExtColor` puts `ESC[=2M` before music for a SyncTERM caller and `MKDoor.EndScreen` sends `ESC[=0M` after the screen.  **Decided not to do:** fonts (`CSI Ps1;Ps2 sp D`, `DCS CTerm:Font`), palette (`OSC 4`), the `APC SyncTERM:` family, sixel; they would need a per-screen way to say which font or palette.  Not verified against a real SyncTERM.
  5. **ANSI music:** `MKMusic.pas` and the `ESC[M` parsing in `MKAvatar.pas` are still there (`AnsiSoundOn := False` in `MK.pas`: the caller's terminal plays it); check that sending music to a caller still works end to end.  **Checked 2026-12-09:** the music reaches the caller byte for byte (`ESC[MF...^N`, `ESC[M...^N`) for 16-colour, UTF-8 and raw callers, also next to the colour filter (`tests/extcolortest.pas`, `tests/pipescreentest.py` through `mklisten`); the sysop's local screen stays silent; MKTerm plays it (off by default).
  6. **Web client (MKTerm, a JavaScript terminal over web socket; kept as a reference in `original/mkterm/`, not bundled yet).**  Fonts (decided 2026-12-09, checked against the files and their licences): **Px437 IBM VGA9** (CC BY-SA 4.0, VileR; attribution and a licence link in a notice file, as `games/wordguess-NOTICE.txt` does) for CP437 text and the **current UNSCII 16** (`fontfiles/unscii-16.woff` of github.com/viznut/unscii, public domain; the plain build, not `unscii-16-full`, which is GPL; the 2019 copy in `original/mkterm/fonts` lacks the sextants) as the fallback.  Draw the block elements, sextants, octants and Braille in code (filled sub-cells) so they tile exactly, whatever the font: UNSCII / Unifont glyphs are 8 px wide and Px437 VGA9 is 9 px, so a fallback glyph leaves gaps (or use VileR's 8-px variant).  GNU Unifont Upper 16 (OFL 1.1 or GPL + font exception) is the only free font with the octants but is 5.9 MB (subset it, after checking for a reserved font name); not needed if the octants are drawn.  Do **not** ship Perfect DOS VGA / More Perfect DOS VGA (informal "do not sell" terms) or Classic Console (a bare "GPL", no font exception found).  Drop the Google tag and the hard-coded hosts.  The plan for the finished client is `MKTERM-PLAN.md` (`web/mkterm/`).
  7. **A UTF-8 drawing program, `mkdraw8` (idea 2026-12-09, a plan only, nothing started; the phased plan is `MKDRAW8-PLAN.md`; phase 0 (design) and phase 1 (grid, `.utf` load and save, renderer, viewer `mkdraw8`) and phase 2 (keys, widgets, editor core) done 2026-12-09).**  Decision: a **separate program**, not a mode of `MKDraw`.  `MKDraw` (about 1600 lines) is built on one byte for the character and one byte (16 colours) for the attribute (`PutCell`, `VGetCell`, the 256-glyph picker, the CP437 / SAUCE / `.ans` load and save, the Free Vision screen buffer); UTF-8 art needs a code point per cell, 24 bit colour and wide / combining characters, which touches all of that, and `MKDraw` should stay the editor for authentic `.ans` / `.avt` art.
     * **First, before building:** try `tools/img2utf.sh` (chafa) and `mkcat -u` on a few screens; if chafa output plus hand edits is enough, a drawing program may not be needed.
     * **Cell:** code point (32 bit), foreground and background (24 bit with a "default" value, or a 256 / 16 palette index), flags (bold, blink, and so on); the width of the character (1 or 2) kept with the cell.
     * **Files:** saves `name.utf` (UTF-8 text with `SGR 38;2` / `48;2` and `ESC[0m` at each line end, as `img2utf.sh` makes it); loads `.utf`; exports a CP437 `.ans` through `MKFold` (the same fold a CP437 caller gets), with the colours cut to 16 by `MKExtColor`.
     * **Tools:** half-block, sextant (2x3) and octant (2x4) painting, so one terminal cell holds several "pixels"; Braille dots; a picker for block, box, Braille and symbol characters by group (the tables of `MKFold` and `web/mkterm/js/glyph-tables.js` have the groups); a colour picker with the 16, 256 and 24 bit modes; the usual line, box, fill, copy and paste; an import of chafa output.
     * **Reused, not rewritten:** `MKFold` / `MKFoldTab.Inc`, `MKExtColor` (the terminal's colour depth), `IsUtf8Screen`, the Free Vision shell of `MKDraw` (menus, file dialogs, keys), `MKFile` for all file calls.
     * **To decide first (a design pass, then a small first version):** the cell model and the file format (is a plain `.utf` enough, or also a structured save that keeps the cells); the terminals it must run on (a UTF-8 terminal with truecolour, or also 256 / 16 colour with the nearest-colour downgrade; Free Vision's screen buffer is byte based, so the program probably writes its own screen); the size of a first version (24 bit colour and block / sextant drawing, not a copy of every `MKDraw` feature); the name and where it lives (this repository, packaged with `mkdraw`).
     * **Windows:** the editor itself only needs the console in UTF-8 mode and truecolour (Windows Terminal has both); the old console host does not: warn when the code is written.
  Still open from before: ban lists, the remaining `mkcheck` checks, the API's writes (built 2026-11-30), the `self:` calls of callers, logrotate and a JSON-lines log.
