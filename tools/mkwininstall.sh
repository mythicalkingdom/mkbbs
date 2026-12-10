#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# mkwininstall.sh - build the Windows programs (win64) and the Inno Setup installer from them, on Linux, with wine
#
#   MK_WIN64_UNITS=.../rtl/units/x86_64-win64 tools/mkwininstall.sh [--no-build] [--no-setup]
#
#   needs: the win64 cross compiler (see WINDOWS.md), wine, and Inno Setup 6 installed in a wine prefix:
#     INNO_ISCC   the path of ISCC.exe as a Linux path   (default: the Inno Setup 6 or 7 in C:\Program Files of ~/.wine, else $INNO_PREFIX/drive_c/InnoSetup/ISCC.exe)
#     INNO_PREFIX the wine prefix of Inno Setup           (default: ~/.wine when it has Inno Setup, else $HOME/.wine-inno)
#   (install it:  WINEPREFIX=$HOME/.wine-inno wine innosetup-6.x.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART '/DIR=C:\InnoSetup'
#    the installer is on https://github.com/jrsoftware/issrc/releases)
#   VERSION     the version of the setup (default: 0.4+git<date>.<commit>)
#   output:     build/win/bin/*.exe  and  build/mkbbs-setup-<version>.exe
cd "$(dirname "$0")/.." || exit 1
BUILD=1; SETUP=1
for a in "$@"; do case "$a" in --no-build) BUILD=0;; --no-setup) SETUP=0;; esac; done
VERSION=${VERSION:-0.4+git$(date +%Y%m%d).$(git rev-parse --short HEAD 2>/dev/null || echo x)}
BIN=build/win/bin
# the programs of the Makefile, except mkbink (its own project) and mkdosdoor (DOS doors do not exist on Windows)
PROGRAMS=$(sed -n 's/^PROGRAMS = //p' Makefile)
if [ $BUILD = 1 ]; then
  [ -n "$MK_WIN64_UNITS" ] || { echo "mkwininstall: set MK_WIN64_UNITS (see WINDOWS.md)" >&2; exit 2; }
  mkdir -p $BIN
  fail=0
  for p in $PROGRAMS; do
    case $p in mkapitoken) f=mkapitoktool;; mkstats) f=mkstatsrep;; mkfilelist) f=mkallfiles;; *) f=$p;; esac   # programs whose source has another name
    src=$(ls src/ | grep -i "^$f\.pas$" | head -1)
    [ -n "$src" ] || { echo "mkwininstall: no source for $p"; fail=1; continue; }
    X=""
    # mk with the Lua interpreter (../mklua, no threads) when it is there
    if [ "$p" = mk ] && [ -f "${MKLUA:-../mklua/src}/mklua.pas" ]; then X="-dMKLUA -dMKLUA_NOTHREADS -Fu${MKLUA:-../mklua/src}"; fi
    if tools/winfpc.sh -vewn $X -o$BIN/$p.exe src/$src > build/win/inst-$p.log 2>&1; then :
    else echo "mkwininstall: $p FAILED (build/win/inst-$p.log)"; grep -E "Error|Fatal" build/win/inst-$p.log | head -3; fail=1; fi
  done
  [ $fail = 0 ] || exit 1
  echo "mkwininstall: $(ls $BIN/*.exe | wc -l) programs built in $BIN"
fi
[ $SETUP = 1 ] || exit 0
# Inno Setup: INNO_ISCC / INNO_PREFIX when given; else the one installed in the default wine prefix (C:\Program Files\Inno Setup 6 or 7, as the other projects find it); else the old private prefix
PREFIX=${INNO_PREFIX:-}
ISCC=${INNO_ISCC:-}
if [ -z "$ISCC" ] && [ -z "$PREFIX" ]; then
  ISCC=$(ls -d "$HOME"/.wine/drive_c/Program\ Files*/Inno\ Setup*/ISCC.exe 2>/dev/null | tail -1)
  [ -n "$ISCC" ] && PREFIX=$HOME/.wine
fi
PREFIX=${PREFIX:-$HOME/.wine-inno}
ISCC=${ISCC:-$PREFIX/drive_c/InnoSetup/ISCC.exe}
[ -f "$ISCC" ] || { echo "mkwininstall: ISCC.exe not found at $ISCC (see the top of this script)" >&2; exit 2; }
mkdir -p build
export WINEPREFIX=$PREFIX WINEDEBUG=-all
W() { winepath -w "$1"; }
SRCW=$(W "$(pwd)"); BINW=$(W "$(pwd)/$BIN"); OUTW=$(W "$(pwd)/build")
wine "$ISCC" /Qp "/DSrc=$SRCW" "/DBin=$BINW" "/DVersion=$VERSION" "/DOutDirX=$OUTW" "$(W "$(pwd)/packaging/windows/mkbbs.iss")" || exit 1
ls -l build/mkbbs-setup-*.exe
