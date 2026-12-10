#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# winfpc.sh - the win64 cross compiler with the flags of the Windows checks: the script itself is in mkrtl (the base units project), this one runs it from here
# usage: tools/winfpc.sh [fpc options] src/Unit.pas      needs MK_WIN64_UNITS (see wincheck.sh); mkrtl is ../mkrtl or $MKRTL
cd "$(dirname "$0")/.." || exit 1
exec "${MKRTL:-../mkrtl}/tools/winfpc.sh" "$@"
