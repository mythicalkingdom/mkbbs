#!/usr/bin/env python3
"""Writes src/MKU8Line.Inc: the box drawing characters with their arms, for MKU8Line.
Arms are up, down, left, right, each 0 (none), 1 (light), 2 (heavy) or 3 (double); a character is
  cp, arms = up | down << 2 | left << 4 | right << 6
Dashed lines, arcs and diagonals are left out (the arcs are listed apart: U8LineArcs)."""
import unicodedata as u

STYLE = {'LIGHT': 1, 'SINGLE': 1, 'HEAVY': 2, 'DOUBLE': 3}
DIRS = {'UP': 'u', 'DOWN': 'd', 'LEFT': 'l', 'RIGHT': 'r', 'VERTICAL': 'ud', 'HORIZONTAL': 'lr'}


def arms(name):
    w = name[len('BOX DRAWINGS '):].split()
    if any(x in w for x in ('DASH', 'ARC', 'DIAGONAL', 'TRIPLE', 'QUADRUPLE')):
        return None
    out = {}
    if w[0] in STYLE:                      # LIGHT DOWN AND RIGHT: one style for all
        st = 0
        for x in w:                        # LIGHT LEFT AND HEAVY RIGHT: the style changes at each style word
            if x in STYLE:
                st = STYLE[x]
            else:
                for d in DIRS.get(x, ''):
                    out[d] = st
        return out
    group = ''
    for x in w:
        if x in DIRS:
            group += DIRS[x]
        elif x in STYLE:
            for d in group:
                out[d] = STYLE[x]
            group = ''
        elif x != 'AND':
            return None
    return None if group else out


rows = {}
for cp in range(0x2500, 0x2580):
    a = arms(u.name(chr(cp)))
    if a:
        v = a.get('u', 0) | a.get('d', 0) << 2 | a.get('l', 0) << 4 | a.get('r', 0) << 6
        assert v not in rows.values(), hex(cp)
        rows[cp] = v
print('{ made by tools/gen-u8-line.py from the Unicode names of the box drawing characters: do not edit }')
print('Const')
print('  U8LineCount = %d;' % len(rows))
print('  U8LineCp: Array[0..%d] Of LongInt = (' % (len(rows) - 1))
items = ['$%X' % c for c in rows]
for i in range(0, len(items), 10):
    print('    ' + ', '.join(items[i:i + 10]) + (',' if i + 10 < len(items) else ''))
print('  );')
print('  U8LineArms: Array[0..%d] Of Byte = (' % (len(rows) - 1))
items = ['%d' % v for v in rows.values()]
for i in range(0, len(items), 16):
    print('    ' + ', '.join(items[i:i + 16]) + (',' if i + 16 < len(items) else ''))
print('  );')
# arcs: down and right, down and left, up and left, up and right
print('  U8LineArcs: Array[0..3] Of LongInt = ($256D, $256E, $256F, $2570);')
