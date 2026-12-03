# MK on Windows

**Status: the programs compile for Windows (win64); they have been run only under wine, not yet on a real Windows.**  Linux is the primary system and is not
changed by any of this: every Windows part sits behind `{$IFDEF UNIX}` / `{$ELSE}` in a small set of portable units, and the Linux code in them is the original code.
This file says what exists, how to build it, what works, and what is **untested or missing**, so that nobody takes the build for more than it is.

## What there is

* All 43 programs (`mk`, `mklisten`, `mksetup`, `mktoss`, `mkmon`, `mkconnect`, `mkread`, `mkconfig`, ...) compile for win64 with Free Pascal 3.2.2 as a cross
  compiler on Linux.  `tools/wincheck.sh` (called by `build.sh`) compiles them all and fails the build when one stops compiling.
* Under wine 10 a full log-on through `mklisten.exe` and `mk.exe` reached the main menu.  The portable units have tests that run on Linux **and** under wine:
  `winfiletest`, `socktest`, `fdtest`, `proctest`, `spawntest`.
* An Inno Setup installer (`packaging/windows/mkbbs.iss`, built on Linux by `tools/mkwininstall.sh`); no service wrapper and no Windows test run of the whole suite yet.

## The portable units

Code outside these units does not call `BaseUnix`, `Unix`, `Termio` or the Windows API directly (`tests/filecalls.py` checks the file calls).  New code should use them.

| Unit | What it hides |
|---|---|
| `MKFile` (`mf...`), `MKFileWin` | files and folders: open, stat (with `st_dev`/`st_ino`), rename, locks, links, long paths, `TMKStat` |
| `MKFdIO` (`fd...`) | read, write, wait (also several at once: `fdWaitAny`), seek, truncate, whole-file lock, terminal size and raw mode (VT input and output, code page 437 on Windows) |
| `MKSock` (`sk...`) | sockets, Unix-domain sockets, `skWaitAny`, would-block test, resolver |
| `MKProc` | run a program and collect its output, `procAlive`, `procShell` (`sh -c` / `cmd /S /C`), `procRestartWithMK` (the `-c dir` restart of the tools) |
| `MKSpawn` | start a program with chosen standard handles and environment, wait, stop; Windows: `CreateProcessW`, handle list, a job object so children die with the parent |
| `MKSignal` | stop (SIGTERM/SIGINT or Ctrl-C/close) and reload (SIGHUP, Linux only) |
| `MKPty` | a program on a pseudo terminal (Linux) or pseudo console (ConPTY) |
| `MKPlat` | time, process id, user tag, temp folder, delay |

## Building

You need Free Pascal 3.2.2 with the **win64 cross units**, built from source, for example with `fpcupdeluxe` (the cross compiler `x86_64-w64-mingw32-` binutils must be on the path).  Then:

```
export MK_WIN64_UNITS=$HOME/fpcupdeluxe/fpcsrc/rtl/units/x86_64-win64     # the run-time library units for win64
tools/winfpc.sh -vewn src/MKListen.pas        # one program; the output goes to build/win/o
tools/wincheck.sh                             # everything: units, tests under wine, MK.pas, every other program
```

`winfpc.sh` adds the package sources it needs (fcl-base, fcl-json, fcl-process, paszlib, hash, openssl, FreeVision `fv`, `rtl-console`) from the source tree that
`MK_WIN64_UNITS` belongs to.  `-s` stops after the assembler step (compile check only, no link).  Without `MK_WIN64_UNITS` `build.sh` skips all of this.
`build.sh` wipes `build/win`.

## Install and layout

### With the installer

`mkbbs-setup-<version>.exe` (Inno Setup 6) puts the programs in `{app}\bin` (default `%LOCALAPPDATA%\Programs\MK BBS`, or `Program Files\MK BBS` for an administrator install), the
language files, the sample door and the hub scripts in `{app}\share\mkbbs`, the documents in `{app}\doc`, and asks where the BBS goes (default `C:\mkbbs\bbs`: short, and writable;
the installer refuses Program Files and names over 40 characters), the name of the BBS, the name of the sysop and the sysop password.  It then runs `mksetup` to make the BBS and
`mklisten.json` there (shows the sysop-monitor password once, in a message box), and adds a Start menu group: start the BBS, check it (`mkcheck`), configure it (`mkconfig`), the BBS folder,
the documents.  A folder that already holds a BBS is left alone (no questions, no changes), so the same installer upgrades the programs.  The uninstaller removes the programs and never the BBS.
Optional task (administrator install): a firewall rule for `mklisten.exe`.  Silent install:

