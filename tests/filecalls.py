#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""filecalls.py: every call that names a file or a folder (open, create, erase, rename, look for, list, change into) in src/ goes through MKFile (the mf... routines).
Finds the direct calls of the run-time library that are left; MKFile (which makes the calls) and MKPlat are the exceptions.
usage: filecalls.py [src dir]   exit 1 when there are some"""
import glob, os, re, sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, '..', 'tools'))
from mfconv import mask, PLAIN

src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, '..', 'src')
SKIP = ('mkfile.pas', 'mkplat.pas')
pat = re.compile(r'(?<![\w.])(' + '|'.join(PLAIN) + r'|getcurrentdir)(?=\s*(\(|;|\)|:=|$))|(?<![\w.])TFileStream\s*\.\s*Create|\.\s*(LoadFromFile|SaveToFile)\s*\(', re.I | re.M)
bad = 0
for fn in sorted(glob.glob(os.path.join(src, '*.pas'))):
    if os.path.basename(fn).lower() in SKIP:
        continue
    t = open(fn, encoding='latin-1').read()
    m = mask(t)
    for mt in pat.finditer(m):
        word = (mt.group(1) or '').lower()
        rest = m[mt.end():mt.end() + 1]
        if word and word != 'getcurrentdir' and not m[mt.end():].lstrip().startswith('('):
            continue                                  # a name that is used as a variable or a method, not a call
        ln = m.count('\n', 0, mt.start()) + 1
        print('%s:%d: %s' % (os.path.basename(fn), ln, t.split('\n')[ln - 1].strip()[:100]))
        bad += 1
print('direct file calls left: %d' % bad)
sys.exit(1 if bad else 0)
