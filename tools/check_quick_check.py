# `sh tools/check.sh quick` (working-notes 10), and how check.sh reads a check's last line, in both modes. No browser,
# no server. Usage, from anywhere: python3 tools/check_quick_check.py     The last line is `errors: []` when clean.
# Each case runs a copy of tools/check.sh (and tools/opens_browser.py, the rule it reads) in a temp folder of its own,
# next to a checks.txt and stand-in checks. A stand-in has the real tool's text below it, after a line that ends the
# stand-in, so check.sh decides what to run from the real code, but only the stand-in runs: it notes its name, its
# arguments and FS_TEST_PORT in a log, then prints the last line the case wants. So this test runs inside the quick
# run without running the real checks, or itself.
#  1. the real tools/checks.txt, quick, run from another folder: it runs every check whose tool opens no browser
#     (by tools/opens_browser.py, the rule check.sh reads; the hand-measured TODAY at least), none that does, then the
#     three email and wire checks; every check is handed the same free port, with nothing on it; no test pictures
#  2. quick never uses the caller's FS_TEST_PORT: unset, empty, a free port, a port in use or one that isn't a number
#     (the full run refuses the last two), each check gets a port of its own choosing with nothing listening on it
#  3. any argument but `quick` is refused: a usage line, exit 2, nothing run
#  4. a last line that is neither `errors: []` nor `PASS []`: the failure says "no result line" and shows that
#     line; a check that fails with a result line is reported as before
#  5. JOBS is honoured: JOBS=1 runs one at a time, JOBS=3 runs three at once
#  6. the rule: `import chromedriver`, `from chromedriver import x`, `import chrome_helper` and a comment naming
#     `import chrome` or sync_playwright run in quick; `import chrome`, `from chrome import x`, `import os, chrome` and a
#     sync_playwright use are left out
#  7. a check that reaches the server without importing chrome.py fails loudly in quick (nothing is served)
#  8. FS_SHARD: the parts together run every check once, the email and wire checks only in part 1; a part that isn't
#     one, or has nothing in it, is refused; a failing check fails its own part
import os, shutil, socket, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = tempfile.mkdtemp(prefix='fs-quick-check-')
LOG = os.path.join(TMP, 'ran.log')
PICTURES = os.path.join(TMP, 'pictures-made')
fails = []

def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not detail else ' :: ' + str(detail)[:600]))
    if not ok: fails.append(name)

NODE = ('emails_check.mjs', 'emails_run_check.mjs', 'wire_pipeline_check.mjs')
# Measured on 20 Dec by reading each tool, again for working-notes 16: the lines of checks.txt that need no browser
# and no server. The anchor for the rule both this test and check.sh read (tools/opens_browser.py).
TODAY = ['stamp_check.py', 'smoke_read_check.py', 'words_check.py', 'lists_names_check.py', 'lists_contract_words_check.py',
         'nav_check.py', 'baseline_static_check.py', 'use_before_create_check.py', 'policy_uid_check.py', 'fk_index_check.py',
         'table_grants_check.py', 'rollback_suite_check.py', 'sql_send_check.py', 'staging_send_check.py',
         'deploy_functions_check.py', 'check_quick_check.py', 'stub_known_check.py']

def stand_in(last, real='', sleep=0, out=None):
    """A stand-in check: logs itself, then prints `last` as its last line. `out` replaces everything it prints."""
    lines = ['import os, sys, time',
             't0 = time.time(); time.sleep(%r)' % sleep,
             "open(os.environ['QUICK_LOG'], 'a').write('%s|%s|%s|%.3f|%.3f\\n' % (os.path.basename(__file__), "
             "' '.join(sys.argv[1:]), os.environ.get('FS_TEST_PORT', '-'), t0, time.time()))"]
    lines += ['sys.stdout.write(%r)' % out] if out is not None else ["print('ok   stand-in')", 'print(%r)' % last]
    # the real text stays code (the rule reads code, not comments), but never runs
    return '\n'.join(lines + ['sys.stdout.flush(); os._exit(0)']) + '\n' + real + '\n'

def node_stand_in(last):
    return ("import { appendFileSync } from 'node:fs';\n"
            "import { basename } from 'node:path';\n"
            "appendFileSync(process.env.QUICK_LOG, basename(new URL(import.meta.url).pathname) + '||' + (process.env.FS_TEST_PORT || '-') + '|0|0\\n');\n"
            "console.log('ok   stand-in'); console.log(%r);\n" % last)

