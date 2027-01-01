"""The rolled-back suite's own tooling, no database: a RETURN that could end a block early is refused (one inside a
comment, a string or a function body isn't), every real test builds, each test runs as its own DO inside the suite's
block, --summary never counts a test that ran no checks as passed, and a test in suite.ALONE gets a block of its own. Ends 'errors: []'."""
import contextlib, io, os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RB = os.path.join(ROOT, 'tools', 'rollback_tests')
sys.path.insert(0, RB)
from blockcheck import returns
import suite

errors = []
def want(cond, what):
    if not cond: errors.append(what)

# 1. what counts as a RETURN (or a transaction statement) that could end the block
lines = lambda sql: [ln for ln, _ in returns(sql)]
want(lines("  ok := ok + 1;\n  return;\n") == [2], 'a bare return not found')
want(lines("  if x then RETURN; end if;") == [1], 'an upper-case return not found')
want(lines("  -- return here\n  /* return /* nested */ return */\n  perform 'return';\n  x := 'it''s return';") == [], 'return in a comment or string counted')
want(lines("  execute $f$ create function pg_temp.f() returns int language plpgsql as $b$ begin return 1; end $b$ $f$;") == [],
     'return inside a dollar-quoted body counted')
want(lines("  r := public.f(); -- returns\n  return query select 1;") == [2], 'return query not found')
want(lines("  x := E'a\\'b'; return;") == [1], "return after an E-string with an escaped quote missed")
want(lines("  x := e'a\\\\'; return;") == [1], "return after an E-string ending in a backslash missed")
want(lines('  select 1 as "it\'s"; return;') == [1], "return after a quoted identifier with a quote missed")
want(lines('  select 1 as "a -- b"; return;') == [1], "return after a quoted identifier with -- missed")
want(lines("  x := U&'d\\0061t''a'; return;") == [1], "return after a U& string missed")
want(lines('  select 1 as U&"x\'y"; return;') == [1], "return after a U& identifier missed")
want(lines("  x := 'Return'; y := \"return\";") == [], 'return inside a string or identifier counted')
for stmt in ('commit;', 'COMMIT', 'rollback;', 'savepoint s1;', 'release s1;', 'release savepoint s1;', 'start transaction;', 'START  TRANSACTION', 'begin;'):
    want(returns(f"  ok := 1;\n  {stmt}\n") != [], f'{stmt} not refused')
want(returns("begin\n  ok := 1;\nexception when others then null;\nend;") == [], 'a plpgsql begin block was refused')
want(returns("  x := 'commit'; -- rollback\n  perform $q$ savepoint $q$;") == [], 'transaction words in strings refused')

# 2. the builders refuse it, naming the file and line; and build every real test
tmp = os.path.join(RB, 'zz_return_probe_checks.sql')
try:
    open(tmp, 'w').write("-- probe\n  ok := ok + 1;\n  return;\n")
    for cmd in ([sys.executable, os.path.join(RB, 'build.py'), 'zz_return_probe', '--checks-only'],
                [sys.executable, os.path.join(RB, 'build.py'), 'zz_return_probe'],
                [sys.executable, os.path.join(RB, 'suite.py'), '--only', 'zz_return_probe', '--out', tempfile.mkdtemp()]):
        r = subprocess.run(cmd, capture_output=True, text=True, cwd=tempfile.gettempdir())
        want(r.returncode != 0 and 'zz_return_probe_checks.sql' in r.stderr and 'line 3' in r.stderr,
             f'{os.path.basename(cmd[1])} built a block with a RETURN: {r.stderr.strip()[-200:]}')
finally:
    os.remove(tmp)
# a COMMIT in the migration text build.py includes is refused too, naming the migration file
mtmp = os.path.join(ROOT, 'supabase', 'migrations', 'zz_commit_probe.sql')
ctmp = os.path.join(RB, 'zz_commit_probe_checks.sql')
try:
    open(mtmp, 'w').write("create table if not exists zz_x (id int);\ncommit;\n")
    open(ctmp, 'w').write("  ok := ok + 1;\n")
    r = subprocess.run([sys.executable, os.path.join(RB, 'build.py'), 'zz_commit_probe'], capture_output=True, text=True)
    want(r.returncode != 0 and 'zz_commit_probe.sql' in r.stderr and 'COMMIT on line 2' in r.stderr, f'a COMMIT in a migration built: {r.stderr.strip()[-200:]}')
finally:
    os.remove(mtmp); os.remove(ctmp)
# plain messages, no tracebacks: no name, no checks file, a body that uses the block's own tag
for args, expect in (([], 'usage:'), (['zz_nothing_here'], 'no checks file')):
    r = subprocess.run([sys.executable, os.path.join(RB, 'build.py')] + args, capture_output=True, text=True)
    want(r.returncode != 0 and expect in r.stderr and 'Traceback' not in r.stderr, f'build.py {args}: {r.stderr.strip()[-200:]}')
