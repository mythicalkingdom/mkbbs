#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# release.sh - build everything for a release on this machine and publish it on GitHub.
#   tools/release.sh -n                 dry run: the checks are only reported, everything is built, nothing is tagged or published
#   tools/release.sh -n --no-tests      the same without the full test run (./build.sh --build-only): to try the script itself; refused without -n
#   tools/release.sh                    the checks (they stop it), the full ./build.sh, the packages and the installer, then the tag v<VERSION>, the push of the tag and the GitHub release
# VERSION is the one in src/MKGlobT.pas (BbsVersionNum, which BbsVersion and the tear line BbsTear are made of); the notes are releases/<VERSION>.md (write them and commit them first; they are the text of the release).
# Assets: the Debian packages mkbbs, mkdraw and mkconnect for amd64 and arm64, and the Windows installer mkbbs-setup-<VERSION>.exe.
# Needs what the full build needs (see README.md and WINDOWS.md), ../mkbink (the mailer in the mkbbs package), the arm64 cross compiler (tools/cross-arm64.sh), the win64 units
# of the run-time library (MK_WIN64_UNITS, default ~/fpcupdeluxe/fpcsrc/rtl/units/x86_64-win64) and Inno Setup 6 or 7 in the default wine prefix (tools/mkwininstall.sh), and `gh` (logged in).
# About 15 minutes with the tests.  The log of each step is in build/release-*.log.
set -e
cd "$(dirname "$0")/.."
DRY=no; TESTS=yes
for a in "$@"; do
  case "$a" in
    -n) DRY=yes;;
    --no-tests) TESTS=no;;
    *) echo "usage: tools/release.sh [-n] [--no-tests]" >&2; exit 2;;
  esac
done
[ $TESTS = yes ] || [ $DRY = yes ] || { echo "--no-tests is only for a dry run (-n)" >&2; exit 2; }
problems=0
bad() { echo "release: $*" >&2; problems=$((problems + 1)); }

VERSION=$(sed -n "s/^ *BbsVersionNum = '\([0-9][0-9.]*\)'.*/\1/p" src/MKGlobT.pas)
[ -n "$VERSION" ] || { echo "release: no version in src/MKGlobT.pas" >&2; exit 1; }
TAG=v$VERSION
NOTES=releases/$VERSION.md
echo "== version $VERSION ($TAG)"

# the checks
[ -f "$NOTES" ] || bad "no release notes: write $NOTES (and commit it)"
tears=$(grep -l -- "--- MK Bbs v" src/*.pas | tr '\n' ' ')
[ "$tears" = "src/MKGlobT.pas " ] || bad "a tear line is written out in src/ besides MKGlobT (use BbsTear): $tears"
command -v gh > /dev/null || bad "the gh command is needed"
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || bad "not on main"
[ -z "$(git status --porcelain | grep -v '^??')" ] || bad "uncommitted changes: commit them first"
git fetch -q origin main --tags 2>/dev/null || bad "cannot reach origin"
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main 2>/dev/null)" ] || bad "main is not the same as origin/main: push (or pull) first"
if git rev-parse -q --verify "refs/tags/$TAG" > /dev/null; then bad "the tag $TAG exists: bump BbsVersionNum in src/MKGlobT.pas first"; fi
if git submodule status mkrtl 2>/dev/null | grep -q '^[-+U]'; then bad "the submodule mkrtl is not at the pinned commit (git submodule update --init)"; fi
if [ -d mkrtl/.git ] || [ -f mkrtl/.git ]; then
  git -C mkrtl fetch -q origin 2>/dev/null || true
  git -C mkrtl branch -r --contains "$(git -C mkrtl rev-parse HEAD)" 2>/dev/null | grep -q origin/main || bad "the pinned mkrtl commit is not on origin/main of mkrtl: push mkrtl first"
fi
[ -d ../mkbink ] || bad "../mkbink is missing (the mailer is in the mkbbs package)"
export MK_WIN64_UNITS=${MK_WIN64_UNITS:-$HOME/fpcupdeluxe/fpcsrc/rtl/units/x86_64-win64}
[ -f "$MK_WIN64_UNITS/sysutils.ppu" ] || bad "no win64 units in MK_WIN64_UNITS=$MK_WIN64_UNITS"
if [ $problems -gt 0 ]; then
  if [ $DRY = no ]; then echo "release: $problems problem(s): nothing was built" >&2; exit 1; fi
  echo "release: $problems problem(s) (a real release would stop here)" >&2
fi

mkdir -p build
if [ $TESTS = yes ]; then
  echo "== the full build and tests (build/release-build.log)"
  ./build.sh > build/release-build.log 2>&1 || { tail -20 build/release-build.log; echo "release: build.sh failed" >&2; exit 1; }
  # build.sh can end with 0 although a test failed: look at the output
  if grep -qE "^FAIL|failures: [1-9]|Fatal:|Error:" build/release-build.log; then
    grep -nE "^FAIL|failures: [1-9]|Fatal:|Error:" build/release-build.log | head -10
    echo "release: the full build has failures (build/release-build.log)" >&2; exit 1
  fi
else
  echo "== the programs only (build/release-build.log)"
  ./build.sh --build-only > build/release-build.log 2>&1 || { tail -20 build/release-build.log; exit 1; }
fi

# the packages come after the tests: tests/debtest.py removes the mkbbs and mkdraw packages in build/
echo "== the packages (build/release-deb.log)"
rm -f build/mkbbs_${VERSION}_*.deb build/mkdraw_${VERSION}_*.deb build/mkconnect_${VERSION}_*.deb build/mkbbs-setup-${VERSION}.exe
{ VERSION=$VERSION make deb deb-mkdraw deb-mkconnect && VERSION=$VERSION make deb-arm64; } > build/release-deb.log 2>&1 || { tail -20 build/release-deb.log; echo "release: the packages failed" >&2; exit 1; }
echo "== the Windows installer (build/release-win.log)"
VERSION=$VERSION tools/mkwininstall.sh > build/release-win.log 2>&1 || { tail -20 build/release-win.log; echo "release: the installer failed" >&2; exit 1; }
rm -f link[0-9]*.res

ASSETS="build/mkbbs_${VERSION}_amd64.deb build/mkbbs_${VERSION}_arm64.deb build/mkdraw_${VERSION}_amd64.deb build/mkdraw_${VERSION}_arm64.deb build/mkconnect_${VERSION}_amd64.deb build/mkconnect_${VERSION}_arm64.deb build/mkbbs-setup-${VERSION}.exe"
for f in $ASSETS; do [ -f "$f" ] || { echo "release: missing $f" >&2; exit 1; }; done
for f in build/*_${VERSION}_*.deb; do
  [ "$(dpkg-deb -f "$f" Version)" = "$VERSION" ] || { echo "release: $f has the wrong version" >&2; exit 1; }
done
ls -l $ASSETS

if [ $DRY = yes ]; then echo "dry run: nothing tagged or published"; exit 0; fi
git tag -a "$TAG" -m "Mythical Kingdom Bbs $VERSION"
git push origin "$TAG"
gh release create "$TAG" --target main --title "Mythical Kingdom Bbs $VERSION" --notes-file "$NOTES" $ASSETS
echo "published $TAG"
