"""Every rolled-back test's checks, without their migrations, against a database that already has them (staging).

  python3 tools/rollback_tests/suite.py                 # writes the blocks, prints where and how big
  python3 tools/rollback_tests/suite.py --only a,b      # just these tests (names as listed by --list)
  python3 tools/rollback_tests/suite.py --list          # the test names
  python3 tools/rollback_tests/suite.py --max-kb 40     # smaller blocks (default 60; one test bigger than that goes alone)
  python3 tools/rollback_tests/suite.py --out DIR       # where the blocks go (default: a folder in the system temp)
  python3 tools/rollback_tests/suite.py --summary < results.txt   # reads what the blocks answered, says which failed

Run each written block with execute_sql on staging. Each always ends in an error (so everything rolls back) whose
message is 'SUITE' and one line per test: 'TEST <name> ok=N problems=none' or 'TEST <name> ok=N problems=…'. A test
that stops part way says 'problems=stopped: <error>'. Paste every answer into a file and run --summary on it.

Each test runs in its own sub-block, so one failing test doesn't hide the others; the whole block still rolls back.
The shared test member (test_member.sql) is created as a temporary function at the top of every block.
"""
import glob, os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from blockcheck import refuse
PRELUDE = "ok int := 0; problems text[] := '{}'; skipped text[] := '{}'; sid uuid; rid bigint; u text; has_secret boolean; tmo int;"   # as build.py
# A checks file ends with this; skipped checks (nothing to test them on here) are listed, never counted in ok
FINAL = ("  raise exception 'TEST ok=% problems=%', ok, case when cardinality(problems) = 0 then 'none' else array_to_string(problems, '; ') end\n"
         "    || case when cardinality(skipped) = 0 then '' else ' skipped=' || array_to_string(skipped, '; ') end;")

def helper():
    return open(os.path.join(HERE, 'test_member.sql')).read()

def tests():
    """name -> the test as one plpgsql block (declare … begin … raise exception 'TEST ok=…'; end)."""
    out = {}
    for f in sorted(glob.glob(os.path.join(HERE, '*_checks.sql'))):
        name = os.path.basename(f)[:-len('_checks.sql')]
        checks = open(f).read()
        refuse(checks, f)
        decl = re.search(r'^-- declare: (.*)$', checks, re.M)
        out[name] = f"declare {PRELUDE}{(' ' + decl.group(1)) if decl else ''}\nbegin\n{checks}\n{FINAL}\nend;"
    for f in sorted(glob.glob(os.path.join(HERE, 'wire*_test.py'))):
        name = os.path.basename(f)[:-len('_test.py')]
        sql = subprocess.run([sys.executable, f, '--no-migration'], capture_output=True, text=True, check=True, cwd=ROOT).stdout.strip()
        assert sql.startswith('do $wrap$') and sql.endswith('$wrap$;'), f
        body = sql[len('do $wrap$'):-len('$wrap$;')].strip()
        if not body.endswith(';'): body += ';'
        refuse(body, f + ' (its --no-migration checks; line numbers count from the block)')
        out[name] = body
    return out

def wrapped(name, body):
    # The test runs as its own DO inside the suite's block: even a RETURN in it only ends that inner DO, so the suite's
    # last line (the raise that rolls everything back) always runs. A test that ends without its raise is reported.
    t, x = f'$t_{name}$', f'$x_{name}$'
    assert t not in body and x not in body, name
    return f"""  -- ===== {name}
  begin
    execute {x}
do {t}
{body}
{t}
{x};
    raise exception 'TEST ok=0 problems=ended without its result line';
  exception when others then
    res := res || case when sqlerrm like 'TEST ok=%' then 'TEST {name} ' || substr(sqlerrm, 6)
                       else 'TEST {name} ok=0 problems=stopped: ' || sqlerrm end;
  end;
  reset role;   -- the sub-block's rollback already undid its role and claims; this is belt and braces
"""

def block(parts):
    return ("do $suite$\ndeclare res text[] := '{}';\nbegin\n  execute $member$\n" + helper() + "\n$member$;\n"
            + ''.join(parts)
            + "  raise exception 'SUITE%', E'\\n' || array_to_string(res, E'\\n');\nend $suite$;\n")

def summary(text):
    seen = {}
    for m in re.finditer(r'TEST (\S+) ok=(\d+) problems=(.*?)(?=\\n|\n|$)', text):
        probs, _, skip = m.group(3).strip().partition(' skipped=')
        if int(m.group(2)) == 0 and probs == 'none': probs = 'no checks ran (ok=0)'   # ran nothing: never a pass
        seen[m.group(1)] = (int(m.group(2)), probs, skip)
    names = list(tests())
    failed = {n: v for n, v in seen.items() if v[1] != 'none'}
    for n, (ok, p, _) in sorted(failed.items()): print(f'FAILED {n} (ok={ok}): {p}')
    for n, (_, _, sk) in sorted(seen.items()):
        if sk: print(f'SKIPPED in {n}: {sk}')
    missing = [n for n in names if n not in seen]
    for n in missing: print(f'NO ANSWER {n}')
    passed = [n for n, v in seen.items() if v[1] == 'none']
    print(f'SUITE tests={len(names)} passed={len(passed)} failed={len(failed)} no_answer={len(missing)} '
          f'skipped_checks={sum(len(v[2].split("; ")) for v in seen.values() if v[2])} checks_ok={sum(v[0] for v in seen.values())}')
    return 0 if not failed and not missing else 1

def main(argv):
    if '--summary' in argv: return summary(sys.stdin.read())
    all_tests = tests()
    if '--list' in argv: print('\n'.join(all_tests)); return 0
    def arg(k, d):
        if k not in argv: return d
        if argv.index(k) + 1 >= len(argv) or argv[argv.index(k) + 1].startswith('--'): raise SystemExit(f'{k} needs a value')
        return argv[argv.index(k) + 1]
    only = [n for n in arg('--only', '').split(',') if n]
    unknown = [n for n in only if n not in all_tests]
    if unknown: raise SystemExit(f'unknown test(s): {", ".join(unknown)} (see --list)')
    chosen = {n: b for n, b in all_tests.items() if not only or n in only}
    limit = int(arg('--max-kb', '60')) * 1024
    out = arg('--out', os.path.join(tempfile.gettempdir(), 'fs-rollback-suite'))
    os.makedirs(out, exist_ok=True)
    for old in glob.glob(os.path.join(out, 'block_*.sql')): os.remove(old)
    chunks, cur = [], []
    base = len(block([]).encode())
    for name, body in chosen.items():
        part = wrapped(name, body)
        if cur and base + sum(len(p.encode()) for p, _ in cur) + len(part.encode()) > limit:
            chunks.append(cur); cur = []
        cur.append((part, name))
    if cur: chunks.append(cur)
    for i, c in enumerate(chunks, 1):
        path = os.path.join(out, f'block_{i:02d}.sql')
        sql = block([p for p, _ in c])
        open(path, 'w').write(sql)
        big = ' (over the limit: one test alone)' if len(sql.encode()) > limit else ''
        print(f'{path}  {len(sql.encode()) // 1024} KB  {", ".join(n for _, n in c)}{big}')
    print(f'{len(chosen)} tests in {len(chunks)} blocks. Run each with execute_sql on staging, then --summary on the answers.')
    return 0

if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
