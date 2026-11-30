#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Ban lists: mkban (addresses and names: add, del, list, check, purge, end dates, validation), mklisten turning an address away (banip.lst, read again when it changes, sysop port exempt),
and mk refusing a banned name at log-on (banname.lst, real mk over telnet on a private copy of the sample BBS).
usage: bantest.py <build dir> <work dir>"""
import json, os, re, shutil, socket, subprocess, sys, time, datetime

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import cfgpatch

build, work = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
repo = os.path.realpath(os.path.join(here, '..'))
src = os.path.join(repo, 'bbs', 'bbsc', 'ra')
srcmenus = os.path.join(repo, 'bbs', 'bbsc', 'myth', 'menus')
if not os.path.isdir(src) or not os.path.exists(build + '/mkban') or not os.path.exists(build + '/mklisten'):
    print('skip: no sample BBS or mkban'); sys.exit(0)
shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'ban: ' + name + ('' if ok else '  ' + str(info)[-500:]))
    if not ok:
        fails += 1


def ban(*a, env=None):
    r = subprocess.run([build + '/mkban'] + list(a), capture_output=True, text=True, env=env)
    return r.returncode, r.stdout, r.stderr


# --- mkban, address list
ipf = work + '/banip.lst'
open(ipf, 'w').write('# the ban list\n\n198.51.100.0/24  # a spam net\n')
rc, o, e = ban('-f', ipf, 'ip', 'add', '203.0.113.7', 'port', 'scanner')
check('ip add: a line with the reason; the comments and the other entries stay', rc == 0 and open(ipf).read() == '# the ban list\n\n198.51.100.0/24  # a spam net\n203.0.113.7  # port scanner\n', open(ipf).read())
rc, o, e = ban('-f', ipf, 'ip', 'add', '2001:0db8:0000::7', '-u', '2099-12-31', 'v6 until')
check('ip add: IPv6 in its shortest form, -u: an end date', rc == 0 and '2001:db8::7  until=2099-12-31  # v6 until' in open(ipf).read(), open(ipf).read())
rc, o, e = ban('-f', ipf, 'ip', 'add', '192.0.2.0/24', '-d', '2')
check('-d DAYS: ends at a time of the day', rc == 0 and re.search(r'^192\.0\.2\.0/24  until=\d{4}-\d\d-\d\dT\d\d:\d\d$', open(ipf).read(), re.M), open(ipf).read())
rc, o, e = ban('-f', ipf, 'ip', 'add', '203.0.113.7', 'again')
check('adding a pattern that is there replaces it (once)', rc == 0 and open(ipf).read().count('203.0.113.7') == 1 and 'again' in open(ipf).read())
check('an address or net that is no address is refused', ban('-f', ipf, 'ip', 'add', 'not-an-address')[0] == 1 and ban('-f', ipf, 'ip', 'add', '10.0.0.0/99')[0] == 1 and ban('-f', ipf, 'ip', 'add', '1.2.3.4', '-u', 'tomorrow')[0] == 1)
rc, o, e = ban('-f', ipf, 'ip', 'check', '198.51.100.77')
check('ip check: inside a net: banned, exit 0, names the entry', rc == 0 and '198.51.100.0/24' in o and 'a spam net' in o, o)
rc, o, e = ban('-f', ipf, 'ip', 'check', '198.51.101.1')
check('ip check: not banned: exit 1', rc == 1 and 'not banned' in o, (rc, o))
rc, o, e = ban('-f', ipf, 'ip', 'check', '2001:db8::7')
check('ip check: IPv6', rc == 0, (rc, o))
open(ipf, 'a').write('203.0.113.99  until=2001-01-01  # old\n')
rc, o, e = ban('-f', ipf, 'ip', 'check', '203.0.113.99')
check('an entry whose end is past does not ban (and list marks it over)', rc == 1 and '(over)' in ban('-f', ipf, 'ip', 'list')[1], o)
rc, o, e = ban('-f', ipf, 'ip', 'purge')
check('purge takes out the entries that are over and nothing else', rc == 0 and '203.0.113.99' not in open(ipf).read() and '198.51.100.0/24' in open(ipf).read() and '# the ban list' in open(ipf).read(), (o, open(ipf).read()))
rc, o, e = ban('-f', ipf, 'ip', 'del', '2001:db8:0::7')
check('del: also an address in another spelling; the others stay', rc == 0 and '2001:db8::7' not in open(ipf).read() and '203.0.113.7' in open(ipf).read(), (o, open(ipf).read()))
check('del of something that is not there: exit 1', ban('-f', ipf, 'ip', 'del', '9.9.9.9')[0] == 1)

# --- mkban, names (globs)
nf = work + '/banname.lst'
ban('-f', nf, 'name', 'add', '*admin*', 'impersonation')
ban('-f', nf, 'name', 'add', 'fake sysop')
ban('-f', nf, 'name', 'add', 'Bob ?ones', '-u', '2099-01-01', 'one letter')
ban('-f', nf, 'name', 'add', 'old name', '-u', '2001-01-01')
t = open(nf).read()
check('name add: a pattern with blanks is in quotes', '"fake sysop"' in t and '*admin*  # impersonation' in t and '"Bob ?ones"  until=2099-01-01' in t, t)
res = {n: ban('-f', nf, 'name', 'check', n)[0] for n in ['The ADMIN Guy', 'admin', 'Fake Sysop', 'Fake Sysop Two', 'bob jones', 'Bob Smith', 'Old Name', 'Mark May']}
check('name check: the whole name, any case, * and ?; a name that only contains a word is not matched without stars; an entry that is over does not count',
      res == {'The ADMIN Guy': 0, 'admin': 0, 'Fake Sysop': 0, 'Fake Sysop Two': 1, 'bob jones': 0, 'Bob Smith': 1, 'Old Name': 1, 'Mark May': 1}, res)

# --- mklisten: the address list, read again when it changes
lport, sport = 24731, 24732
fake = work + '/fakemk.sh'
open(fake, 'w').write('#!/bin/sh\necho "HELLO-NODE $*"\nsleep 1\n')
os.chmod(fake, 0o755)
lip = work + '/lban.lst'
cfgp = work + '/listen.json'
json.dump({'mk': fake, 'mkmon': build + '/mkmon', 'logfile': work + '/listen.log', 'rundir': work + '/run', 'banlist': lip, 'banmessage': 'You are banned.',
           'ports': [{'port': lport, 'type': 'telnet', 'nodes': '1-4', 'bind': '127.0.0.1'},
                     {'port': sport, 'type': 'sysop', 'bind': '127.0.0.1', 'password': 'sesame'}]}, open(cfgp, 'w'))
open(lip, 'w').write('127.0.0.1  # test machine\n')
r = subprocess.run([build + '/mklisten', '-t', '-c', cfgp], capture_output=True, text=True)
check('mklisten -t accepts "banlist" and "banmessage"', r.returncode == 0, r.stderr)


def talk(port, secs=3):
    for _ in range(40):
        s = socket.socket()
        try:
            s.connect(('127.0.0.1', port))
            break
        except OSError:
            s.close(); time.sleep(0.1)
    else:
        return b'(no connection)'
    s.settimeout(0.3)
    b = b''
    end = time.time() + secs
    while time.time() < end:
        try:
            d = s.recv(4096)
            if not d:
                break
            b += d
        except socket.timeout:
            pass
    s.close()
    return b


lst = subprocess.Popen([build + '/mklisten', '-f', '-c', cfgp], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    time.sleep(1.5)
    b = talk(lport)
    check('a banned address is refused with the message, no node is used', b'You are banned.' in b and b'HELLO-NODE' not in b, b)
    log = open(work + '/listen.log').read()
    check('... the log says why (the entry and its reason)', 'refused 127.0.0.1: banned (127.0.0.1: test machine)' in log, log[-400:])
    rc, o, e = ban('-f', lip, 'ip', 'del', '127.0.0.1')
    time.sleep(1.3)
    b = talk(lport, 2)
    check('the entry taken out: the next caller gets a node (the list is read again, no restart)', b'HELLO-NODE' in b, b)
    ban('-f', lip, 'ip', 'add', '127.0.0.0/8', 'the whole loopback net')
    time.sleep(1.3)
    check('a net with an entry: banned again', b'You are banned.' in talk(lport, 2))
    s = socket.create_connection(('127.0.0.1', sport)); s.settimeout(2)
    b = b''
    end = time.time() + 4
    while time.time() < end and b'assword' not in b:
        try:
            b += s.recv(200)
        except socket.timeout:
            pass
    s.close()
    check('the sysop port is never turned away by the list (the password is asked)', b'assword' in b and b'banned' not in b.lower(), b)
    ban('-f', lip, 'ip', 'add', '127.0.0.0/8', '-u', '2001-01-01', 'over')
    time.sleep(1.3)
    check('an entry whose end is past lets the caller in', b'HELLO-NODE' in talk(lport, 2))
finally:
    lst.terminate(); lst.wait()

# --- mk: a banned name cannot log on (real mk, telnet, private copy of the sample)
if os.path.isdir(srcmenus) and os.path.exists(build + '/mk'):
    tmp = cfgpatch.short_dir()
    ra = tmp + '/r'
    menus = tmp + '/m'
    ign = lambda d, n: [f for f in n if f.lower().startswith(('mkbink.conf', 'mailer.mk', 'chat.mk')) or not os.access(os.path.join(d, f), os.R_OK)]
    shutil.copytree(cfgpatch.snapshot(src), ra, ignore=ign)
    cfgpatch.fix_sample(ra)
    shutil.copytree(cfgpatch.snapshot(srcmenus), menus, ignore=ign)
    maps = {(src + '/').encode(): (ra + '/').encode(), (srcmenus + '/').encode(): (menus + '/').encode()}
    cfgpatch.patch(os.path.join(ra, 'config.mk'), (repo + '/bbs/').encode(), lambda s: maps.get(s, s))
    os.makedirs(ra + '/temp', exist_ok=True)
    cj = work + '/cj'; os.makedirs(cj)
    envj = dict(os.environ, MK=ra, MKJSON=cj)
    subprocess.run([build + '/mkcfgcvt', '-y', '1', '5'], env=envj, check=True, capture_output=True)
    dj = json.load(open(cj + '/bbsconfig.json', encoding='utf-8'))
    dj['config']['TempPath'] = ra + '/temp/'
    dj['config']['LogFileName'] = ra + '/mk.log'
    json.dump(dj, open(cj + '/bbsconfig.json', 'w', encoding='utf-8'), ensure_ascii=False)
    subprocess.run([build + '/mkcfgcvt', '-y', '5', '1'], env=envj, check=True, capture_output=True)
    rc, o, e = ban('-c', ra, 'name', 'add', 'Mark M*', 'test ban')
    check('mkban name add -c <BBS dir>: the file is in the BBS folder', rc == 0 and os.path.exists(ra + '/banname.lst') and '"Mark M*"  # test ban' in open(ra + '/banname.lst').read(), (o, e, os.listdir(ra)[:5]))
    json.dump({'mk': build + '/mk', 'rundir': work + '/run2', 'logfile': work + '/listen2.log', 'workdir': ra, 'nodes': '1-4',
               'ports': [{'port': 24733, 'type': 'telnet', 'bind': '127.0.0.1', 'config': ra}]}, open(work + '/listen2.json', 'w'))
    lst = subprocess.Popen([build + '/mklisten', '-c', work + '/listen2.json'], stdout=subprocess.DEVNULL)
    try:
        time.sleep(1.5)
        for _ in range(50):
            try:
                c = socket.create_connection(('127.0.0.1', 24733)); break
            except OSError:
                time.sleep(0.1)
        c.sendall(bytes([255, 251, 0, 255, 253, 0]))
        c.settimeout(0.3)
        seen = b''

        def until(needle, secs=10):
            global seen
            b = b''
            end = time.time() + secs
            while time.time() < end and needle not in b:
                try:
                    d = c.recv(4096)
                    if not d:
                        break
                    b += d
                    if b'\x1b[6n' in d:
                        c.sendall(b'\x1b[1;1R')
                except socket.timeout:
                    pass
            seen += b
            return b
        until(b'language choice'); time.sleep(1.5); c.sendall(b'\r')
        until(b'last name: '); time.sleep(2.5)
        c.sendall(b'Mark May\r')
        b = until(b'not acceptable', 8)
        check('a banned name: "not acceptable", no password asked', b'not acceptable' in b and b'assword' not in b, b[-300:])
        time.sleep(1)
        log = open(ra + '/mk.log', encoding='latin-1').read() if os.path.exists(ra + '/mk.log') else ''
        check('... the BBS log says banname.lst and the entry', 'banname.lst: Mark May is banned (Mark M*: test ban)' in log, log[-300:])
        c.close()
    finally:
        lst.terminate(); lst.wait()
else:
    print('skip: no mk or menus for the log-on check')
print('failures: %d' % fails)
sys.exit(1 if fails else 0)
