#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""mfconv.py - turns the direct file calls of the program units into the mf... routines of MKFile (the conversion of 2026-12-03; tests/filecalls.py uses its tables to keep them out).
usage: mfconv.py file.pas ...     (rewrites the files; prints what was changed and what was left)"""
import re, sys

PLAIN = {'assign': 'mfAssign', 'assignfile': 'mfAssign', 'reset': 'mfReset', 'rewrite': 'mfRewrite', 'append': 'mfAppend', 'erase': 'mfErase', 'rename': 'mfRename',
         'chdir': 'mfChDir', 'mkdir': 'mfMkDir', 'rmdir': 'mfRmDir', 'getdir': 'mfGetDir', 'fileexists': 'mfFileExists', 'directoryexists': 'mfDirExists',
         'deletefile': 'mfDeleteFile', 'renamefile': 'mfRenameFile', 'forcedirectories': 'mfForceDirs', 'expandfilename': 'mfExpand',
         'findfirst': 'mfFindFirst', 'findnext': 'mfFindNext', 'findclose': 'mfFindClose', 'fileopen': 'mfFileOpen',
         'fpopen': 'mfFpOpen', 'fpstat': 'mfFpStat', 'fplstat': 'mfFpLStat', 'fpunlink': 'mfFpUnlink', 'fprename': 'mfFpRename', 'fpaccess': 'mfFpAccess',
         'fpmkdir': 'mfFpMkDir', 'fprmdir': 'mfFpRmDir', 'fpchdir': 'mfFpChDir', 'fpchmod': 'mfFpChmod', 'fpsymlink': 'mfFpSymlink',
         'fpreadlink': 'mfFpReadLink', 'fpchown': 'mfFpChown', 'fputime': 'mfFpUtime', 'filesetdate': 'mfFileSetDate', 'setcurrentdir': 'mfSetCurrentDir'}


def mask(t):
    """the text with comments and strings blanked (same length), so that what is left is code"""
    out = list(t)
    i, n = 0, len(t)
    while i < n:
        c = t[i]
        if c == '{':
            j = t.find('}', i)
            j = n - 1 if j < 0 else j
            for k in range(i, j + 1):
                if out[k] != '\n': out[k] = ' '
            i = j + 1
        elif c == '(' and t.startswith('(*', i):
            j = t.find('*)', i + 2)
            j = n - 2 if j < 0 else j
            for k in range(i, j + 2):
                if out[k] != '\n': out[k] = ' '
            i = j + 2
        elif c == '/' and t.startswith('//', i):
            j = t.find('\n', i)
            j = n if j < 0 else j
            for k in range(i, j): out[k] = ' '
            i = j
        elif c == "'":
            j = i + 1
            while j < n:
                if t[j] == "'":
                    if j + 1 < n and t[j + 1] == "'":
                        j += 2
                        continue
                    break
                if t[j] == '\n': break
                j += 1
            for k in range(i + 1, min(j, n)): out[k] = ' '
            i = j + 1
        else:
            i += 1
    return ''.join(out)


def balanced(m, i):
    """index of the ')' that closes the '(' at i (in the masked text)"""
    d = 0
    while i < len(m):
        if m[i] == '(': d += 1
        elif m[i] == ')':
            d -= 1
            if d == 0: return i
        i += 1
    return -1


def receiver_start(m, dot):
    """start of the expression in front of the '.' at dot"""
    i = dot
    while i > 0:
        c = m[i - 1]
        if c.isalnum() or c in '_.^':
            i -= 1
        elif c == ']':
            d = 0
            while i > 0:
                i -= 1
                if m[i] == ']': d += 1
                elif m[i] == '[':
                    d -= 1
                    if d == 0: break
        else:
            break
    return i


def convert(text):
    m = mask(text)
    edits = []          # (start, end, new)
    notes = []
    for mt in re.finditer(r'(?<![\w.])(' + '|'.join(PLAIN) + r')(?=\s*\()', m, re.I):
        k = mt.group(1).lower()
        edits.append((mt.start(1), mt.end(1), PLAIN[k]))
    for mt in re.finditer(r'(?<![\w.])TFileStream\s*\.\s*Create(?=\s*\()', m, re.I):
        edits.append((mt.start(), mt.end(), 'mfOpenStream'))
    for mt in re.finditer(r'\.\s*(LoadFromFile|SaveToFile)\s*\(', m, re.I):
        op = 'mfLoadList' if mt.group(1).lower() == 'loadfromfile' else 'mfSaveList'
        dot = mt.start()
        rs = receiver_start(m, dot)
        po = mt.end() - 1
        pc = balanced(m, po)
        if pc < 0 or rs == dot:
            notes.append('left: %s' % text[rs:mt.end()])
            continue
        recv = text[rs:dot]
        arg = text[po + 1:pc]
        edits.append((rs, pc + 1, '%s(%s, %s)' % (op, recv, arg)))
    # edits must not overlap (a nested conversion inside an argument of a list call): apply the outer ones, rerun for the rest
    edits.sort()
    keep, last = [], -1
    for e in edits:
        if e[0] >= last:
            keep.append(e)
            last = e[1]
    for s, e, new in reversed(keep):
        text = text[:s] + new + text[e:]
    return text, len(keep), notes, len(edits) - len(keep)


if __name__ == '__main__':
    for fn in sys.argv[1:]:
        t = open(fn, encoding='latin-1', newline='').read()
        total = 0
        for _ in range(4):
            t, n, notes, skipped = convert(t)
            total += n
            for x in notes: print('  ', fn, x)
            if not skipped: break
        open(fn, 'w', encoding='latin-1', newline='').write(t)
        print('%-24s %3d changed' % (fn, total))
