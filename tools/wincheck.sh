#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# wincheck.sh - cross-compiles the units that are already ported to Windows (MKFile, MKPlat, MKFileWin) for win64, so a change that breaks them is seen on Linux.
# Needs the Free Pascal run-time library built for win64 (a fpcupdeluxe cross install, or: make -C <fpcsrc>/rtl OS_TARGET=win64 CPU_TARGET=x86_64) and mingw binutils.
# usage: tools/wincheck.sh [dir of the win64 units]   (default: $MK_WIN64_UNITS; without any the check is skipped, exit 0)
U=${1:-$MK_WIN64_UNITS}
if [ -z "$U" ] || [ ! -f "$U/sysutils.ppu" ]; then echo "wincheck: skipped (no win64 units; set MK_WIN64_UNITS)"; exit 0; fi
cd "$(dirname "$0")/.." || exit 1
O=build/win/o
mkdir -p $O
fail=0
for u in MKFileWin MKPlat MKFile; do
  if ! fpc -Twin64 -Px86_64 -B -Fu"$U" -Fusrc -FU$O -XPx86_64-w64-mingw32- -vewn -s src/$u.pas > build/win/$u.log 2>&1; then echo "wincheck: $u FAILED"; grep -E "Error|Fatal" build/win/$u.log | head -5; fail=1; fi
  if grep -q "Warning" build/win/$u.log; then echo "wincheck: $u has warnings"; grep Warning build/win/$u.log | head -3; fi
done
[ $fail = 0 ] && echo "wincheck: MKFileWin MKPlat MKFile compile for win64"
if [ $fail = 0 ] && command -v wine > /dev/null 2>&1; then
  # run the file-call test as a Windows program (wine)
  mkdir -p build/win/t build/win/work
  if fpc -Twin64 -Px86_64 -B -Fu"$U" -Fusrc -FEbuild/win/t -FU$O -XPx86_64-w64-mingw32- -vew tests/winfiletest.pas > build/win/winfiletest.log 2>&1; then
    r=$(cd build/win/t && WINEDEBUG=-all timeout 300 wine winfiletest.exe ../work 2>&1 | tr -d '\r' | grep -E "^FAIL|^failures")
    echo "wincheck: winfiletest under wine: $r"
    case "$r" in *"failures: 0"*) ;; *) fail=1;; esac
  else echo "wincheck: winfiletest did not compile"; fail=1; fi
fi
exit $fail
