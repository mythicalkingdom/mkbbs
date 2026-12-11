#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# wincheck.sh - cross-compiles the units that are already ported to Windows (MKFile, MKPlat, MKFileWin) for win64, so a change that breaks them is seen on Linux.
# Needs the Free Pascal run-time library built for win64 (a fpcupdeluxe cross install, or: make -C <fpcsrc>/rtl OS_TARGET=win64 CPU_TARGET=x86_64) and mingw binutils.
# usage: tools/wincheck.sh [dir of the win64 units]   (default: $MK_WIN64_UNITS; without any the check is skipped, exit 0)
U=${1:-$MK_WIN64_UNITS}
if [ -z "$U" ] || [ ! -f "$U/sysutils.ppu" ]; then echo "wincheck: skipped (no win64 units; set MK_WIN64_UNITS)"; exit 0; fi
cd "$(dirname "$0")/.." || exit 1
. tools/mkrtl.sh || exit 1
# the packages of the FPC source tree that the ported units use (Sockets for Windows, ...): the source tree is three folders above the units
SRC=$(cd "$U/../../.." 2>/dev/null && pwd)
PK="-Fu$SRC/packages/rtl-extra/src/win -Fu$SRC/packages/rtl-extra/src/inc -Fi$SRC/packages/rtl-extra/src/win -Fi$SRC/packages/rtl-extra/src/inc -Fu$SRC/packages/winunits-base/src -Fu$SRC/packages/hash/src -Fu$SRC/packages/fcl-base/src -Fu$SRC/packages/openssl/src -Fu$SRC/packages/fcl-process/src -Fu$SRC/packages/fcl-process/src/win -Fi$SRC/packages/fcl-process/src -Fi$SRC/packages/fcl-process/src/win"
O=build/win/o
mkdir -p $O
fail=0
for u in MKFileWin MKPlat MKFile MKSock MKNet MKFdIO MKComFd MKComStd MKComTelnet MKComWS MKTls MKSess MKComClient MKProc MKPty MKHubExec MKSandbox MKSpawn MKSignal MKSdNotify; do
  f=src/$u.pas; [ -f "$f" ] || f="$MKRTL/src/$u.pas"
  if ! fpc -Twin64 -Px86_64 -B -Fu"$U" $PK -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -FU$O -XPx86_64-w64-mingw32- -vewn -s $f > build/win/$u.log 2>&1; then echo "wincheck: $u FAILED"; grep -E "Error|Fatal" build/win/$u.log | head -5; fail=1; fi
  if grep "Warning" build/win/$u.log | grep -v -e ShortNetToHost -e "base64.pp" -e "process.inc" -e "processbody.inc" | grep -q .; then echo "wincheck: $u has warnings"; grep Warning build/win/$u.log | grep -v -e ShortNetToHost -e "base64.pp" -e "process.inc" -e "processbody.inc" | head -3; fi   # (ShortNetToHost: a warning inside the FPC package)
done
[ $fail = 0 ] && echo "wincheck: MKFileWin MKPlat MKFile MKSock MKNet MKFdIO MKComFd MKComStd MKComTelnet MKComWS MKTls MKSess MKComClient MKProc MKPty MKHubExec MKSandbox MKSpawn MKSignal MKSdNotify compile for win64"
if [ $fail = 0 ] && command -v wine > /dev/null 2>&1; then
  # run the file-call test as a Windows program (wine)
  mkdir -p build/win/t build/win/work
  if fpc -Twin64 -Px86_64 -B -Fu"$U" $PK -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -FEbuild/win/t -FU$O -XPx86_64-w64-mingw32- -vew "$MKRTL/tests/winfiletest.pas" > build/win/winfiletest.log 2>&1; then
    r=$(cd build/win/t && WINEDEBUG=-all timeout 300 wine winfiletest.exe ../work 2>&1 | tr -d '\r' | grep -E "^FAIL|^failures")
    echo "wincheck: winfiletest under wine: $r"
    case "$r" in *"failures: 0"*) ;; *) fail=1;; esac
  else echo "wincheck: winfiletest did not compile"; fail=1; fi
fi
if [ $fail = 0 ] && command -v wine > /dev/null 2>&1; then
  if fpc -Twin64 -Px86_64 -B -Fu"$U" $PK -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -FEbuild/win/t -FU$O -XPx86_64-w64-mingw32- -vew "$MKRTL/tests/socktest.pas" > build/win/socktest.log 2>&1; then
    r=$(cd build/win/t && WINEDEBUG=-all timeout 300 wine socktest.exe ../work 2>&1 | tr -d '\r' | grep -E "^FAIL|^skip|^failures")
    echo "wincheck: socktest under wine: $r" | tr '\n' ' '; echo
    case "$r" in *"failures: 0"*) ;; *) fail=1;; esac
  else echo "wincheck: socktest did not compile"; fail=1; fi
