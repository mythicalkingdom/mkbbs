#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes src/MKFoldTab.Inc: for a character that CP437 has not, the CP437 character that comes nearest (a .utf screen shown to a caller whose terminal is CP437).
Box drawing: by the arms of the character (heavy and rounded become light, a mix becomes single or double); blocks, sextants, octants and Braille: by how much of
each quarter of the cell is filled (a space, a shade, a half block or the full block); accented letters: the letter without its accent; punctuation and a few symbols
by hand.  A character that is not in the table is shown as ?  (MKFold.pas).   usage: gen-fold-table.py > ../mkrtl/src/MKFoldTab.Inc   (the table is a unit of mkrtl, the generator stays here: it reads web/mkterm)
Needs the glyph tables of MKTerm (web/mkterm/js/glyph-tables.js: sextants and octants, Unicode 16) and Python's unicodedata (Unicode 15.1 or later)."""
import os, re, sys, unicodedata

here = os.path.dirname(os.path.abspath(__file__))
UNI = [0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7, 0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5, 0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9,
       0x00FF, 0x00D6, 0x00DC, 0x00A2, 0x00A3, 0x00A5, 0x20A7, 0x0192, 0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA, 0x00BF, 0x2310, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
       0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556, 0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510, 0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F,
       0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567, 0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B, 0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
       0x03B1, 0x00DF, 0x0393, 0x03C0, 0x03A3, 0x03C3, 0x00B5, 0x03C4, 0x03A6, 0x0398, 0x03A9, 0x03B4, 0x221E, 0x03C6, 0x03B5, 0x2229, 0x2261, 0x00B1, 0x2265, 0x2264, 0x2320, 0x2321, 0x00F7, 0x2248,
       0x00B0, 0x2219, 0x00B7, 0x221A, 0x207F, 0x00B2, 0x25A0, 0x00A0]
CP = {u: 128 + i for i, u in enumerate(UNI)}         # CP437 characters from 128 on, by Unicode
table = {}


def put(u, ch):
    if u in CP or u < 128:
        return
    table[u] = ch if isinstance(ch, int) else ord(ch)


# ---- blocks: the filled part of the four quarters (top left, top right, bottom left, bottom right), 0..1
CAND = {32: (0, 0, 0, 0), 176: (.25,) * 4, 177: (.5,) * 4, 178: (.75,) * 4, 219: (1, 1, 1, 1), 223: (1, 1, 0, 0), 220: (0, 0, 1, 1), 221: (1, 0, 1, 0), 222: (0, 1, 0, 1)}


def nearest(q):
    best, bd = 32, 9
    for ch, c in CAND.items():
        d = sum((a - b) ** 2 for a, b in zip(q, c)) + (0.001 if ch in (176, 177, 178) else 0)
        if d < bd - 1e-9:
            best, bd = ch, d
    return best


def quarters(cols, rows, cells, weight=1.0):
    """cells: set of (col, row) of a cols x rows grid, each filled by weight."""
    q = [0.0] * 4
    for (c, r) in cells:
        for qi in range(4):
            qc, qr = qi % 2, qi // 2
            ox = max(0, min((c + 1) / cols, (qc + 1) / 2) - max(c / cols, qc / 2))
            oy = max(0, min((r + 1) / rows, (qr + 1) / 2) - max(r / rows, qr / 2))
            q[qi] += ox * oy * weight * 4          # the fraction of the quarter (a quarter is 1/4 of the cell)
    return tuple(min(1.0, x) for x in q)


