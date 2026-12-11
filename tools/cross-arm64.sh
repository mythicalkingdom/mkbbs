#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Cross-compile the programs of the Makefile (PROGRAMS) for 64 bit ARM Linux (aarch64: Raspberry Pi, ARM servers) on an x86-64 Linux machine.
#   tools/cross-arm64.sh        -> build/arm64/<program>;   make deb-arm64 (or ARCH=arm64 packaging/mkdeb.sh) packages them
# The toolchain (fpcupdeluxe's ppcrossa64, binutils-aarch64-linux-gnu and libc6-dev-arm64-cross from apt, the RTL and packages built once into A64) is set up by
# mkrtl/tools/arm64-toolchain.sh, which every project uses (FPCUP, A64: see there).
# The interpreters of the menu commands (mkbasic, mkpascal, mklua: separate projects) are built in when they are found, as build.sh does (MKBASIC, MKPASCAL, MKLUA).
# mkbink (the binkp mailer, its own project) is cross-built by its own make arm64 (build/arm64/mkbink there), which make deb-arm64 runs through the install target.
# The programs are only compiled and linked here: run the tests on an ARM machine (build.sh tests the host build).
set -e
cd "$(dirname "$0")/.."
. tools/mkrtl.sh || exit 1   # MKRTL: the base units (sibling ../mkrtl, the submodule mkrtl, or $MKRTL)
. tools/mktui.sh || exit 1   # MKTUI: the text user interface (sibling ../mktui, the submodule mktui, or $MKTUI)
. "$MKRTL/tools/arm64-toolchain.sh" || exit 1   # the cross compiler ($CROSS, $PPC, $A64 ...): in mkrtl, one for every project
HOSTREG="${MKHOSTREG:-../mkhostreg-fpc/src}"
[ -f "$HOSTREG/HostReg.pas" ] || { echo "HostReg.pas not found in $HOSTREG (set MKHOSTREG)" >&2; exit 1; }
OUT=build/arm64
rm -rf $OUT build/arm64-units build/arm64-tui build/arm64-mk build/arm64-pascal build/arm64-lua
mkdir -p $OUT build/arm64-units build/arm64-mk

# the interpreters, as build.sh: each compiled on its own with its own flags
FLAGS=""
BASIC_SRC="${MKBASIC:-../mkbasic-fpc/src}"
if [ -f "$BASIC_SRC/Basic.pas" ]; then FLAGS="$FLAGS -dMKBASIC -Fu$BASIC_SRC"; echo "BASIC interpreter: $BASIC_SRC"; fi
PASCAL_SRC="${MKPASCAL:-../mkpascal-fpc/src}"
if [ -f "$PASCAL_SRC/mkpascal.pas" ]; then
  mkdir -p build/arm64-pascal
  $PPC -Tlinux -Paarch64 -XX -Xs -Mobjfpc -Sh -O2 -vewn -Fu"$PASCAL_SRC" -Fu"$HOSTREG" -FUbuild/arm64-pascal -FEbuild/arm64-pascal "$PASCAL_SRC/mkpascal.pas" > build/arm64-pascal/compile.log 2>&1 \
    || { cat build/arm64-pascal/compile.log; exit 1; }
  FLAGS="$FLAGS -dMKPASCAL -Fubuild/arm64-pascal"; echo "Pascal interpreter: $PASCAL_SRC"
fi
LUA_SRC="${MKLUA:-../mklua/src}"
if [ -f "$LUA_SRC/mklua.pas" ]; then
  mkdir -p build/arm64-lua
  # the units of src/ that mklua uses are compiled for arm64 first (into build/arm64-units, as for the other programs)
  $CROSS -B -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fu"$HOSTREG" -FUbuild/arm64-units -FEbuild/arm64-units "$MKRTL/src/MKString.pas" > /dev/null 2>&1 || true
  $PPC -Tlinux -Paarch64 -XX -Xs -Mobjfpc -Sh -O2 -Cr -Ct -vewn -dMKLUA_NOTHREADS -Fubuild/arm64-units -Fu"$LUA_SRC" -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fu"$HOSTREG" -FUbuild/arm64-lua -FEbuild/arm64-lua "$LUA_SRC/mklua.pas" > build/arm64-lua/compile.log 2>&1 \
    || { cat build/arm64-lua/compile.log; exit 1; }
  FLAGS="$FLAGS -dMKLUA -dMKLUA_NOTHREADS -Fubuild/arm64-lua"; echo "Lua interpreter: $LUA_SRC"
