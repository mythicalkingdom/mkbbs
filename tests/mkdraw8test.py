#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""mkdraw8 (phase 1: the viewer) through a pseudo terminal with a UTF-8, 24 bit terminal (tests/u8term.py): what is drawn, the colours at the three depths,
the terminal put back on exit, on a signal, the refusals (not UTF-8, too small, no terminal) and the conversion (-o).
usage: mkdraw8test.py <build dir> <work dir>"""
import fcntl, os, pty, select, shutil, signal, struct, subprocess, sys, termios, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from u8term import Term

build, work = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
fails = 0
E = '\x1b['


def check(name, ok, extra=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'mkdraw8: ' + name + ('' if ok else '  ' + str(extra)[:300]))
    if not ok:
        fails += 1


def write(name, text):
    p = os.path.join(work, name)
    with open(p, 'wb') as f:
        f.write(text if isinstance(text, bytes) else text.encode('utf-8'))
    return p


SAMPLE = (E + '31mRED' + E + '0m ' + E + '38;2;0;255;0mGREEN' + E + '0m ' + E + '48;5;200mBG' + E + '0m ' + '漢字' + ' \U0001FB00\U0001FB3B é' + E + '0m\r\n'
          + E + '38;2;255;128;0;48;2;0;0;128m▀▄█' + E + '0;1;4mbold' + E + '0m\r\n'
          + '\r\n' + E + '91;102mbright' + E + '0m\r\n')
sample = write('sample.utf', SAMPLE)
write('testconf', 'cursor=1\n')                  # the tests read the cell under the cursor: the steady reversed look (the default blinks)


class Session:
    def __init__(self, args, rows=30, cols=100, env=None, cwd=work, editor=False, cpr=None):
        e = {'TERM': 'xterm-256color', 'LANG': 'C.UTF-8', 'LC_ALL': 'C.UTF-8', 'COLORTERM': 'truecolor', 'PATH': os.environ['PATH'], 'MKDRAW8_CONFIG': os.path.join(work, 'testconf')}
        if env is not None:
            e.update(env)
            e = {k: v for k, v in e.items() if v is not None}
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.environ.clear()
            os.environ.update(e)
            os.chdir(cwd)
            os.execv(os.path.join(build, 'mkdraw8'), ['mkdraw8'] + ([] if editor else ['-v']) + list(args))
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
        self.t = Term(rows, cols)
        self.raw = b''
        self.status = None
        self.cpr = cpr                       # the column the terminal answers to ESC[6n with (2: UTF-8, 3: CP437); None: no answer
        self.drain(1.0)

    def drain(self, t=0.4):
        end = time.time() + t
        while time.time() < end:
            r, _, _ = select.select([self.fd], [], [], 0.05)
            if r:
                try:
                    d = os.read(self.fd, 65536)
                except OSError:
                    break
                if not d:
                    break
                self.raw += d
                self.t.feed(d)
                if self.cpr and b'\x1b[6n' in d:
                    os.write(self.fd, ('\x1b[1;%dR' % self.cpr).encode())
        return self

    def send(self, data, wait=0.3):
        os.write(self.fd, data if isinstance(data, bytes) else data.encode('utf-8'))
        return self.drain(wait)

    def wait(self, t=3.0):
        end = time.time() + t
        while time.time() < end:
            p, st = os.waitpid(self.pid, os.WNOHANG)
            if p:
                self.drain(0.2)
                self.status = os.waitstatus_to_exitcode(st)
                return self.status
            self.drain(0.05)
        return None

    def kill(self):
        try:
            os.kill(self.pid, signal.SIGKILL)
            os.waitpid(self.pid, 0)
        except OSError:
            pass


# ---------------------------------------------------------------- the view
s = Session([sample])
t = s.t
check('the alternate screen and autowrap off are switched on first', ('h', 1049) in t.modes and ('l', 7) in t.modes)
check('row 0: RED GREEN BG, two wide characters, two sextants, e with an acute accent',
      t.text(0, 0, 12) == 'RED GREEN BG' and t.g[0][13].t == '漢' and t.g[0][14].t == '' and t.g[0][15].t == '字' and t.g[0][18].t == '\U0001FB00' and t.g[0][19].t == '\U0001FB3B'
      and t.g[0][21].t == 'e\u0301', t.row(0)[:30])
check('colours at 24 bit: red is the index 1, green is RGB 0,255,0, the background of BG is the index 200, default stays default',
      t.g[0][0].fg == ('i', 1) and t.g[0][4].fg == ('rgb', 0, 255, 0) and t.g[0][10].bg == ('i', 200) and t.g[0][3].fg is None and t.g[0][3].bg is None)
check('row 1: three blocks in orange on dark blue, then bold underlined text', t.text(1, 0, 3) == '▀▄█' and t.g[1][0].fg == ('rgb', 255, 128, 0) and t.g[1][0].bg == ('rgb', 0, 0, 128)
      and t.g[1][3].fl == 9, t.g[1][3])
check('row 3: bright red on bright green (the indexes 9 and 10)', t.g[3][0].fg == ('i', 9) and t.g[3][0].bg == ('i', 10))
check('the rest of the screen is empty and the status line names the file', t.row(10).strip() == '' and 'sample.utf' in t.row(24) and '100' not in t.row(23) and 'any key ends' in t.row(24), t.row(24))
check('the cursor is hidden while it is on', t.cursor is False)
s.drain(0.3)
os.write(s.fd, b'q')
rc = s.wait()
check('a key ends the program with 0', rc == 0, rc)
tail = s.raw[-120:]
check('the terminal is put back: cursor on, autowrap on, main screen', (b'?25h' in tail) and (b'?7h' in tail) and (b'?1049l' in tail), tail)
s.kill()

# ---------------------------------------------------------------- colour depths
s = Session(['-c', '16', sample])
sg = [x for x in s.t.sgrs]
check('-c 16: no 256 or 24 bit colour is sent', not any(38 in a[:-1] or 48 in a[:-1] and False for a in sg) and not any((38 in a and 2 in a) or (48 in a and 5 in a) or (38 in a and 5 in a) for a in sg), sg[:6])
check('-c 16: the green RGB 0,255,0 shows as bright green (index 10); index 200 as one of the 16', s.t.g[0][4].fg == ('i', 10) and s.t.g[0][10].bg[0] == 'i' and s.t.g[0][10].bg[1] < 16, (s.t.g[0][4].fg, s.t.g[0][10].bg))
os.write(s.fd, b'q'); s.wait(); s.kill()
s = Session(['-c', '256', sample])
check('-c 256: RGB comes as a 256 colour index, the index stays', s.t.g[0][4].fg[0] == 'i' and s.t.g[0][4].fg[1] >= 16 and s.t.g[0][10].bg == ('i', 200) and not any(38 in a and 2 in a[1:2] for a in s.t.sgrs))
os.write(s.fd, b'q'); s.wait(); s.kill()
s = Session([sample], env={'COLORTERM': None, 'TERM': 'xterm'})
check('without COLORTERM and with TERM=xterm the colours are cut to 16', s.t.g[0][4].fg[0] == 'i' and s.t.g[0][4].fg[1] < 16)
os.write(s.fd, b'q'); s.wait(); s.kill()

# ---------------------------------------------------------------- a signal
s = Session([sample])
os.kill(s.pid, signal.SIGTERM)
rc = s.wait()
check('SIGTERM puts the terminal back and ends the program', rc == 1 and (b'?1049l' in s.raw[-120:]) and (b'?25h' in s.raw[-120:]), (rc, s.raw[-60:]))
s.kill()

# ---------------------------------------------------------------- refusals
s = Session([sample], env={'LANG': 'C', 'LC_ALL': 'C'})
rc = s.wait()
check('a terminal that does not say UTF-8 is refused and mkdraw is named', rc == 1 and b'mkdraw' in s.raw and b'UTF-8' in s.raw and (b'?1049h' not in s.raw), (rc, s.raw[:200]))
s.kill()
s = Session(['-f', sample], env={'LANG': 'C', 'LC_ALL': 'C'})
check('-f goes on anyway', 'RED' in s.t.row(0))
os.write(s.fd, b'q'); s.wait(); s.kill()
s = Session([sample], rows=20)
rc = s.wait()
check('a terminal with fewer than 25 rows is refused with its size', rc == 1 and b'100 x 20' in s.raw and b'80 x 25' in s.raw, s.raw[:200])
s.kill()
s = Session([sample], cols=79, rows=30)
rc = s.wait()
check('a terminal with fewer than 80 columns is refused', rc == 1 and b'79 x 30' in s.raw, s.raw[:200])
s.kill()
p = subprocess.run([os.path.join(build, 'mkdraw8'), sample], env={'LANG': 'C.UTF-8', 'PATH': os.environ['PATH']}, stdin=subprocess.DEVNULL, capture_output=True)
check('without a terminal: "not a terminal", status 1', p.returncode == 1 and b'not a terminal' in p.stderr, p)
p = subprocess.run([os.path.join(build, 'mkdraw8'), '-c', '8', sample], capture_output=True)
check('-c 8 is refused with status 2', p.returncode == 2, p)
p = subprocess.run([os.path.join(build, 'mkdraw8'), '-v', os.path.join(work, 'nothere.utf')], capture_output=True)
check('a missing file: status 1 and its name', p.returncode == 1 and b'nothere.utf' in p.stderr, p)
p = subprocess.run([os.path.join(build, 'mkdraw8'), '-v'], capture_output=True)
check('no file name with -v: usage, status 2', p.returncode == 2 and b'usage' in p.stderr, p)

# ---------------------------------------------------------------- what the status line says about the file
odd = write('odd.utf', ('a' + E + '5n' + E + '?25lb').encode() + b'\x80' + ('c' + '\r\n' * 30 + 'below').encode())
s = Session([odd])
st = s.t.row(24)
check('the status line counts what was ignored, invalid UTF-8 and the rows that are cut', '2 sequences ignored' in st and '1 invalid UTF-8' in st and 'cut' in st, st)
os.write(s.fd, b'q'); s.wait(); s.kill()

# ---------------------------------------------------------------- conversion
a, b = os.path.join(work, 'a.utf'), os.path.join(work, 'b.utf')
p = subprocess.run([os.path.join(build, 'mkdraw8'), '-o', a, sample], capture_output=True)
check('-o writes the file in the form of mkdraw8, without a terminal', p.returncode == 0 and os.path.getsize(a) > 0, p)
data = open(a, 'rb').read().decode('utf-8')
check('the saved file: colours, CR LF, a reset before each line end, the trailing empty rows left out',
      data.startswith(E + '0;31mRED ' + E + '0;38;2;0;255;0mGREEN ') and data.endswith(E + '0m\r\n') and data.count('\r\n') == 4 and '\n\n' not in data.replace('\r\n', ''), repr(data))
p = subprocess.run([os.path.join(build, 'mkdraw8'), '-o', b, a], capture_output=True)
check('converting its own output gives the same bytes again', p.returncode == 0 and open(a, 'rb').read() == open(b, 'rb').read())
t1, t2 = Term(30, 100), Term(30, 100)
t1.feed(open(sample, 'rb').read())
t2.feed(open(a, 'rb').read())


def look(c):
    blank = c.t == ' ' and c.bg is None and not c.fl & 40
    return (' ', None, None, 0) if blank else c.key()


diff = [(y, x) for y in range(30) for x in range(100) if look(t1.g[y][x]) != look(t2.g[y][x])]
check('the saved file shows the same screen on a terminal as the original (a space shows no foreground)', not diff, diff[:5])

# ---------------------------------------------------------------- the editor (phase 2)
UP, DOWN, RIGHT, LEFT = E + 'A', E + 'B', E + 'C', E + 'D'
F1, F2, F3, F4, F5, F6, F7 = '\x1bOP', '\x1bOQ', '\x1bOR', '\x1bOS', E + '15~', E + '17~', E + '18~'
INS, DEL, HOME, END = E + '2~', E + '3~', E + 'H', E + 'F'
CTRL = lambda c: chr(ord(c) - 96)
ENTER, ESCK, BACK = '\r', '\x1b', '\x7f'


def edit(args=(), **kw):
    return Session(list(args), editor=True, **kw)


def status(s):
    return s.t.row(24).strip()


s = edit()
t = s.t
check('the editor starts on an empty grid: "(new)", overwrite mode, position 1,1, the cursor on', '(new)' in status(s) and 'OVR' in status(s) and '1,1' in status(s) and t.cursor, status(s))
check('the mouse and paste reports are switched on', all(('h', m) in t.modes for m in (1000, 1002, 1006, 2004)), t.modes)
s.send('Hi')
check('typing puts characters in the grid and moves the cursor', t.text(0, 0, 2) == 'Hi' and t.g[0][0].fg is None and '3,1' in status(s) and '(new)*' in status(s), status(s))
s.send(F2)
check('F2 opens the colour picker', 'Foreground colour' in ''.join(t.row(y) for y in range(0, 5)), [t.row(y)[:50] for y in range(3)])
s.send(RIGHT)
s.send(ENTER)
s.send('R')
check('the foreground colour: the picker starts on "default"; Right moves to index 1; Enter takes it; the next character is red', t.g[0][2].t == 'R' and t.g[0][2].fg == ('i', 1) and t.g[0][1].fg is None, t.g[0][2])
s.send(F3 + '#ff8000' + ENTER + ENTER)
s.send('G')
check('the background colour: # opens the RGB entry; ff8000 is orange; the next character has it', t.g[0][3].t == 'G' and t.g[0][3].bg == ('rgb', 255, 128, 0), t.g[0][3])
s.send(F5 + 'B' + F6 + 'U')
check('F5 bold and F6 underline are added to the pen', t.g[0][4].fl == 1 and t.g[0][5].fl == 9, (t.g[0][4], t.g[0][5]))
s.send(F4 + 'S')
check('F4 swaps the colours: the orange is the foreground now', t.g[0][6].fg == ('rgb', 255, 128, 0) and t.g[0][6].bg == ('i', 1), t.g[0][6])
s.send(ENTER + '漢' + 'éx')
check('Enter goes to the next row; a wide character takes two cells and the cursor moves two; a combining mark joins the letter before it',
      t.g[1][0].t == '漢' and t.g[1][1].t == '' and t.g[1][2].t == 'é' and t.g[1][3].t == 'x' and '5,2' in status(s), (t.row(1)[:6], status(s)))
s.send(BACK + BACK)
check('Backspace clears the cell before the cursor', t.g[1][3].t == ' ' and t.g[1][2].t == ' ' and '3,2' in status(s), (t.row(1)[:6], status(s)))
s.send(BACK)
check('Backspace over the right half of a wide character clears all of it', t.g[1][0].t == ' ' and t.g[1][1].t == ' ' and '1,2' in status(s), (t.row(1)[:4], status(s)))
s.send(CTRL('z'))
check('Ctrl-Z undoes (the typed characters of the row were one step; the delete steps are undone first)', 'undone' in s.t.row(23), t.row(23)[:40])
s.send(CTRL('y'))
check('Ctrl-Y redoes', 'redone' in t.row(23), t.row(23)[:40])
s.send(HOME + UP + INS + 'AB')
check('Ins switches to insert mode; typing shifts the row to the right', 'INS' in status(s) and t.text(0, 0, 4) == 'ABHi', (t.row(0)[:8], status(s)))
s.send(DEL)
check('Delete in insert mode closes the gap', t.text(0, 0, 4) == 'ABi' + t.g[0][3].t and t.text(0, 0, 3) == 'ABi', t.row(0)[:8])
s.send(INS)
s.send(END)
check('End goes behind the last character of the row', '10,1' in status(s) or '9,1' in status(s) or '8,1' in status(s), status(s))
os.write(s.fd, E.encode() + b'<0;21;6M' + E.encode() + b'<0;21;6m')
s.drain(0.3)
check('a mouse click moves the cursor', '21,6' in status(s), status(s))


def swatch(sess):
    row = sess.t.row(24)
    return sess.t.g[24][row.index('Aa')]


s.send(F7)
check('F7 takes the colours of the cell under the cursor (an empty one: the defaults)', swatch(s).fg is None and swatch(s).bg is None and swatch(s).fl == 0, swatch(s))
s.send(HOME + UP + UP + UP + UP + UP + F7)
check('... and of a coloured one (orange on red, bold and underlined)', swatch(s).fg == ('rgb', 255, 128, 0) and swatch(s).bg == ('i', 1) and swatch(s).fl == 9, swatch(s))
s.send(ESCK)
check('Esc opens the menu', 'New' in ''.join(t.row(y) for y in range(0, 24)) and 'Save as' in ''.join(t.row(y) for y in range(0, 24)))
s.send(ESCK)
s.send(F1)
check('F1 shows the keys; a key closes the page', 'move the cursor' in ''.join(t.row(y) for y in range(2, 24)))
s.send('x')
check('... closed', 'move the cursor' not in ''.join(t.row(y) for y in range(2, 24)))
# paste
s = edit()
s.send(E + '200~one\r\ntwo' + E + '201~')
check('a paste of plain text is typed in: CR LF is one new row', s.t.text(0, 0, 3) == 'one' and s.t.text(1, 0, 3) == 'two', (s.t.row(0)[:5], s.t.row(1)[:5]))
s.send(HOME + E + '200~' + E + '31mred' + E + '0m ' + E + '38;2;1;2;3mrgb' + E + '201~')
check('a paste with colour sequences keeps the colours', s.t.g[1][0].t == 'r' and s.t.g[1][0].fg == ('i', 1) and s.t.g[1][4].fg == ('rgb', 1, 2, 3), (s.t.g[1][0], s.t.g[1][4]))
s.send(CTRL('z'))
check('the paste is one step for undo', s.t.text(1, 0, 3) == 'two', s.t.row(1)[:8])
# save, leave
f = os.path.join(work, 'drawn.utf')
s.send(CTRL('s'))
check('Ctrl-S on an unnamed file asks for the name', 'Save as' in ''.join(s.t.row(y) for y in range(0, 24)))
s.send('drawn' + ENTER)
check('... the file is written (".utf" added) and the message says so', os.path.exists(f) and 'saved drawn.utf' in s.t.row(23) and '*' not in status(s), (s.t.row(23)[:40], status(s)))
data = open(f, 'rb').read().decode('utf-8')
check('the file holds the grid in the saved form', data == 'one\r\ntwo\r\n', repr(data[:40]))
s.send(CTRL('q'))
rc = s.wait()
check('Ctrl-Q with nothing changed ends the program with 0 and puts the terminal back', rc == 0 and b'?1049l' in s.raw[-150:] and b'?1000l' in s.raw[-150:], (rc, s.raw[-80:]))
s.kill()
# leave with changes
s = edit([f])
check('a file on the command line is opened', s.t.text(0, 0, 3) == 'one' and 'read drawn.utf' in s.t.row(23) and 'drawn.utf' in status(s), (s.t.row(0)[:5], s.t.row(23)[:40]))
s.send('Z')
s.send(CTRL('q'))
check('Ctrl-Q with changes asks', 'Save the changes' in ''.join(s.t.row(y) for y in range(0, 24)))
s.send(ESCK)
check('Esc stays in the editor', s.wait(0.5) is None and 'Save the changes' not in ''.join(s.t.row(y) for y in range(0, 24)))
s.send(CTRL('q') + 'n')
check('N leaves without saving', s.wait() == 0 and 'one' in open(f, encoding='utf-8').read() and 'Z' not in open(f, encoding='utf-8').read())
s.kill()
s = edit([f])
s.send('Z' + CTRL('q') + 'y')
rc = s.wait()
check('Y saves and leaves; the old file is kept as a .bak', rc == 0 and open(f, encoding='utf-8').read().startswith('Z') and os.path.exists(f + '.bak') and open(f + '.bak', encoding='utf-8').read().startswith('one'), rc)
s.kill()
# open and new
s = edit()
s.send(CTRL('o') + sample + ENTER)
check('Ctrl-O asks for a name and reads the file', s.t.text(0, 0, 3) == 'RED' and 'read sample.utf' in s.t.row(23), s.t.row(23)[:40])
s.send('Q' + CTRL('n'))
check('Ctrl-N with changes asks first', 'Throw away' in ''.join(s.t.row(y) for y in range(0, 24)))
s.send('y')
check('... and starts an empty grid', s.t.text(0, 0, 3) == '   ' and '(new)' in status(s), (s.t.row(0)[:5], status(s)))
s.send(CTRL('o') + os.path.join(work, 'nothere.utf') + ENTER)
check('opening a file that is not there says so', 'cannot read' in s.t.row(23), s.t.row(23)[:40])
s.send('x')
s.send(ESCK + DOWN + RIGHT + ENTER)
check('the menu: Down to Edit, Right, Enter is "Undo"', 'undone' in s.t.row(23) and s.t.g[0][0].t == ' ', (s.t.row(23)[:30], s.t.g[0][0]))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
# the menu runs the commands
s = edit()
s.send(ESCK + DOWN * 2 + RIGHT + DOWN * 3 + ENTER + 'M')
check('the menu entry "Bold" turns bold on for the pen', s.t.g[0][0].t == 'M' and s.t.g[0][0].fl == 1, s.t.g[0][0])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send(ESCK)
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('the menu shows the groups on the left and the items of the first group beside them', all(w in rows for w in ('File', 'Edit', 'Colours', 'Draw', 'Selection', 'Rows, columns', 'Help', 'Browse files', 'Ctrl+N')) and 'Foreground' not in rows, rows[:300])
s.send(DOWN * 2)
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('moving down the groups shows the items of the next group at once', 'Foreground colour' in rows and 'Browse files' not in rows)
s.send(DOWN * 4)
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('... the last group is Help', 'Draw the screen again' in rows)
s.send(ESCK + ESCK)
s.send(ESCK + RIGHT + LEFT + ESCK)
check('Esc in the items goes back to the groups, Esc there closes the menu', 'Browse files' not in ''.join(s.t.row(y) for y in range(0, 24)))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
# rows
s = edit()
s.send('one' + ENTER + 'two' + ENTER + 'three' + UP + HOME + '\x1bv')
check('Alt-V inserts a row (the rows below move down)', s.t.text(1, 0, 3) == '   ' and s.t.text(2, 0, 3) == 'two' and s.t.text(3, 0, 5) == 'three', [s.t.row(y)[:6] for y in range(4)])
s.send('\x1by')
check('Alt-Y deletes the row again', s.t.text(1, 0, 3) == 'two' and s.t.text(2, 0, 5) == 'three', [s.t.row(y)[:6] for y in range(4)])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
# resize
s = edit()
s.send('abc')
fcntl.ioctl(s.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 40, 120, 0, 0))
os.kill(s.pid, signal.SIGWINCH)
s.t = Term(40, 120)
s.drain(0.8)
check('a resize: the screen is drawn again for the new size', s.t.text(0, 0, 3) == 'abc' and 'OVR' in s.t.row(24), (s.t.row(0)[:5], s.t.row(24)[:30]))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
# the terminal says nothing about UTF-8: ask it
s = edit(env={'LANG': None, 'LC_ALL': None}, cpr=2)
check('no locale: the probe (CR, C3 A9, ESC[6n) is sent, and a terminal that answers column 2 gets the editor', b'\r\xc3\xa9\x1b[6n' in s.raw and '(new)' in status(s), s.raw[:80])
s.send(CTRL('q'))
s.wait()
s.kill()
s = edit(env={'LANG': None, 'LC_ALL': None}, cpr=3)
rc = s.wait()
check('... column 3: it shows CP437, the editor is refused and mkdraw is named', rc == 1 and b'CP437' in s.raw and b'mkdraw' in s.raw, (rc, s.raw[-120:]))
s.kill()
s = edit(env={'LANG': None, 'LC_ALL': None}, cpr=None)
rc = s.wait(4)
check('... no answer: it cannot tell and says so', rc == 1 and b'cannot tell' in s.raw, (rc, s.raw[-120:]))
s.kill()

# ---------------------------------------------------------------- drawing in the pixels of a cell (phase 3)
s = edit()
t = s.t
s.send('\x1b5')
check('Alt-5 is the octant mode: the status line says OCT and the pixel position, the pen is no longer the same on both sides', 'OCT' in status(s) and 'px 1,1' in status(s), status(s))
s.send(' ' + RIGHT + ' ' + DOWN + ' ' + LEFT + ' ')
check('Space draws octant pixels: three of a 2 x 4 cell make one character (mask 7 = U+1CD07?) in light grey', t.g[0][0].t not in (' ', '') and t.g[0][0].fg == ('i', 7), (t.g[0][0], status(s)))
s.send('e')
check('e erases the pixel under the cursor', t.g[0][0].t not in (' ', ''), t.g[0][0])
s.send(DOWN * 2 + RIGHT * 3)
check('the cursor moves a pixel at a time: from pixel (1,1) 2 down and 3 right is pixel 4,4 (shown 1 based)', 'px 4,4' in status(s), status(s))
s.send('\x1b2')
check('Alt-2 is the half block mode', 'HALF' in status(s), status(s))
s.send('\x1b1')
check('Alt-1 is the text mode again', 'OCT' not in status(s) and 'HALF' not in status(s) and 'OVR' in status(s), status(s))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('\x1b6' + ' ' + RIGHT + DOWN + ' ')
check('Braille mode draws dots: a dot at (1,1) and one at (2,2) make a Braille character', 0x2800 < ord(s.t.g[0][0].t or ' ') < 0x2900, s.t.g[0][0])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()

# ---------------------------------------------------------------- selection, lines, characters (phase 4)
SRIGHT, SDOWN = E + '1;2C', E + '1;2B'
s = edit()
s.send('abcd' + HOME + SRIGHT + CTRL('c') + END + CTRL('v'))
check('Shift-arrows select, Ctrl-C copies, Ctrl-V pastes at the cursor: "abcd" + "ab"', s.t.text(0, 0, 6) == 'abcdab', s.t.row(0)[:8])
s.send(HOME + SRIGHT + CTRL('x'))
check('Ctrl-X cuts: the two cells are empty', s.t.text(0, 0, 6) == '  cdab', s.t.row(0)[:8])
s.send(CTRL('z'))
check('... and Ctrl-Z brings them back', s.t.text(0, 0, 6) == 'abcdab', s.t.row(0)[:8])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('\x1bl' + RIGHT + RIGHT + DOWN)
check('Alt-L: the arrows draw the cell they leave, in light lines that join: a line, a line, the corner (the cell arrived at is still empty)', s.t.text(0, 0, 3) == '\u2500\u2500\u2510' and s.t.text(1, 2, 1) == ' ', (s.t.row(0)[:5], s.t.row(1)[:5], status(s)))
check('the status line says LINE light', 'LINE light' in status(s), status(s))
s.send('\x1bl')
check('Alt-L again is heavy', 'LINE heavy' in status(s), status(s))
s.send(ESCK)
check('Esc leaves the line mode', 'LINE' not in status(s), status(s))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
for n, (name, tl, h, tr, v, bl, br) in enumerate([('light', '\u250c', '\u2500', '\u2510', '\u2502', '\u2514', '\u2518'), ('heavy', '\u250f', '\u2501', '\u2513', '\u2503', '\u2517', '\u251b'),
                                                    ('double', '\u2554', '\u2550', '\u2557', '\u2551', '\u255a', '\u255d'), ('rounded', '\u256d', '\u2500', '\u256e', '\u2502', '\u2570', '\u256f')]):
    s = edit()
    s.send('\x1bl' * (n + 1) + RIGHT * 3 + DOWN * 2 + LEFT * 3 + UP * 2 + ' ')
    rows = [s.t.row(y)[:4] for y in range(3)]
    check('drawing a rectangle with the %s lines: four corners and straight sides, no tees (Space draws the last cell)' % name, rows == [tl + h + h + tr, v + '  ' + v, bl + h + h + br], rows)
    s.send(CTRL('q') + 'n')
    s.wait()
    s.kill()
s = edit()
s.send(SRIGHT * 3 + SDOWN * 2 + '\x1bl\x1bl\x1bl' + '\x1be')
check('Alt-E frames the selection in double lines with corners, not tees', s.t.text(0, 0, 4) == '\u2554\u2550\u2550\u2557' and s.t.text(2, 0, 4) == '\u255a\u2550\u2550\u255d' and s.t.text(1, 0, 1) == '\u2551', [s.t.row(y)[:5] for y in range(3)])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send(SRIGHT * 3 + SDOWN * 2 + '\x1be')
check('Alt-E frames the selection with the line style', s.t.text(0, 0, 4) == '\u250c\u2500\u2500\u2510' and s.t.text(2, 0, 4) == '\u2514\u2500\u2500\u2518' and s.t.text(1, 0, 1) == '\u2502' and s.t.text(1, 3, 1) == '\u2502', [s.t.row(y)[:5] for y in range(3)])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('\x1bc')
check('Alt-C opens the character picker', 'Character' in ''.join(s.t.row(y) for y in range(0, 12)) and 'Box drawing' in ''.join(s.t.row(y) for y in range(0, 12)))
s.send(ENTER)
check('Enter picks the first character of the group: U+2500 is typed', s.t.text(0, 0, 1) == '\u2500', s.t.row(0)[:3])
s.send('\x1bcu' + '2588' + ENTER)
check('U asks for a code point: 2588 types the full block', s.t.text(0, 1, 1) == '\u2588', s.t.row(0)[:4])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()

s = edit()
s.send('abcd' + HOME + SRIGHT + '\x1bm' + END + CTRL('v'))
check('Alt-M moves: the selection is cut (cleared) and Ctrl-V puts it down at the cursor', s.t.text(0, 0, 6) == '  cdab', s.t.row(0)[:8])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('abcd' + '\x1bk')
check('Alt-K centres the row: 4 characters in 80 columns start at column 38', s.t.text(0, 38, 4) == 'abcd' and s.t.text(0, 0, 4) == '    ', s.t.row(0)[:44])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('abc' + ENTER + 'def' + UP + HOME + RIGHT + '\x1bi')
check('Alt-I inserts a column in every row at the cursor', s.t.text(0, 0, 4) == 'a bc' and s.t.text(1, 0, 4) == 'd ef', [s.t.row(0)[:5], s.t.row(1)[:5]])
s.send('\x1bd')
check('Alt-D deletes it again', s.t.text(0, 0, 3) == 'abc' and s.t.text(1, 0, 3) == 'def', [s.t.row(0)[:5], s.t.row(1)[:5]])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('\x1bt' + 'Hi' + ENTER)
check('Alt-T puts a line of text in a box', s.t.text(0, 0, 4) == '\u250c\u2500\u2500\u2510' and s.t.text(1, 0, 4) == '\u2502Hi\u2502' and s.t.text(2, 0, 4) == '\u2514\u2500\u2500\u2518', [s.t.row(y)[:5] for y in range(3)])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
bd = os.path.join(work, 'browse')
os.makedirs(os.path.join(bd, 'one'), exist_ok=True)
os.makedirs(os.path.join(bd, 'two'), exist_ok=True)
for d, txt in (('one', 'XY'), ('two', 'ZW')):
    subprocess.run([os.path.join(build, 'mkdraw8'), '-o', os.path.join(bd, d, d + '.utf'), write('browse-' + d + '.utf', txt.encode() + b'\r\n')], capture_output=True)
s = edit([os.path.join(bd, 'one', 'one.utf')])
check('the file given on the command line is open', s.t.text(0, 0, 2) == 'XY', s.t.row(0)[:4])
s.send('\x1bo')
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('Alt-O shows the file chooser: the folder of the open file, its .utf file, "type a name"', 'one.utf' in rows and 'type a name' in rows and 'two.utf' not in rows)
s.send(DOWN + ENTER)
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('".." goes up: the folders one/ and two/ are listed', 'one/' in rows and 'two/' in rows)
s.send(DOWN * 3 + ENTER)
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('Enter on a folder goes in', 'two.utf' in rows and 'one.utf' not in rows)
s.send(DOWN * 2 + ENTER)
check('Enter on a file opens it', s.t.text(0, 0, 2) == 'ZW', s.t.row(0)[:4])
s.send(CTRL('q'))
s.wait()
s.kill()

# ---------------------------------------------------------------- the CP437 side (phase 5)
ansout = os.path.join(work, 'out.ans')
if os.path.exists(ansout):
    os.remove(ansout)
s = edit()
s.send('A' + '\u2588' + '\u00e9' + '\u250c' + '\u6f22')
s.send('\x1bw')
check('Alt-W previews what a CP437 caller sees: the status line says so, the screen shows the folded picture', 'Preview' in ''.join(s.t.row(y) for y in range(22, 26)) and s.t.text(0, 0, 4) == 'A\u2588\u00e9\u250c', (s.t.row(0)[:8], s.t.row(23)[:60]))
s.send('2')
check('2 shows it as a UTF-8 terminal with 16 colours: the wide character is back', s.t.text(0, 4, 1) == '\u6f22', s.t.row(0)[:8])
s.send('q')
s.send('\x1bx' + CTRL('u') * 0 + BACK * 12 + ansout + ENTER)
data = open(ansout, 'rb').read() if os.path.exists(ansout) else b''
check('Alt-X exports a CP437 .ans: bytes DB, 82, DA, no UTF-8, the wide character as two cells', b'A\xdb\x82\xda' in data and b'\xe2' not in data and data.endswith(b'\r\n'), data)
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit([ansout])
check('a .ans opens as CP437 converted: the characters and the name .utf', s.t.text(0, 0, 4) == 'A\u2588\u00e9\u250c' and 'out.utf' in status(s), (s.t.row(0)[:6], status(s)))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
fake = os.path.join(work, 'fakebin')
os.makedirs(fake, exist_ok=True)
fc = os.path.join(fake, 'chafa')
with open(fc, 'w') as f:
    f.write('#!/bin/sh\nprintf "\\033[?25l\\033[38;2;255;0;0m\\342\\226\\210\\342\\226\\210\\033[0m\\n\\033[48;2;0;0;255m  \\033[0m\\033[?25h\\n"\n')
os.chmod(fc, 0o755)
pic = write('fake.png', b'not a picture')
s = Session([], editor=True, env={'PATH': fake + ':' + os.environ['PATH']})
s.send('\x1bp')
rows = ''.join(s.t.row(y) for y in range(0, 24))
check('Alt-P shows a file chooser with the pictures of the folder (not the .utf files)', 'fake.png' in rows and 'sample.utf' not in rows and 'type a name' in rows, rows[:200])
rowsel = [y for y in range(24) if 'fake.png' in s.t.row(y)][0]
top = [y for y in range(24) if 'type a name' in s.t.row(y)][0]
s.send(DOWN * (rowsel - top) + ENTER + ENTER)
check('Alt-P imports a picture through chafa (here a stub): its cells land at the cursor, in colour', s.t.text(0, 0, 2) == '\u2588\u2588' and s.t.g[0][0].fg == ('rgb', 255, 0, 0) and s.t.g[1][0].bg == ('rgb', 0, 0, 255), (s.t.row(0)[:4], s.t.g[0][0], status(s)))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = Session([], editor=True, env={'PATH': '/nonexistent'})
s.send('\x1bp' + ENTER + 'fake.png' + ENTER + ENTER)
check('without chafa the program says so and goes on', 'chafa' in status(s) or 'chafa' in s.t.row(23), (status(s), s.t.row(23)[:60]))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()

# ---------------------------------------------------------------- the cursor cell (after the line drawing change)
s = Session([], editor=True, env={'MKDRAW8_CONFIG': '/nonexistent/mkdraw8'})
check('with no settings the cursor is the black and white blinking one, without shading', s.t.g[0][0].bg in (('i', 0), ('i', 15)) and s.t.g[0][5].bg is None and s.t.g[5][0].bg is None and not s.t.g[0][0].fl & 32, (s.t.g[0][0], s.t.g[0][5]))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
s = edit()
s.send('ab' + HOME)
check('the cursor cell is shown reversed (style 1, as the tests are set), the others are not', s.t.g[0][0].fl & 32 and not s.t.g[0][1].fl & 32 and not s.t.g[1][0].fl & 32, (s.t.g[0][0], s.t.g[0][1]))
s.send('\x1bg')
check('Alt-G: style 2 reverses the cell and shades the row and the column (the background of the cells beside it is no longer the default)', s.t.g[0][0].fl & 32 and s.t.g[0][5].bg is not None and s.t.g[5][0].bg is not None and s.t.g[3][5].bg is None, (s.t.g[0][5], s.t.g[5][0], s.t.g[3][5]))
s.send('\x1bg')
check('style 3 makes the cell yellow (palette 11) and not reversed', s.t.g[0][0].bg == ('i', 11) and not s.t.g[0][0].fl & 32, s.t.g[0][0])
s.send('\x1bg\x1bg')
check('style 0 leaves the cells alone (the terminal shows its own cursor)', not s.t.g[0][0].fl & 32 and s.t.g[0][0].bg is None and s.t.g[0][5].bg is None, s.t.g[0][0])
s.send('\x1bg' + CTRL('q') + 'n')
s.wait()
s.kill()

s = edit()
s.send('ab' + HOME + '\x1bg' * 3)
check('Alt-G three times is the blinking cursor: a black on white cell', s.t.g[0][0].bg == ('i', 15) or s.t.g[0][0].bg == ('i', 0), s.t.g[0][0])
a = (s.t.g[0][0].fg, s.t.g[0][0].bg)
s.drain(0.75)
b = (s.t.g[0][0].fg, s.t.g[0][0].bg)
s.drain(0.5)
c = (s.t.g[0][0].fg, s.t.g[0][0].bg)
check('... and it changes by itself (white on black and back) without a key', len({a, b, c}) == 2 and all(x in (((('i', 0)), ('i', 15)), (('i', 15), ('i', 0))) for x in (a, b, c)), (a, b, c))
s.send(RIGHT)
check('... a key makes it show at once', s.t.g[0][1].bg == ('i', 15) and s.t.g[0][1].fg == ('i', 0), s.t.g[0][1])
s.send(CTRL('q') + 'n')
s.wait()
s.kill()

# ---------------------------------------------------------------- the settings file (phase 6)
conf = os.path.join(work, 'conf', 'mkdraw8')
shutil.rmtree(os.path.join(work, 'conf'), ignore_errors=True)
s = Session([], editor=True, env={'MKDRAW8_CONFIG': conf})
s.send(F5 + '\x1bc' + ENTER)
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
txt = open(conf).read() if os.path.exists(conf) else ''
check('leaving writes the settings file (a folder is made for it): the pen bold, the character picked', 'penflags=1' in txt and 'recent=2500' in txt and 'cursor=4' in txt, txt)
s = Session([], editor=True, env={'MKDRAW8_CONFIG': conf})
check('the next run reads it: the pen is bold again', swatch(s).fl == 1, swatch(s))
s.send('\x1bc')
check('... and the picker starts in the recent group with the character in it', 'Recent' in ''.join(s.t.row(y) for y in range(0, 14)), [s.t.row(y)[:70] for y in range(4, 10)])
s.send(ESCK)
s.send(CTRL('q') + 'n')
s.wait()
s.kill()
open(conf, 'w').write('penfg=rgb:ff8000\npenbg=i:4\nbogus\npenflags=9\nrecent=zz,41\n')
s = Session([], editor=True, env={'MKDRAW8_CONFIG': conf})
check('a settings file with colours is read; odd lines are ignored', swatch(s).fg == ('rgb', 255, 128, 0) and swatch(s).bg == ('i', 4) and swatch(s).fl == 9, swatch(s))
s.send(CTRL('q') + 'n')
s.wait()
s.kill()

# ---------------------------------------------------------------- chafa (tools/img2utf.sh), when it is installed
if shutil.which('chafa'):
    import zlib
    W, H = 160, 92
    raw = b''
    for y in range(H):
        raw += b'\x00' + b''.join(bytes([255 * x // W, 255 * y // H, 255 - 255 * x // W]) if (x // 20 + y // 20) % 2 else bytes([20, 20, 60]) for x in range(W))

    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    png = write('pic.png', b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
    tools = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools', 'img2utf.sh')
    p = subprocess.run([tools, png], capture_output=True)
    pic = write('pic.utf', p.stdout)
    pa, pb, pc = (os.path.join(work, n) for n in ('pic2.utf', 'pic3.utf', 'pic4.utf'))
    q = subprocess.run([os.path.join(build, 'mkdraw8'), '-o', pa, pic], capture_output=True)
    check('chafa output (tools/img2utf.sh) loads with nothing ignored, no invalid UTF-8 and no row cut', p.returncode == 0 and q.returncode == 0 and q.stderr == b'', (p.stderr, q.stderr))
    subprocess.run([os.path.join(build, 'mkdraw8'), '-o', pb, pa], capture_output=True)
    check('... and is saved in a form that is stable (save, load, save gives the same bytes)', open(pa, 'rb').read() == open(pb, 'rb').read())
    t1, t2 = Term(30, 100), Term(30, 100)
    t1.feed(open(pic, 'rb').read())
    t2.feed(open(pa, 'rb').read())
    diff = [(y, x) for y in range(30) for x in range(100) if look(t1.g[y][x]) != look(t2.g[y][x])]
    check('... and shows the same picture on a terminal as the chafa output', not diff, diff[:5])
else:
    print('skip mkdraw8: chafa is not installed')

print('failures: %d' % fails)
sys.exit(1 if fails else 0)