def copy(name, checks, tools, node_last=None):
    """A folder with tools/check.sh (the real one), tools/checks.txt and the stand-ins. tools: {file: text}."""
    d = os.path.join(TMP, name)
    os.makedirs(os.path.join(d, 'tools')); os.makedirs(os.path.join(d, 'docs'))
    shutil.copy(os.path.join(ROOT, 'tools', 'check.sh'), os.path.join(d, 'tools', 'check.sh'))
    if os.path.exists(RULE): shutil.copy(RULE, os.path.join(d, 'tools', 'opens_browser.py'))
    open(os.path.join(d, 'tools', 'checks.txt'), 'w').write(checks)
    for f, text in tools.items(): open(os.path.join(d, 'tools', f), 'w').write(text)
    for f in NODE:
        if f not in tools: open(os.path.join(d, 'tools', f), 'w').write(node_stand_in((node_last or {}).get(f, 'errors: []')))
    return d

# A Pillow stand-in, found first on PYTHONPATH: if check.sh makes its test pictures, this notes it.
FAKE = os.path.join(TMP, 'fakepil', 'PIL')
os.makedirs(FAKE)
open(os.path.join(FAKE, '__init__.py'), 'w').write('open(%r, "a").write("made\\n")\n' % PICTURES)
open(os.path.join(FAKE, 'Image.py'), 'w').write('def new(*a):\n    class I:\n        def save(self, *a): pass\n    return I()\n')
ELSEWHERE = os.path.join(TMP, 'elsewhere'); os.makedirs(ELSEWHERE)
RULE = os.path.join(ROOT, 'tools', 'opens_browser.py')

def listening(port):
    s = socket.socket()
    try: return s.connect_ex(('127.0.0.1', int(port))) == 0
    finally: s.close()

def handed(ran, caller=None):
    """Every check was handed the same port, a number, nothing listening on it, and not the caller's."""
    ports = {r[2] for r in ran}
    p = next(iter(ports)) if len(ports) == 1 else None
    return bool(ran) and p is not None and p.isdigit() and 0 < int(p) < 65536 and p != str(caller) and not listening(p)

def run(d, args=(), **env_extra):
    for f in (LOG, PICTURES):
        if os.path.exists(f): os.remove(f)
    env = dict(os.environ)
    for k in ('FS_TEST_PORT', '_FS_CHECK_FIRST_PORT', 'JOBS', 'FS_SHARD'): env.pop(k, None)
    env.update(QUICK_LOG=LOG, PYTHONPATH=os.path.join(TMP, 'fakepil'))
    env.update({k: str(v) for k, v in env_extra.items()})
    r = subprocess.run(['sh', os.path.join(d, 'tools', 'check.sh')] + list(args), cwd=ELSEWHERE, env=env,
                       capture_output=True, text=True, timeout=300)
    ran = [l.split('|') for l in open(LOG).read().splitlines()] if os.path.exists(LOG) else []
    return r.returncode, r.stdout, r.stderr, ran

