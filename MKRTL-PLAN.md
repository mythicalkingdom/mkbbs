# MKRTL: the base units as a project of their own

Decided 2026-12-10: the base units (strings, files, platform, sockets, JSON helpers, terminal charset and colour) move out of `mk-fpc/src` into a project `mkrtl` (`/home/mmay/mkrtl`) that `mk-fpc`,
`mkbink`, `mklua`, `mkedit` and the new `mktui` all build against, so that there is one source and no copies to keep in sync.  The user said copying between projects is allowed, but the worry is
copies that drift; this plan is the way not to have them.  `MKRTL-MAP.md` (made by `tools/depmap.py`) is the data behind it.

## What the map shows

* 270 units, 175 000 lines.  The seed list below uses **nothing outside itself** (`tools/depmap.py --check` passes; `build.sh` now runs it, so the layering cannot regress while the move is prepared):

  | wave 1 (seed) | lines | note |
  |---|---|---|
  | MKString 794, MKPlat 330, MKDos 98, MKFileWin 231 | leaves | used by 150 / 51 / 27 / 1 units |
  | MKFile 1744 | uses MKFileWin, MKPlat, MKString | used by 155 units; the `mf...` calls, the Windows port, `tests/filecalls.py` |
  | MKFFile 335, MKSock 506 | use MKFile | sockets (Unix and Winsock) |
  | MKJsonSafe 143 | leaf | the only JSON helper unit; the other JSON code is in `MKCfgJs` (the bbsconfig.json format: BBS-specific, stays) and in the API units that use `fpjson` directly |
  | MKCp437 131, MKFold 126 (+ `MKFoldTab.Inc`, `tools/gen-fold-table.py`), MKSgr 162, MKExtColor 344 | use MKString / MKCp437 | terminal charset and colour: used by the BBS side and by the UI |
  | `MKB.Def` | | the compiler switches every unit includes |

* **Wave 2 candidates** (leaves or near leaves, small, general): `Crc16`, `Crc32`, `MKFdIO` (870, fd and pipe I/O, used by 28), `MKSignal`, `MKSdNotify`, `MKTlsLib` (loads OpenSSL on demand), `MKLogHook` (lets low
  level units log without using the log unit: it belongs next to the units that need it).  `MKComAbs` (the comm session object, used by 40) is general too but is the BBS's
  line to the caller: decide when wave 1 is done.  `MKEvent`, `MKPipe`, `MKPromptEsc`, `MKReadO` are BBS features: they stay.
* **Not movable** (they sit above the config and message layers): everything from layer 3 up in the map; the cycles in the map (MKCmd, MKCodes, MKLogOn, MKMiscB, MKOffExt, MKOfflin, MKQuest) are all in the BBS part.
* **There are three text user interfaces in the tree**, and one more idea: Free Vision (mkconfig, mkmenu, mkusered, mkdraw, mkqwkcfg: `MKKbd`, `CfgForm`, `MKDrawCf` ...), the one copied from mkedit for
  mkconnect (`MKTuiCp`, `MKTuiKeys`, `MKTuiScr`, over the `Video` unit with CP437 cells) and the new `MKU8*` of mkdraw8.  `mktui` is meant to replace all three; `MKTuiKeys` / `MKTuiScr` are exactly the kind of
  copy this plan is meant to stop (mkedit has the master).
* The Pascal tests that use only wave 1 units: `foldtest`, `locktest`, `winfiletest` (and `tests/filecalls.py`): they move with it.

## How the others find it

1. Development: `mkrtl` is a sibling checkout, `-Fu../mkrtl/src` (the convention the siblings already use: `mkbink` and `mklua` use `../mk-fpc/src`, `mk-fpc` uses `../mkhostreg-fpc/src`).
2. Releases: a git submodule at a pinned commit (or a pinned tag in a `MKRTL.VERSION` file the build checks), so a clone of `mk-fpc` builds.  mkrtl exports a constant `MKRtlLevel`; a consumer's build fails with a clear message when it is older than it needs.
3. No vendored copies.

## Steps

1. (done) The map and the check.
2. Make `mkrtl` (a repository with `src/`, `tests/`, `tools/` of the wave 1 units, their include files and tests); keep the history with `git subtree split` / `git filter-repo`.
3. In `mk-fpc`, **one commit** that deletes the moved units and adds `-Fu../mkrtl/src` everywhere: `build.sh`, `Makefile`, `tools/winfpc.sh`, `tools/wincheck.sh`, `tools/cross-arm64.sh`, `tools/mkwininstall.sh`,
   `packaging/*` (the Debian packages need only the binaries, but a source build needs the path).  Delete the stale `.ppu` / `.o` of the moved units from `build/` and `src/` (the compiler takes the first copy it finds).
4. A script `tools/check-consumers.sh` (in mkrtl) that builds mk-fpc, mkbink, mklua and mktui against the working copy of mkrtl; run it before every change to a wave 1 unit.
5. Run the full `build.sh` (about 11 minutes) on the branch before merging; the arm64 and Windows cross builds too.
6. Wave 2, then mktui on top.

## Decided (2026-12-10)

* **Releases pin mkrtl with a git submodule** (development still uses the sibling checkout path; the submodule is at `mk-fpc/mkrtl` or the sibling, to be settled when it is made: the build takes `MKRTL` from the environment, default `../mkrtl`, and the submodule makes that path exist).
* **The HTTP / TLS side goes into mkrtl too** (`MKTls`, `MKHttp`, `MKNet` with `MKSock` and `MKTlsLib`); they are layer 3 and up in the map, so their dependencies (check with `tools/depmap.py`) come along or are cut first.
* **The build helpers go with it:** `tools/winfpc.sh`, `tools/wincheck.sh`, `tools/cross-arm64.sh` and the toolchain notes of `WINDOWS.md`, since every project needs them.
* `MKComAbs` stays an open question for after wave 1.

