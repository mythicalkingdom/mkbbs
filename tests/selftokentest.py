#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Menu command 176 (a caller makes, renews and deletes his own API token) in the real mk over telnet on a private copy of the sample BBS, and the token used on an api port.
usage: selftokentest.py <build dir> <work dir>"""
import json, os, re, shutil, socket, subprocess, sys, time

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import cfgpatch

build, work = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
repo = os.path.realpath(os.path.join(here, '..'))
src = os.path.join(repo, 'bbs', 'bbsc', 'ra')
srcmenus = os.path.join(repo, 'bbs', 'bbsc', 'myth', 'menus')
if not (os.path.isdir(src) and os.path.isdir(srcmenus)) or not os.path.exists(build + '/mk'):
    print('skip: no sample BBS'); sys.exit(0)
shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
tmp = cfgpatch.short_dir()
ra = tmp + '/r'
menus = tmp + '/m'
ign = lambda d, n: [f for f in n if f.lower().startswith(('mkbink.conf', 'mailer.mk', 'chat.mk')) or not os.access(os.path.join(d, f), os.R_OK)]
shutil.copytree(cfgpatch.snapshot(src), ra, ignore=ign)
cfgpatch.fix_sample(ra)
shutil.copytree(cfgpatch.snapshot(srcmenus), menus, ignore=ign)
maps = {(src + '/').encode(): (ra + '/').encode(), (srcmenus + '/').encode(): (menus + '/').encode()}
cfgpatch.patch(os.path.join(ra, 'config.mk'), (repo + '/bbs/').encode(), lambda s: maps.get(s, s))
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'selftoken: ' + name + ('' if ok else '  ' + str(info)[-500:]))
    if not ok:
        fails += 1


cj = os.path.join(work, 'cj'); os.makedirs(cj)
envj = dict(os.environ, MK=ra, MKJSON=cj)
os.makedirs(ra + '/temp', exist_ok=True)


def configure(chat):
    """the chat settings of the BBS (None: no chat.mk at all)"""
    subprocess.run([build + '/mkcfgcvt', '-y', '1', '5'], env=envj, check=True, capture_output=True)
    dj = json.load(open(os.path.join(cj, 'bbsconfig.json'), encoding='utf-8'))
    dj['config']['TempPath'] = ra + '/temp/'
    k1 = sorted(dj['files'], key=int)[0]                   # the first file area is the folder of the test: the list command and the search use the index for it
    dj['files'][k1]['FilePath'] = area + '/'
    dj['files'][k1]['ViewSec'] = {'Level': 0, 'Flags': 0}
    dj['files'][k1]['DLSec'] = {'Level': 0, 'Flags': 0}
    if chat is not None:
        dj['chat'].update(chat)
    json.dump(dj, open(os.path.join(cj, 'bbsconfig.json'), 'w', encoding='utf-8'), ensure_ascii=False)
    subprocess.run([build + '/mkcfgcvt', '-y', '5', '1'], env=envj, check=True, capture_output=True)


def strip(b):
    return re.sub(rb'\x1b\[[0-9;?]*[A-Za-z]', b'', b)


def show(b):
    return b[-400:].decode('latin-1').replace('\r', '\\r').replace('\n', '\\n')


class Caller:
    def __init__(self):
        for _ in range(50):
            try:
                self.s = socket.create_connection(('127.0.0.1', 24693))
                break
            except OSError:
                time.sleep(0.1)
        self.s.sendall(bytes([255, 251, 0, 255, 253, 0]))
        self.buf = b''
        self.seen = b''
        self.until(b'language choice', 10)
        time.sleep(1.5); self.s.sendall(b'\r')
        self.until(b'last name: ', 10); time.sleep(2.5)
        self.s.sendall(b'Mark May\r'); self.until(b'assword'); time.sleep(0.5); self.s.sendall(b'windows\r')
        x = b''
        for _ in range(8):
            x = self.until(b'zzzz', 3)
            if b'continue' in x or b'Enter' in x:
                self.s.sendall(b'\r')
            else:
                break
        self.at_menu = b'Command >' in x

    def until(self, needle, secs=8):
        """read until the needle is in what came since the last call (returns everything of that time)"""
        self.s.settimeout(0.2)
        b = b''
        mores = 0
        end = time.time() + secs
        while time.time() < end and needle not in strip(b):
            try:
                d = self.s.recv(4096)
                if not d:
                    break
                b += d
                if b'\x1b[6n' in d:
                    self.s.sendall(b'\x1b[1;1R')
                if strip(b).count(b'More? (Y)es (N)o (C)ontinuous?') > mores:
                    mores += 1
                    self.s.sendall(b'c')
            except socket.timeout:
                pass
        self.seen += strip(b)
        return strip(b)

    def line(self, text):
        self.s.sendall(text.encode('latin-1') + b'\r')

    def close(self):
        self.s.close()


def start():
    global lst
    stop()
    lst = subprocess.Popen([build + '/mklisten', '-c', os.path.join(work, 'listen.json')], stdout=subprocess.DEVNULL)
    time.sleep(1.5)


def stop():
    global lst
    if lst:
        lst.terminate(); lst.wait()
        lst = None
        time.sleep(0.5)




area = os.path.join(work, 'area')
os.makedirs(area)
path = None
for f in os.listdir(menus):
    if f.lower() == 'realtop.mnu':
        path = os.path.join(menus, f)
d = bytearray(open(path, 'rb').read())
REC = 167
used = {chr(d[i * REC + 7 + 1 + 75]).upper() for i in range(1, len(d) // REC) if d[i * REC] != 0}
free = [k for k in 'WXYZ1234567ABCDEFGHJKLNOPQRSTUV890' if k not in used]
keys = {}
slot = 1
for name, data in [('tok', 'max=2 days=30')]:
    while slot * REC < len(d) and d[slot * REC] != 0:
        slot += 1
    if (slot + 1) * REC > len(d):
        d += bytes((slot + 1) * REC - len(d))
    k = free.pop(0)
    r = bytearray(REC)
    r[0] = 176
    prompt = b'API TOKEN'
    r[7] = len(prompt); r[8:8 + len(prompt)] = prompt
    r[7 + 76] = ord(k)
    dd = data.encode()
    r[84] = len(dd); r[85:85 + len(dd)] = dd
    r[REC - 2] = 15; r[REC - 1] = 0
    d[slot * REC:(slot + 1) * REC] = r
    keys[name] = k
    slot += 1
open(path, 'wb').write(d)

cfg = {'mk': build + '/mk', 'mkapi': build + '/mkapi', 'rundir': os.path.join(work, 'run'), 'logfile': os.path.join(work, 'listen.log'),
       'workdir': ra, 'nodes': '1-4', 'ports': [{'port': 24693, 'type': 'telnet', 'bind': '127.0.0.1', 'config': ra},
                                               {'port': 24694, 'type': 'api', 'config': ra}]}
json.dump(cfg, open(os.path.join(work, 'listen.json'), 'w'))
lst = None
configure(None)


def tool(*a):
    return subprocess.run([build + '/mkapitoken', '-c', ra] + list(a), capture_output=True, text=True)


def api(path, token):
    for _ in range(40):
        try:
            sk = socket.create_connection(('127.0.0.1', 24694)); break
        except OSError:
            time.sleep(0.1)
    sk.sendall(('GET %s HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\n\r\n' % (path, token)).encode())
    sk.settimeout(5)
    b = b''
    try:
        while True:
            x = sk.recv(65536)
            if not x:
                break
            b += x
    except socket.timeout:
        pass
    sk.close()
    return int(b.split()[1]) if b.startswith(b'HTTP/1.1') else 0


def token_in(x):
    m = re.search(rb'mkapi_[A-Za-z0-9_-]{43}', x)
    return m.group(0).decode() if m else None


tool('add', 'sysopmade', '-s', 'status', '-u', 'Mark May')
try:
    start()
    c = Caller()
    check('caller logged in', c.at_menu)
    c.s.sendall(keys['tok'].encode())
    x = c.until(b'(Q)uit', 10)
    check('the command shows "Your API access" and that he has no token (the one the sysop made is not his to see)', b'Your API access' in x and b'You have no token' in x and b'sysopmade' not in x, show(x))
    c.s.sendall(b'C\r'); x = c.until(b'assword', 8)
    c.s.sendall(b'wrongpass\r'); x = c.until(b'(Q)uit', 8)
    check('a token is made only after the password: a wrong one makes nothing', b'incorrect' in x.lower() and 'u-markmay' not in tool('list').stdout, show(x))
    c.s.sendall(b'C\r'); c.until(b'assword', 8)
    c.s.sendall(b'windows\r'); x = c.until(b'Press (Enter)', 8)
    t1 = token_in(x)
    check('with his password: the token is shown (once), mkapi_ and 43 characters', t1 is not None and b'only now' in x, show(x))
    c.s.sendall(b'\r'); x = c.until(b'(Q)uit', 8)
    check('the list now has the token, and it is never shown again', b'u-markmay' in x and (t1 or 'zzz').encode() not in x, show(x))
    lst1 = tool('list').stdout
    tf = json.load(open(ra + '/apitokens.json'))
    mine = [t for t in tf['tokens'] if t['id'] == 'u-markmay']
    check('the token is of the profile user for Mark May, noted self-service, ends in 30 days, with the scopes of the profile (self:mail among them), only its hash is kept', len(mine) == 1 and mine[0]['profile'] == 'user' and mine[0]['user'] == 'Mark May' and mine[0]['note'] == 'self-service' and 'self:mail' in mine[0]['scopes']
          and mine[0]['expires'] > time.strftime('%Y-%m-%d') and mine[0]['hash'].startswith('sha256:') and (t1 or '') not in open(ra + '/apitokens.json').read(), mine)
    check('the token works on the api port: his own mail (200); it has no other scopes (/v1/nodes is 403)', t1 and api('/v1/self/mail', t1) == 200 and api('/v1/nodes', t1) == 403)
    c.s.sendall(b'C\r'); c.until(b'assword', 8); c.s.sendall(b'windows\r'); x = c.until(b'Press (Enter)', 8)
    t2 = token_in(x); c.s.sendall(b'\r'); c.until(b'(Q)uit', 8)
    c.s.sendall(b'C\r'); x = c.until(b'(Q)uit', 8)
    check('max=2: a second token (u-markmay-2), a third is refused', t2 and 'u-markmay-2' in tool('list').stdout and b'as many tokens as you may have' in x, show(x))
    c.s.sendall(b'R\r'); x = c.until(b'Which token', 8)
    c.s.sendall(b'1\r'); c.until(b'assword', 8); c.s.sendall(b'windows\r'); x = c.until(b'Press (Enter)', 8)
    t1b = token_in(x); c.s.sendall(b'\r'); c.until(b'(Q)uit', 8)
    check('renew: a new token for the first one; the old one stops (401), the new one works, the second is untouched', t1b and t1b != t1 and api('/v1/self/mail', t1) == 401 and api('/v1/self/mail', t1b) == 200 and api('/v1/self/mail', t2) == 200, (t1b, ))
    c.s.sendall(b'D\r'); c.until(b'Which token', 8); c.s.sendall(b'2\r'); c.until(b'assword', 8); c.s.sendall(b'windows\r'); x = c.until(b'(Q)uit', 8)
    check('delete: the second token is gone at once (401); the first stays; the one the sysop made was never touched', b'is deleted' in x and api('/v1/self/mail', t2) == 401 and api('/v1/self/mail', t1b) == 200 and 'sysopmade' in tool('list').stdout and 'u-markmay-2' not in tool('list').stdout, show(x))
    c.s.sendall(b'Q\r'); x = c.until(b'Command >', 8)
    check('Q is back at the menu', b'Command >' in x, show(x))
    log = open(ra + '/mk.log', encoding='latin-1').read() if os.path.exists(ra + '/mk.log') else ''
    c.close()
finally:
    stop()
print('failures: %d' % fails)
sys.exit(1 if fails else 0)
