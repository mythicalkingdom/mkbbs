#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""NAME.UTF screens: a caller whose terminal shows UTF-8 gets name.utf (before name.avt / .ans / .asc), any other caller the old screens.  Real mklisten and mk on a
private copy of the sample BBS with its own txt folder: a web socket caller (terminal type WEBSOCKET = UTF-8), a raw caller of an unknown terminal type that
answers the character set probe (ESC[6n after C3 A9) with column 2 (UTF-8) and one that answers column 3 (CP437).   usage: utfscreentest.py <work dir>"""
import base64, json, os, shutil, socket, struct, subprocess, sys, time
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import cfgpatch

repo = os.path.realpath(os.path.join(here, '..'))
build = os.path.join(repo, 'build')
src = os.path.join(repo, 'bbs', 'bbsc', 'ra')
live_txt = os.path.join(repo, 'bbs', 'bbsc', 'myth', 'txtfiles')
work = os.path.abspath(sys.argv[1])
shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
if not os.path.isdir(src) or not os.path.isdir(live_txt):
    print('skip: the sample BBS is not here'); sys.exit(0)
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'utf screens: ' + name + ('' if ok else '  ' + str(info)[-400:]))
    if not ok:
        fails += 1


tmp = cfgpatch.short_dir()
ra = tmp + '/r'
shutil.copytree(cfgpatch.snapshot(src), ra, ignore=lambda d, n: [f for f in n if f.lower().startswith(('mkbink.conf', 'mailer.mk')) or not os.access(os.path.join(d, f), os.R_OK)])
cfgpatch.fix_sample(ra)
txt = tmp + '/t/'
os.makedirs(txt)
old_txt = (live_txt + '/').encode()
cfgpatch.patch(os.path.join(ra, 'config.mk'), (repo + '/bbs/').encode(), lambda s: (ra + '/').encode() if s == (src + '/').encode() else (txt.encode() if s == old_txt else s))
OLD = b'ANSI-LOGO\r\n'
UTF_TEXT = b'UTF-LOGO \xe2\xa3\xbf \xe2\x95\x94\xe2\x95\x90\xe2\x95\x97 \xc3\xa9'     # reaches the caller as it is (not translated again)
UTF = b'\x1b[1;36m' + UTF_TEXT + b'\x1b[0m\r\n'
open(txt + 'logo.ans', 'wb').write(OLD)
open(txt + 'logo.asc', 'wb').write(OLD)
open(txt + 'logo.utf', 'wb').write(UTF)
cfg = {'mk': build + '/mk', 'mkmon': build + '/mkmon', 'rundir': tmp + '/run', 'logfile': tmp + '/l.log', 'workdir': ra, 'nodes': '1-4',
       'ports': [{'port': 24921, 'type': 'ws', 'bind': '127.0.0.1', 'config': ra},
                 {'port': 24922, 'type': 'raw', 'bind': '127.0.0.1', 'config': ra}]}
json.dump(cfg, open(work + '/l.json', 'w'))


def connect(port):
    for _ in range(60):
        s = socket.socket()
        s.settimeout(3)
        try:
            s.connect(('127.0.0.1', port))
            return s
        except OSError:
            s.close()
            time.sleep(0.1)
    return None


class Ws:
    """just enough of a web socket client: the handshake, unmasked frames in, masked frames out"""
    def __init__(self, port):
        self.s = connect(port)
        self.buf = b''
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(('GET / HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n'
                        'Sec-WebSocket-Protocol: binary\r\n\r\n' % key).encode())
        self.raw = b''
        self.hs = False

    def send(self, data):
        mask = os.urandom(4)
        n = len(data)
        self.s.sendall(bytes([0x82, 0x80 | n]) + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def recv(self):
        try:
            d = self.s.recv(4096)
        except socket.timeout:
            return b''
        except OSError:
            return b''
        self.raw += d
        if not self.hs:
            i = self.raw.find(b'\r\n\r\n')
            if i < 0:
                return b''
            self.raw = self.raw[i + 4:]
            self.hs = True
        out = b''
        while len(self.raw) >= 2:
            n = self.raw[1] & 0x7f
            h = 2
            if n == 126:
                if len(self.raw) < 4:
                    break
                n = struct.unpack('>H', self.raw[2:4])[0]; h = 4
            if len(self.raw) < h + n:
                break
            out += self.raw[h:h + n]
            self.raw = self.raw[h + n:]
        return out


class Raw:
    def __init__(self, port):
        self.s = connect(port)
        self.s.settimeout(0.3)

    def send(self, data):
        self.s.sendall(data)

    def recv(self):
        try:
            return self.s.recv(4096)
        except (socket.timeout, OSError):
            return b''


def session(conn, probe_answers, secs=14):
    """Reads what the BBS sends, answers the ESC[6n requests (the answers in order: a column text like '1;2', None = no answer, then '1;1'),
    presses Enter at the language prompt; returns all that came"""
    seen = b''
    asked = 0
    entered = False
    t_lang = None
    end = time.time() + secs
    while time.time() < end:
        d = conn.recv()
        if d:
            new = seen + d
            for _ in range(new.count(b'\x1b[6n') - seen.count(b'\x1b[6n')):
                a = probe_answers[asked] if asked < len(probe_answers) else '1;1'
                if a is not None:
                    conn.send(('\x1b[' + a + 'R').encode())
                asked += 1
            seen = new
        if b'language choice' in seen and t_lang is None:
            t_lang = time.time()
        if t_lang and not entered and time.time() - t_lang > 1.5:
            conn.send(b'\r')
            entered = True
        if b'last name' in seen:
            break
    return seen


lst = subprocess.Popen([build + '/mklisten', '-c', work + '/l.json'], stdout=subprocess.DEVNULL)
try:
    time.sleep(1.5)
    w = Ws(24921)
    seen = session(w, ['1;1'])
    w.s.close()
    check('web socket caller (UTF-8): logo.utf, bytes as they are', UTF_TEXT in seen and b'ANSI-LOGO' not in seen, seen[-300:])
    for name, answers, want_utf in (('raw caller of an unknown terminal that answers the probe with column 2 (UTF-8): logo.utf', ['1;1', '1;2'], True),
                                    ('... with column 3 (CP437): the old logo, no .utf', ['1;1', '1;3'], False),
                                    ('... with no answer to the probe: the old logo', ['1;1', None], False)):
        time.sleep(2)
        r = Raw(24922)
        seen = session(r, answers)
        r.s.close()
        ok = (UTF_TEXT in seen and b'ANSI-LOGO' not in seen) if want_utf else (b'ANSI-LOGO' in seen and b'UTF-LOGO' not in seen)
        check(name, ok, seen[-300:])
    os.remove(txt + 'logo.ans')                  # a caller who has no .avt or .ans of the screen (and the .asc is not there)
    os.remove(txt + 'logo.asc')
    time.sleep(2)
    r = Raw(24922)
    seen = session(r, ['1;1', '1;3'])
    r.s.close()
    check('only a .utf of the screen, CP437 caller: it is shown in CP437 (Braille -> B1, double box C9 CD BB, e-acute 82)', b'UTF-LOGO \xb1 \xc9\xcd\xbb \x82' in seen and b'\xe2' not in seen.split(b'UTF-LOGO')[1][:20], seen[-300:])
finally:
    lst.terminate()
    lst.wait()
print('failures: %d' % fails)
sys.exit(1 if fails else 0)
