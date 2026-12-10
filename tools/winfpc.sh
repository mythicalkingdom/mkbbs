#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# winfpc.sh - the win64 cross compiler with the flags of the Windows checks: the script itself is in mkrtl (the base units project), this one runs it from here
# usage: tools/winfpc.sh [fpc options] src/Unit.pas      needs MK_WIN64_UNITS (see wincheck.sh); mkrtl: see tools/mkrtl.sh
cd "$(dirname "$0")/.." || exit 1
. tools/mkrtl.sh || exit 1
. tools/mktui.sh || exit 1
exec "$MKRTL/tools/winfpc.sh" -Fu"$MKTUI/src" -Fi"$MKTUI/src" "$@"
