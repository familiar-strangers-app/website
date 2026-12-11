"""The rolled-back suite's own tooling, no database: a RETURN that could end a block early is refused (one inside a
comment, a string or a function body isn't), every real test builds, each test runs as its own DO inside the suite's
block, and --summary never counts a test that ran no checks as passed. Ends 'errors: []'."""
import os, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RB = os.path.join(ROOT, 'tools', 'rollback_tests')
sys.path.insert(0, RB)
from blockcheck import returns
import suite

errors = []
def want(cond, what):
    if not cond: errors.append(what)

# 1. what counts as a RETURN that leaves the block
want(returns("  ok := ok + 1;\n  return;\n") == [2], 'a bare return not found')
want(returns("  if x then RETURN; end if;") == [1], 'an upper-case return not found')
want(returns("  -- return here\n  /* return */\n  perform 'return';\n  x := 'it''s return';") == [], 'return in a comment or string counted')
want(returns("  execute $f$ create function pg_temp.f() returns int language plpgsql as $b$ begin return 1; end $b$ $f$;") == [],
     'return inside a dollar-quoted body counted')
want(returns("  r := public.f(); -- returns\n  return query select 1;") == [2], 'return query not found')

# 2. the builders refuse it, naming the file and line; and build every real test
tmp = os.path.join(RB, 'zz_return_probe_checks.sql')
try:
    open(tmp, 'w').write("-- probe\n  ok := ok + 1;\n  return;\n")
    for cmd in ([sys.executable, os.path.join(RB, 'build.py'), 'zz_return_probe', '--checks-only'],
                [sys.executable, os.path.join(RB, 'suite.py'), '--only', 'zz_return_probe', '--out', tempfile.mkdtemp()]):
        r = subprocess.run(cmd, capture_output=True, text=True, cwd=tempfile.gettempdir())
        want(r.returncode != 0 and 'zz_return_probe_checks.sql' in r.stderr and 'line 3' in r.stderr,
             f'{os.path.basename(cmd[1])} built a block with a RETURN: {r.stderr.strip()[-200:]}')
finally:
    os.remove(tmp)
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

print('errors:', errors)