fi
if [ $fail = 0 ] && command -v wine > /dev/null 2>&1; then
  if fpc -Twin64 -Px86_64 -B -Fu"$U" $PK -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -FEbuild/win/t -FU$O -XPx86_64-w64-mingw32- -vew tests/fdtest.pas > build/win/fdtest.log 2>&1; then
    r=$(cd build/win/t && WINEDEBUG=-all timeout 300 wine fdtest.exe 2>&1 | tr -d '\r' | grep -E "^FAIL|^failures")
    echo "wincheck: fdtest under wine: $r" | tr '\n' ' '; echo
    case "$r" in *"failures: 0"*) ;; *) fail=1;; esac
  else echo "wincheck: fdtest did not compile"; fail=1; fi
fi
if [ $fail = 0 ] && command -v wine > /dev/null 2>&1; then
  if fpc -Twin64 -Px86_64 -B -Fu"$U" $PK -Fu$SRC/packages/fcl-process/src -Fu$SRC/packages/fcl-process/src/win -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -FEbuild/win/t -FU$O -XPx86_64-w64-mingw32- -vew tests/proctest.pas > build/win/proctest.log 2>&1; then
    r=$(cd build/win/t && WINEDEBUG=-all timeout 300 wine proctest.exe 2>&1 | tr -d '\r' | grep -E "^FAIL|^skip|^failures")
    echo "wincheck: proctest under wine: $r" | tr '\n' ' '; echo
    case "$r" in *"failures: 0"*) ;; *) fail=1;; esac
  else echo "wincheck: proctest did not compile"; fail=1; fi
fi
if [ $fail = 0 ] && command -v wine > /dev/null 2>&1; then
  if MK_WIN64_UNITS="$U" tools/winfpc.sh -B -FEbuild/win/t -vew tests/spawntest.pas > build/win/spawntest.log 2>&1; then
    r=$(cd build/win/t && WINEDEBUG=-all timeout 300 wine spawntest.exe 2>&1 | tr -d '\r' | grep -E "^FAIL|^skip|^failures")
    echo "wincheck: spawntest under wine: $r" | tr '\n' ' '; echo
    case "$r" in *"failures: 0"*) ;; *) fail=1;; esac
  else echo "wincheck: spawntest did not compile"; grep -E "Error|Fatal" build/win/spawntest.log | head -3; fail=1; fi
fi
# the whole of mk (MK.pas and every unit it uses) for win64: it must compile; linking is not tried (-s)
HOSTREG="${MKHOSTREG:-../mkhostreg-fpc/src}"
if [ $fail = 0 ]; then
  if fpc -Twin64 -Px86_64 -Fu"$U" $PK -Fu$SRC/packages/fcl-json/src -Fu$SRC/packages/rtl-objpas/src/inc -Fu$SRC/packages/rtl-objpas/src/win -Fi$SRC/packages/fcl-json/src -Fi$SRC/packages/rtl-objpas/src/win -Fi$SRC/packages/rtl-objpas/src/inc -Fu$SRC/packages/fcl-process/src -Fu$SRC/packages/fcl-process/src/win -Fi$SRC/packages/fcl-process/src -Fi$SRC/packages/fcl-process/src/win -Fu"$HOSTREG" -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -FU$O -XPx86_64-w64-mingw32- -vewn -s src/MK.pas > build/win/mk.log 2>&1; then
    echo "wincheck: MK.pas and all its units compile for win64"
  else echo "wincheck: MK.pas FAILED for win64"; grep -E "Error|Fatal" build/win/mk.log | head -5; fail=1; fi
fi
# mk with the Lua interpreter built in (../mklua, without threads): the same units, and the MKLua units for win64
LUA="${MKLUA:-../mklua/src}"
if [ $fail = 0 ] && [ -f "$LUA/mklua.pas" ]; then
  if MK_WIN64_UNITS="$U" tools/winfpc.sh -vewn -s -dMKLUA -dMKLUA_NOTHREADS -Fu"$LUA" src/MK.pas > build/win/mklua.log 2>&1; then
    echo "wincheck: MK.pas with MKLua (no threads) compiles for win64"
  else echo "wincheck: MK.pas with MKLua FAILED for win64"; grep -E "Error|Fatal" build/win/mklua.log | head -5; fail=1; fi
fi
# every other program (a source that starts with "Program") for win64
if [ $fail = 0 ]; then
  n=0; bad=""
  for f in $(grep -il "^ *program " src/*.pas); do
    b=$(basename $f .pas)
    [ "$b" = MK ] && continue
    n=$((n+1))
    x=""
    case "$b" in MKConfig|MKUserEd|MKQwkCfg|MKMenu|MKDraw|MKRead) { mkdir -p build/win/o-tui; x="-dMKTUI -FUbuild/win/o-tui"; };; esac   # on mktui (step 6): its own unit folder, the other programs use the Free Vision units
    if ! MK_WIN64_UNITS="$U" tools/winfpc.sh -vewn -s $x $f > build/win/prog-$b.log 2>&1; then bad="$bad $b"; fi
  done
  if [ -z "$bad" ]; then echo "wincheck: all $n other programs compile for win64"
  else echo "wincheck: programs FAILED for win64:$bad"; for b in $bad; do grep -E "Error|Fatal" build/win/prog-$b.log | head -2; done; fail=1; fi
fi
exit $fail
