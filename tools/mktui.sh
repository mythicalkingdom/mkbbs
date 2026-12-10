# SPDX-License-Identifier: GPL-3.0-or-later
# mktui.sh - sourced by the build scripts (run from the top of mk-fpc): sets MKTUI to the text user interface library (units Tui*).
# Order: $MKTUI, a sibling checkout ../mktui (development), the git submodule ./mktui (a clone of mk-fpc: git submodule update --init).
# mktui builds on mkrtl: source tools/mkrtl.sh as well.
if [ -z "$MKTUI" ]; then
  if [ -f ../mktui/src/TuiCell.pas ]; then MKTUI=../mktui
  else MKTUI=mktui; fi
fi
if [ ! -f "$MKTUI/src/TuiCell.pas" ]; then echo "TuiCell.pas not found in $MKTUI/src (the project mktui: run git submodule update --init, put it next to this one, or set MKTUI)" >&2; exit 1; fi
export MKTUI
