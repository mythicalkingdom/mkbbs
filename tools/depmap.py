#!/usr/bin/env python3
"""Dependency map of the units of src/ (for the MKRTL split, see MKRTL-MAP.md).

  tools/depmap.py            the report (markdown) on standard output
  tools/depmap.py --check    only the layering check of the MKRTL seed list: exit 1 when a unit of the seed list uses a unit that is not in it

Reads the uses clauses of src/*.pas (interface and implementation, every {$IFDEF} branch counted), the {$I file} includes, and the units of the compiler that
mark a platform (BaseUnix, Unix, Windows ...).  Project units are the .pas files of src/."""
import os, re, sys

here = os.path.dirname(os.path.abspath(__file__))
src = os.path.join(here, '..', 'src')

# the seed list of MKRTL (the base project); an include file travels with the unit that includes it
SEED = ['MKString', 'MKPlat', 'MKDos', 'MKFile', 'MKFileWin', 'MKFFile', 'MKSock', 'MKJsonSafe', 'MKCp437', 'MKFold', 'MKSgr', 'MKExtColor']
PLATFORM = {'baseunix', 'unix', 'windows', 'winsock2', 'sockets', 'termio', 'linux', 'libc', 'ctypes', 'dos', 'crt', 'video', 'keyboard', 'mouse'}

# since the move the seed units are in mkrtl (a project of its own: ../mkrtl or $MKRTL); then the seed list is whatever is in its src/
rtl = os.environ.get('MKRTL') or next((d for d in (os.path.join(here, '..', '..', 'mkrtl'), os.path.join(here, '..', 'mkrtl')) if os.path.isdir(os.path.join(d, 'src'))), os.path.join(here, '..', 'mkrtl'))
rtlsrc = os.path.join(rtl, 'src')
if os.path.isdir(rtlsrc):
    SEED = sorted(f[:-4] for f in os.listdir(rtlsrc) if f.lower().endswith('.pas'))
dirs = {}
units = {}
for d in (src, rtlsrc):
    if os.path.isdir(d):
        for f in sorted(os.listdir(d)):
            if f.lower().endswith('.pas'):
                units[f[:-4].lower()] = f[:-4]
                dirs[f[:-4]] = d


def strip(t):
    t = re.sub(r'\(\*.*?\*\)', ' ', t, flags=re.S)
    out, i, n = [], 0, len(t)
    while i < n:                                   # braces comments, but keep the compiler directives {$I name}
        c = t[i]
        if c == '{':
            j = t.find('}', i)
            if j < 0:
                break
            body = t[i + 1:j]
            m = re.match(r'\$I\s+(\S+)', body, re.I)
            out.append(' @INC:%s ' % m.group(1) if m and not body.startswith('$I+') and not body.startswith('$I-') else ' ')
            i = j + 1
        elif c == "'":
            j = i + 1
            while j < n and t[j] != "'":
                j += 1
            i = j + 1
            out.append(' ')
        elif t[i:i + 2] == '//':
            j = t.find('\n', i)
            i = n if j < 0 else j
        else:
            out.append(c)
            i += 1
    return ''.join(out)


deps, ext, incs, lines = {}, {}, {}, {}
for key, name in units.items():
    raw = open(os.path.join(dirs[name], name + '.pas'), encoding='latin-1').read()
    lines[name] = raw.count('\n') + 1
    t = strip(raw)
    used = set()
    for m in re.finditer(r'\buses\b(.*?);', t, re.I | re.S):
        for u in re.split(r'[,\s]+', m.group(1)):
            u = u.strip()
            if u and not u.startswith('@') and re.match(r'^\w+$', u):
                used.add(u)
    inc = set(re.findall(r'@INC:(\S+)', t))
    incs[name] = sorted(inc)
    deps[name] = sorted(units[u.lower()] for u in used if u.lower() in units and u.lower() != key)
    ext[name] = sorted(u for u in used if u.lower() in PLATFORM)

rev = {n: [] for n in units.values()}
for n, ds in deps.items():
    for d in ds:
        rev[d].append(n)


def closure(n, seen=None):
    seen = set() if seen is None else seen
    for d in deps[n]:
        if d not in seen:
            seen.add(d)
            closure(d, seen)
    return seen


layer = {}


def lay(n, stack=()):
    if n in layer:
        return layer[n]
    if n in stack:
        return 0
    layer[n] = 0
    layer[n] = 1 + max([lay(d, stack + (n,)) for d in deps[n]] or [-1])
    return layer[n]


for n in units.values():
    lay(n)

seed = [s for s in SEED if s in units.values()]
missing = [s for s in SEED if s not in units.values()]
blockers = {s: [d for d in deps[s] if d not in seed] for s in seed}