for u in range(0x2580, 0x25A0):
    name = unicodedata.name(chr(u))
    if 'SHADE' in name:
        continue
    m = re.match(r'(LOWER|LEFT) (ONE|TWO|THREE|FOUR|FIVE|SIX|SEVEN) (EIGHTH|EIGHTHS) BLOCK', name)
    n8 = {'ONE': 1, 'TWO': 2, 'THREE': 3, 'FOUR': 4, 'FIVE': 5, 'SIX': 6, 'SEVEN': 7}
    if m:
        k = n8[m.group(2)]
        cells = {(c, r) for c in range(8) for r in range(8) if (r >= 8 - k if m.group(1) == 'LOWER' else c < k)}
    elif name in ('UPPER ONE EIGHTH BLOCK', 'RIGHT ONE EIGHTH BLOCK'):
        cells = {(c, r) for c in range(8) for r in range(8) if (r < 1 if name.startswith('UPPER') else c >= 7)}
    elif name.startswith('QUADRANT'):
        cells = set()
        for part in name[len('QUADRANT '):].split(' AND '):
            r = 0 if 'UPPER' in part else 1
            c = 0 if 'LEFT' in part else 1
            cells |= {(c * 4 + i, r * 4 + j) for i in range(4) for j in range(4)}
    else:
        continue                                   # the halves and the full block are CP437
    put(u, nearest(quarters(8, 8, cells)))

js = open(os.path.join(here, '..', 'web', 'mkterm', 'js', 'glyph-tables.js')).read()


def masks(name):
    body = re.search(name + r' = Object\.freeze\(\[(.*?)\]\)', js, re.S).group(1)
    body = re.sub(r'//.*', '', body)
    return [int(x, 16) for x in re.findall(r'0x[0-9A-Fa-f]+', body)]


