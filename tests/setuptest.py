#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""mksetup: makes a BBS that mk can run: the folder, the configuration (read back with mkcfgcvt), the language file, two local message areas (Merlin), a file area with an example file, the sample door, the
menu and the screens; refuses a folder that has a configuration; then the real mk (mk -L on a pty, started from another directory) takes a new caller through registration to the menu, reads a message
area, lists the files, and says goodbye with the screen.   usage: setuptest.py <build dir> <work dir>"""
import hashlib, json, os, pty, re, select, shutil, subprocess, sys, time

here = os.path.dirname(os.path.abspath(__file__))
build, work = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
repo = os.path.realpath(os.path.join(here, '..'))
if not os.path.exists(build + '/mksetup') or not os.path.exists(repo + '/lang/AMERICAN.lc'):
    print('skip: no mksetup or language files'); sys.exit(0)
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'mksetup: ' + name + ('' if ok else '  ' + str(info)[-700:]))
    if not ok:
        fails += 1


shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
sys.path.insert(0, here)
import cfgpatch
tmp = cfgpatch.short_dir()
B = tmp + '/bbs'            # a short path: the configuration holds file area paths in 50 characters
cwd = work + '/cwd'
os.makedirs(cwd)


def setup(*a, stdin=None):
    return subprocess.run([build + '/mksetup', '-L', repo + '/lang'] + ([] if '-c' in a else ['-c', 'none']) + list(a), capture_output=True, text=True, input=stdin)


r = setup('-d', B, '-n', 'Test BBS', '-s', 'Test Sysop', '-y')
check('mksetup -y makes the BBS: exit 0, and says how to try it', r.returncode == 0 and 'mk -L' in r.stdout, r.stdout + r.stderr)
need = ['config.mk', 'messages.mk', 'files.mk', 'american.lc', 'mkmenu.lc', 'limits.ctl', 'newuser.q-a', 'menus/top.mnu', 'txtfiles/welcome.asc', 'txtfiles/goodbye.asc', 'txtfiles/newuser1.asc',
        'files/area01/readme.txt', 'files/area01/files.bbs', 'msgs/gen.mer', 'msgs/sys.mer', 'users.bbs', 'node1']
check('the folders and files are there', all(os.path.exists(B + '/' + n) for n in need), [n for n in need if not os.path.exists(B + '/' + n)])
has_lua = 'sample Lua program' in r.stdout          # mksetup knows the interpreters it was built with (-dMKLUA, -dMKBASIC)
has_bas = 'sample BASIC program' in r.stdout
has_pas = 'sample door' in r.stdout
print('note: this mksetup has Pascal: %s, Lua: %s, BASIC: %s' % (has_pas, has_lua, has_bas))
check('the sample programs are there when mksetup has their interpreters (Pascal: the game; Lua: the game with its word lists; BASIC), else they are not',
      os.path.exists(B + '/games/cowsandbulls.pas') == has_pas and
      all(os.path.exists(B + '/games/' + n) == has_lua for n in ('wordguess.lua', 'wordguess-guesses.txt', 'wordguess-answers.txt')) and
      os.path.exists(B + '/games/doctor.bas') == has_bas)
check('the menu is whole records of 167 bytes (a header and 16 items and the sample programs with the version)', os.path.getsize(B + '/menus/top.mnu') == 167 * (1 + 16 + 1 + has_pas + has_lua + has_bas), os.path.getsize(B + '/menus/top.mnu'))
check('the screens are one short line', open(B + '/txtfiles/welcome.asc').read().strip() == 'Welcome to Test BBS' and open(B + '/txtfiles/goodbye.asc').read().strip() == 'Thank you for visiting Test BBS')
check('the example file and its list', 'files.bbs' not in open(B + '/files/area01/files.bbs').read().split()[0] and open(B + '/files/area01/files.bbs').read().startswith('readme.txt'))

# the configuration, read back
cj = work + '/cj'
os.makedirs(cj)
r = setup('-d', work + '/' + 'a' * 60, '-y')
check('a folder name that is too long for the configuration is refused with the reason', r.returncode == 1 and 'too long' in r.stderr, r.stderr)
subprocess.run([build + '/mkcfgcvt', '-y', '1', '5'], env=dict(os.environ, MK=B, MKJSON=cj), check=True, capture_output=True)
d = json.load(open(cj + '/bbsconfig.json', encoding='utf-8'))
c = d['config']
check('the configuration: name, sysop, language, the paths of the folder', c['SystemName'] == 'Test BBS' and c['SysopName'] == 'Test Sysop' and c['LangFile'][0] == 'american' and c['MsgPath'][0] == B + '/msgs/'
      and c['MenuPath'][0] == B + '/menus/' and c['TxtPath'][0] == B + '/txtfiles/', {k: c.get(k) for k in ('SystemName', 'SysopName', 'LangFile', 'MsgPath')})
m = d['messages']
ks = sorted(m, key=int)
named = [k for k in ks if m[k]['Name']]
check('two message areas: General Messages and Comments to the Sysop, Merlin bases, local only', [m[k]['Name'] for k in named] == ['General Messages', 'Comments to the Sysop'] and all(m[k]['MsgBaseType'] == 'M' and m[k]['MsgType'] == 0 for k in named), [(m[k]['Name'], m[k]['MsgBaseType']) for k in named])
check('no purge by age or count in them', all(m[k]['DaysKept'] == 0 and m[k]['RcvdDays'] == 0 and m[k]['MsgsKept'] == 0 for k in named))
f = d['files']
fk = [k for k in sorted(f, key=int) if f[k]['Name']]
check('one file area: Example Files in files/area01', len(fk) == 1 and f[fk[0]]['FilePath'] == B + '/files/area01/', [(f[k]['Name'], f[k]['FilePath']) for k in fk])

# not over an existing configuration
h0 = hashlib.sha1(open(B + '/config.mk', 'rb').read()).hexdigest()
r = setup('-d', B, '-y')
check('a folder that has a configuration is refused: exit 2, nothing changed', r.returncode == 2 and 'configuration already' in r.stderr and hashlib.sha1(open(B + '/config.mk', 'rb').read()).hexdigest() == h0, r.stderr)
r = setup('-d', tmp + '/x', '-l', 'klingon', '-y')
check('a language that is not there: exit 1', r.returncode == 1 and not os.path.exists(tmp + '/x/config.mk'), r.stderr)
r = setup('-d', tmp + '/eng', '-l', 'english', '-y')
check('-l english: english.lc and the language in the configuration', r.returncode == 0 and os.path.exists(tmp + '/eng/english.lc') and not os.path.exists(tmp + '/eng/american.lc'), r.stdout + r.stderr)
r = setup(stdin=tmp + '/ask\nAsk BBS\nAsk Sysop\nenglish\n')
check('without -y the questions are asked (folder, name, sysop, language)', r.returncode == 0 and os.path.exists(tmp + '/ask/config.mk') and 'Ask BBS' in open(tmp + '/ask/txtfiles/welcome.asc').read(), r.stdout + r.stderr)


# a caller, through the real mk on a pty, started from another directory
class Term:
    def __init__(self, bbs, cwd):
        self.buf = b''
        pid, self.fd = pty.fork()
        if pid == 0:
            os.chdir(cwd)
            os.environ.update(MK=bbs, TERM='xterm')
            os.execv(build + '/mk', ['mk', '-L'])
        self.pid = pid

    def drain(self, t):
        end = time.time() + t
        while time.time() < end:
            r, _, _ = select.select([self.fd], [], [], 0.1)
            if r:
                try:
                    self.buf += os.read(self.fd, 65536)
                except OSError:
                    return

    def settle(self, quiet=0.6, limit=6):
        end = time.time() + limit
        last = len(self.buf)
        stable = time.time()
        while time.time() < end and time.time() - stable < quiet:
            self.drain(0.1)
            if len(self.buf) != last:
                last = len(self.buf)
                stable = time.time()

    def send(self, s, t=1.3):
        self.settle()
        for _ in range(4):                       # a page is waiting: More? (Y)es (N)o (C)ontinuous?
            if self.text().rstrip().endswith('Continuous?'):
                os.write(self.fd, b'C')
                self.settle()
        os.write(self.fd, s.encode())
        self.drain(t)

    def text(self):
        return re.sub(rb'\x1b\[[0-9;?]*[A-Za-z]', b'', self.buf).decode('latin-1')


# the data files are not there yet: mk makes them in the BBS folder, not in the directory it was started from
for n_ in ('users.bbs', 'extusers.bbs', 'usersidx.bbs', 'useron.bbs', 'timelog.bbs', 'lastread.bbs'):
    os.remove(B + '/' + n_)
t = Term(B, cwd)
t.drain(3)
for k in ('Test User\r', 'Y\r', 'Dayton OH\r', 'N\r', 'N\r', '\r', '\r', '\r', '513-555-1234\r', '513-555-1234\r', '01/01/80\r', 'M\r', 'secret1\r', 'secret1\r', 'Y\r', '\r', '\r', '\r'):
    t.send(k)
s = t.text()
check('a new caller is registered (name, city, phones, password) without an error from the questionnaire', 'Command >' in s and 'Error in Questionaire' not in s and 'Time Limit Exceeded' not in s, s[-500:])
check('the welcome and the registration screens are shown', 'Welcome, new caller' in s and 'Welcome to Test BBS' in s)
check('the menu: the title, the current areas (names from \\kY and \\kZ), the items in two columns', 'Main menu' in s and 'Messages: General Messages   Files: Example Files' in s and '(R)ead messages                 (P)ost a message' in s, s[-900:])
if has_bas:
    t.send('K')                                          # the BASIC sample: it greets, answers, and ends on BYE
    t.send('I am happy about my dog\r')
    s = t.text()
    check('K runs the BASIC sample (the Doctor answers: the keyword, the words turned around)', 'I AM THE DOCTOR' in s and 'WHY DO YOU SAY YOU ARE HAPPY ABOUT YOUR DOG' in s, s[-400:])
    t.send('bye\r')
    s = t.text()
    check('... and BYE ends it', 'GOODBYE.  I HOPE IT HELPED' in s, s[-300:])
    t.send('\r')
if has_lua:
    t.send('O')                                          # the Lua sample: the word game starts; q gives up
    s = t.text()
    check('O runs the Lua sample (the word game starts)', 'WORD' in s.upper() and 'Error' not in s, s[-400:])
    t.send('C')                                          # the pager of mk (More?) may be asking, if the menu and the game fill the screen
    t.send('q\r')                                        # q gives up the game
    t.send('q\r')
    t.send('\r')
t.send('R')
s = t.text()
check('R reads the first message area (a new caller starts in area 1)', 'Reading message area 1 - General Messages' in s and 'security to read' not in s, s[-300:])
t.send('Q')
t.send('F')
s = t.text()
check('F lists the files of the area: the example file with its description', 'readme.txt' in s and 'An example file' in s, s[-1500:])
t.send('\r')
t.send('G')
s = t.text()
check('G says goodbye with the screen', 'Thank you for visiting Test BBS' in s, s[-300:])
t.drain(1.5)
try:
    os.waitpid(t.pid, os.WNOHANG)
except OSError:
    pass
check('nothing was written in the directory mk was started from but the exitinfo of the node (the data files are in the BBS folder)', set(os.listdir(cwd)) <= {'exitinfo.bbs'}, os.listdir(cwd))
check('the user file in the BBS folder has the one caller', os.path.getsize(B + '/users.bbs') == 158 and os.path.getsize(B + '/extusers.bbs') == 614, (os.path.getsize(B + '/users.bbs'), os.path.getsize(B + '/extusers.bbs')))
# the account of the sysop and the listener configuration
S = tmp + '/sys'
r = setup('-d', S, '-n', 'Sys BBS', '-s', 'Boss Man', '-p', 'sysop1', '-y')
check('-p: the account of the sysop is made, the passwords are shown once', r.returncode == 0 and 'Boss Man' in r.stdout and 'password  sysop1' in r.stdout and 'Sysop monitor:' in r.stdout, r.stdout + r.stderr)
u = open(S + '/users.bbs', 'rb').read()
check('the account: the name, the password, security level 110, one record in users.bbs, extusers.bbs and usersidx.bbs', len(u) == 158 and u[1:1 + u[0]] == b'Boss Man' and u[63:63 + u[62]] == b'sysop1' and int.from_bytes(u[132:134], 'little') == 110
      and os.path.getsize(S + '/extusers.bbs') == 614 and os.path.getsize(S + '/usersidx.bbs') == 8, (len(u), u[:12], int.from_bytes(u[132:134], 'little')))
lj = json.load(open(S + '/mklisten.json'))
mon = [p_ for p_ in lj['ports'] if p_['type'] == 'sysop'][0]
mp = re.search(r'Sysop monitor:.*password\s+(\S+)', r.stdout).group(1)
check('mklisten.json: mode 600, a telnet port and the sysop monitor on 127.0.0.1 with the sha1 of the password that was shown', oct(os.stat(S + '/mklisten.json').st_mode & 0o777) == '0o600' and lj['workdir'] == S
      and mon['bind'] == '127.0.0.1' and mon['password'] == 'sha1:' + hashlib.sha1(mp.encode()).hexdigest() and any(p_['type'] == 'telnet' for p_ in lj['ports']), lj)
r2 = subprocess.run([build + '/mklisten', '-c', S + '/mklisten.json', '-t'], capture_output=True, text=True)
check('mklisten -t accepts it', r2.returncode == 0, r2.stdout + r2.stderr)
r = setup('-d', tmp + '/nolisten', '-N', '-y')
check('-N: no mklisten.json, no account without -u', r.returncode == 0 and not os.path.exists(tmp + '/nolisten/mklisten.json') and os.path.getsize(tmp + '/nolisten/users.bbs') == 0, r.stdout + r.stderr)
r = setup('-d', tmp + '/shortpw', '-u', '-p', 'ab', '-y')
check('a password that is too short is refused (exit 1)', r.returncode == 1 and 'password' in r.stderr and not os.path.exists(tmp + '/shortpw/config.mk'), r.stderr)
r = setup('-d', tmp + '/made', '-u', '-y')
check('-u without -p: a password is made up and shown', r.returncode == 0 and re.search(r'Sysop account:.*password\s+\S{10}', r.stdout), r.stdout)
t = Term(S, tmp)
t.drain(3)
for k in ('Boss Man\r', 'sysop1\r', '\r', '\r', '\r'):
    t.send(k)
s_ = t.text()
check('the sysop logs on with the password and gets the menu (no registration)', 'Command >' in s_ and 'Main menu' in s_ and 'not found in the user records' not in s_, s_[-500:])
# -a: the FTN address: the main address, the mailer on (listen, tosser), the domain; mkbinkcfg can then write the settings of mkbink
r = setup('-d', tmp + '/ftn', '-N', '-a', '1:2/3.4@FidoNet', '-y')
check('-a 1:2/3.4@FidoNet: done, and it says the mailer is on', r.returncode == 0 and '1:2/3.4@fidonet' in r.stdout and 'mailer is on' in r.stdout, r.stdout + r.stderr)
bk = subprocess.run([build + '/mkbinkcfg', '-n'], capture_output=True, text=True, env=dict(os.environ, MK=tmp + '/ftn'))
check('... mkbinkcfg reads it: the address, the domain, listening on 24554', bk.returncode == 0 and 'address 1:2/3.4' in bk.stdout and 'domain fidonet' in bk.stdout and 'listen yes' in bk.stdout and 'port 24554' in bk.stdout, bk.stdout + bk.stderr)
r = setup('-d', tmp + '/noftn', '-N', '-y')
bk = subprocess.run([build + '/mkbinkcfg', '-o', tmp + '/noftn/mkbink.conf'], capture_output=True, text=True, env=dict(os.environ, MK=tmp + '/noftn'))
check('without -a the mailer is not enabled (mkbinkcfg: exit 3, nothing written)', bk.returncode == 3 and 'not enabled' in bk.stdout and not os.path.exists(tmp + '/noftn/mkbink.conf'), bk.stdout + bk.stderr)
for bad in ('1:2', 'x:y/z', '0:1/1', '1:2/3@', '1:2/70000'):
    r = setup('-d', tmp + '/bad', '-N', '-a', bad, '-y')
    check('-a %s is refused (exit 1, nothing made)' % bad, r.returncode == 1 and 'is not zone:net/node' in r.stderr and not os.path.exists(tmp + '/bad/config.mk'), r.stdout + r.stderr)
r = setup(stdin=tmp + '/askftn\nAsk BBS\nAsk Sysop\nenglish\nn\n2:240/1\nn\n')
check('the question for the FTN address: 2:240/1 is taken', r.returncode == 0 and '2:240/1' in r.stdout and 'FTN address' in r.stdout, r.stdout + r.stderr)

# -c: the listener configuration of the system (the package's copy of mklisten.example.json) gets the folder of this BBS
sysl = tmp + '/sys-mklisten.json'
shutil.copy(repo + '/mklisten.example.json', sysl)
r = setup('-d', tmp + '/lsn', '-N', '-c', sysl, '-y')
txt = open(sysl).read()
check('-c FILE: "/bbs/ra" is the BBS folder in the ports, workdir and mailer; the old file is FILE.orig',
      r.returncode == 0 and '"/bbs/ra"' not in txt and txt.count('"' + tmp + '/lsn"') >= 10 and os.path.exists(sysl + '.orig') and '"/bbs/ra"' in open(sysl + '.orig').read(), r.stdout + r.stderr)
check('... the file is still JSON (the comments are keys), and the other lines are as they were',
      json.loads(re.sub(r'\s+$', '', txt))['workdir'] == tmp + '/lsn' and json.loads(txt)['mk'] == '/usr/local/bin/mk' and json.loads(txt)['ports'][0]['port'] == 2323, txt[:300])
r = setup('-d', tmp + '/lsn2', '-N', '-c', sysl, '-y')
check('a second BBS leaves it alone (no "/bbs/ra" any more): nothing said about the listener', r.returncode == 0 and 'Listener:' not in r.stdout and tmp + '/lsn2' not in open(sysl).read(), r.stdout)
os.chmod(sysl, 0o400)
shutil.copy(repo + '/mklisten.example.json', sysl + '2'); os.chmod(sysl + '2', 0o400)
r = setup('-d', tmp + '/lsn3', '-N', '-c', sysl + '2', '-y')
check('a file that cannot be written: the command that does it is shown, the BBS is made', r.returncode == 0 and 'could not be changed' in r.stdout and 'sed -i.orig' in r.stdout and os.path.exists(tmp + '/lsn3/config.mk'), r.stdout)
r = setup('-d', tmp + '/lsn4', '-N', '-c', tmp + '/not-there.json', '-y')
check('a file that is not there: nothing said, the BBS is made', r.returncode == 0 and 'Listener:' not in r.stdout and os.path.exists(tmp + '/lsn4/config.mk'), r.stdout)

print('failures: %d' % fails)
sys.exit(1 if fails else 0)