```
mkbbs-setup.exe /VERYSILENT /BBSDIR=C:\mkbbs\bbs /BBSNAME="My BBS" /SYSOP="Sysop Name" /SYSOPPW=secret1 [/TASKS=firewall] [/DIR=...]
```

(without a good `/SYSOPPW` no sysop account is made; `mksetup`'s output, with the monitor password, is then kept in `<bbs folder>\mksetup.log`).

Build it (on Linux, with the win64 cross compiler and Inno Setup 6 in a wine prefix; the top of `tools/mkwininstall.sh` says how to install Inno Setup there):

```
INNO_PREFIX=$HOME/.wine-inno tools/mkwininstall.sh        # the programs into build/win/bin, the setup into build/mkbbs-setup-<version>.exe
```

Tried under wine only: compile, silent install, `mksetup`, `mklisten -t`, `mkcheck` (nothing FAIL), the BBS banner through `mklisten.exe`, uninstall.  Not tried: the wizard pages by hand, the Start menu entries
(wine), the firewall task, an administrator install, upgrading over an older install, a real Windows.

### By hand

Without the installer a BBS is a folder you put together by hand.  This is the layout that ran under wine (a log-on to the main menu);
the names are examples, any folder works.

```
C:\mkbbs\
  bin\                     the programs: mk.exe  mklisten.exe  mksetup.exe  mkmon.exe  mkconfig.exe ...   (build output, see below)
  lang\                    american.lc  mkmenu.lc  (and english.lc ...), from the compiled language files of the source tree
  bbs\                     the BBS folder: config.mk, messages.mk, files.mk, users.bbs, menus\, msgs\, files\, mk.log ...   (mksetup makes it)
  run\                     the run folder of mklisten (sockets, node files); made when it starts
  mklisten.json            the listener's configuration
```

1. **Build.**  Compile to a folder with `-FE` so the `.exe` files land together, for example
   `tools/winfpc.sh -FEC:/mkbbs/bin src/MK.pas`, and the same for `MKListen.pas`, `MKSetup.pas` and each tool you want (without `-s`, which only checks).
   Keep `mk.exe` next to `mklisten.exe`: the listener starts `mk` from its own folder unless `"mk"` in `mklisten.json` names it.  The tools restart themselves with
   `-c dir` the same way (`procRestartWithMK`), so they also want to be found by their own path.
2. **Make the BBS folder** with `mksetup`, giving the folder (its default `/opt/bbs` means nothing on Windows) and the language folder:

   ```
   mksetup.exe -d C:\mkbbs\bbs -L C:\mkbbs\lang -n "My BBS" -s "Sysop Name" -u -p secret1 -N -y
   ```

   `-N` leaves `mklisten.json` out (its example paths are Linux ones; write it as below).  The folder name is limited to a short path (see `SETUP.md`): keep it short.
   `-u` makes the sysop account (password 4 to 15 characters).
3. **Write `mklisten.json`**, with Windows paths (a backslash is `\\` in JSON, or use `/`), and a port that is free:

   ```json
   { "mk": "C:/mkbbs/bin/mk.exe", "rundir": "C:/mkbbs/run", "logfile": "C:/mkbbs/mklisten.log", "nodes": "1-4",
     "ports": [ { "port": 2323, "type": "telnet", "config": "C:/mkbbs/bbs" } ] }
   ```

   Leave out `user`, `group`, `workdir` and anything about a daemon: those are Unix only.  `config` is the BBS folder (`MK` is set to it for each caller).
4. **Check and run:** `mkcheck.exe -c C:\mkbbs\bbs` (when built) says what is wrong with the configuration; `mklisten.exe -c C:\mkbbs\mklisten.json -t` shows what each port would
   do; then `mklisten.exe -c C:\mkbbs\mklisten.json` in a console.  Stop it with Ctrl-C.  Connect with any Telnet client to port 2323 and log on as the sysop.
5. **Firewall:** Windows asks the first time a program listens; allow only the ports you mean to open, and keep a `sysop` port on `127.0.0.1`.
6. **Anything that runs a program** (events, doors, packers, `mkbink`) needs its Windows form: full paths or the `PATH`, `cmd.exe` syntax, and `unzip`/`zip`/`7z` installed
   (the packer commands in the configuration are plain command lines).

Not worked out yet: starting `mklisten` at boot (a service wrapper).

## What differs on Windows

* **Daemon things are gone:** no `-d` (daemon), no privilege drop, no `SIGHUP` reload, no systemd notify, no `make install`.  Run `mklisten.exe` in a console (or
  under a service wrapper such as NSSM, not tried).  The default configuration file is `mklisten.json` in the current folder; the run folder is under the temp folder.
* **DOS doors** (command 7, `mkdosdoor`) are not available: the door reports that and returns.  Native Windows doors (32-bit/64-bit programs) run through `MKSpawn`.
* **SSH entries in `mkconnect`** are not available (they need a pseudo terminal); telnet, telnets and the others work.
* **`mkbbsssh`** is built, but the Windows OpenSSH server would have to be set up to run it as the shell of an account; not tried (`SSH.md` describes Linux only).
* **Shell commands** (unpackers, `mkbink`, the TIC check command) run through `cmd.exe`: they must be on the `PATH`, and the Linux `timeout` is replaced by the
  time limit of `procShell`.  Command lines written for `sh` (quotes, `&&`, `>/dev/null`) need a Windows form.
* **File modes and owners** do not exist: `chmod`/`chown` calls do nothing, the stat mode is made up from the read-only flag.  Symbolic links are not made; hard links need NTFS.
* **Console:** `MKFdIO` switches the console to VT input/output and code page 437; `mkcat` shows CP437 as it is.  Free Vision tools use FPC's own console driver
  (`MKKbd` is the Unix driver and does nothing on Windows).
* **Window size:** there is no SIGWINCH; `mkconnect` and `mkbbsssh` look at the size on each loop.
* **Waiting on the keyboard and a socket together** polls in slices of 5 ms.

## Untested on a real Windows (please report what you find)

* console raw mode, CP437 and the VT sequences; the Free Vision screens; `mkcat` output; `mkconnect` keys
* ConPTY data path (wine does not give a pseudo console); the Unix-domain sockets (wine has none: `mkmon`, the mailer control socket, snoop, the API's mailer calls)
* a socket handed from `mklisten` to `mk` as a child's standard handles: on wine it is not a Winsock socket in the child (handled by the "opaque" path of `MKFdIO`, a
  reader thread with overlapped I/O); on real Windows the normal path should apply, neither is proven
* process start-up and stopping: the job object, the mailer's soft stop (works only with a shared console), exit status of children
* long paths, case, reserved names (`CON`, `NUL`) and the `\` / `/` handling of names that come from the configuration or from callers
* the full test suite (`build.sh` is Linux only; most tests start Linux tools and shell scripts)

## Rules for new code

1. File and folder work through `MKFile` (`mf...`); descriptors through `MKFdIO`; sockets through `MKSock`; programs through `MKSpawn`/`MKProc`.
2. No `BaseUnix`, `Unix`, `Termio`, `Sockets`-with-`fp...`, `fpSystem`, `fpFork`, `fpKill` outside the portable units, unless the whole thing is under `{$IFDEF UNIX}` with a
   Windows alternative or a clear "not available" answer.
3. Build the shell command text with `procShellQuote`, `procShellCd`, `procShellNull`; do not write `'...'` quotes or `/dev/null` into command lines.
4. Run `tools/wincheck.sh` before a commit that touches a unit; a new program is picked up by it automatically.
5. Say in the commit or in this file what is not tested on Windows.
