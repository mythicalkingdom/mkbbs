#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Cross-compile the programs of the Makefile (PROGRAMS) for 64 bit ARM Linux (aarch64: Raspberry Pi, ARM servers) on an x86-64 Linux machine.
#   tools/cross-arm64.sh        -> build/arm64/<program>;   make deb-arm64 (or ARCH=arm64 packaging/mkdeb.sh) packages them
# The same toolchain as the project mkbible: fpcupdeluxe's ppcrossa64 (FPCUP), binutils-aarch64-linux-gnu and libc6-dev-arm64-cross (apt).  The RTL and the FPC
# packages for aarch64-linux are built once into A64 (default ~/.local/share/fpc-a64linux, about 0.5 GB) and reused; delete that folder to rebuild it (after updating FPC).
# The interpreters of the menu commands (mkbasic, mkpascal, mklua: separate projects) are built in when they are found, as build.sh does (MKBASIC, MKPASCAL, MKLUA).
# mkbink (the binkp mailer, its own project) is cross-built by its own make arm64 (build/arm64/mkbink there), which make deb-arm64 runs through the install target.
# The programs are only compiled and linked here: run the tests on an ARM machine (build.sh tests the host build).
set -e
cd "$(dirname "$0")/.."
FPCUP=${FPCUP:-$HOME/fpcupdeluxe}
A64=${A64:-$HOME/.local/share/fpc-a64linux}
PPC=$FPCUP/fpc/bin/x86_64-linux/ppcrossa64
PFX=aarch64-linux-gnu-
[ -x "$PPC" ] || { echo "no cross compiler at $PPC (set FPCUP)" >&2; exit 1; }
command -v ${PFX}ld > /dev/null || { echo "apt install binutils-aarch64-linux-gnu" >&2; exit 1; }
[ -f /usr/aarch64-linux-gnu/lib/libc.so ] || [ -f /usr/aarch64-linux-gnu/lib/libc.so.6 ] || { echo "apt install libc6-dev-arm64-cross" >&2; exit 1; }
MKRTL="${MKRTL:-../mkrtl}"   # the base units (a separate project: next to this one, a git submodule in a release, or named by MKRTL)
if [ ! -f "$MKRTL/src/MKFile.pas" ]; then echo "MKFile.pas not found in $MKRTL/src (the project mkrtl: put it next to this one, run git submodule update --init, or set MKRTL)" >&2; exit 1; fi
HOSTREG="${MKHOSTREG:-../mkhostreg-fpc/src}"
[ -f "$HOSTREG/HostReg.pas" ] || { echo "HostReg.pas not found in $HOSTREG (set MKHOSTREG)" >&2; exit 1; }
if [ ! -d "$A64/fpcsrc/packages/regexpr/units/aarch64-linux" ]; then
  echo "== first run: building the RTL and the FPC packages for aarch64-linux into $A64" >&2
  mkdir -p "$A64"
  rsync -a --exclude tests --exclude utils --exclude compiler --exclude .git --exclude .svn "$FPCUP/fpcsrc/" "$A64/fpcsrc/"
  make -C "$A64/fpcsrc/rtl" all FPC="$PPC" OS_TARGET=linux CPU_TARGET=aarch64 BINUTILSPREFIX=$PFX > "$A64/rtl.log" 2>&1 \
    || { echo "the RTL failed, see $A64/rtl.log" >&2; exit 1; }
  # (the final 'ide' package fails to build; the others are all that is needed)
  (cd "$A64/fpcsrc" && PATH=$(dirname "$PPC"):$PATH make -C packages all FPC="$PPC" OS_TARGET=linux CPU_TARGET=aarch64 \
     BINUTILSPREFIX=$PFX OPT="-Fu$A64/fpcsrc/rtl/units/aarch64-linux" -j4 > "$A64/pkgs.log" 2>&1) || true
  [ -d "$A64/fpcsrc/packages/regexpr/units/aarch64-linux" ] || { echo "the packages failed, see $A64/pkgs.log" >&2; exit 1; }
fi
# the cross compiler's configuration: aarch64 units of the RTL and every package
{ echo "-Fu$A64/fpcsrc/rtl/units/aarch64-linux"
  ls -d "$A64"/fpcsrc/packages/*/units/aarch64-linux | sed 's/^/-Fu/'
  echo "-XP$PFX"; echo "-Fl/usr/aarch64-linux-gnu/lib"; } > "$A64/fpc.cfg"
export PPC_CONFIG_PATH=$A64
CROSS="$PPC -Tlinux -Paarch64 -O2 -XX -Xs -vew"
OUT=build/arm64
rm -rf $OUT build/arm64-units build/arm64-mk build/arm64-pascal build/arm64-lua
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
  $PPC -Tlinux -Paarch64 -XX -Xs -Mobjfpc -Sh -O2 -Cr -Ct -vewn -dMKLUA_NOTHREADS -Fubuild/arm64-units -Fu"$LUA_SRC" -Fu"$HOSTREG" -FUbuild/arm64-lua -FEbuild/arm64-lua "$LUA_SRC/mklua.pas" > build/arm64-lua/compile.log 2>&1 \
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
  case " $(echo $LIST | tr '\n' ' ' | sed 's/:[A-Za-z]*//g') " in *" $p "*) ;; *) echo "cross-arm64.sh: $p is in the Makefile but not in the list of this script" >&2; exit 1 ;; esac
done
n=0
for e in $LIST; do
  p=${e%%:*}; s=${e##*:}
  if [ $p = mk ]; then   # mk has the interpreters' flags: its own unit directory, so the other programs are not compiled with them
    $CROSS -B -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fisrc -Fu"$HOSTREG" $FLAGS -FUbuild/arm64-mk -FE$OUT -o$p src/$s.pas > $OUT/$p.log 2>&1 || { tail -8 $OUT/$p.log; echo "$p failed" >&2; exit 1; }
  else
    $CROSS -Fusrc -Fu"$MKRTL/src" -Fi"$MKRTL/src" -Fisrc -Fu"$HOSTREG" -FUbuild/arm64-units -FE$OUT -o$p src/$s.pas > $OUT/$p.log 2>&1 || { tail -8 $OUT/$p.log; echo "$p failed" >&2; exit 1; }
  fi
  rm -f $OUT/$p.log
  n=$((n + 1))
done
echo "build/arm64: $n programs for aarch64"
