#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A picture as a UTF-8 screen for the BBS (name.utf), made with chafa (https://hpjansson.github.io/chafa/).
#
#   img2utf.sh [-w columns] [-h rows] [-c colors] [-s symbols] picture > name.utf
#
#   -w, -h   size in characters (default 80 x 23: a screen with the prompt under it)
#   -c       colors: full (24 bit, default), 256, 16 or 8.  A caller whose terminal has fewer gets the nearest ones
#            (see MKBBS.md, "256 colours, truecolour and iCE"), so full is fine.
#   -s       the characters chafa may use (chafa --symbols): "block+border+space" by default (the block elements and the box
#            drawing ones, which a CP437 caller also has as near shades and half blocks); "braille" for fine detail,
#            "all" for everything
#
# The lines end with CR LF (a screen needs it: a bare LF only moves down), the colours are reset at the end of each line
# and at the end of the screen.  Check the result with  mkcat name.utf  on your terminal.
w=80; h=23; c=full; s='block+border+space'
while getopts 'w:h:c:s:' o; do
  case $o in
    w) w=$OPTARG ;;
    h) h=$OPTARG ;;
    c) c=$OPTARG ;;
    s) s=$OPTARG ;;
    *) sed -n '5,8p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 3 ;;
  esac
done
shift $((OPTIND - 1))
if [ $# -ne 1 ] || [ ! -r "$1" ]; then
  echo "usage: img2utf.sh [-w columns] [-h rows] [-c colors] [-s symbols] picture > name.utf" >&2
  exit 3
fi
if ! command -v chafa >/dev/null 2>&1; then
  echo "img2utf.sh: chafa is not installed (apt install chafa)" >&2
  exit 1
fi
chafa -f symbols --animate off -s "${w}x${h}" -c "$c" --symbols "$s" "$1" | sed 's/\r$//; s/\x1b\[?25[lh]//g; s/$/\x1b[0m\r/'
