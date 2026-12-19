# How tools/check.sh picks its port (working-notes 07). Not in checks.txt: it runs check.sh itself, so it
# must never run inside it. Usage, from the repo root, with nothing else to start:
#   python3 tools/check_port_check.py
# It builds throwaway copies of this checkout (docs/, tools/, supabase/) in a temp folder, cuts each copy's
# checks.txt to one marker check and one real screen test (tim_check.py 390), runs the copy's check.sh, and
# cleans up. A copy's marker check fetches /fs-port-marker.txt from the server and compares it with the copy's
# own file, so a run that reaches another server fails. The first-choice port (8791 in real runs) is steered
# with _FS_CHECK_FIRST_PORT, an internal variable only this test sets, so the cases don't depend on whether
# another session holds 8791. It stops only the servers it started, by process id.
# Takes about a minute. Ends `errors: []` when clean.
import os, re, shutil, signal, socket, subprocess, sys, tempfile, time, uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = tempfile.mkdtemp(prefix='fs-port-check-')
fails = []
mine = []  # every process this test started itself (busy servers and check.sh runs)

def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail if not ok else '')
    if not ok: fails.append(name)

MARKER = '''import os, sys, urllib.request
sys.path.insert(0, 'tools')
from chrome import BASE, PORT
want = open('docs/fs-port-marker.txt').read()
open('used_port', 'w').write(PORT)
try: got = urllib.request.urlopen(BASE + '/fs-port-marker.txt', timeout=10).read().decode()
except Exception as e: got = 'error: %s' % e
print('ok  ' if got == want else 'FAIL', 'server on', PORT, 'serves this copy')
print('errors: %s' % ([] if got == want else ['another server on ' + PORT]))
'''

def copy(name):
    d = os.path.join(TMP, name)
    for sub in ('docs', 'tools', 'supabase'):
        shutil.copytree(os.path.join(ROOT, sub), os.path.join(d, sub), ignore=shutil.ignore_patterns('__pycache__'))
    open(os.path.join(d, 'docs', 'fs-port-marker.txt'), 'w').write(uuid.uuid4().hex)
    open(os.path.join(d, 'tools', 'port_marker_check.py'), 'w').write(MARKER)
    open(os.path.join(d, 'tools', 'checks.txt'), 'w').write('port_marker_check.py\ntim_check.py 390\n')
    return d

def free_port():
    s = socket.socket(); s.bind(('', 0)); p = s.getsockname()[1]; s.close(); return p