fi

# program:source (the file in src/ without .pas)
LIST="mk:MK mklisten:MKListen mkmon:MKMon mkconfig:MKConfig mkread:MKRead mkmenu:MKMenu mkusered:MKUserEd mklc:MKLC mklistmsgarea:MKListMsgArea mknodelist:MKNodeList
mknodeidx:MKNodeIdx mkcfgcvt:MKCfgCvt mkbinkcfg:MKBinkCfg mklower:MKLower mktoss:MKToss mkhatch:MKHatch mkbbsssh:MKBbsSsh mkqwk:MKQwk mkqwkcfg:MKQwkCfg mkcat:MKCat
mkdraw:MKDraw mkdraw8:MKDraw8 mkpwconv:MKPwConv mkfreq:MKFreq mkevents:MKEvents mkbackup:MKBackup mkmaint:MKMaint mkstats:MKStatsRep mkuserpurge:MKUserPurge mkfilecheck:MKFileCheck
mkfilelist:MKAllFiles mkban:MKBan mkmcp:MKMcp mkuserpack:MKUserPack mkapi:MKApi mkapitoken:MKApiTokTool mksetup:MKSetup mkcheck:MKCheck mkmsgconv:MKMsgConv
mkchatctl:MKChatCtl mkconnect:MKConnect"
# every program of the Makefile must be in the list
for p in $(sed -n 's/^PROGRAMS = //p' Makefile); do
  case " $(echo $LIST | tr '\n' ' ' | sed 's/:[A-Za-z0-9]*//g') " in *" $p "*) ;; *) echo "cross-arm64.sh: $p is in the Makefile but not in the list of this script" >&2; exit 1 ;; esac
done
n=0
for e in $LIST; do
  p=${e%%:*}; s=${e##*:}
  if [ $p = mk ]; then   # mk has the interpreters' flags: its own unit directory, so the other programs are not compiled with them
    $CROSS -B -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fu"$MKTUI/src" -Fi"$MKTUI/src" -Fisrc -Fu"$HOSTREG" $FLAGS -FUbuild/arm64-mk -FE$OUT -o$p src/$s.pas > $OUT/$p.log 2>&1 || { tail -8 $OUT/$p.log; echo "$p failed" >&2; exit 1; }
  elif [ $p = mkconfig ] || [ $p = mkusered ] || [ $p = mkqwkcfg ] || [ $p = mkmenu ] || [ $p = mkdraw ] || [ $p = mkread ]; then   # on mktui (step 6): its own unit folder, the other programs use the Free Vision units
    mkdir -p build/arm64-tui
    $CROSS -dMKTUI -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fu"$MKTUI/src" -Fi"$MKTUI/src" -Fisrc -Fu"$HOSTREG" -FUbuild/arm64-tui -FE$OUT -o$p src/$s.pas > $OUT/$p.log 2>&1 || { tail -8 $OUT/$p.log; echo "$p failed" >&2; exit 1; }
  else
    $CROSS -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fu"$MKTUI/src" -Fi"$MKTUI/src" -Fisrc -Fu"$HOSTREG" -FUbuild/arm64-units -FE$OUT -o$p src/$s.pas > $OUT/$p.log 2>&1 || { tail -8 $OUT/$p.log; echo "$p failed" >&2; exit 1; }
  fi
  rm -f $OUT/$p.log
  n=$((n + 1))
done
echo "build/arm64: $n programs for aarch64"