try:
    suite.run_inner('zz', 'declare x int; begin perform $t_zz$ $t_zz$; end;', 'null;'); want(False, 'the tag guard let its own tag through')
except SystemExit as e:
    want('$t_zz$' in str(e), f'the tag guard message: {e}')
built = suite.tests()
want(len(built) >= 20, f'only {len(built)} tests built')

# 3. each test is its own DO inside the suite's block, and the block ends in its raise
blk = suite.block([suite.wrapped('wire1', built['wire1'])])
want('do $t_wire1$' in blk and "ended without its result line" in blk, 'a test is not run as its own DO')
want(blk.rstrip().endswith("raise exception 'SUITE%', E'\\n' || array_to_string(res, E'\\n');\nend $suite$;"), 'the suite block does not end in its raise')

# 4. the summary: ok=0 with no problems is not a pass; skipped checks are listed and not counted
names = list(built)
ans = '\\n'.join(f'TEST {n} ok=3 problems=none' for n in names[1:]) + f'\\nTEST {names[0]} ok=0 problems=none'
r = subprocess.run([sys.executable, os.path.join(RB, 'suite.py'), '--summary'], input=ans, capture_output=True, text=True)
want(r.returncode == 1 and f'FAILED {names[0]} (ok=0): no checks ran' in r.stdout, f'ok=0 counted as passed: {r.stdout[-200:]}')
ans = '\\n'.join(f'TEST {n} ok=3 problems=none' for n in names[1:]) + f'\\nTEST {names[0]} ok=2 problems=none skipped=x (no token)'
r = subprocess.run([sys.executable, os.path.join(RB, 'suite.py'), '--summary'], input=ans, capture_output=True, text=True)
want(r.returncode == 0 and 'SKIPPED in' in r.stdout and 'skipped_checks=1' in r.stdout, f'skipped not listed: {r.stdout[-200:]}')

# 5. a test in suite.ALONE gets a block with nothing else in it, however big the limit, and with --only too; the others
# still share, in their order, and the block it is in says it is alone on purpose
def blocks(*args):
    """[(the tests in the block's text, the tests its printed line names, that line), ...], written by suite.py"""
    with tempfile.TemporaryDirectory() as out:
        r = subprocess.run([sys.executable, os.path.join(RB, 'suite.py'), '--out', out] + list(args), capture_output=True, text=True)
        want(r.returncode == 0, f'suite.py {args}: {r.stderr.strip()[-200:]}')
        res = []
        for line in r.stdout.splitlines()[:-1]:
            path, _, rest = line.partition('  ')
            text = open(path).read()
            res.append((re.findall(r'^  -- ===== (\S+)$', text, re.M), re.sub(r' \(.*', '', rest.split(' KB  ')[1]).split(', '), line))
        return res
ON_PURPOSE = 'alone on purpose'
want('team_invites' in suite.ALONE, 'team_invites is not in suite.ALONE')
BIG = ['--max-kb', '100000']
at = names.index('team_invites')
got = blocks(*BIG)
want([b[0] for b in got] == [names[:at], ['team_invites'], names[at + 1:]], f'with one big limit, not three blocks with team_invites alone: {[len(b[0]) for b in got]}')
want(all(b[0] == b[1] for b in got), 'a printed line does not name the tests in its block')
want([ON_PURPOSE in b[2] for b in got] == [False, True, False], f'which blocks say they are alone on purpose: {[b[2][-60:] for b in got]}')
for only, expect in (('roles_store,sandbox_mark,team_invites', [['roles_store', 'sandbox_mark'], ['team_invites']]),
                     ('team_invites,who_can_find_you', [['team_invites'], ['who_can_find_you']]),
                     ('team_invites', [['team_invites']]), ('roles_store,sandbox_mark', [['roles_store', 'sandbox_mark']])):
    got = blocks('--only', only, *BIG)
    want([b[0] for b in got] == expect, f'--only {only}: {[b[0] for b in got]}')
    want([ON_PURPOSE in b[2] for b in got] == [b == ['team_invites'] for b in expect], f'--only {only}: which say they are alone on purpose')
got = blocks()   # the limit as it is by default
want([n for b in got for n in b[0]] == names, 'the default blocks do not hold every test once, in order')
want(['team_invites'] in [b[0] for b in got], 'team_invites shares a block at the default limit')
# a name in the set that is no test is refused, whatever was asked for
was = suite.ALONE
try:
    suite.ALONE = set(was) | {'zz_no_such_test'}
    for args in ([], ['--only', 'roles_store'], ['--list']):
        with tempfile.TemporaryDirectory() as out, contextlib.redirect_stdout(io.StringIO()):
            try: suite.main(args + ['--out', out]); want(False, f'an unknown name in ALONE was let through: {args}')
            except SystemExit as e: want('zz_no_such_test' in str(e) and 'ALONE' in str(e), f'the unknown name in ALONE, the message: {e}')
finally:
    suite.ALONE = was

print('errors:', errors)
