#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Pipe codes (|00..|23) in screens and language prompts: off unless the configuration (GfxFlags in config.mk, "Pipe Codes" in mkconfig) turns them on.
Real mklisten and mk on two private copies of the sample BBS (the switch off and on, each with its own txt folder and a language file whose name prompt has a code).
usage: pipescreentest.py <work dir>"""
import json, os, shutil, socket, subprocess, sys, time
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
if not os.path.isdir(src) or not os.path.isdir(live_txt) or not os.path.exists(build + '/mkcfgcvt'):
    print('skip: the sample BBS is not here'); sys.exit(0)
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'pipe codes: ' + name + ('' if ok else '  ' + str(info)[-500:]))
    if not ok:
        fails += 1


tmp = cfgpatch.short_dir()
LANG = open(os.path.join(repo, 'lang', 'AMERICAN.TXT'), encoding='latin-1').read()
assert '\n032 Enter your first and last name:' in LANG.replace('\r\n', '\n')


def make_ra(tag, pipes):
    ra = tmp + '/' + tag
    shutil.copytree(cfgpatch.snapshot(src), ra, ignore=lambda d, n: [f for f in n if f.lower().startswith(('mkbink.conf', 'mailer.mk')) or not os.access(os.path.join(d, f), os.R_OK)])
    cfgpatch.fix_sample(ra)
    txt = tmp + '/t' + tag + '/'
    os.makedirs(txt)
    old_txt = (live_txt + '/').encode()
    cfgpatch.patch(os.path.join(ra, 'config.mk'), (repo + '/bbs/').encode(), lambda s: (ra + '/').encode() if s == (src + '/').encode() else (txt.encode() if s == old_txt else s))
    for ext in ('.ans', '.asc'):
        open(txt + 'logo' + ext, 'wb').write(b'\x1b[0mA|14B|17C|07D|24E|x F||G\r\n\x1b[38;5;196mR\x1b[48;2;0;0;255mB\x1b[?33hI\x1b[0m\x1b[MFT120O3L8CDEG\x0e\r\n')
    if pipes:                                   # the switch, through the JSON form of the configuration
        env = dict(os.environ, MK=ra, MKJSON=tmp + '/j' + tag)
        os.makedirs(env['MKJSON'])
        subprocess.run([build + '/mkcfgcvt', '-y', '1', '5'], env=env, capture_output=True)
        p = env['MKJSON'] + '/bbsconfig.json'
        d = json.load(open(p, encoding='utf-8'))
        d['config']['GfxFlags'] = 1
        json.dump(d, open(p, 'w', encoding='utf-8'), ensure_ascii=False)
        subprocess.run([build + '/mkcfgcvt', '-y', '5', '1'], env=env, capture_output=True)
    open(work + '/AMERICAN.TXT', 'w', encoding='latin-1', newline='').write(LANG.replace('032 Enter your first and last name:', '032 |11Enter your first and last name:|07'))
    subprocess.run([build + '/mklc', work + '/AMERICAN.TXT'], capture_output=True)
    shutil.copy(work + '/AMERICAN.lc', ra + '/american.lc')
    return ra


ra_off, ra_on = make_ra('off', False), make_ra('on', True)
def listener(ra, port):                   # one mklisten per BBS copy: mk looks for its files in the working directory first
    cfg = {'mk': build + '/mk', 'mkmon': build + '/mkmon', 'rundir': tmp + '/run' + str(port), 'logfile': tmp + '/l' + str(port) + '.log', 'workdir': ra, 'nodes': '1-4',
           'ports': [{'port': port, 'type': 'raw', 'bind': '127.0.0.1', 'config': ra, 'charset': 'cp437'}]}
    json.dump(cfg, open(work + '/l' + str(port) + '.json', 'w'))
    p = subprocess.Popen([build + '/mklisten', '-c', work + '/l' + str(port) + '.json'], stdout=subprocess.DEVNULL)
    time.sleep(1.5)
    return p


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



lst = listener(ra_off, 24931)
try:
    r = Raw(24931)
    off = session(r, ['1;1'])
    r.s.close()
    check('256 colour and truecolour in the screen: a plain terminal gets 16 colours (91, 104), iCE is switched off again after the screen', b'\x1b[91mR\x1b[104mBI' in off.replace(b'\x1b[?33h', b'') and b'38;5' not in off and b'48;2' not in off and off.index(b'\x1b[?33l') > off.index(b'\x1b[?33h'), off[-500:])
    check('ANSI music in a screen reaches the caller as it is (ESC[MF...^N): the terminal plays it', b'\x1b[MFT120O3L8CDEG\x0e' in off, off[-500:])
    check('switch off: the codes are text (screen and prompt)', b'A|14B|17C|07D|24E|x F||G' in off and b'|11Enter your first and last name:|07' in off, off[-400:])
finally:
    lst.terminate()
    lst.wait()
lst = listener(ra_on, 24932)
try:
    r = Raw(24932)
    on = session(r, ['1;1'])
    r.s.close()
    # |14 yellow (attribute 0E), |17 blue background, |07 light gray, ... |24 and |x and || stay
    want = b'A\x1b[0;1;33;40mB\x1b[0;1;33;44mC\x1b[0;37;44mD|24E|x F||G'
    check('switch on: the screen has colour codes for |14 |17 |07; |24, |x and || stay', want in on, on[-500:])
    check('... and no |14 is left over', b'|14' not in on and b'|17' not in on)
    check('switch on: the prompt of the language file has its code (|11 bright cyan, |07 back)', b'\x1b[0;1;36;44mEnter your first and last name:' in on or b'\x1b[0;1;36;40mEnter your first and last name:' in on, on[-500:])
    check('... the code is not shown', b'|11Enter' not in on)
finally:
    lst.terminate()
    lst.wait()
print('failures: %d' % fails)
sys.exit(1 if fails else 0)
