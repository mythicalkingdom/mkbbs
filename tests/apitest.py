#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The JSON API, phase 1: the "api" port type of mklisten, mkapi (HTTP, JSON, GET and HEAD only, one request), the token file and mkapitoken (hash only, mode 600, scopes, expiry, addresses), TLS,
the login guard counting bad tokens.  Real programs on a private copy of the sample BBS.   usage: apitest.py <work dir>"""
import json, os, re, shutil, socket, ssl, stat, subprocess, sys, time, hashlib
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import cfgpatch

repo = os.path.realpath(os.path.join(here, '..'))
build = os.path.join(repo, 'build')
src = os.path.join(repo, 'bbs', 'bbsc', 'ra')
if not os.path.isdir(src) or not os.path.exists(build + '/mkapi'):
    print('skip: no sample BBS or mkapi'); sys.exit(0)
work = os.path.abspath(sys.argv[1])
shutil.rmtree(work, ignore_errors=True)
os.makedirs(work)
fails = 0


def check(name, ok, info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ') + 'api: ' + name + ('' if ok else '  ' + str(info)[-500:]))
    if not ok:
        fails += 1


tmp = cfgpatch.short_dir()
ra = tmp + '/r'
shutil.copytree(cfgpatch.snapshot(src), ra, ignore=lambda d, n: [f for f in n if f.lower().startswith(('mkbink.conf', 'mailer.mk', 'events.mk', 'fileecho.mk')) or not os.access(os.path.join(d, f), os.R_OK)])
cfgpatch.fix_sample(ra)
cfgpatch.patch(os.path.join(ra, 'config.mk'), (repo + '/bbs/').encode(), lambda s: (ra + '/').encode() + s[len((src + '/').encode()):] if s.startswith((src + '/').encode()) else b'/nonexistent/' + s[len((repo + '/bbs/').encode()):])
env = dict(os.environ, MK=ra)
TF = ra + '/apitokens.json'
# a file area with files of its own (the first file area of the sample gets a directory)
cj = tmp + '/cj'
os.makedirs(cj)
envj = dict(env, MKJSON=cj)
subprocess.run([build + '/mkcfgcvt', '-y', '1', '5'], env=envj, check=True, capture_output=True)
cd = json.load(open(cj + '/bbsconfig.json', encoding='utf-8'))
FA = int(sorted(cd['files'], key=int)[0])
fdir = tmp + '/f1/'
os.makedirs(fdir)
cd['files'][str(FA)]['FilePath'] = fdir
MA = int(sorted([k for k in cd['messages'] if cd['messages'][k]['Name']], key=int)[0])
cd['messages'][str(MA)]['MsgBaseType'] = 'M'
cd['messages'][str(MA)]['FileId'] = 'api.mer'
cd['messages'][str(MA)]['MsgPathNum'] = 1
# a second message area that a user without flag 31 may not read, and two more file areas: one the user may not view, one he may view and not download
MB = int(sorted([k for k in cd['messages'] if cd['messages'][k]['Name'] and int(k) != MA], key=int)[0])
cd['messages'][str(MB)]['MsgBaseType'] = 'M'
cd['messages'][str(MB)]['FileId'] = 'apib.mer'
cd['messages'][str(MB)]['MsgPathNum'] = 1
cd['messages'][str(MB)]['ReadSec'] = {'Level': 1, 'Flags': 1 << 30}
EC = int([k for k in sorted(cd['messages'], key=int) if cd['messages'][k]['Name'] and cd['messages'][k]['MsgType'] == 3 and int(k) not in (MA, MB) and cd['echo']['EchoArea'].get(k, {}).get('AreaTag')][0])
cd['messages'][str(EC)]['MsgBaseType'] = 'M'
cd['messages'][str(EC)]['FileId'] = 'apic.mer'
cd['messages'][str(EC)]['MsgPathNum'] = 1
cd['echo']['InBoundFiles'] = tmp + '/in/'                        # the inbound directory of the tosser: its dupe.mk
os.makedirs(tmp + '/in', exist_ok=True)
fk = [int(k) for k in sorted(cd['files'], key=int) if cd['files'][k]['Name'] and int(k) != FA]
FB, FC = fk[0], fk[1]
fdirb, fdirc = tmp + '/f2/', tmp + '/f3/'
os.makedirs(fdirb); os.makedirs(fdirc)
cd['files'][str(FB)]['FilePath'] = fdirb
cd['files'][str(FB)]['ViewSec'] = {'Level': 1, 'Flags': 1 << 30}
cd['files'][str(FC)]['FilePath'] = fdirc
cd['files'][str(FC)]['ViewSec'] = {'Level': 1, 'Flags': 0}
cd['files'][str(FC)]['DLSec'] = {'Level': 1, 'Flags': 1 << 30}
json.dump(cd, open(cj + '/bbsconfig.json', 'w', encoding='utf-8'), ensure_ascii=False)
subprocess.run([build + '/mkcfgcvt', '-y', '5', '1'], env=envj, check=True, capture_output=True)
MID = 'M' + ra + '/api.mer'
MIDB = 'M' + ra + '/apib.mer'
MIDC = 'M' + ra + '/apic.mer'
def put(*a):
    subprocess.run([build + '/msgput'] + [x if isinstance(x, bytes) else x.encode() for x in a], check=True)
put('add', MID, 'Alice', 'All', 'Hello world', '0', b'line one|second line with \x82cole|', '0', 'MSGID: 1:110/100 abcd1234')
put('add', MID, 'Bob', 'Carol', 'A secret', '1', 'for your eyes only')
put('add', MID, 'Carol', 'Alice', 'Re: Hello world', '0', 'a reply', '1')
put('add', MID, 'Dave', 'All', 'Deleted one', '0', 'gone')
put('del', MID, '4')
put('add', MIDC, 'Bob', 'Mark May', 'Mail one', '1', 'private mail for you')
put('add', MIDC, 'Carol', 'Mark May', 'Mail two', '0', 'public, to you by name')
put('add', MIDC, 'Bob', 'Dave', 'Not yours', '1', 'for Dave')
put('add', MIDC, 'Mark May', 'Bob', 'Sent by him', '1', 'he wrote this')
put('add', MIDB, 'Eve', 'All', 'In the area nobody may read', '0', 'hidden text')
open(fdirb + 'hidden.zip', 'wb').write(b'h' * 10)
open(fdirc + 'nodl.zip', 'wb').write(b'n' * 10)
for n_, sz in (('alpha.zip', 100), ('Beta.TXT', 2000), ('gamma.lzh', 5), ('unlisted.dat', 7)):
    open(fdir + n_, 'wb').write(b'x' * sz)
open(fdir + 'files.bbs', 'w', encoding='latin-1').write('alpha.zip     The first file\n              with a second line\nBeta.TXT      Beta notes\ngamma.lzh     A \x82cole archive\nGONE.ZIP      listed, not there\n')
os.utime(fdir + 'alpha.zip', (1700000000, 1700000000))


def tool(*a):
    return subprocess.run([build + '/mkapitoken', '-c', ra] + list(a), capture_output=True, text=True)


# --- mkapitoken
r = tool('add', 'dash', '-s', 'status,nodes', '-n', 'the dashboard', '-q')
tok = r.stdout.strip()
check('add: prints the token once (-q: only the token), 6 + 43 characters', r.returncode == 0 and re.fullmatch(r'mkapi_[A-Za-z0-9_-]{43}', tok), r.stdout + r.stderr)
d = json.load(open(TF))
check('the file holds the SHA-256 of the token, never the token', d['tokens'][0]['hash'] == 'sha256:' + hashlib.sha256(tok.encode()).hexdigest() and tok not in open(TF).read())
check('the token file is mode 600', stat.S_IMODE(os.stat(TF).st_mode) == 0o600, oct(os.stat(TF).st_mode))
r = tool('add', 'dash', '-s', 'status')
check('the same id twice is refused', r.returncode == 1 and 'already' in r.stderr, r.stderr)
r = tool('add', 'x', '-s', 'nonsense')
check('an unknown scope is refused', r.returncode == 1 and 'unknown scope' in r.stderr, r.stderr)
r = tool('add', 'x', '-s', 'self:mail')
check('a self: scope needs a user (-u)', r.returncode == 1 and '-u' in r.stderr, r.stderr)
r = tool('add', 'bad id!', '-s', 'status')
check('an id with odd characters is refused', r.returncode == 1)
exp = tool('add', 'old', '-s', 'status', '-e', '2000-01-01', '-q').stdout.strip()
net = tool('add', 'lan', '-s', 'status', '-f', '10.0.0.0/8,192.168.1.5', '-q').stdout.strip()
nodes_only = tool('add', 'nodesonly', '-s', 'nodes', '-q').stdout.strip()
allq = tool('add', 'all', '-s', '*', '-q').stdout.strip()
usr = tool('add', 'mark', '-s', 'self:mail,status', '-u', 'Mark May', '-q').stdout.strip()
r = tool('list')
check('list: scopes, expiry (EXPIRED), addresses, the user, never used; no token', 'old: scopes status expires 2000-01-01 (EXPIRED)' in r.stdout and 'from 10.0.0.0/8, 192.168.1.5' in r.stdout and 'acts for the user Mark May' in r.stdout
      and 'never used' in r.stdout and tok not in r.stdout, r.stdout)

# --- mklisten with api ports
subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', work + '/key.pem', '-out', work + '/cert.pem', '-days', '2', '-subj', '/CN=localhost',
                '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], capture_output=True, check=True)
cfg = {'mk': build + '/mk', 'mkapi': build + '/mkapi', 'rundir': tmp + '/run', 'logfile': work + '/listen.log', 'workdir': ra, 'nodes': '1-4',
       'loginguard': {'fails': 500, 'window': 60, 'block': 5, 'allow': []},
       'tls': {'cert': work + '/cert.pem', 'key': work + '/key.pem'},
       'ports': [{'port': 24861, 'type': 'api', 'config': ra},
                 {'port': 24862, 'type': 'api', 'config': ra, 'tls': True, 'label': 'api-tls'}]}


def listen_t(c, name='t.json'):
    json.dump(c, open(work + '/' + name, 'w'))
    return subprocess.run([build + '/mklisten', '-c', work + '/' + name, '-t'], capture_output=True, text=True)


r = listen_t(cfg)
check('mklisten -t accepts api ports (plain on loopback, TLS) and names mkapi', r.returncode == 0 and 'mkapi:' in r.stdout, r.stdout + r.stderr)
bad = json.loads(json.dumps(cfg)); bad['ports'][0]['bind'] = '0.0.0.0'
r = listen_t(bad)
check('an api port that is not on 127.0.0.1 without TLS is refused', r.returncode != 0 and 'needs "tls"' in (r.stdout + r.stderr), r.stdout + r.stderr)
bad['ports'][0]['insecure'] = True
r = listen_t(bad)
check('... unless "insecure": true says so', r.returncode == 0, r.stdout + r.stderr)
bad = json.loads(json.dumps(cfg)); bad['ports'][1]['bind'] = '0.0.0.0'
r = listen_t(bad)
check('an api port with TLS may be on every address', r.returncode == 0, r.stdout + r.stderr)
lst = subprocess.Popen([build + '/mklisten', '-c', work + '/t.json' if False else (json.dump(cfg, open(work + '/listen.json', 'w')) or work + '/listen.json')], stdout=subprocess.DEVNULL)


def http(raw, port=24861, tls=False, secs=6):
    for _ in range(50):
        try:
            s = socket.create_connection(('127.0.0.1', port)); break
        except OSError:
            time.sleep(0.1)
    if tls:
        ctx = ssl.create_default_context(cafile=work + '/cert.pem')
        s = ctx.wrap_socket(s, server_hostname='localhost')
    s.sendall(raw if isinstance(raw, bytes) else raw.encode())
    s.settimeout(secs)
    b = b''
    try:
        while True:
            x = s.recv(65536)
            if not x:
                break
            b += x
    except (socket.timeout, ssl.SSLError, ConnectionError):
        pass
    s.close()
    head, _, body = b.partition(b'\r\n\r\n')
    st = int(head.split()[1]) if head.startswith(b'HTTP/1.1') else 0
    return st, head.decode('latin-1'), body


def get(path, token=None, method='GET', **kw):
    h = '%s %s HTTP/1.1\r\nHost: x\r\n' % (method, path)
    if token:
        h += 'Authorization: Bearer %s\r\n' % token
    return http(h + '\r\n', **kw)


try:
    time.sleep(2)
    st, head, body = get('/v1/status', tok)
    j = json.loads(body) if st == 200 else {}
    check('a good token: 200 and the status as JSON (bbs, software, time, nodes)', st == 200 and 'bbs' in j and 'software' in j and 'in_use' in j.get('nodes', {}) and 'application/json' in head, (st, head, body))
    check('the answer has the length, no caching, nosniff, close', 'Content-Length: %d' % len(body) in head and 'no-store' in head and 'nosniff' in head and 'Connection: close' in head, head)
    st, head, body = get('/v1', tok)
    j = json.loads(body)
    check('/v1: the token id, its scopes and the paths', st == 200 and j['token'] == 'dash' and j['scopes'] == ['status', 'nodes'] and '/v1/status' in j['paths'], body)
    st, head, body = get('/v1/status', tok, method='HEAD')
    check('HEAD: the headers and the length, no body', st == 200 and body == b'' and 'Content-Length:' in head)
    st, _, body = get('/v1/status', allq)
    check('the scope * is every scope', st == 200)
    st, _, body = get('/v1/nothing', tok)
    check('an unknown path with a good token: 404 JSON', st == 404 and json.loads(body)['error'], body)
    st, _, body = get('/v1/status', nodes_only)
    check('a token without the scope of the endpoint: 403', st == 403 and json.loads(body)['error'], (st, body))
    time.sleep(0.5)
    st, _, body = get('/v1/status', exp)
    check('an expired token: 401', st == 401)
    st, _, body = get('/v1/status', net)
    check('a token for other addresses: 401 from 127.0.0.1', st == 401)
    st, head, body = get('/v1/status', usr)
    check('a token that names a user works for the scopes it has', st == 200)
    st, head, body = http('POST /v1/status HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Length: 2\r\n\r\n{}' % tok)
    check('POST: 405 with Allow: GET, HEAD (read only)', st == 405 and 'Allow: GET, HEAD' in head, (st, head))
    st, head, body = http('GET /v1/status HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Length: 5\r\n\r\nhello' % tok)
    check('a GET with a body is refused (400)', st == 400, (st, body))
    st, head, body = http('GARBAGE\r\n\r\n')
    check('a request line that is no HTTP: 400', st == 400, (st, body))
    st, head, body = http('GET /v1/status HTTP/1.1\r\nX: ' + 'a' * 9000 + '\r\n\r\n')
    check('a header that is too long: 431', st == 431, (st, head))
    st, head, body = get('/v1/status', 'mkapi_' + 'A' * 43)
    check('a token that is not known: 401 with WWW-Authenticate, and the answer does not say why', st == 401 and 'WWW-Authenticate: Bearer' in head and json.loads(body)['error'] == 'a valid token is needed', (st, head, body))
    # last use, the log
    time.sleep(0.5)
    lu = open(ra + '/apitokens.use').read()
    check('apitokens.use has the last use of the token (id, time, address)', re.search(r'^dash\t\d+\t127\.0\.0\.1$', lu, re.M), lu)
    log = open(work + '/listen.log').read()
    check('the log has a line for each request (token id, address, request, answer) and never a token', 'api: dash 127.0.0.1 GET /v1/status 200' in log and 'mkapi_' not in log, log[-700:])
    # ---- phase 2: the data endpoints
    run = tmp + '/run'
    import struct, threading
    # nodes: a node file whose process is there (this one), a record of useron.bbs for the node
    open(run + '/node2.info', 'w').write('node=2\npid=%d\nport=2323\ntype=telnet\nbaud=0\naddr=192.0.2.9\nstart=%d\n' % (os.getpid(), int(time.time()) - 600))
    open(run + '/node3.info', 'w').write('node=3\npid=999999\nport=2323\ntype=telnet\nbaud=0\naddr=192.0.2.10\nstart=1\n')     # a process that is not there
    rec = bytes([len(b'Test Caller')]) + b'Test Caller'.ljust(35, b'\0') + bytes([0]) + b''.ljust(35, b'\0') + bytes([2]) + struct.pack('<H', 0) + bytes([5]) + b'Dayton'.ljust(25, b'\0') + bytes([4])
    uo = bytearray(open(ra + '/useron.bbs', 'rb').read().ljust(1020, b'\0'))
    uo[102:204] = rec
    open(ra + '/useron.bbs', 'wb').write(bytes(uo))
    st, _, body = get('/v1/nodes', allq)
    j = json.loads(body)
    n2 = [x for x in j['nodes'] if x['node'] == 2]
    check('/v1/nodes: the nodes in use only (a node file whose process is gone is left out), with user, activity (as mkmon shows it), port, address, since', st == 200 and j['count'] == 1 and n2 and n2[0]['user'] == 'Test Caller'
          and n2[0]['activity'] == 'door' and n2[0]['address'] == '192.0.2.9' and n2[0]['port'] == 2323 and 'T' in n2[0]['since'], (st, body))
    # events: events.info as mklisten writes it
    open(run + '/events.info', 'w').write('# written by mklisten\nnow=%d\nblocked=1\nqueue=0\nrunning=1\ncallers=2\nE\t1\t1\t150\t127\tidle\t1\t45\t%d\t0\t0\trun /bbs/bin/housekeeping.sh\nE\t2\t0\t60\t0\tdisabled\t0\t-1\t0\t-1\t5\t\n' % (time.time(), int(time.time()) - 3600))
    st, _, body = get('/v1/events', allq)
    j = json.loads(body)
    e1 = j['events'][0] if st == 200 and j.get('events') else {}
    check('/v1/events: the events with time, days, state, exclusive, next, last run and result, action; the counters', st == 200 and len(j['events']) == 2 and e1.get('time') == '02:30' and e1['days'] == ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat']
          and e1['exclusive'] is True and e1['next_in_minutes'] == 45 and e1['last_result'] == 0 and e1['action'] == 'run /bbs/bin/housekeeping.sh' and j['new_logons_refused'] is True and j['callers'] == 2 and j['running'] == 1
          and j['events'][1]['enabled'] is False and j['events'][1]['next_in_minutes'] is None and j['events'][1]['last_run'] is None, (st, body))
    # the mailer: a control socket that sends a frame
    frame = 'STATE 1700000000\nME 2:123/456\tTest BBS\tSysop\t1700000000\t24554\tmkbink 1\nSTAT 5\t4\t1\t2\t1000\t2000\t3\t4\n' + \
            'LINK 2:123/1\tHub\thub.example.org\tCM\t60\tidle\t0\t1700003600\tok\t2\t4096\t1700000000\nSESS 7\tO\t2:123/1\tHub\tAdmin\tSomewhere\t1700000100\tbusy\t\t100\t200\t1\t2\n' + 'END\n'
    sockp = run + '/mailer.sock'
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(sockp); srv.listen(2); srv.settimeout(10)
    def serve(lsock):
        try:
            while True:
                c, _ = lsock.accept()
                c.sendall(frame.encode()); time.sleep(0.3); c.close()
        except OSError:
            pass
    threading.Thread(target=serve, args=(srv,), daemon=True).start()
    st, _, body = get('/v1/mailer', allq)
    j = json.loads(body)
    check('/v1/mailer: the frame of the mailer as JSON (me, statistics, links, sessions); nothing is sent to it', st == 200 and j['running'] and j['me']['address'] == '2:123/456' and j['statistics']['calls'] == 5 and j['statistics']['bytes_received'] == 2000
          and j['links'][0]['address'] == '2:123/1' and j['links'][0]['waiting_bytes'] == 4096 and j['sessions'][0]['direction'] == 'out' and j['sessions'][0]['files_received'] == 2, (st, body))
    srv.close(); os.remove(sockp)
    st, _, body = get('/v1/mailer', allq)
    check('/v1/mailer without a mailer: {"running": false}', st == 200 and json.loads(body) == {'running': False}, body)
    # actions: run an event, call a link, hang up a node (scopes events:run, mailer:poll, nodes:kick; never part of *)
    acttok = tool('add', 'act', '-s', 'events:run,mailer:poll,nodes:kick', '-q').stdout.strip()
    def post(path, token, body=None):
        h = 'POST %s HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\n' % (path, token)
        if body is not None:
            b = body.encode()
            h += 'Content-Type: application/json\r\nContent-Length: %d\r\n\r\n' % len(b)
            return http(h.encode() + b)
        return http(h + 'Content-Length: 0\r\n\r\n')
    st, _, body = post('/v1/events/1/run', allq)
    check('the scope * does not hold the scopes that act: 403', st == 403 and not os.path.exists(run + '/events.cmd'), (st, body))
    st, _, body = post('/v1/events/1/run', acttok)
    check('POST /v1/events/1/run: 202 queued, and "RUN 1" is in events.cmd for mklisten', st == 202 and json.loads(body) == {'queued': True, 'event': 1} and open(run + '/events.cmd').read() == 'RUN 1\n', (st, body))
    os.remove(run + '/events.cmd')
    check('an event that is not there: 404; a GET on that path: 405; a body where none is wanted: 400', post('/v1/events/9/run', acttok)[0] == 404 and get('/v1/events/1/run', acttok)[0] == 405 and post('/v1/events/1/run', acttok, '{}')[0] == 400)
    old = os.stat(run + '/events.info').st_mtime
    os.utime(run + '/events.info', (old - 60, old - 60))
    st, _, body = post('/v1/events/1/run', acttok)
    check('an old events.info (the scheduler is not running): 503, nothing is written', st == 503 and not os.path.exists(run + '/events.cmd'), (st, body))
    os.utime(run + '/events.info', None)
    # the mailer: commands on the control socket
    got = []
    sockp = run + '/mailer.sock'
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(sockp); srv.listen(4); srv.settimeout(10)
    def serve2(lsock):
        try:
            while True:
                c, _ = lsock.accept()
                try:
                    c.sendall(b'STATE 1\nEND\n')
                    c.settimeout(2)
                    try:
                        cmd = c.recv(200).decode().strip()
                    except socket.timeout:
                        cmd = ''
                    got.append(cmd)
                    if cmd == 'POLL *':
                        c.sendall(b'ACK 1 link(s) will be called\n')
                    elif cmd == 'POLL 2:123/1':
                        c.sendall(b'ACK 2:123/1 will be called\n')
                    elif cmd.startswith('POLL '):
                        c.sendall(('ERR %s is not a link\n' % cmd[5:]).encode())
                    time.sleep(0.2)
                except OSError:
                    pass
                c.close()
        except OSError:
            pass
    threading.Thread(target=serve2, args=(srv,), daemon=True).start()
    st, _, body = post('/v1/mailer/poll', acttok, '{"link": "2:123/1"}')
    check('POST /v1/mailer/poll {"link"}: POLL <address> on the control socket, the answer of the mailer', st == 200 and json.loads(body) == {'ok': True, 'reply': '2:123/1 will be called'} and got[-1] == 'POLL 2:123/1', (st, body, got))
    st, _, body = post('/v1/mailer/poll', acttok, '{"all": true}')
    check('{"all": true}: POLL *', st == 200 and got[-1] == 'POLL *' and 'will be called' in json.loads(body)['reply'], (st, body, got))
    st, _, body = post('/v1/mailer/poll', acttok, '{"link": "9:9/9"}')
    check('a link that is not one: 404 with the words of the mailer', st == 404 and 'is not a link' in json.loads(body)['error'], (st, body, got))
    n_before = len(got)
    check('a body that is not JSON, or a link with a line feed in it: 400, nothing is sent', post('/v1/mailer/poll', acttok, 'poll everything')[0] == 400 and post('/v1/mailer/poll', acttok, '{"link": "1:2/3\\nHOLD 2:123/1"}')[0] == 400 and len(got) == n_before, got)
    check('mailer:poll is not in *: 403', post('/v1/mailer/poll', allq, '{"all": true}')[0] == 403)
    srv.close(); os.remove(sockp)
    st, _, body = post('/v1/mailer/poll', acttok, '{"all": true}')
    check('without a mailer: 503', st == 503, (st, body))
    # hang up a node: the snoop socket of the node answers ESC _ text ESC \
    snp = run + '/node2.snoop'
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(snp); srv.listen(2); srv.settimeout(10)
    kicked = []
    def serve3(lsock):
        try:
            while True:
                c, _ = lsock.accept()
                kicked.append(c.recv(10))
                c.sendall(b'\x1b_Caller hung up\x1b\\')
                c.close()
        except OSError:
            pass
    threading.Thread(target=serve3, args=(srv,), daemon=True).start()
    st, _, body = post('/v1/nodes/2/kick', acttok)
    check('POST /v1/nodes/2/kick: the K goes to the node, the answer names the caller', st == 200 and json.loads(body) == {'kicked': True, 'node': 2, 'user': 'Test Caller'} and kicked == [b'K'], (st, body, kicked))
    check('a node with no caller: 404; the scope is needed (not in *): 403; GET: 405', post('/v1/nodes/7/kick', acttok)[0] == 404 and post('/v1/nodes/2/kick', allq)[0] == 403 and get('/v1/nodes/2/kick', acttok)[0] == 405 and len(kicked) == 1)
    srv.close(); os.remove(snp)
    st, _, body = post('/v1/nodes/2/kick', acttok)
    check('a node that does not answer: 502, nothing is claimed', st == 502, (st, body))
    def kickk(n, token, key):
        return http('POST /v1/nodes/%d/kick HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nIdempotency-Key: %s\r\nContent-Length: 0\r\n\r\n' % (n, token, key))
    k1 = kickk(2, acttok, 'kick-1'); k2 = kickk(2, acttok, 'kick-1')
    import glob
    check('an answer of 500 or more is not kept: the same key may try again (the second is a new try, not a replay), no record is left', k1[0] == 502 and k2[0] == 502 and 'Idempotent-Replayed' not in k2[1] and not glob.glob(ra + '/apiidem/act/*.idm'), (k1[0], k2[0], glob.glob(ra + '/apiidem/act/*')))
    check('/v1 lists the three paths', all(x in json.loads(get('/v1', acttok)[2])['paths'] for x in ('/v1/events/{n}/run', '/v1/mailer/poll', '/v1/nodes/{n}/kick')))
    # statistics and calls: lines in stats/
    os.makedirs(ra + '/stats', exist_ok=True)
    t0 = 1795000000
    def line(i, user, res, secs, node=1, label='telnet', day='2026-11-20', hour=10):
        return '\t'.join([str(t0 + i * 100), str(t0 + i * 100 + secs), day, str(node), 'telnet', label, '2323', '192.0.2.%d' % i, user, res, str(secs), '1', '2', '10', '20', '3', '']) + '\n'
    lines = ['#mkstats 1\n', line(1, 'Ann', 'ok', 600), line(2, 'Bob', 'ok', 300, node=2), line(3, '', 'failed', 20, day='2026-11-21'), line(4, 'Ann', 'ok', 60, day='2026-11-21'), line(5, '', 'nologon', 1, day='2026-10-30')]
    open(ra + '/stats/2026-11.tsv', 'w').write(''.join(lines[:5]))
    open(ra + '/stats/2026-10.tsv', 'w').write('#mkstats 1\n' + lines[5])
    st, _, body = get('/v1/stats?from=2026-11-01&to=2026-11-30', allq)
    j = json.loads(body)
    t = j['totals']
    check('/v1/stats: totals for the days (calls, logons, failed, callers, minutes, files, K, messages, busiest day)', st == 200 and t['calls'] == 4 and t['logons'] == 3 and t['failed'] == 1 and t['no_logon'] == 0 and t['callers'] == 2 and t['minutes'] == 16.3
          and t['upload_files'] == 4 and t['download_k'] == 80 and t['messages'] == 12 and t['busiest_day'] in ('2026-11-20', '2026-11-21'), (st, body))
    st, _, body = get('/v1/stats?from=2026-10-01&to=2026-11-30&by=user', allq)
    j = json.loads(body)
    rows = {r['user']: r for r in j['rows']}
    check('/v1/stats?by=user: a row for each user, over two months', st == 200 and j['totals']['calls'] == 5 and rows['Ann']['calls'] == 2 and rows['Bob']['logons'] == 1 and rows['(nobody)']['calls'] == 2, (st, body))
    st, _, body = get('/v1/stats?by=nonsense', allq)
    check('/v1/stats with a wrong "by" or a bad date: 400', st == 400 and get('/v1/stats?from=yesterday', allq)[0] == 400, (st, body))
    # /v1/metrics: Prometheus text, scope metrics
    mtok = tool('add', 'prom', '-s', 'metrics', '-q').stdout.strip()
    st, head, body = get('/v1/metrics', mtok)
    m = body.decode('utf-8', 'replace')
    check('/v1/metrics: 200, text/plain version 0.0.4, the length, no caching', st == 200 and 'Content-Type: text/plain; version=0.0.4' in head and 'Content-Length: %d' % len(body) in head and 'no-store' in head, (st, head))
    check('/v1/metrics: every metric has a HELP and a TYPE line and every line is "name{labels} number"', all(re.fullmatch(r'#( HELP| TYPE) \w+ .+|\w+(\{[^}]*\})? -?[0-9.]+', l) for l in m.splitlines()) and m.endswith('\n') and '# TYPE mkbbs_calls_total counter' in m, m[:800])
    check('/v1/metrics: info, nodes, and the call counters from the statistics files (3 logons, 1 failed, 1 no logon)',
          re.search(r'^mkbbs_info\{version="[^"]+",bbs="[^"]*"\} 1$', m, re.M) and re.search(r'^mkbbs_nodes_in_use \d+$', m, re.M)
          and 'mkbbs_calls_total{result="ok"} 3\n' in m and 'mkbbs_calls_total{result="failed"} 1\n' in m and 'mkbbs_calls_total{result="no_logon"} 1\n' in m
          and re.search(r'^mkbbs_call_minutes_total 16\.\d$', m, re.M) is not None, m[:1500])
    check('/v1/metrics: no events file and no mailer are said by their "up" gauges', 'mkbbs_mailer_up 0\n' in m and re.search(r'^mkbbs_events_up [01]$', m, re.M), m[-600:])
    check('/v1/metrics: HEAD works; a token without the scope: 403; the scope of another endpoint does not open it', get('/v1/metrics', mtok, method='HEAD')[0] == 200 and get('/v1/metrics', tok)[0] == 403 and get('/v1/status', mtok)[0] == 403)
    check('/v1: lists /v1/metrics', '/v1/metrics' in json.loads(get('/v1', mtok)[2])['paths'])
    st, _, body = get('/v1/calls?limit=3', allq)
    j = json.loads(body)
    check('/v1/calls?limit=3: the last calls, newest first, with start, user, result, seconds, address', st == 200 and j['count'] == 3 and len(j['calls']) == 3 and j['calls'][0]['user'] == 'Ann' and j['calls'][0]['seconds'] == 60 and j['calls'][0]['address'] == '192.0.2.4'
          and j['calls'][0]['start'] > j['calls'][1]['start'], (st, body))
    st, _, body = get('/v1/calls?limit=500&since=%d' % (t0 + 250), allq)
    check('/v1/calls?since=<unix time>: only the calls from then on', st == 200 and json.loads(body)['count'] == 3, body)
    # the areas of the sample
    st, _, body = get('/v1/areas/messages', allq)
    j = json.loads(body)
    a4 = [a for a in j['areas'] if a['number'] == 4]
    check('/v1/areas/messages: every area with its type, base kind, messages and highest number (the netmail area has one message)', st == 200 and len(j['areas']) > 10 and a4 and a4[0]['type'] == 'netmail' and a4[0]['base'] == 'H' and a4[0]['messages'] == 1 and a4[0]['highest'] >= 1, (st, body[:300]))
    st, _, body = get('/v1/areas/files', allq)
    j = json.loads(body)
    check('/v1/areas/files: every area with number, name, files, listed, bytes (or "available": false)', st == 200 and len(j['areas']) > 10 and all('available' in a and 'name' in a for a in j['areas']), (st, body[:300]))
    # the files of an area
    st, _, body = get('/v1/areas/files/%d' % FA, allq)
    j = json.loads(body)
    fl = {f['name']: f for f in j.get('files', [])}
    check('/v1/areas/files/<area>: the files that are there with name, description (continuation lines joined), size and date; the listed file that is gone is left out', st == 200 and j['area'] == FA and sorted(fl, key=str.lower) == ['alpha.zip', 'Beta.TXT', 'gamma.lzh', 'unlisted.dat']
          and fl['alpha.zip']['description'] == 'The first file\nwith a second line' and fl['alpha.zip']['size'] == 100 and fl['alpha.zip']['date'] == '2023-11-14' and fl['Beta.TXT']['size'] == 2000 and 'GONE.ZIP' not in fl, (st, body[:500]))
    check('a file that the list does not name: description null; CP437 descriptions come out as UTF-8; the order is by name without regard to case', fl['unlisted.dat']['description'] is None and fl['gamma.lzh']['description'] == 'A \u00e9cole archive'
          and [f['name'] for f in j['files']] == ['alpha.zip', 'Beta.TXT', 'gamma.lzh', 'unlisted.dat'], body[:500])
    st, _, body = get('/v1/areas/files/%d?limit=2' % FA, allq)
    j = json.loads(body)
    st2, _, body2 = get('/v1/areas/files/%d?limit=2&after=%s' % (FA, j['next']), allq)
    j2 = json.loads(body2)
    check('paging: limit 2 gives "next" (the last name), after= continues, the last page has next null', st == 200 and j['count'] == 2 and j['next'] == 'Beta.TXT' and [f['name'] for f in j2['files']] == ['gamma.lzh', 'unlisted.dat'] and j2['next'] is None, (body, body2))
    j = json.loads(get('/v1/areas/files/%d?q=beta' % FA, allq)[2])
    check('q searches names and descriptions (any case)', [f['name'] for f in j['files']] == ['Beta.TXT'] and len(json.loads(get('/v1/areas/files/%d?q=second%%20line' % FA, allq)[2])['files']) == 1)
    saved = open(fdir + 'files.bbs', encoding='latin-1').read()
    open(fdir + 'files.bbs', 'w', encoding='latin-1').write('PCBoard file list\nalpha.zip    100  15-NOV-23  00:00:00  The @X0Efirst file\n  | with a second line\nBeta.TXT   2000  11-14-23  Beta notes\n')
    fl = {f['name']: f for f in json.loads(get('/v1/areas/files/%d' % FA, allq)[2])['files']}
    check('a PCBoard DIR list: descriptions from primary lines (@X codes stripped) and secondary lines (without the bar)', fl.get('alpha.zip', {}).get('description') == 'The first file\nwith a second line' and fl.get('Beta.TXT', {}).get('description') == 'Beta notes', fl)
    open(fdir + 'files.bbs', 'w', encoding='latin-1').write(saved)
    check('an area that is not there: 404', get('/v1/areas/files/9999', allq)[0] == 404 and get('/v1/areas/files/x', allq)[0] == 404)
    tf = tool('add', 'areasonly', '-s', 'areas', '-q').stdout.strip()
    check('the files need their own scope: "areas" lists the areas, not the files (403)', get('/v1/areas/files', tf)[0] == 200 and get('/v1/areas/files/%d' % FA, tf)[0] == 403)
    # uploads through the API: PUT /v1/areas/files/<area>/<name>, as the user of the token (scope files:upload, never part of *)
    r = tool('add', 'upnouser', '-s', 'files:upload', '-q')
    check('mkapitoken: files:upload needs -u (the user who uploads)', r.returncode == 1 and '-u' in r.stderr, r.stderr)
    upt = tool('add', 'uploader', '-s', 'files:upload', '-u', 'Mark May', '-q').stdout.strip()
    def putfile(area, name, data, token, query=''):
        h = 'PUT /v1/areas/files/%s/%s%s HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Type: application/octet-stream\r\nContent-Length: %d\r\n\r\n' % (area, name, query, token, len(data))
        return http(h.encode() + data)
    check('the scope * does not hold files:upload: 403, nothing is stored', putfile(FA, 'x.txt', b'abc', allq)[0] == 403 and not os.path.exists(fdir + 'x.txt'))
    st, _, body = putfile(FA, 'my%20file.txt', b'hello\n', upt, '?description=A%20test%20file%0Asecond%20line')
    j = json.loads(body) if st == 201 else {}
    check('PUT: 201, the name is made safe (a blank becomes _), the file is in the area with its content', st == 201 and j.get('stored') is True and j['name'] == 'my_file.txt' and j['size'] == 6 and j['description'] == ['A test file', 'second line']
          and open(fdir + 'my_file.txt', 'rb').read() == b'hello\n', (st, body))
    ltxt = open(fdir + 'files.bbs', encoding='latin-1').read()
    check('... listed in files.bbs with its description lines', 'my_file.txt  A test file\n             second line\n' in ltxt, ltxt[-200:])
    jl = json.loads(get('/v1/areas/files/%d?q=my_file' % FA, allq)[2])
    check('... and the file list of the API has it with its description', [f['name'] for f in jl['files']] == ['my_file.txt'] and jl['files'][0]['description'] == 'A test file\nsecond line', jl)
    check('the same name again: 409; no body: 400; an area that is not there: 404; a GET on the file path needs files:download (403)',
          putfile(FA, 'my_file.txt', b'again', upt)[0] == 409 and http('PUT /v1/areas/files/%d/zero.txt HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Length: 0\r\n\r\n' % (FA, upt))[0] == 400
          and putfile(9999, 'a.txt', b'abc', upt)[0] == 404 and get('/v1/areas/files/%d/my_file.txt' % FA, upt)[0] == 403)
    check('a path in the name cannot leave the area: the slashes and dots are made safe (_), the file is in the area', putfile(FA, '..%2F..%2Fx', b'abc', upt)[0] == 201 and not os.path.exists(fdir + '../x') and not os.path.exists(os.path.dirname(fdir.rstrip('/')) + '/x'))
    # uploads.cfg: the limit of the area, the test, the scanner, the quarantine
    tools = run + '/tools'
    os.makedirs(tools, exist_ok=True)
    open(tools + '/test.sh', 'w').write('#!/bin/sh\nif grep -aq BAD "$1"; then echo "bad archive: $1"; exit 2; fi\nexit 0\n')
    open(tools + '/scan.sh', 'w').write('#!/bin/sh\nif grep -aq EICAR "$1"; then echo "$1: Eicar-Test FOUND"; exit 1; fi\nexit 0\n')
    os.chmod(tools + '/test.sh', 0o755); os.chmod(tools + '/scan.sh', 0o755)
    qd = ra + '/q'
    open(ra + '/uploads.cfg', 'w').write('[global]\nquarantine = %s\nsandbox = off\nscan = %s/scan.sh %%f\n[type txt]\ntest = %s/test.sh %%f\n[area %d]\nmaxsize = 1\n' % (qd, tools, tools, FA))
    st, _, body = putfile(FA, 'big.dat', b'x' * 2000, upt)
    check('the limit of the area (maxsize): 413 before the body is read, nothing stored', st == 413 and not os.path.exists(fdir + 'big.dat'), (st, body))
    st, _, body = putfile(FA, 'bad.txt', b'BAD archive', upt)
    check('the test of the type fails: 422 with the words of the test, the file is in the quarantine with a .why note, not in the area',
          st == 422 and 'failed its test' in json.loads(body)['error'] and not os.path.exists(fdir + 'bad.txt') and any(n.endswith('-bad.txt') for n in os.listdir(qd)) and any(n.endswith('.why') for n in os.listdir(qd)), (st, body))
    st, _, body = putfile(FA, 'virus.bin', b'EICAR test', upt)
    check('the scanner finds something: 422, quarantine', st == 422 and 'Eicar-Test FOUND' in json.loads(body)['error'] and not os.path.exists(fdir + 'virus.bin') and any(n.endswith('-virus.bin') for n in os.listdir(qd)), (st, body))
    st, _, body = putfile(FA, 'good.txt', b'fine', upt, '?description=Fine')
    check('a file that passes the test and the scanner is accepted', st == 201 and os.path.exists(fdir + 'good.txt'), (st, body))
    os.remove(ra + '/uploads.cfg')
    def putk(area, name, data, token, key):
        h = 'PUT /v1/areas/files/%s/%s HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nIdempotency-Key: %s\r\nContent-Length: %d\r\n\r\n' % (area, name, token, key, len(data))
        return http(h.encode() + data)
    s1, _, c1 = putk(FA, 'once.txt', b'content once', upt, 'u-1')
    s2, h2, c2 = putk(FA, 'once.txt', b'content once', upt, 'u-1')
    s3, _, c3 = putk(FA, 'once.txt', b'other content', upt, 'u-1')
    s4 = putfile(FA, 'once.txt', b'content once', upt)[0]
    check('an upload with a key twice: the first answer again (not 409), the file is there once; other content with the key: 422; without the key the name is taken: 409', s1 == 201 and s2 == 201 and c1 == c2 and 'Idempotent-Replayed: true' in h2 and s3 == 422 and s4 == 409
          and open(fdir + 'once.txt', 'rb').read() == b'content once', (s1, s2, s3, s4))
    # reading as the user of the token: the areas he may see, his own private messages, downloads
    ur = tool('add', 'userread', '-s', 'messages,messages:private,files,areas,files:download', '-u', 'Mark May', '-q').stdout.strip()
    ut_ = tool('add', 'utilread', '-s', 'messages,messages:private,files,areas,files:download', '-q').stdout.strip()
    names = lambda r: [a['number'] for a in json.loads(r[2])['areas']]
    check('/v1/areas/messages: a token that names a user lists the message areas he may read, a utility token all', MA in names(get('/v1/areas/messages', ur)) and MB not in names(get('/v1/areas/messages', ur)) and MB in names(get('/v1/areas/messages', ut_)), (names(get('/v1/areas/messages', ur))[:5]))
    check('a message area he may not read: 404 for the list and for a message (as if it was not there); a utility token reads it', get('/v1/messages/%d' % MB, ur)[0] == 404 and get('/v1/messages/%d/1' % MB, ur)[0] == 404
          and get('/v1/messages/%d' % MB, ut_)[0] == 200 and json.loads(get('/v1/messages/%d/1' % MB, ut_)[2])['text'].startswith('hidden text'))
    fn = lambda r: [a['number'] for a in json.loads(r[2])['areas']]
    check('/v1/areas/files: the file areas he may view; a file area he may not view is 404 (list), a utility token sees it', FA in fn(get('/v1/areas/files', ur)) and FC in fn(get('/v1/areas/files', ur)) and FB not in fn(get('/v1/areas/files', ur)) and FB in fn(get('/v1/areas/files', ut_))
          and get('/v1/areas/files/%d' % FB, ur)[0] == 404 and get('/v1/areas/files/%d' % FB, ut_)[0] == 200)
    st, head, body = get('/v1/areas/files/%d/alpha.zip' % FA, ur)
    check('GET /v1/areas/files/<area>/<name>: the file as it is, application/octet-stream, Content-Disposition with the name, the length', st == 200 and body == b'x' * 100 and 'application/octet-stream' in head and 'filename="alpha.zip"' in head and 'Content-Length: 100' in head, (st, head[:300]))
    st, head, body = get('/v1/areas/files/%d/alpha.zip' % FA, ur, method='HEAD')
    check('HEAD: the headers and the length, no body', st == 200 and body == b'' and 'Content-Length: 100' in head)
    check('the name in another case finds the file; a name that is not a file of the area (the list, a path, a name that is not there): 404',
          get('/v1/areas/files/%d/ALPHA.ZIP' % FA, ur)[0] == 200 and get('/v1/areas/files/%d/files.bbs' % FA, ur)[0] == 404 and get('/v1/areas/files/%d/..%%2F..%%2Fconfig.mk' % FA, ur)[0] == 404 and get('/v1/areas/files/%d/nothing.zip' % FA, ur)[0] == 404)
    check('a token without files:download: 403; the scope * does not hold it', get('/v1/areas/files/%d/alpha.zip' % FA, tf)[0] == 403 and get('/v1/areas/files/%d/alpha.zip' % FA, allq)[0] == 403)
    # self:mail: the mail of the user of the token
    sm1 = tool('add', 'selfmail', '-s', 'self:mail', '-u', 'Mark May', '-q').stdout.strip()
    sm2 = tool('add', 'selfdel', '-s', 'self:mail,self:delete', '-u', 'Mark May', '-q').stdout.strip()
    ml = json.loads(get('/v1/self/mail', sm1)[2])
    mine = [(m_['area'], m_['number'], m_['subject']) for m_ in ml['messages'] if m_['area'] == EC and m_['number'] <= 4]
    check('GET /v1/self/mail: the messages addressed to the user (private or not, any area he may read), the unread count; not what is for others or from him', mine == [(EC, 1, 'Mail one'), (EC, 2, 'Mail two')] and ml['unread'] >= 2 and ml['count'] >= 2, (mine, ml['unread']))
    p1 = json.loads(get('/v1/self/mail?limit=1', sm1)[2])
    p2 = json.loads(get('/v1/self/mail?limit=1&after=%s' % p1['next'], sm1)[2]) if p1['next'] else {}
    check('paging: limit and next (area.number), after= continues; unread=1 lists the unread ones', p1['count'] == 1 and p1['next'] == '%d.1' % EC and p2.get('messages', [{}])[0].get('number') == 2 and all(not m_['received'] for m_ in json.loads(get('/v1/self/mail?unread=1', sm1)[2])['messages']))
    check('GET /v1/self/mail/<area>/<number>: the message in full when it is to him or from him (the kludges and text as for a message); a message for someone else is 404', json.loads(get('/v1/self/mail/%d/1' % EC, sm1)[2])['text'].startswith('private mail for you')
          and get('/v1/self/mail/%d/4' % EC, sm1)[0] == 200 and get('/v1/self/mail/%d/3' % EC, sm1)[0] == 404 and get('/v1/self/mail/%d/99' % EC, sm1)[0] == 404 and get('/v1/self/mail/9999/1', sm1)[0] == 404)
    r_ = post('/v1/self/mail/%d/1/received' % EC, sm1)
    ml2 = json.loads(get('/v1/self/mail', sm1)[2])
    one = [m_ for m_ in ml2['messages'] if m_['area'] == EC and m_['number'] == 1]
    check('POST .../received marks the message as received (the unread count goes down by one); marking again is fine; a message that is not to him (his own, someone else\'s) is 404',
          r_[0] == 200 and one and one[0]['received'] is True and ml2['unread'] == ml['unread'] - 1 and post('/v1/self/mail/%d/1/received' % EC, sm1)[0] == 200 and post('/v1/self/mail/%d/4/received' % EC, sm1)[0] == 404 and post('/v1/self/mail/%d/3/received' % EC, sm1)[0] == 404)
    check('deleting needs self:delete (403 without; not part of *); with it a message to him or from him goes, one for someone else is 404',
          post('/v1/self/mail/%d/2/delete' % EC, sm1)[0] == 403 and post('/v1/self/mail/%d/2/delete' % EC, allq)[0] == 403 and post('/v1/self/mail/%d/3/delete' % EC, sm2)[0] == 404 and post('/v1/self/mail/%d/2/delete' % EC, sm2)[0] == 200
          and 2 not in [m_['number'] for m_ in json.loads(get('/v1/self/mail', sm1)[2])['messages'] if m_['area'] == EC] and get('/v1/self/mail/%d/2' % EC, sm1)[0] == 404 and post('/v1/self/mail/%d/4/delete' % EC, sm2)[0] == 200)
    check('a token that names no user has no mail (403), and self: scopes only exist as self:mail and self:delete', get('/v1/self/mail', allq)[0] == 403 and tool('add', 'self-bad', '-s', 'self:profile', '-u', 'Mark May').returncode == 1)
    gone = tool('add', 'readgone', '-s', 'messages,files,areas,files:download', '-u', 'Nobody Here', '-q').stdout.strip()
    check('a token that names a user who is not there reads nothing (403), it does not fall back to a stranger\'s view', get('/v1/areas/messages', gone)[0] == 403 and get('/v1/areas/files', gone)[0] == 403 and get('/v1/messages/%d' % MA, gone)[0] == 403)
    check('no view access: 404; view and no download access: 403; a utility token downloads from both', get('/v1/areas/files/%d/hidden.zip' % FB, ur)[0] == 404 and get('/v1/areas/files/%d/nodl.zip' % FC, ur)[0] == 403
          and get('/v1/areas/files/%d/hidden.zip' % FB, ut_)[2] == b'h' * 10 and get('/v1/areas/files/%d/nodl.zip' % FC, ut_)[2] == b'n' * 10)
    # messages
    tm = tool('add', 'msgs', '-s', 'messages', '-q').stdout.strip()
    tp = tool('add', 'msgspriv', '-s', 'messages,messages:private', '-q').stdout.strip()
    st, _, body = get('/v1/messages/%d' % MA, tm)
    j = json.loads(body)
    nums = [m_['number'] for m_ in j.get('messages', [])]
    check('/v1/messages/<area>: the headers of the public messages, not the private one, not the deleted one', st == 200 and nums == [1, 3] and j['name'] and j['next'] is None and j['messages'][0]['subject'] == 'Hello world'
          and j['messages'][0]['from'] == 'Alice' and j['messages'][0]['to'] == 'All' and j['messages'][0]['date'] == '2026-11-20' and j['messages'][0]['time'] == '10:15' and j['messages'][1]['reply_to'] == 1, (st, body[:600]))
    st, _, body = get('/v1/messages/%d' % MA, tp)
    check('with messages:private the private message is listed too', st == 200 and [m_['number'] for m_ in json.loads(body)['messages']] == [1, 2, 3], body[:500])
    st, _, body = get('/v1/messages/%d/1' % MA, tm)
    j = json.loads(body)
    check('/v1/messages/<area>/<number>: the header, the addresses, the kludge lines and the text (CP437 as UTF-8, lines separated by a line feed)', st == 200 and j['text'].split('\n')[:2] == ['line one', 'second line with \u00e9cole'] and j['origin_address'] == '1:110/100'
          and j['kludges'] == ['MSGID: 1:110/100 abcd1234'] and j['subject'] == 'Hello world' and j['area'] == MA and j['private'] is False and j['truncated'] is False, (st, body[:600]))
    st, _, body = get('/v1/messages/%d/3' % MA, tm)
    check('a reply: reply_to is the number of the message it answers', st == 200 and json.loads(body)['reply_to'] == 1 and json.loads(body)['text'].startswith('a reply'), body[:400])
    check('a private message is 404 without messages:private, and readable with it', get('/v1/messages/%d/2' % MA, tm)[0] == 404 and json.loads(get('/v1/messages/%d/2' % MA, tp)[2])['text'].startswith('for your eyes only'))
    check('a deleted message, a number that is not there, an area that is not there: 404', get('/v1/messages/%d/4' % MA, tp)[0] == 404 and get('/v1/messages/%d/99' % MA, tp)[0] == 404 and get('/v1/messages/9999', tp)[0] == 404 and get('/v1/messages/9999/1', tp)[0] == 404)
    j = json.loads(get('/v1/messages/%d?limit=1' % MA, tm)[2])
    j2 = json.loads(get('/v1/messages/%d?limit=1&after=%d' % (MA, j['next']), tm)[2])
    check('paging by message number: limit 1 gives next, after= continues', j['count'] == 1 and j['next'] == 1 and [m_['number'] for m_ in j2['messages']] == [3] and j2['next'] is None, (j, j2))
    # posting: as the user the token names, if that user may write in the area (scope messages:post, never part of *)
    pt = tool('add', 'poster', '-s', 'messages:post', '-u', 'Mark May', '-q').stdout.strip()
    r = tool('add', 'posternouser', '-s', 'messages:post', '-q')
    check('mkapitoken: messages:post needs -u (the user who posts)', r.returncode == 1 and '-u' in r.stderr, r.stderr)
    pg = tool('add', 'postergone', '-s', 'messages:post', '-u', 'Nobody Here', '-q').stdout.strip()
    def postmsg(area, token, obj):
        b = (obj if isinstance(obj, str) else json.dumps(obj)).encode()
        return http(('POST /v1/messages/%s HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n' % (area, token, len(b))).encode() + b)
    check('the scope * does not hold messages:post: 403; a user that is not there: 403',
          postmsg(MA, allq, {'subject': 'x', 'text': 'y'})[0] == 403 and postmsg(MA, pg, {'subject': 'x', 'text': 'y'})[0] == 403)
    long_line = ' '.join(['word%d' % k for k in range(60)])
    st, _, body = postmsg(MA, pt, {'to': 'All', 'subject': 'Posted by the API', 'text': 'first line\n\u00e9cole line two\n' + long_line})
    j = json.loads(body) if st == 201 else {}
    check('POST /v1/messages/<area>: 201 with the number, the sender is the user of the token', st == 201 and j.get('posted') is True and j['number'] == 5 and j['from'] == 'Mark May' and j['to'] == 'All' and j['private'] is False, (st, body))
    st, _, body = get('/v1/messages/%d/%d' % (MA, j.get('number', 0)), tm)
    m = json.loads(body) if st == 200 else {}
    lines = m.get('text', '').split('\n')
    check('... it reads back: from, to, subject, the text with the DOS character set round trip, a long line broken at blanks (78 columns)', st == 200 and m['from'] == 'Mark May' and m['subject'] == 'Posted by the API' and lines[:2] == ['first line', '\u00e9cole line two']
          and all(len(x) <= 78 for x in lines) and ' '.join(lines[2:]).replace('  ', ' ').strip().startswith('word0 word1') and 'word59' in m['text'], (st, body[:600]))
    st, _, body = postmsg(MA, pt, json.dumps({'subject': 'caf\u00e9 raw \u20ac', 'text': 'raw \u00e9 UTF-8 body'}, ensure_ascii=False))
    jn = json.loads(body)['number'] if st == 201 else 0
    m = json.loads(get('/v1/messages/%d/%d' % (MA, jn), tm)[2]) if jn else {}
    check('UTF-8 sent as it is (not as \\u escapes) keeps its place too; what the DOS set has no place for (the euro sign) becomes ?', st == 201 and m.get('subject') == 'caf\u00e9 raw ?' and m['text'] == 'raw \u00e9 UTF-8 body', (st, m))
    st, _, body = postmsg(MA, pt, {'to': 'Mark May', 'subject': 'Private one', 'text': 'for you', 'private': True})
    check('a private message to a user of the BBS: 201, private', st == 201 and json.loads(body)['private'] is True and json.loads(body)['to'] == 'Mark May', (st, body))
    check('a private message to nobody (All) or to a name that is no user: 400', postmsg(MA, pt, {'subject': 'x', 'text': 'y', 'private': True})[0] == 400 and postmsg(MA, pt, {'to': 'Nobody Here', 'subject': 'x', 'text': 'y', 'private': True})[0] == 400)
    check('no subject, no text, not JSON, a subject over 72 characters: 400', postmsg(MA, pt, {'text': 'y'})[0] == 400 and postmsg(MA, pt, {'subject': 'x'})[0] == 400 and postmsg(MA, pt, 'not json')[0] == 400 and postmsg(MA, pt, {'subject': 'x' * 73, 'text': 'y'})[0] == 400)
    check('an area that is not there: 404; GET on the area still lists (messages scope)', postmsg(9999, pt, {'subject': 'x', 'text': 'y'})[0] == 404 and get('/v1/messages/%d' % MA, tm)[0] == 200)
    check('a token without messages:post: 403', postmsg(MA, tm, {'subject': 'x', 'text': 'y'})[0] == 403)
    # setting the sender: the scope messages:sender (with messages:post; never part of *)
    r = tool('add', 'senderonly', '-s', 'messages:sender', '-u', 'Mark May', '-q')
    check('mkapitoken: messages:sender goes with messages:post', r.returncode == 1 and 'messages:post' in r.stderr, r.stderr)
    pf = tool('add', 'posterfrom', '-s', 'messages:post,messages:sender', '-u', 'Mark May', '-q').stdout.strip()
    st, _, body = postmsg(MA, pt, {'from': 'Somebody Else', 'subject': 'x', 'text': 'y'})
    check('a "from" without the scope: 403, nothing is posted', st == 403 and 'messages:sender' in json.loads(body)['error'], (st, body))
    check('the scope * does not hold it either', postmsg(MA, allq, {'from': 'Somebody Else', 'subject': 'x', 'text': 'y'})[0] == 403)
    st, _, body = postmsg(MA, pf, {'from': 'Gateway Bot', 'subject': 'From outside', 'text': 'posted for a name that is no user'})
    j = json.loads(body) if st == 201 else {}
    m = json.loads(get('/v1/messages/%d/%d' % (MA, j['number']), tm)[2]) if st == 201 else {}
    check('with the scope a name that is no user of the BBS is the sender (posted with the access of the token\'s user)', st == 201 and j['from'] == 'Gateway Bot' and m.get('from') == 'Gateway Bot', (st, body))
    st, _, body = postmsg(MA, pf, {'from': 'mark may', 'subject': 'As a user', 'text': 'z'})
    check('a user of the BBS (any case) is the sender with that user\'s own name', st == 201 and json.loads(body)['from'] == 'Mark May', (st, body))
    check('a sender over 35 characters: 400; without "from" the token\'s user posts as before', postmsg(MA, pf, {'from': 'x' * 36, 'subject': 'x', 'text': 'y'})[0] == 400 and json.loads(postmsg(MA, pf, {'subject': 'x', 'text': 'y'})[2])['from'] == 'Mark May')
    # the Idempotency-Key: an action is done once
    import hashlib
    def postk(area, token, obj, key):
        b = json.dumps(obj).encode()
        return http(('POST /v1/messages/%s HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Type: application/json\r\nIdempotency-Key: %s\r\nContent-Length: %d\r\n\r\n' % (area, token, key, len(b))).encode() + b)
    cnt = lambda: json.loads(get('/v1/messages/%d?limit=500' % MA, tm)[2])['count']
    n0 = cnt()
    st1, h1, b1 = postk(MA, pt, {'subject': 'Once', 'text': 'only one of these'}, 'k-once-1')
    st2, h2, b2 = postk(MA, pt, {'subject': 'Once', 'text': 'only one of these'}, 'k-once-1')
    check('the same Idempotency-Key and request again: the first answer (Idempotent-Replayed: true), the message is posted once', st1 == 201 and st2 == 201 and b1 == b2 and 'Idempotent-Replayed: true' in h2 and 'Idempotent-Replayed' not in h1 and cnt() == n0 + 1, (st1, st2, b1, b2, cnt() - n0))
    st3, _, b3 = postk(MA, pt, {'subject': 'Another', 'text': 'not the same request'}, 'k-once-1')
    check('the same key with another request: 422, nothing posted', st3 == 422 and 'different request' in json.loads(b3)['error'] and cnt() == n0 + 1, (st3, b3))
    postk(MA, pt, {'subject': 'Twice', 'text': 'no key: two messages'}, 'k-a')
    n1 = cnt()
    ptoff = tool('add', 'posteroff', '-s', 'messages:post', '-u', 'Mark May', '--dupes', 'off', '-q').stdout.strip()
    postmsg(MA, ptoff, {'subject': 'Twice', 'text': 'no key: two messages'}); postmsg(MA, ptoff, {'subject': 'Twice', 'text': 'no key: two messages'})
    check('without a key every request acts (the dupe check is off for this token)', cnt() == n1 + 2)
    st4, _, b4 = postk(MA, ptoff, {'subject': 'Once', 'text': 'only one of these'}, 'k-once-1')
    check('a key belongs to a token: another token with the same key posts', st4 == 201 and json.loads(b4)['number'] != json.loads(b1)['number'])
    st5, _, b5 = postk(MA, pt, {'text': 'no subject'}, 'k-bad-1')
    st6, h6, b6 = postk(MA, pt, {'text': 'no subject'}, 'k-bad-1')
    check('an answer of 4xx is kept too (the same request gets the same refusal)', st5 == 400 and st6 == 400 and b5 == b6 and 'Idempotent-Replayed: true' in h6)
    check('a key that is not 1 to 64 characters of A-Z a-z 0-9 . _ : -: 400', postk(MA, pt, {'subject': 'x', 'text': 'y'}, 'a b')[0] == 400 and postk(MA, pt, {'subject': 'x', 'text': 'y'}, 'k' * 65)[0] == 400)
    # a record that was started and not finished: 409 (nobody knows whether the first request did its work)
    body_ = json.dumps({'subject': 'Stuck', 'text': 'stuck'}).encode()
    pr = hashlib.sha256(('POST /v1/messages/%d?\n%s' % (MA, hashlib.sha256(body_).hexdigest())).encode()).hexdigest()
    kd = ra + '/apiidem/poster/'
    os.makedirs(kd, exist_ok=True)
    open(kd + hashlib.sha256(b'k-stuck').hexdigest()[:32] + '.idm', 'w').write('started\n%s\n%d\n' % (pr, int(time.time())))
    n2 = cnt()
    st7, _, b7 = postk(MA, pt, {'subject': 'Stuck', 'text': 'stuck'}, 'k-stuck')
    check('a request whose first try did not end: 409, not done again', st7 == 409 and cnt() == n2, (st7, b7))
    recs = os.listdir(kd)
    old = time.time() - 25 * 3600
    for r_ in recs:
        os.utime(kd + r_, (old, old))
    postk(MA, pt, {'subject': 'Fresh', 'text': 'purge'}, 'k-fresh')
    check('records older than 24 hours are taken away when the token uses a key again', not any(r_ for r_ in os.listdir(kd) if os.path.getmtime(kd + r_) < time.time() - 24 * 3600))
    check('the record files are private (mode 600, the folder 700)', all(oct(os.stat(kd + r_).st_mode & 0o777) == '0o600' for r_ in os.listdir(kd)) and oct(os.stat(ra + '/apiidem').st_mode & 0o777) == '0o700')
    # the dupe check: the same message within 15 days is not posted again
    nd = cnt()
    d1 = postmsg(MA, pt, {'to': 'All', 'subject': 'Dupe test', 'text': 'the same words\nin two lines'})
    d2 = postmsg(MA, pt, {'to': 'all', 'subject': 'Dupe test', 'text': 'the same words  \nin two lines  \n'})
    j1, j2 = json.loads(d1[2]), json.loads(d2[2])
    check('the same message again (names in any case, blanks at the ends of the lines do not count): 200 duplicate with the number that is there, not posted twice', d1[0] == 201 and d2[0] == 200 and j2 == {'posted': False, 'duplicate': True, 'area': MA, 'number': j1['number']} and cnt() == nd + 1, (d1[0], d2[0], d2[2], cnt() - nd))
    check('another text, another subject, another recipient, private or not, another area, another sender: a new message each',
          all(postmsg(MA, pt, o_)[0] == 201 for o_ in ({'subject': 'Dupe test', 'text': 'the same words\nin two LINES'}, {'subject': 'Dupe test 2', 'text': 'the same words\nin two lines'}, {'to': 'Mark May', 'subject': 'Dupe test', 'text': 'the same words\nin two lines'}))
          and postmsg(MA, pf, {'from': 'Gateway Bot', 'subject': 'Dupe test', 'text': 'the same words\nin two lines'})[0] == 201 and postmsg(MB, pt, {'to': 'Mark May', 'subject': 'Dupe test', 'text': 'the same words\nin two lines'})[0] == 201)
    d3 = postmsg(MA, ptoff, {'subject': 'Dupe test', 'text': 'the same words\nin two lines'})
    check('a token with --dupes off posts it again', d3[0] == 201 and json.loads(d3[2]).get('posted') is True)
    pu_off = tool('add', 'utilpost', '--profile', 'utility', '-s', 'messages:post', '-u', 'Mark May', '-f', '127.0.0.1', '-q').stdout.strip()
    pu_on = tool('add', 'utilposton', '--profile', 'utility', '-s', 'messages:post', '-u', 'Mark May', '-f', '127.0.0.1', '--dupes', 'on', '-q').stdout.strip()
    u1 = postmsg(MA, pu_off, {'subject': 'Daily status', 'text': 'all green'}); u2 = postmsg(MA, pu_off, {'subject': 'Daily status', 'text': 'all green'})
    u3 = postmsg(MA, pu_on, {'subject': 'Daily status 2', 'text': 'all green'}); u4 = postmsg(MA, pu_on, {'subject': 'Daily status 2', 'text': 'all green'})
    check('a utility profile token posts a repeated status message (the check is off for it); with --dupes on it is checked', u1[0] == 201 and u2[0] == 201 and u3[0] == 201 and u4[0] == 200 and 'a duplicate' not in u4[2].decode() and json.loads(u4[2])['duplicate'] is True)
    check('mkapitoken list says whether the posted messages are checked', 'posted messages are checked for duplicates: yes' in tool('list').stdout and 'posted messages are checked for duplicates: no' in tool('list').stdout)
    dl = ra + '/apidupe.dat'
    check('the ledger apidupe.dat is private (mode 600)', os.path.exists(dl) and oct(os.stat(dl).st_mode & 0o777) == '0o600')
    lines_ = open(dl).read().split('\n')
    aged = []
    for l_ in lines_:
        if l_.strip() and json.loads(d1[2])['number'] == int(l_.split()[2]) and int(l_.split()[1]) == MA:
            parts = l_.split(); parts[3] = str(int(time.time()) - 16 * 86400); l_ = ' '.join(parts)
        aged.append(l_)
    open(dl, 'w').write('\n'.join(aged))
    d4 = postmsg(MA, pt, {'to': 'All', 'subject': 'Dupe test', 'text': 'the same words\nin two lines'})
    check('a line older than 15 days no longer counts: the message is posted', d4[0] == 201 and json.loads(d4[2]).get('posted') is True, d4[2])
    # msgid and reply: an echomail message that keeps the identity it has (a gateway), checked like the tosser does
    ecp = lambda o_, tk_=pf: postmsg(EC, tk_, o_)
    base = {'subject': 'From elsewhere', 'text': 'a message that has its MSGID already'}
    check('msgid and reply need messages:sender (403); a value that is not one line of printable ASCII of 120 characters: 400',
          postmsg(EC, pt, dict(base, msgid='1:110/290 aa000001'))[0] == 403 and postmsg(MA, pt, dict(base, msgid='x'))[0] == 403
          and ecp(dict(base, msgid='1:110/290 line\nbreak'))[0] == 400 and ecp(dict(base, msgid='x' * 121))[0] == 400 and ecp(dict(base, reply='\u00e9'))[0] == 400)
    e1 = ecp(dict(base, msgid='1:110/290 aa000001', reply='2:250/1 bb000002'))
    je1 = json.loads(e1[2]) if e1[0] == 201 else {}
    me = json.loads(get('/v1/messages/%d/%d' % (EC, je1.get('number', 0)), tm)[2]) if e1[0] == 201 else {}
    check('an echomail post with msgid and reply: 201, and the message has the kludge lines MSGID: and REPLY: (the scanner keeps this MSGID, it does not make a new one)', e1[0] == 201 and 'MSGID: 1:110/290 aa000001' in me.get('kludges', []) and 'REPLY: 2:250/1 bb000002' in me.get('kludges', []), (e1[0], e1[2][:200], me.get('kludges')))
    e2 = ecp(dict(base, text='the same MSGID, other words', msgid='1:110/290 AA000001'))
    check('the same MSGID again (whatever the text, any case): 200 duplicate with the number of the message that is there; another MSGID is a new message', e2[0] == 200 and json.loads(e2[2]) == {'posted': False, 'duplicate': True, 'area': EC, 'number': je1['number']} and ecp(dict(base, msgid='1:110/290 aa000003'))[0] == 201, (e2[0], e2[2]))
    try:
        os.remove(ra + '/apidupe.dat')
    except OSError:
        pass
    e3 = ecp(dict(base, text='the ledger is gone, the tosser file remembers', msgid='1:110/290 aa000001'))
    check('the dupe file of the tosser (dupe.mk of the inbound directory) knows the MSGID too: 200 duplicate, number null, not posted', e3[0] == 200 and json.loads(e3[2]).get('duplicate') is True and json.loads(e3[2]).get('number') is None and os.path.exists(tmp + '/in/dupe.mk'), (e3[0], e3[2]))
    pfoff = tool('add', 'posterfromoff', '-s', 'messages:post,messages:sender', '-u', 'Mark May', '--dupes', 'off', '-q').stdout.strip()
    check('a token with --dupes off: the same MSGID is posted again, no check at all', ecp(dict(base, msgid='1:110/290 aa000001'), pfoff)[0] == 201)
    # the same in a local area: the kludge lines are stored, the check is by the MSGID of the area (the tosser has no say there)
    l1 = postmsg(MA, pf, dict(base, subject='Local with a MSGID', msgid='gw-id-0001', reply='gw-id-0000'))
    jl1 = json.loads(l1[2]) if l1[0] == 201 else {}
    ml = json.loads(get('/v1/messages/%d/%d' % (MA, jl1.get('number', 0)), tm)[2]) if l1[0] == 201 else {}
    l2 = postmsg(MA, pf, dict(base, subject='Local, other words', text='different text', msgid='GW-ID-0001'))
    l3 = postmsg(MB, pf, dict(base, to='Mark May', subject='Same id, other area', msgid='gw-id-0001'))
    check('msgid and reply in a local area: stored as kludge lines; the same MSGID in that area is a duplicate (any case, any text, the number of the message that is there); in another area it is a new message',
          l1[0] == 201 and 'MSGID: gw-id-0001' in ml.get('kludges', []) and 'REPLY: gw-id-0000' in ml.get('kludges', []) and l2[0] == 200 and json.loads(l2[2]) == {'posted': False, 'duplicate': True, 'area': MA, 'number': jl1['number']} and l3[0] == 201, (l1[0], l2[0], l2[2], l3[0], ml.get('kludges')))
    # profiles: user, qwk, node, utility
    r = tool('profiles')
    check('mkapitoken profiles: the four profiles with what they start with and need', r.returncode == 0 and all(x + ':' in r.stdout for x in ('user', 'qwk', 'node', 'utility')) and 'needs -u' in r.stdout and 'needs -f' in r.stdout, r.stdout)
    r = tool('add', 'pr-u1', '--profile', 'user', '-q')
    check('profile user without -u: refused', r.returncode == 1 and '-u' in r.stderr, r.stderr)
    r = tool('add', 'pr-u2', '--profile', 'user', '-u', 'Mark May', '-q')
    pru = r.stdout.strip()
    check('profile user with -u: made, with the scopes of the profile, and list says the profile', r.returncode == 0 and 'profile user' in tool('list').stdout and 'messages:post' in tool('list').stdout and 'files:download' in tool('list').stdout, r.stderr)
    check('a scope the profile does not allow (an action, *, qwk) is refused', tool('add', 'pr-u3', '--profile', 'user', '-u', 'Mark May', '-s', 'events:run').returncode == 1 and tool('add', 'pr-u4', '--profile', 'user', '-u', 'Mark May', '-s', '*').returncode == 1
          and tool('add', 'pr-u5', '--profile', 'user', '-u', 'Mark May', '-s', 'messages:sender').returncode == 1)
    r = tool('add', 'pr-u6', '--profile', 'user', '-u', 'Mark May', '-x', 'files:upload,messages:post', '-q')
    check('-x leaves scopes of the profile out', r.returncode == 0 and 'pr-u6: profile user, scopes areas,messages,messages:private,files,files:download,self:mail ' in tool('list').stdout, tool('list').stdout[-400:])
    check('profile qwk and node need the addresses (-f) or --anywhere; utility needs -s too', tool('add', 'pr-q1', '--profile', 'qwk', '-u', 'Mark May').returncode == 1 and tool('add', 'pr-n1', '--profile', 'node', '-u', 'Mark May').returncode == 1
          and tool('add', 'pr-q2', '--profile', 'qwk', '-u', 'Mark May', '-f', '203.0.113.0/24', '-q').returncode == 0 and tool('add', 'pr-n2', '--profile', 'node', '-u', 'Mark May', '--anywhere', '-q').returncode == 0
          and tool('add', 'pr-x1', '--profile', 'utility', '-f', '127.0.0.1').returncode == 1 and tool('add', 'pr-x2', '--profile', 'utility', '-s', 'status').returncode == 1)
    r = tool('add', 'pr-x3', '--profile', 'utility', '-s', 'status,events:run,*', '-f', '127.0.0.1', '-q')
    check('a utility takes any scope, the actions and * too', r.returncode == 0)
    check('an unknown profile: refused', tool('add', 'pr-z', '--profile', 'wizard', '-s', 'status').returncode == 1)
    # what a user token can do, and what the profile keeps it from even if the token file says otherwise
    check('a user profile token reads as the user and posts and uploads: it works', get('/v1/areas/messages', pru)[0] == 200 and postmsg(MA, pru, {'subject': 'Profile post', 'text': 'from a user profile'})[0] == 201 and putfile(FA, 'profile.txt', b'by profile', pru)[0] == 201
          and get('/v1/areas/files/%d/profile.txt' % FA, pru)[2] == b'by profile')
    check('a user profile token has no node scopes: /v1/nodes is 403', get('/v1/nodes', pru)[0] == 403)
    tf_ = json.load(open(ra + '/apitokens.json'))
    for t_ in tf_['tokens']:
        if t_['id'] == 'pr-u2':
            t_['scopes'] += ['events:run', 'nodes', '*']
    json.dump(tf_, open(ra + '/apitokens.json', 'w'))
    check('a scope that was written into the token file by hand but is not in the profile does nothing', post('/v1/events/1/run', pru)[0] == 403 and get('/v1/nodes', pru)[0] == 403 and get('/v1/status', pru)[0] == 403)
    # qwk:reply is not part of *
    check('the scope * does not hold qwk:reply either: 403', http('PUT /v1/qwk/reply HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer %s\r\nContent-Length: 4\r\n\r\nabcd' % allq)[0] == 403)
    # limits of a token
    r = tool('add', 'lim-bad', '-s', 'status', '--limits', 'speed=5')
    r2 = tool('add', 'lim-bad2', '-s', 'status', '--limits', 'posts_day=-1')
    check('--limits: a name that is no limit, or a number that is no number: refused', r.returncode == 1 and 'is not a limit' in r.stderr and r2.returncode == 1)
    lt = tool('add', 'lim-posts', '-s', 'messages:post,status', '-u', 'Mark May', '--limits', 'posts_day=2', '-q').stdout.strip()
    a1 = postmsg(MA, lt, {'subject': 'Limit 1', 'text': 'one'}); a2 = postmsg(MA, lt, {'subject': 'Limit 2', 'text': 'two'}); a3 = postmsg(MA, lt, {'subject': 'Limit 3', 'text': 'three'})
    check('posts_day=2: the third post of the day is 429 with Retry-After (seconds to midnight), nothing posted; other requests still work', a1[0] == 201 and a2[0] == 201 and a3[0] == 429 and re.search(r'Retry-After: \d+', a3[1]) and 'limit of this token' in json.loads(a3[2])['error'] and get('/v1/status', lt)[0] == 200, (a1[0], a2[0], a3[0], a3[1][-120:]))
    d_ = postmsg(MA, lt, {'subject': 'Limit 1', 'text': 'one'})
    check('the limit is checked before the dupe check: once it is reached even a repeat of a message is 429', d_[0] == 429)
    lt2 = tool('add', 'lim-req', '-s', 'status', '--limits', 'requests_hour=3', '-q').stdout.strip()
    rs = [get('/v1/status', lt2)[0] for _ in range(5)]
    check('requests_hour=3: the fourth request is 429 (a refused request is not counted)', rs == [200, 200, 200, 429, 429], rs)
    r = tool('limit', 'lim-req', 'requests_hour=0')
    check('mkapitoken limit ID name=0 takes the limit away at once (no restart)', r.returncode == 0 and get('/v1/status', lt2)[0] == 200, r.stderr)
    us = tool('usage', 'lim-posts').stdout
    check('mkapitoken usage: what the token has used and its limits', re.search(r'posts_day: 2 of 2', us) and 'requests_hour: ' in us and 'no limit' in us, us)
    lf = ra + '/apilimits/lim-posts.cnt'
    check('the counters are private (mode 600, the folder 700)', os.path.exists(lf) and oct(os.stat(lf).st_mode & 0o777) == '0o600' and oct(os.stat(ra + '/apilimits').st_mode & 0o777) == '0o700')
    lu = tool('add', 'lim-up', '-s', 'files:upload,files:download,status', '-u', 'Mark May', '--limits', 'upload_files_day=1,upload_bytes_day=200,download_bytes_day=150', '-q').stdout.strip()
    u1 = putfile(FA, 'lim1.txt', b'a' * 60, lu); u2 = putfile(FA, 'lim2.txt', b'b' * 60, lu)
    check('upload_files_day=1: the second file is 429', u1[0] == 201 and u2[0] == 429 and not os.path.exists(fdir + 'lim2.txt'), (u1[0], u2[0]))
    tool('limit', 'lim-up', 'upload_files_day=0')
    u3 = putfile(FA, 'lim3.txt', b'c' * 150, lu)
    check('upload_bytes_day=200: 60 + 150 bytes is over: 429', u3[0] == 429 and not os.path.exists(fdir + 'lim3.txt'), (u3[0], u3[2]))
    d1_ = get('/v1/areas/files/%d/alpha.zip' % FA, lu); d2_ = get('/v1/areas/files/%d/alpha.zip' % FA, lu); h3_ = get('/v1/areas/files/%d/alpha.zip' % FA, lu, method='HEAD')
    check('download_bytes_day=150: the first download (100) is fine, the second (200 in all) is 429; HEAD sends nothing and counts nothing', d1_[0] == 200 and d2_[0] == 429 and h3_[0] == 200, (d1_[0], d2_[0], h3_[0]))
    la = tool('add', 'lim-act', '-s', 'events:run', '--limits', 'actions_hour=1', '-f', '127.0.0.1', '-q').stdout.strip()
    ev1 = post('/v1/events/1/run', la); ev2 = post('/v1/events/1/run', la)
    check('actions_hour=1: the second action of the hour is 429', ev1[0] == 202 and ev2[0] == 429, (ev1[0], ev2[0]))
    # a request that is refused for a limit is not kept by the Idempotency-Key: it can be sent again when there is room
    tool('add', 'lim-idem', '-s', 'messages:post', '-u', 'Mark May', '--limits', 'posts_day=1', '-q')
    li = json.load(open(ra + '/apitokens.json'))
    lit = tool('rotate', 'lim-idem', '-q').stdout.strip()
    k1 = postk(MA, lit, {'subject': 'Idem limit 1', 'text': 'first'}, 'lim-key-1'); k2 = postk(MA, lit, {'subject': 'Idem limit 2', 'text': 'second'}, 'lim-key-2')
    tool('limit', 'lim-idem', 'posts_day=5')
    k3 = postk(MA, lit, {'subject': 'Idem limit 2', 'text': 'second'}, 'lim-key-2')
    k4 = postk(MA, lit, {'subject': 'Idem limit 1', 'text': 'first'}, 'lim-key-1')
    check('a 429 is not kept for an Idempotency-Key (the same request goes through when the limit is raised); a replay is not counted again', k1[0] == 201 and k2[0] == 429 and k3[0] == 201 and 'Idempotent-Replayed' not in k3[1] and k4[0] == 201 and 'Idempotent-Replayed: true' in k4[1] and re.search(r'posts_day: 2 of 5', tool('usage', 'lim-idem').stdout), (k1[0], k2[0], k3[0], k4[0], tool('usage', 'lim-idem').stdout))
    check('the profile defaults: a user profile token has its limits (requests_hour 600 ...), a utility has none; list says them',
          'requests_hour: ' in tool('usage', 'pr-u2').stdout and 'of 600' in tool('usage', 'pr-u2').stdout and 'limits: requests_hour 600' in tool('list').stdout and 'of no limit' in tool('usage', 'pr-x3').stdout)
    # scopes with a parameter: events:run=1+3, messages:post=<areas>, ...
    check('a parameter only where a scope has values; and well made: refused otherwise', tool('add', 'sp-bad1', '-s', 'status=1').returncode == 1 and tool('add', 'sp-bad2', '-s', 'events:run=').returncode == 1 and tool('add', 'sp-bad3', '-s', 'events:run=1++3').returncode == 1
          and tool('add', 'sp-ok', '-s', 'events:run=1+3,nodes:kick=1-4,messages:post=%d+7-9' % MA, '-u', 'Mark May', '-q').returncode == 0 and 'events:run=1+3' in tool('list').stdout)
    spe = tool('add', 'sp-ev', '-s', 'events:run=1', '-q').stdout.strip()
    check('events:run=1: event 1 yes, event 2 no (403 for the value; a good token is not counted as a bad one)', post('/v1/events/1/run', spe)[0] == 202 and post('/v1/events/2/run', spe)[0] == 403 and get('/v1/status', spe)[0] == 403)
    spm = tool('add', 'sp-post', '-s', 'messages:post=%d' % MA, '-u', 'Mark May', '--dupes', 'off', '-q').stdout.strip()
    check('messages:post=<area>: that area yes, another no', postmsg(MA, spm, {'subject': 'Param post', 'text': 'in the area it may'})[0] == 201 and postmsg(MB, spm, {'to': 'Mark May', 'subject': 'Param post', 'text': 'in another'})[0] == 403)
    spr = tool('add', 'sp-read', '-s', 'areas,messages=%d,files=%d' % (MA, FA), '-q').stdout.strip()
    check('messages=<area> and files=<area>: the lists of areas have only those, the others are 403', names(get('/v1/areas/messages', spr)) == [MA] and fn(get('/v1/areas/files', spr)) == [FA] and get('/v1/messages/%d' % MA, spr)[0] == 200 and get('/v1/messages/%d' % MB, spr)[0] == 403
          and get('/v1/areas/files/%d' % FA, spr)[0] == 200 and get('/v1/areas/files/%d' % FC, spr)[0] == 403)
    spf = tool('add', 'sp-files', '-s', 'files:download=%d,files:upload=%d' % (FA, FA), '-u', 'Mark May', '-q').stdout.strip()
    check('files:download=<area>, files:upload=<area>: the area yes, another 403', get('/v1/areas/files/%d/alpha.zip' % FA, spf)[0] == 200 and get('/v1/areas/files/%d/nodl.zip' % FC, spf)[0] == 403 and putfile(FA, 'param.txt', b'p', spf)[0] == 201 and putfile(FC, 'param.txt', b'p', spf)[0] == 403)
    spk = tool('add', 'sp-poll', '-s', 'mailer:poll=2:123/1', '-q').stdout.strip()
    check('mailer:poll=<link>: that link passes the scope (503: no mailer here), another link and "all" are 403', post('/v1/mailer/poll', spk, '{"link": "2:123/1"}')[0] == 503 and post('/v1/mailer/poll', spk, '{"link": "2:123/9"}')[0] == 403 and post('/v1/mailer/poll', spk, '{"all": true}')[0] == 403)
    check('/v1 shows the scopes as they are (with the parameter)', 'events:run=1' in json.loads(get('/v1', spe)[2])['scopes'])
    # announce: a message to the callers of the nodes
    an = tool('add', 'an-all', '-s', 'announce', '-q').stdout.strip()
    an3 = tool('add', 'an-3', '-s', 'announce=3', '-q').stdout.strip()
    sm = run + '/sysopmsg.log'
    st, _, body = post('/v1/announce', an, '{"text": "The BBS goes down in 5 minutes \u00e9", "node": 0}')
    log_ = open(sm, encoding='latin-1').read() if os.path.exists(sm) else ''
    check('POST /v1/announce: every node, the message in sysopmsg.log (the DOS character set), the node 0', st == 200 and json.loads(body) == {'sent': True, 'node': 0} and 'The BBS goes down in 5 minutes \x82\t0' in log_, (st, body, log_[-200:]))
    st, _, body = post('/v1/announce', an3, '{"text": "For node 3", "node": 3}')
    check('announce=3: node 3 yes; every node (node 0 or none) and another node: 403', st == 200 and 'For node 3\t3' in open(sm, encoding='latin-1').read() and post('/v1/announce', an3, '{"text": "x"}')[0] == 403 and post('/v1/announce', an3, '{"text": "x", "node": 4}')[0] == 403)
    check('an announcement without text, with a long text or a node that is no node: 400; the scope is named: * does not have it', post('/v1/announce', an, '{"node": 1}')[0] == 400 and post('/v1/announce', an, json.dumps({'text': 'x' * 201}))[0] == 400 and post('/v1/announce', an, '{"text": "x", "node": 300}')[0] == 400 and post('/v1/announce', allq, '{"text": "x"}')[0] == 403)
    # users:edit
    ue = tool('add', 'ue-all', '-s', 'users:edit', '-q').stdout.strip()
    ue2 = tool('add', 'ue-city', '-s', 'users:edit=city', '-q').stdout.strip()
    st, _, body = post('/v1/users/Mark%20May', ue, '{"city": "Testville", "flagon": 20, "credit": 7}')
    jc = json.loads(body) if st == 200 else {}
    check('POST /v1/users/<name>: the fields are changed (city, a flag, credit), the answer says which', st == 200 and jc.get('user') == 'Mark May' and jc.get('changed') == ['flagon', 'city', 'credit'] or (st == 200 and sorted(jc.get('changed', [])) == ['city', 'credit', 'flagon']), (st, body))
    check('... and the user list shows it', json.loads(get('/v1/users/Mark%20May', allq)[2]).get('city') == 'Testville')
    post('/v1/users/Mark%20May', ue, '{"flagoff": 20}')
    check('users:edit=city: the city yes, any other field 403; a field that is not one, a value out of range, a number as the name, a user that is not there: 400/404',
          post('/v1/users/Mark%20May', ue2, '{"city": "Elsewhere"}')[0] == 200 and post('/v1/users/Mark%20May', ue2, '{"credit": 1}')[0] == 403 and post('/v1/users/Mark%20May', ue, '{"password": "x"}')[0] == 400
          and post('/v1/users/Mark%20May', ue, '{"level": 70000}')[0] == 400 and post('/v1/users/0', ue, '{"city": "x"}')[0] == 400 and post('/v1/users/Nobody%20Here', ue, '{"city": "x"}')[0] == 404 and post('/v1/users/Mark%20May', allq, '{"city": "x"}')[0] == 403)
    # mailer:control: the commands of the mailer that the monitor has keys for
    got2 = []
    sockp2 = run + '/mailer.sock'
    srv2 = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv2.bind(sockp2); srv2.listen(4); srv2.settimeout(20)
    def serve4(lsock):
        try:
            while True:
                c, _ = lsock.accept()
                try:
                    c.settimeout(2)
                    cmd = c.recv(200).decode().strip()
                    got2.append(cmd)
                    c.sendall(b'STATE 1\nEND\n')
                    c.sendall(('ACK done: %s\n' % cmd).encode())
                    time.sleep(0.2)
                except OSError:
                    pass
                c.close()
        except OSError:
            pass
    threading.Thread(target=serve4, args=(srv2,), daemon=True).start()
    mc = tool('add', 'mc-all', '-s', 'mailer:control', '-q').stdout.strip()
    mc2 = tool('add', 'mc-hold', '-s', 'mailer:control=hold+free', '-q').stdout.strip()
    r1 = post('/v1/mailer/rescan', mc); r2 = post('/v1/mailer/reload', mc); r3 = post('/v1/mailer/hold', mc, '{"link": "2:123/1"}'); r4 = post('/v1/mailer/free', mc2, '{"link": "2:123/1"}')
    check('POST /v1/mailer/rescan, reload, hold, free: the command goes to the control socket, the answer of the mailer comes back', r1[0] == 200 and r2[0] == 200 and r3[0] == 200 and r4[0] == 200 and got2 == ['RESCAN', 'RELOAD', 'HOLD 2:123/1', 'FREE 2:123/1'], (r1[0], r2[0], r3[0], r4[0], got2))
    check('mailer:control=hold+free: rescan is 403; hold with no link or a bad one 400; an unknown command 404; * does not have the scope', post('/v1/mailer/rescan', mc2)[0] == 403 and post('/v1/mailer/hold', mc, '{}')[0] == 400 and post('/v1/mailer/hold', mc, '{"link": "x y"}')[0] == 400
          and post('/v1/mailer/restart', mc)[0] in (404, 405) and post('/v1/mailer/rescan', allq)[0] == 403)
    srv2.close(); os.remove(sockp2)
    ur2 = tool('add', 'userread2', '-s', 'messages,messages:private', '-u', 'Mark May', '-q').stdout.strip()
    ut2 = tool('add', 'utilread2', '-s', 'messages,messages:private', '-q').stdout.strip()
    own = json.loads(get('/v1/messages/%d' % MA, ur2)[2])['messages']
    allp = json.loads(get('/v1/messages/%d' % MA, ut2)[2])['messages']
    check('private messages: a user token with messages:private sees only his own (from or to him), a utility token all of them',
          2 not in [m_['number'] for m_ in own] and any(m_['subject'] == 'Private one' for m_ in own) and 2 in [m_['number'] for m_ in allp] and get('/v1/messages/%d/2' % MA, ur2)[0] == 404 and get('/v1/messages/%d/2' % MA, ut2)[0] == 200, ([m_['number'] for m_ in own], [m_['number'] for m_ in allp]))
    check('q searches subject, from and to', [m_['number'] for m_ in json.loads(get('/v1/messages/%d?q=carol' % MA, tm)[2])['messages']] == [3])
    check('the messages need their own scope: "areas" is not enough (403)', get('/v1/messages/%d' % MA, tf)[0] == 403)
    # users
    st, _, body = get('/v1/users?limit=5', allq)
    j = json.loads(body)
    check('/v1/users?limit=5: five users, no password or phone, "next" for the following page', st == 200 and j['count'] == 5 and len(j['users']) == 5 and j['next'] == j['users'][-1]['number'] and b'password' not in body.lower() and b'phone' not in body.lower()
          and all(k in j['users'][0] for k in ('number', 'name', 'city', 'level', 'calls', 'last_call', 'deleted')), (st, body[:400]))
    st, _, body2 = get('/v1/users?limit=5&after=%d' % j['next'], allq)
    j2 = json.loads(body2)
    check('the next page starts after it (no user twice)', st == 200 and j2['users'][0]['number'] > j['next'] and not ({u['number'] for u in j['users']} & {u['number'] for u in j2['users']}), body2[:200])
    st, _, body = get('/v1/users?q=mark%20may&limit=10', allq)
    j = json.loads(body)
    check('/v1/users?q=: a search in names and handles (any case)', st == 200 and j['count'] >= 1 and all('mark may' in u['name'].lower() or (u['handle'] or '').lower().find('mark may') >= 0 for u in j['users']), body[:300])
    st, _, body = get('/v1/users/Mark%20May', allq)
    check('/v1/users/<name>: one user, any case, URL encoded', st == 200 and json.loads(body)['name'].lower() == 'mark may' and get('/v1/users/mark%20MAY', allq)[0] == 200, (st, body))
    check('/v1/users/<name> for nobody: 404', get('/v1/users/No%20Such%20Person', allq)[0] == 404)
    alln = json.loads(get('/v1/users?limit=1000', allq)[2])
    withdel = json.loads(get('/v1/users?limit=1000&deleted=1', allq)[2])
    check('deleted users are hidden unless asked for (?deleted=1)', all(not u['deleted'] for u in alln['users']) and withdel['count'] >= alln['count'], (alln['count'], withdel['count']))
    check('every data endpoint needs its scope: a token with only "status" gets 403 on all of them', all(get(pth, tool('add', 'st' + str(i), '-s', 'status', '-q').stdout.strip())[0] == 403 for i, pth in enumerate(['/v1/metrics', '/v1/nodes', '/v1/events', '/v1/mailer', '/v1/stats', '/v1/calls', '/v1/areas/messages', '/v1/areas/files', '/v1/areas/files/1', '/v1/messages/1', '/v1/messages/1/1', '/v1/users', '/v1/users/x'])))
    # TLS
    st, head, body = get('/v1/status', tok, port=24862, tls=True)
    check('TLS: the same answer over HTTPS (certificate and name checked)', st == 200 and 'bbs' in json.loads(body), (st, head, body))
    check('the log says api-tls for the label / TLS ready', 'native TLS ready' in open(work + '/listen.log').read())
    st, head, body = http('GET /v1/status HTTP/1.1\r\n\r\n', port=24862, secs=3)
    check('plain HTTP on a TLS port gets no answer', st == 0)
    # the login guard: 3 failed tokens within 60 s block the address (mklisten again with "fails": 3)
    lst.terminate(); lst.wait()
    cfg['loginguard'] = {'fails': 3, 'window': 60, 'block': 5, 'allow': []}
    json.dump(cfg, open(work + '/listen.json', 'w'))
    lst = subprocess.Popen([build + '/mklisten', '-c', work + '/listen.json'], stdout=subprocess.DEVNULL)
    time.sleep(2)
    for i in range(3):
        get('/v1/status', 'mkapi_' + 'B' * 43)
        time.sleep(0.4)
    time.sleep(1.5)
    st, head, body = get('/v1/status', tok)
    log = open(work + '/listen.log').read()
    check('the login guard counts bad tokens: the address is blocked after 3 (even for a good token), said in the log', st != 200 and 'is blocked' in log and 'refused 127.0.0.1: blocked after failed log-ons' in log, (st, log[-500:]))
    time.sleep(6)
    st, head, body = get('/v1/status', tok)
    check('... and can use the API again when the block is over', st == 200, (st, log[-200:]))
    # rotate / revoke work without a restart
    new = tool('rotate', 'dash', '-q').stdout.strip()
    st1, _, _ = get('/v1/status', tok)
    st2, _, _ = get('/v1/status', new)
    check('rotate: the old token stops, the new one works (no restart)', st1 == 401 and st2 == 200, (st1, st2))
    tool('revoke', 'dash')
    time.sleep(1)
    st, _, _ = get('/v1/status', new)
    check('revoke: the token stops at once', st == 401, st)
finally:
    lst.terminate()
    lst.wait()
print('failures: %d' % fails)
sys.exit(1 if fails else 0)