for i, mk in enumerate(masks('SEXTANT_MASKS')):
    put(0x1FB00 + i, nearest(quarters(2, 3, {((b % 2), b // 2) for b in range(6) if mk >> b & 1})))
for i, mk in enumerate(masks('OCTANT_MASKS')):
    put(0x1CD00 + i, nearest(quarters(2, 4, {((b % 2), b // 2) for b in range(8) if mk >> b & 1})))
# blocks of a quarter or three quarters that are neither in the sextant nor the octant tables (columns c0..c1, rows r0..r1 of 8 x 8)
for u, (c0, c1, r0, r1) in {0x2582: (0, 8, 6, 8), 0x2586: (0, 8, 2, 8), 0x1FB82: (0, 8, 0, 2), 0x1FB85: (0, 8, 0, 6), 0x1FBE6: (0, 4, 2, 6), 0x1FBE7: (4, 8, 2, 6),
                            0x1CEA8: (0, 4, 0, 2), 0x1CEAB: (4, 8, 0, 2), 0x1CEA3: (0, 4, 6, 8), 0x1CEA0: (4, 8, 6, 8)}.items():
    put(u, nearest(quarters(8, 8, {(c, r) for c in range(c0, c1) for r in range(r0, r1)})))
DOT = {0: (0, 0), 1: (0, 1), 2: (0, 2), 3: (1, 0), 4: (1, 1), 5: (1, 2), 6: (0, 3), 7: (1, 3)}
for u in range(0x2800, 0x2900):
    put(u, nearest(quarters(2, 4, {DOT[b] for b in range(8) if (u - 0x2800) >> b & 1}, 0.5)))

# ---- box drawing: the arms of each character
DIRS = {'UP': 'U', 'DOWN': 'D', 'LEFT': 'L', 'RIGHT': 'R'}


def arms(name):
    """{'U': 'S'|'D', ...} of 'BOX DRAWINGS ...' (heavy and light count as single), or None for dashes, arcs, diagonals"""
    n = name[len('BOX DRAWINGS '):]
    segs = n.split(' AND ')
    styles = []
    for s in segs:
        w = s.split()
        st = 'D' if 'DOUBLE' in w else ('S' if ('SINGLE' in w or 'LIGHT' in w or 'HEAVY' in w) else None)
        styles.append(st)
    first = next((s for s in styles if s), 'S')
    out = {}
    for s, st in zip(segs, styles):
        for w in s.split():
            for d in (DIRS.get(w) or ('UD' if w == 'VERTICAL' else 'LR' if w == 'HORIZONTAL' else '')):
                out[d] = st or first
    return out


cp437_box = {}
for u in UNI:
    if 0x2500 <= u <= 0x257F:
        cp437_box[tuple(sorted(arms(unicodedata.name(chr(u))).items()))] = CP[u]
for u in range(0x2500, 0x2580):
    if u in CP:
        continue
    name = unicodedata.name(chr(u))
    if 'DASH' in name:
        put(u, 196 if 'HORIZONTAL' in name else 179)
        continue
    if 'DIAGONAL' in name:
        put(u, 'X' if 'CROSS' in name else ('/' if name.endswith('UPPER RIGHT TO LOWER LEFT') else '\\'))
        continue
    a = arms(name)
    if 'ARC' in name:
        a = {d: 'S' for d in a}
    key = tuple(sorted(a.items()))
    ch = cp437_box.get(key)
    if ch is None:
        single = tuple(sorted((d, 'S') for d in a))
        double = tuple(sorted((d, 'D') for d in a))
        ch = cp437_box.get(single) or cp437_box.get(double)
    if ch is None:
        horiz = any(d in a for d in 'LR')
        vert = any(d in a for d in 'UD')
        dbl = 'D' in a.values()
        ch = (205 if dbl else 196) if horiz and not vert else ((186 if dbl else 179) if vert and not horiz else 197)
    put(u, ch)

# ---- letters without the accent
for u in list(range(0x00C0, 0x0250)) + list(range(0x1E00, 0x1F00)):
    if u in CP or u < 128:
        continue
    base = unicodedata.normalize('NFD', chr(u))[0]
    if base.isascii() and base.isalpha():
        put(u, base)
for u, ch in {0x00D8: 'O', 0x00F8: 'o', 0x0110: 'D', 0x0111: 'd', 0x0141: 'L', 0x0142: 'l', 0x00D0: 'D', 0x00F0: 'd', 0x00DE: 'P', 0x00FE: 'p', 0x0152: 'O', 0x0153: 'o', 0x0131: 'i', 0x0126: 'H', 0x0127: 'h'}.items():
    put(u, ch)
# ---- punctuation and symbols by hand
for chars, ch in (('‘’‚′ʼ´', "'"), ('“”„″¨', '"'), ('‐‑‒–—―−⁃', '-'), ('…', '.'),
                  ('•‣◦‧', 249), ('€', 'E'), ('™', 'T'), ('©', 'c'), ('®', 'R'), ('×', 'x'), ('←', '<'), ('→', '>'), ('↑', '^'), ('↓', 'v'),
                  ('↔', '-'), ('↕', '|'), ('▲△▴', '^'), ('►▶▷▸', '>'), ('▼▽▾', 'v'), ('◄◀◁◂', '<'),
                  ('▪▫□◼◻◾◽', 254), ('●◉⚫○◯◌', 'o'), ('◆◇♦♢★☆✶✦', '*'),
                  ('✓✔', 'v'), ('✗✘', 'x'), ('♥♡', 'v'), ('♪♫♬', 'n'), ('      　', ' '),
                  (' ­', ' '), ('⁄', '/'), ('∕', '/'), ('∖', '\\'), ('¸', ','), ('ˆ', '^'), ('˜', '~'), ('¦', '|'), ('‖', '|'), ('¶', 20), ('§', 21)):
    for c in chars:
        put(ord(c), ch)
table.pop(0xAD, None)
out = sorted(table.items())
print('{ GENERATED by tools/gen-fold-table.py: do not edit.  The CP437 character nearest to a Unicode character that CP437 has not (MKFold.pas). }')
print('Const')
print('  FoldCount = %d;' % len(out))
print('  FoldCp: Array[0..%d] Of LongInt = (' % (len(out) - 1))
print(',\n'.join('    ' + ', '.join('$%X' % u for u, _ in out[i:i + 8]) for i in range(0, len(out), 8)))
print('  );')
print('  FoldCh: Array[0..%d] Of Byte = (' % (len(out) - 1))
print(',\n'.join('    ' + ', '.join(str(c) for _, c in out[i:i + 16]) for i in range(0, len(out), 16)))
print('  );')
