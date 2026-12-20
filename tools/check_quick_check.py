# `sh tools/check.sh quick` (working-notes 10), and how check.sh reads a check's last line, in both modes. No browser,
# no server. Usage, from anywhere: python3 tools/check_quick_check.py     The last line is `errors: []` when clean.
# Each case runs a copy of tools/check.sh in a temp folder of its own, next to a checks.txt and stand-in checks. A
# stand-in has the real tool's text below it, every line commented out, so check.sh decides what to run from the
# real text, but only the stand-in runs: it notes its name, its arguments and FS_TEST_PORT in a log, then prints the
# last line the case wants. So this test runs inside the quick run without running the real checks, or itself.
#  1. the real tools/checks.txt, quick, run from another folder: it runs every check whose tool opens no browser
#     (today's thirteen at least), none that does, then the three email and wire checks; no port, no test pictures
#  2. quick ignores FS_TEST_PORT, even a port in use or one that isn't a number (the full run refuses both)
#  3. any argument but `quick` is refused: a usage line, exit 2, nothing run
#  4. a last line that is neither `errors: []` nor `PASS []`: the failure says "no result line" and shows that
#     line; a check that fails with a result line is reported as before
#  5. JOBS is honoured: JOBS=1 runs one at a time, JOBS=3 runs three at once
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
# What a browser check's file holds, written in two parts so this file doesn't hold it.
LAUNCH = 'chromium' + '.launch'
# Measured on 20 Dec by reading each tool: the lines of checks.txt that need no browser and no server.
TODAY = ['stamp_check.py', 'words_check.py', 'lists_names_check.py', 'nav_check.py', 'baseline_static_check.py',
         'use_before_create_check.py', 'policy_uid_check.py', 'fk_index_check.py', 'table_grants_check.py',
         'rollback_suite_check.py', 'sql_send_check.py', 'staging_send_check.py', 'deploy_functions_check.py']

def stand_in(last, real='', sleep=0, out=None):
    """A stand-in check: logs itself, then prints `last` as its last line. `out` replaces everything it prints."""
    lines = ['import os, sys, time',
             't0 = time.time(); time.sleep(%r)' % sleep,
             "open(os.environ['QUICK_LOG'], 'a').write('%s|%s|%s|%.3f|%.3f\\n' % (os.path.basename(__file__), "
             "' '.join(sys.argv[1:]), os.environ.get('FS_TEST_PORT', '-'), t0, time.time()))"]
    lines += ['sys.stdout.write(%r)' % out] if out is not None else ["print('ok   stand-in')", 'print(%r)' % last]
    return '\n'.join(lines) + '\n' + ''.join('# ' + l + '\n' for l in real.splitlines())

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

def run(d, args=(), **env_extra):
    for f in (LOG, PICTURES):
        if os.path.exists(f): os.remove(f)
    env = dict(os.environ)
    for k in ('FS_TEST_PORT', '_FS_CHECK_FIRST_PORT', 'JOBS'): env.pop(k, None)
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
    browser = [l for l in lines if LAUNCH in real[l.split()[0]]]
    check('1: no check that opens a browser ran', not set(py) & set(browser), sorted(set(py) & set(browser)))
    want = [l for l in lines if l not in browser]
    check('1: every check that opens no browser ran', set(py) == set(want), sorted(set(want) ^ set(py)))
    check("1: today's thirteen are among them", set(TODAY) <= set(py), sorted(set(TODAY) - set(py)))
    check('1: and the three email and wire checks', sorted(r[0] for r in ran if r[0] in NODE) == sorted(NODE), ran)
    printed = [l for l in out.splitlines() if not l.startswith('ok ')]
    check('1: one line per check, in the order of checks.txt, then the email and wire checks',
          printed == ['%s: errors: []' % l for l in want] + ['%s: errors: []' % f for f in NODE], printed)
    check('1: no port taken (no FS_TEST_PORT handed to the checks)', all(r[2] == '-' for r in ran), {r[2] for r in ran})
    check('1: no test pictures made', not os.path.exists(PICTURES))
    check('1: nothing on stderr', err == '', err[-400:])

    # 2. FS_TEST_PORT is ignored in quick mode: a port in use, then one that isn't a number
    small = 'a_check.py\nb_check.py\n'
    d = copy('port', small, {'a_check.py': stand_in('errors: []'), 'b_check.py': stand_in('PASS []')})
    s = socket.socket(); s.bind(('127.0.0.1', 0)); s.listen(1); busy = s.getsockname()[1]
    try:
        code, out, err, ran = run(d, ['quick'], FS_TEST_PORT=busy)
    finally:
        s.close()
    check('2: a port in use is ignored, not refused', code == 0 and err == '' and len(ran) == 5, '%s %s %s' % (code, err[-300:], ran))
    check('2: no line about ports', 'port' not in out, out[-300:])
    code, out, err, ran = run(d, ['quick'], FS_TEST_PORT='88x')
    check('2: a port that is not a number is ignored too', code == 0 and err == '' and len(ran) == 5, '%s %s' % (code, err[-300:]))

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
finally:
    shutil.rmtree(TMP, ignore_errors=True)

print('errors: %s' % fails)
sys.exit(1 if fails else 0)
