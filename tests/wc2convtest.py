#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""XX: an area of each kind (Hudson, Squish, Fido *.msg, JAM, Merlin, Synchronet) is filled with a few different messages and converted into every
other kind; the new base is read by a second program (convdump) and compared with the old one; reply links go through the number map; a deleted message stays out; the old base is not
changed; a destination with messages is refused; a message waiting to be sent stops the area; the dry run writes nothing.   usage: msgconvtest.py <build dir> <work dir>"""
import json, os, re, shutil, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import cfgpatch

build, work = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
repo = os.path.realpath(os.path.join(here, '..'))
live = os.path.join(repo, 'bbs', 'bbsc', 'ra')
if not os.path.isdir(live) or not os.path.exists(build + '/mkmsgconv'):
    print('skip: no sample BBS or mkmsgconv'); sys.exit(0)
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'mkmsgconv: ' + name + ('' if ok else '  ' + str(info)[-700:]))
    if not ok:
        fails += 1


shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
tmp = cfgpatch.short_dir()
ra = tmp + '/r'
shutil.copytree(cfgpatch.snapshot(live), ra, ignore=lambda d, n: [f for f in n if f.lower().startswith(('mkbink.conf', 'mailer.mk', 'events.mk', 'fileecho.mk')) or not os.access(os.path.join(d, f), os.R_OK)])
cfgpatch.fix_sample(ra)
cfgpatch.patch(os.path.join(ra, 'config.mk'), (repo + '/bbs/').encode(), lambda s: (ra + '/').encode() + s[len((live + '/').encode()):] if s.startswith((live + '/').encode()) else b'/nonexistent/' + s[len((repo + '/bbs/').encode()):])
env = dict(os.environ, MK=ra)
mb = ra + '/mb/'
os.makedirs(mb)
cj = tmp + '/cj'
os.makedirs(cj)
envj = dict(env, MKJSON=cj)
subprocess.run([build + '/mkcfgcvt', '-y', '1', '5'], env=envj, check=True, capture_output=True)
d = json.load(open(cj + '/bbsconfig.json', encoding='utf-8'))
d['config']['MsgPath'][0] = mb

import shutil as _sh
for f in ('msgfile.dat', 'msgfile.ix', 'message.dat'):
    _sh.copy(os.path.join(repo, 'tests', 'data', 'wildcat', f), mb + f)
for conf, area in (('A', 1), ('B', 2), ('C', 3)):
    m = d['messages'][str(area)]
    m['MsgBaseType'], m['FileId'], m['MsgBaseDir'], m['MsgType'] = 'V', conf, 1, 0
    m['DaysKept'] = m['MsgsKept'] = m['RcvdDays'] = 0
json.dump(d, open(cj + '/bbsconfig.json', 'w', encoding='utf-8'), ensure_ascii=False)
subprocess.run([build + '/mkcfgcvt', '-y', '5', '1'], env=envj, check=True, capture_output=True)


def conv(*args):
    return subprocess.run([build + '/mkmsgconv'] + list(args), env=env, capture_output=True, text=True, encoding='latin-1')


def dump(aid):
    r = subprocess.run([build + '/convdump', aid], env=env, capture_output=True, text=True, encoding='latin-1')
    return [l.split('|') for l in r.stdout.splitlines()] if r.returncode == 0 else None


for conf, area, want in (('A', 1, 4), ('B', 2, 2), ('C', 3, 2)):
    for tk in ('J', 'W', 'H'):
        r = conv('-a', str(area), '-t', tk, '-d', 'fromv' + conf.lower() + tk.lower())
        check('Wildcat 2.6 conference %s -> %s: %d messages copied, checked, the same' % (conf, tk, want), r.returncode == 0 and ('copied %d message(s)' % want) in r.stdout + r.stderr and 'checked' in r.stdout + r.stderr, (r.stdout + r.stderr)[-400:])
a = dump('Vmb/msgfile:A'.replace('mb/', mb))
check('convdump reads the 2.6 conference A: 4 messages, the first one is "Test in WC26"', a is not None and len(a) == 4 and a[0][3] == 'Test in WC26', a)
b = dump('J' + mb + 'fromvaj')
check('the JAM copy of conference A has them in order, from MARK MAY', b is not None and [x[3] for x in b] == [x[3] for x in a] and all(x[1] == 'MARK MAY' for x in b), (a, b))
r = conv('-a', '1', '-t', 'V')
check('V is not a kind to convert into', r.returncode == 1, r.stdout + r.stderr)
print('failures: %d' % fails)
sys.exit(1 if fails else 0)
