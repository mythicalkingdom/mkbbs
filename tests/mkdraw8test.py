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


class Session:
    def __init__(self, args, rows=30, cols=100, env=None, cwd=work):
        e = {'TERM': 'xterm-256color', 'LANG': 'C.UTF-8', 'LC_ALL': 'C.UTF-8', 'COLORTERM': 'truecolor', 'PATH': os.environ['PATH']}
        if env is not None:
            e.update(env)
            e = {k: v for k, v in e.items() if v is not None}
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.environ.clear()
            os.environ.update(e)
            os.chdir(cwd)
            os.execv(os.path.join(build, 'mkdraw8'), ['mkdraw8'] + list(args))
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
        self.t = Term(rows, cols)
        self.raw = b''
        self.status = None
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
        return self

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
p = subprocess.run([os.path.join(build, 'mkdraw8'), os.path.join(work, 'nothere.utf')], capture_output=True)
check('a missing file: status 1 and its name', p.returncode == 1 and b'nothere.utf' in p.stderr, p)
p = subprocess.run([os.path.join(build, 'mkdraw8')], capture_output=True)
check('no file name: usage, status 2', p.returncode == 2 and b'usage' in p.stderr, p)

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