## Status (2026-12-10): wave 1 is moved, on the branch `mkrtl` of mk-fpc (not merged)

* `/home/mmay/mkrtl` exists (own git repository, 27 commits of history kept with `git filter-branch`, no remote yet): the 12 seed units, `MKB.Def`, `MKFoldTab.Inc`, the tests `foldtest`, `locktest`, `winfiletest`, `tests/filecalls.py` (+ `tools/mfconv.py` it uses), `tools/winfpc.sh` (now generic: runs in the project that is built), `tests/run.sh`, `tools/check-consumers.sh`, README.
* mk-fpc (branch `mkrtl`): the moved files are deleted; `build.sh`, `tools/wincheck.sh`, `tools/cross-arm64.sh` take `MKRTL` (default `../mkrtl`; the build stops with a message when it is not there); `tools/winfpc.sh` is a shim to the one in mkrtl; `tools/depmap.py` reads both and its `--check` now tests that mkrtl uses nothing outside itself.
* Stayed in mk-fpc: `tools/gen-fold-table.py` (reads `web/mkterm`; writes into mkrtl), `tools/cross-arm64.sh` and `tools/wincheck.sh` (their program and unit lists are mk-fpc's; the toolchain set-up inside cross-arm64.sh is the part to split out next), the HTTP / TLS units (MKTls, MKHttp, MKNet: wave 2, they sit on layer 3 and have to be checked first).
* **GitHub and the submodule (done, same day):** https://github.com/mythicalkingdom/mkrtl (public, GPL-3.0); in mk-fpc it is the submodule `mkrtl` (pinned commit; a fresh clone needs `git clone --recurse-submodules` or `git submodule update --init`).  `tools/mkrtl.sh` (sourced by the build scripts) picks the units: `$MKRTL`, else a sibling `../mkrtl` (development: your edits are used), else the submodule `./mkrtl`.  To move the pin after a change in mkrtl: commit and push there, then `git add mkrtl` here.
* **Still to do:** `mklua` has **copies** of MKFile, MKFileWin, MKPlat, MKString, MKB.Def (its Makefile `refresh`): switch it to mkrtl and delete them; `mkbink` takes the MKMsg units from `../mk-fpc/src` and needs `-Fu` of mkrtl too (its Makefile); `mkedit` / `mkconnect` TUI copies (MKTuiCp, MKTuiKeys, MKTuiScr) go with mktui.

## Wave 2 (2026-12-10, branch `mkrtl-wave2` here and `wave2` in mkrtl, not pushed or merged)

* Moved: `MKTlsLib`, `MKNet`, `MKTls`, `MKFtp`, `MKHttp` and the tests `socktest`, `nettest` (now run by `mkrtl/tests/run.sh`, which `build.sh` calls).
* **`MKHttp` used `MKPwd`** only for the SHA-256 in it, and `MKPwd` (the BBS password hash block, which needs MKRCfgMK / MKCfgAbs) cannot move.  The hash code (SHA-256, HMAC, PBKDF2: 240 lines, no dependencies) is split out into **`MKSha256`** (mkrtl) with a test of the published vectors (`sha256test`); `MKPwd` keeps `RandomBytes` (it reads /dev/urandom: not Windows-ready, so it is not in mkrtl yet), `SameBytes` and the hash block.  `MKApiDupe`, `MKApiIdem`, `MKApiTok`, `MKConnCrypt`, `MKHttp` and `tests/pwdtest` now use `MKSha256`.
* The submodule pin of mk-fpc has not moved (the new mkrtl commit is not on GitHub yet; the sibling `../mkrtl` is used while it is there).
* Still wave 2 candidates (clean leaves): `MKFdIO`, `MKSignal`, `MKSdNotify`, `Crc16`, `Crc32`, `MKLogHook`; `MKComAbs` is open.

## The arm64 toolchain (2026-12-10, branch `arm64-toolchain` in mk-fpc and in mkrtl, not pushed)

* The toolchain part of `tools/cross-arm64.sh` (checks, the one-time RTL and package build into `A64`, `fpc.cfg`, `$CROSS`) is `mkrtl/tools/arm64-toolchain.sh` (sourced), and `mkrtl/tools/arm64-fpc.sh` runs the cross compiler for one command line (the arm64 counterpart of `winfpc.sh`).  `cross-arm64.sh` keeps mk-fpc's program list and the interpreters.
* `make arm64` of `mkbink` uses the `mkrtl` path (it had the same gap as its native build; the Makefile change there is not committed: it needs the mkrtl branch pushed first).
* Found on the way: the list check of `cross-arm64.sh` mangled `mkdraw8` (digits); fixed.  All 41 programs, `mkdraw8` for the first time, build for aarch64 (only linked, not run).

## Wave 3 (2026-12-10, branch `wave3` here and in mkrtl, not pushed or merged)

* Moved: `MKFdIO` (descriptors and terminal modes, Linux and Windows), `MKSignal` (stop and reload signals), `Crc16`, `Crc32`; new test `crctest` in mkrtl (check values of 123456789: CRC-32 CBF43926, CRC-16/XMODEM 31C3 with the two zero bytes of the Forsberg form).
* `fdtest` stays here (it uses `MKComFd`).
* **Decided to stay in mk-fpc (BBS code):** `MKLogHook` (writes to the BBS call log; set by mk), `MKComAbs` and its sessions (`MKComStd`, `MKComTelnet`, `MKComWS`, `MKComFd`, `MKComClient`, `MKPty`): no other project uses them; a small group of its own if a second project ever serves a terminal app over telnet / WebSocket.
* Left for later: `MKSdNotify` (systemd notify; only mklisten uses it).