try:
    # 1. the real list, quick, from another folder
    lines = [l for l in open(os.path.join(ROOT, 'tools', 'checks.txt')).read().splitlines() if l.strip() and not l.startswith('#')]
    real = {}
    for l in lines:
        f = l.split()[0]
        real[f] = open(os.path.join(ROOT, 'tools', f)).read()
    d = copy('real', open(os.path.join(ROOT, 'tools', 'checks.txt')).read(), {f: stand_in('errors: []', t) for f, t in real.items()})
    code, out, err, ran = run(d, ['quick'])
    check('1: exit 0 when every check passes', code == 0, '%s\n%s\n%s' % (code, out[-800:], err[-400:]))
    py = [(r[0] + (' ' + r[1] if r[1] else '')) for r in ran if r[0] not in NODE]
    check('1: each check ran once', len(py) == len(set(py)), py)
    opens = set(subprocess.run([sys.executable, RULE] + sorted(real), cwd=os.path.join(ROOT, 'tools'),
                               capture_output=True, text=True, check=True).stdout.split())
    browser = [l for l in lines if l.split()[0] in opens]
    check('1: no check that opens a browser ran', not set(py) & set(browser), sorted(set(py) & set(browser)))
    want = [l for l in lines if l not in browser]
    check('1: every check that opens no browser ran', set(py) == set(want), sorted(set(want) ^ set(py)))
    check("1: the hand-measured TODAY are among them", set(TODAY) <= set(py), sorted(set(TODAY) - set(py)))
    check('1: and the three email and wire checks', sorted(r[0] for r in ran if r[0] in NODE) == sorted(NODE), ran)
    printed = [l for l in out.splitlines() if not l.startswith('ok ')]
    check('1: one line per check, in the order of checks.txt, then the email and wire checks',
          printed == ['%s: errors: []' % l for l in want] + ['%s: errors: []' % f for f in NODE], printed)
    check('1: every check handed the same free port, nothing served on it', handed(ran), {r[2] for r in ran})
    check('1: no browser check among TODAY', not set(TODAY) & opens, sorted(set(TODAY) & opens))
    check('1: no test pictures made', not os.path.exists(PICTURES))
    check('1: nothing on stderr', err == '', err[-400:])

    # 2. the caller's FS_TEST_PORT is never used in quick mode: unset, empty, free, in use, not a number
    small = 'a_check.py\nb_check.py\n'
    d = copy('port', small, {'a_check.py': stand_in('errors: []'), 'b_check.py': stand_in('PASS []')})
    s = socket.socket(); s.bind(('127.0.0.1', 0)); free = s.getsockname()[1]; s.close()
    s = socket.socket(); s.bind(('127.0.0.1', 0)); s.listen(1); busy = s.getsockname()[1]
    try:
        for what, val in (('unset', None), ('empty', ''), ('a free port', free), ('a port in use', busy), ('not a number', '88x')):
            code, out, err, ran = run(d, ['quick'], **({} if val is None else {'FS_TEST_PORT': val}))
            check('2: %s: runs, not refused' % what, code == 0 and err == '' and len(ran) == 5, '%s %s %s' % (code, err[-300:], ran))
            check('2: %s: every check handed the same free port, not the caller\'s' % what, handed(ran, val), {r[2] for r in ran})
            check('2: %s: no line about ports' % what, 'port' not in out, out[-300:])
    finally:
        s.close()

    # 3. any other argument: usage, exit 2, nothing run
    for args in (['quik'], ['quick', 'more'], [''], ['--quick'], ['full']):
        code, out, err, ran = run(d, args)
        check('3: %r refused with a usage line and exit 2' % args, code == 2 and 'usage: sh tools/check.sh [quick]' in err, '%s %r %r' % (code, out, err))
        check('3: %r ran nothing and printed nothing' % args, not ran and out == '' and not os.path.exists(PICTURES), '%s %r' % (ran, out))

    # 4. last lines: no result line, a failing result line, a crash, nothing at all
    checks = 'pass_check.py\nallok_check.py\nfailing_check.py\nfailb_check.py\ncrash_check.py\nsilent_check.py\npassb_check.py\n'
    tools = {'pass_check.py': stand_in('errors: []'), 'allok_check.py': stand_in('all ok'),
             'failing_check.py': stand_in("errors: ['broken thing']"), 'failb_check.py': stand_in("FAIL ['x']"),
             'crash_check.py': stand_in('') .replace("print('')", 'print(1 / 0)'),
             'silent_check.py': stand_in('', out=''), 'passb_check.py': stand_in('PASS []')}
    d = copy('last', checks, tools, node_last={'emails_run_check.mjs': 'done'})
    code, out, err, ran = run(d, ['quick'])
    o = out.splitlines()
    check('4: exit 1', code == 1, code)
    check('4: "all ok" is no result line, and shown', 'allok_check.py: no result line; it ended: all ok' in o, out[-1500:])
    check('4: a crash is no result line, its last line shown', 'crash_check.py: no result line; it ended: ZeroDivisionError: division by zero' in o, out[-1500:])
    check('4: printing nothing is no result line', 'silent_check.py: no result line; it printed nothing' in o, out[-1500:])
    check('4: a node check is read the same way', 'emails_run_check.mjs: no result line; it ended: done' in o, out[-1500:])
    check('4: a failing result line is reported as before', "failing_check.py: errors: ['broken thing']" in o and "failb_check.py: FAIL ['x']" in o, out[-1500:])
    check('4: passing lines as before', 'pass_check.py: errors: []' in o and 'passb_check.py: PASS []' in o and 'emails_check.mjs: errors: []' in o, out[-1500:])
    check('4: a failure shows the end of its output', o.count('ok   stand-in') >= 4 and 'Traceback (most recent call last):' in o, out[-1500:])
    check('4: no "no result line" for a check with one', not any('no result line' in l for l in o if l.startswith(('pass', 'failing', 'failb'))), out[-1500:])

    # 5. JOBS, in quick mode
    d = copy('jobs', 'j1_check.py\nj2_check.py\nj3_check.py\n', {'j%d_check.py' % i: stand_in('errors: []', sleep=0.6) for i in (1, 2, 3)})
    for jobs, apart in ((1, True), (3, False)):
        code, out, err, ran = run(d, ['quick'], JOBS=jobs)
        spans = sorted((float(r[3]), float(r[4])) for r in ran if r[0] not in NODE)
        one_at_a_time = len(spans) == 3 and all(spans[i][1] <= spans[i + 1][0] + 0.01 for i in range(2))
        all_at_once = len(spans) == 3 and max(a for a, _ in spans) < min(b for _, b in spans)
        check('5: JOBS=%d honoured' % jobs, code == 0 and (one_at_a_time if apart else all_at_once), '%s %s' % (code, spans))

    # 6. the rule: what counts as opening the browser, and what doesn't
    runs = {'r1_check.py': 'import chromedriver\n', 'r2_check.py': 'from chromedriver import x\n',
            'r3_check.py': 'import chrome_helper\n', 'r4_check.py': '# import chrome\n', 'r5_check.py': 'x = 1   # uses sync_playwright\n'}
    left = {'l1_check.py': 'import chrome\n', 'l2_check.py': 'from chrome import x\n', 'l3_check.py': 'import os, chrome\n',
            'l4_check.py': 'with sync_playwright() as p:\n    pass\n'}
    both = dict(runs, **left)
    d = copy('rule', ''.join(f + '\n' for f in both), {f: stand_in('errors: []', t) for f, t in both.items()})
    code, out, err, ran = run(d, ['quick'])
    py = {r[0] for r in ran if r[0] not in NODE}
    for f, t in runs.items():
        check('6: %r is not a browser check: runs in quick' % t.strip(), f in py, sorted(py))
    for f, t in left.items():
        check('6: %r is a browser check: left out of quick' % t.strip().split('\n')[0], f not in py, sorted(py))

    # 7. a check that reaches the server without chrome.py: refused, and it fails
    reach = ("import os, urllib.request\n"
             "urllib.request.urlopen('http://localhost:%s/' % os.environ['FS_TEST_PORT'], timeout=5)\n"
             "print('errors: []')\n")
    d = copy('reach', 'reach_check.py\n', {'reach_check.py': reach})
    code, out, err, ran = run(d, ['quick'])
    check('7: a check reaching the server without chrome.py fails loudly',
          code == 1 and 'reach_check.py: no result line' in out and 'Connection refused' in out, out[-800:])

    # 8. FS_SHARD: side by side parts, in quick and in the full run
    names = ['s%02d_check.py' % n for n in range(1, 13)]
    d = copy('shard', ''.join(f + '\n' for f in names), {f: stand_in("errors: ['x']" if f == 's07_check.py' else 'errors: []') for f in names})
    for args in (['quick'], []):
        for parts in (1, 3, 5):
            seen, codes = [], []
            for part in range(1, parts + 1):
                code, out, err, ran = run(d, args, FS_SHARD='%d/%d' % (part, parts))
                mine = [r[0] for r in ran]
                seen += mine; codes.append((code, 's07_check.py' in mine))
                check('8: %s %d/%d: the email and wire checks only in part 1' % (args, part, parts),
                      sorted(f for f in mine if f in NODE) == (sorted(NODE) if part == 1 else []), mine)
            check('8: %s %d parts run every check once' % (args, parts), sorted(seen) == sorted(names + list(NODE)), sorted(seen))
            check('8: %s %d parts: only the part with the failing check fails' % (args, parts), all((c == 1) == bad for c, bad in codes), codes)
    code, out, err, ran = run(d, ['quick'], FS_SHARD='')
    check('8: empty runs everything', sorted(r[0] for r in ran) == sorted(names + list(NODE)), ran)
    for bad in ('0/5', '6/5', '2', '2/', '/5', 'a/5', '2/b', '1/2/3', '-1/5', '2 /5', '13/20'):
        code, out, err, ran = run(d, ['quick'], FS_SHARD=bad)
        check('8: %r refused, nothing run' % bad, code == 2 and not ran and 'check.sh: ' in err, '%s %r %r' % (code, err, ran))
finally:
    shutil.rmtree(TMP, ignore_errors=True)

print('errors: %s' % fails)
sys.exit(1 if fails else 0)