def busy(addr='::'):
    """A server of this test's own on an OS-given port, serving an empty folder (no marker, no pages)."""
    empty = tempfile.mkdtemp(dir=TMP)
    fam = 'AF_INET6' if ':' in addr else 'AF_INET'
    # bind port 0 ourselves and print it, so there's no gap between picking the port and holding it
    code = ('import http.server, socket, functools, sys\n'
            'class S(http.server.ThreadingHTTPServer): address_family = socket.%s\n'
            'srv = S((%r, 0), functools.partial(http.server.SimpleHTTPRequestHandler, directory=%r))\n'
            'print(srv.server_address[1], flush=True)\n'
            'srv.serve_forever()\n') % (fam, addr, empty)
    p = subprocess.Popen([sys.executable, '-c', code], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    mine.append(p)
    return p, int(p.stdout.readline())

def start(d, port=None, first=None):
    env = dict(os.environ)
    env.pop('FS_TEST_PORT', None); env.pop('_FS_CHECK_FIRST_PORT', None)
    if port is not None: env['FS_TEST_PORT'] = str(port)
    if first is not None: env['_FS_CHECK_FIRST_PORT'] = str(first)
    p = subprocess.Popen(['sh', os.path.join(d, 'tools', 'check.sh')], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    mine.append(p)
    return p

def finish(p):
    try: out, err = p.communicate(timeout=300)
    except subprocess.TimeoutExpired:
        p.kill(); out, err = p.communicate()
    return p.returncode, out, err

def listeners():
    """{pid: cwd} of every process listening on TCP."""
    r = subprocess.run(['lsof', '-nP', '-iTCP', '-sTCP:LISTEN', '-t'], capture_output=True, text=True).stdout.split()
    res = {}
    for pid in set(r):
        c = subprocess.run(['lsof', '-a', '-p', pid, '-d', 'cwd', '-Fn'], capture_output=True, text=True).stdout
        n = [l[1:] for l in c.splitlines() if l.startswith('n')]
        res[int(pid)] = os.path.realpath(n[0]) if n else ''
    return res

def nothing_left(label):
    """f: no server whose folder is in this test's temp copies is still listening."""
    tmp = os.path.realpath(TMP); busy_pids = {p.pid for p in mine}
    left = {pid: cwd for pid, cwd in listeners().items() if cwd.startswith(tmp) and pid not in busy_pids}
    check(label + ': nothing of the run is still listening', not left, str(left))
    for pid in left:  # ours by folder; stop it so the next case starts clean
        try: os.kill(pid, signal.SIGTERM)
        except OSError: pass

def used(d):
    try: return int(open(os.path.join(d, 'used_port')).read())
    except Exception: return None

def stop(p):
    if p.poll() is None: p.terminate()
    try: p.wait(5)
    except subprocess.TimeoutExpired: p.kill()

try:
    # a. the first-choice port is busy (a server on every address, serving no marker), variable unset
    srv, bp = busy()
    d = copy('a'); code, out, err = finish(start(d, first=bp))
    check('a: exit 0', code == 0, '%s\n%s\n%s' % (code, out[-1500:], err[-800:]))
    check('a: marker check passed (its own files)', 'port_marker_check.py: errors: []' in out, out[-800:])
    check('a: screen test passed', 'tim_check.py 390: errors: []' in out, out[-800:])
    m = re.search(r'^check\.sh: port %d is in use, using (\d+)$' % bp, out, re.M)
    check('a: prints the port it moved to, on stdout', bool(m), out[:400])
    check('a: the tests used that port', bool(m) and used(d) == int(m.group(1)) and used(d) != bp, '%s %s' % (m and m.group(1), used(d)))
    nothing_left('a')

    # b. the variable names a busy port: refused, as today
    d = copy('b'); code, out, err = finish(start(d, port=bp))
    check('b: exit 2', code == 2, '%s %s %s' % (code, out[-300:], err[-300:]))
    check("b: today's message", 'check.sh: port %d is already in use; stop that server or set FS_TEST_PORT to a free port' % bp in err, err)
    check('b: no checks ran', used(d) is None)
    nothing_left('b')
    d = copy('b2'); code, out, err = finish(start(d, port='88x'))
    check('b: a port that is not a number is refused', code == 2 and "FS_TEST_PORT must be a number, got '88x'" in err, '%s %s' % (code, err))
    stop(srv)

    # c. the variable names a free port: used, nothing printed about moving
    fp = free_port()
    d = copy('c'); code, out, err = finish(start(d, port=fp))
    check('c: exit 0', code == 0, '%s\n%s\n%s' % (code, out[-1500:], err[-800:]))
    check('c: the tests used that port', used(d) == fp, str(used(d)))
    check('c: says nothing about moving', 'is in use, using' not in out)
    nothing_left('c')

    # d. two runs started together, variable unset, both wanting the same free first-choice port
    fp = free_port()
    d1, d2 = copy('d1'), copy('d2')
    p1, p2 = start(d1, first=fp), start(d2, first=fp)
    r1, r2 = finish(p1), finish(p2)
    for n, (code, out, err), dd in (('d1', r1, d1), ('d2', r2, d2)):
        check(n + ': exit 0', code == 0, '%s\n%s\n%s' % (code, out[-1500:], err[-800:]))
        check(n + ': marker check passed (its own files)', 'port_marker_check.py: errors: []' in out)
    check('d: on different ports', used(d1) and used(d2) and used(d1) != used(d2), '%s %s' % (used(d1), used(d2)))
    check('d: one of them kept the first choice', fp in (used(d1), used(d2)), '%s %s %s' % (fp, used(d1), used(d2)))
    nothing_left('d')

    # e. a listener on 127.0.0.1 only (a server on :: could come up beside it): the run doesn't settle there
    srv, bp = busy('127.0.0.1')
    d = copy('e'); code, out, err = finish(start(d, first=bp))
    check('e: exit 0', code == 0, '%s\n%s\n%s' % (code, out[-1500:], err[-800:]))
    check('e: not on the 127.0.0.1 port', used(d) not in (None, bp), str(used(d)))
    check('e: marker check passed (its own files)', 'port_marker_check.py: errors: []' in out)
    nothing_left('e')
    stop(srv)
finally:
    for p in mine: stop(p)
    shutil.rmtree(TMP, ignore_errors=True)

print('errors: %s' % fails)