if '--check' in sys.argv:
    bad = {s: b for s, b in blockers.items() if b}
    for s, b in bad.items():
        print('%s uses %s, which is not in the MKRTL seed list' % (s, ', '.join(b)))
    sys.exit(1 if bad or missing else 0)

# cycles
cyc = set()
for n in units.values():
    if n in closure(n):
        cyc.add(n)

print('# MKRTL map: the units of `src/` and who uses whom\n')
print('Made by `tools/depmap.py` (run it again to refresh; `--check` tests that the seed list uses nothing outside itself).  %d units, %d lines of Pascal.\n' % (len(units), sum(lines.values())))
print('## The seed list of MKRTL\n')
print('| unit | lines | project units it uses | compiler units that mark a platform | used by (units) |')
print('|---|---|---|---|---|')
for s in SEED:
    if s in units.values():
        print('| %s | %d | %s | %s | %d |' % (s, lines[s], ', '.join(deps[s]) or '-', ', '.join(ext[s]) or '-', len(rev[s])))
    else:
        print('| %s | - | not found in src/ | | |' % s)
bl = {s: b for s, b in blockers.items() if b}
print('\n**Blockers** (a seed unit that uses a unit outside the list): %s\n' % ('none' if not bl else '; '.join('%s needs %s' % (s, ', '.join(b)) for s, b in bl.items())))
print('Include files that travel with them: ' + ', '.join('%s (%s)' % (i, s) for s in seed for i in incs[s]) + '; `MKB.Def` (the compiler switches every unit includes), `MKFoldTab.Inc` and `tools/gen-fold-table.py`.\n')
print('## Units that use the seed list but are small and general (candidates to follow)\n')
cand = []
for n in units.values():
    if n in seed or not deps[n]:
        continue
    if all(d in seed for d in deps[n]) and len(rev[n]) >= 3:
        cand.append(n)
print(', '.join('%s (%d lines, used by %d)' % (c, lines[c], len(rev[c])) for c in cand) or 'none')
print('\n## Leaf units (they use no project unit): %d\n' % sum(1 for n in units.values() if not deps[n]))
print(', '.join('%s%s' % (n, '*' if n in seed else '') for n in sorted(units.values()) if not deps[n]) + '\n\n(* = in the seed list)\n')
print('## Cycles\n')
print(', '.join(sorted(cyc)) if cyc else 'none (as far as the uses clauses show: a unit that uses another only in its implementation still counts)')
print('\n## The most used units (the ones that are hardest to move)\n')
print('| unit | lines | used by | layer |')
print('|---|---|---|---|')
for n in sorted(units.values(), key=lambda x: -len(rev[x]))[:25]:
    print('| %s%s | %d | %d | %d |' % (n, '*' if n in seed else '', lines[n], len(rev[n]), layer[n]))
print('\n## Layers\n')
print('Layer 0 is a unit that uses no project unit; layer N uses at most layer N-1.  The seed list should come out as layers 0 to 2 with nothing above it.\n')
by = {}
for n, l in layer.items():
    by.setdefault(l, []).append(n)
print('| layer | units |')
print('|---|---|')
for l in sorted(by):
    ns = sorted(by[l])
    print('| %d | %d units: %s |' % (l, len(ns), ', '.join(('**%s**' % n) if n in seed else n for n in ns) if l <= 3 else ', '.join(ns[:12]) + (' ...' if len(ns) > 12 else '')))
print('\n## Who uses the seed units (how far a move reaches)\n')
for s in SEED:
    if s in units.values():
        print('* **%s**: %s' % (s, ', '.join(sorted(rev[s])[:40]) + (' ... (%d more)' % (len(rev[s]) - 40) if len(rev[s]) > 40 else '')))
print('\n## Programs (units no other unit uses)\n')
tops = sorted(n for n in units.values() if not rev[n])
print(', '.join(tops))
print('\n## Outside the compiler: what else the seed units reach\n')
print('* Tests that would move with them: `tests/filecalls.py`, and the Pascal tests that only use seed units (see below).')
only = []
if os.path.isdir(os.path.join(here, '..', 'tests')):
    for f in sorted(os.listdir(os.path.join(here, '..', 'tests'))):
        if f.endswith('.pas'):
            t = strip(open(os.path.join(here, '..', 'tests', f), encoding='latin-1').read())
            used = set()
            for m in re.finditer(r'\buses\b(.*?);', t, re.I | re.S):
                used |= {u for u in re.split(r'[,\s]+', m.group(1)) if u and not u.startswith('@')}
            pu = {units[u.lower()] for u in used if u.lower() in units}
            if pu and pu <= set(seed):
                only.append('%s (%s)' % (f, ', '.join(sorted(pu))))
print('* Pascal tests that use only seed units: ' + (', '.join(only) or 'none'))
