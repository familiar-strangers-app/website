"""Every rolled-back test's checks, without their migrations, against a database that already has them (staging).

  python3 tools/rollback_tests/suite.py                 # writes the blocks, prints where and how big
  python3 tools/rollback_tests/suite.py --only a,b      # just these tests (names as listed by --list)
  python3 tools/rollback_tests/suite.py --list          # the test names
  python3 tools/rollback_tests/suite.py --max-kb 40     # smaller blocks (default 60; one test bigger than that goes alone,
                                                        # and so does a test in ALONE below, at any size)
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
sys.path.insert(0, HERE)
from rbtest import ROOT, checks_body, has_before, helper, run_inner
from blockcheck import refuse

# Tests with a '-- before:' section whose migration can no longer be run again on today's database, because a later
# migration renamed something its function bodies read. Their before section and checks still run, against the
# functions as they are now.
NO_REPLAY = {
    'cities_store',  # its migration adds each main city again without the region cities_main gave it, so every name would be on the list twice
    'contacts_filter',  # its migration puts back the my_contacts_table from before own_contacts_search, without found_by, so its before and after would differ
    'hidden_events_follow',  # its before section reads what the migration changes before it; replayed, it would be rerun over later tickets' versions
    'hidden_events_helper',  # its migration puts back the trigger that holds 'hidden' shut and the first read rule and helper, over what later tickets change
    'team_invites',  # its migration puts back a team_invite that reads the opt-outs table under the name it had before lists_old_names_gone
    'who_can_find_you',  # its migration puts back the rules find_three_choices replaced, so its checks would test those
}

# Tests that get a block with nothing else in it, whatever --max-kb and --only say. One block is one transaction, and
# these read something the whole transaction shares, so a test before them in the block would change their answer.
ALONE = {
    'team_invites',  # its first check reads pg_stat_xact_user_tables, which counts every business_members row the transaction updated or deleted, other tests' too
}

def tests():
    """name -> the test as one plpgsql block (declare … begin … raise exception 'TEST ok=…'; end)."""
    out = {}
    for f in sorted(glob.glob(os.path.join(HERE, '*_checks.sql'))):
        name = os.path.basename(f)[:-len('_checks.sql')]
        # a test with a '-- before:' section checks a fix-up of old rows, so it needs its migration in the block (as
        # build.py does); every other test runs its checks alone, against the database as it is
        out[name] = checks_body(name, with_migration=has_before(name) and name not in NO_REPLAY)
    for f in sorted(glob.glob(os.path.join(HERE, 'wire*_test.py'))):
        name = os.path.basename(f)[:-len('_test.py')]
        sql = subprocess.run([sys.executable, f, '--no-migration'], capture_output=True, text=True, check=True, cwd=ROOT).stdout.strip()
        if not (sql.startswith('do $wrap$') and sql.endswith('$wrap$;')):
            raise SystemExit(f'{f}: --no-migration should print one do $wrap$ … $wrap$; block')
        body = sql[len('do $wrap$'):-len('$wrap$;')].strip()
        if not body.endswith(';'): body += ';'
        refuse(body, f + ' (its --no-migration checks; line numbers count from the block)')
        out[name] = body
    unknown = sorted(ALONE - set(out))
    if unknown: raise SystemExit(f'ALONE in suite.py names no such test: {", ".join(unknown)}')
    return out

def wrapped(name, body):
    # the test runs as its own DO inside the suite's block (rbtest.run_inner): a RETURN or COMMIT in it can't end
    # the suite's block before its last line, the raise that rolls everything back
    return f"  -- ===== {name}\n" + run_inner(name, body, f"""    res := res || case when sqlerrm like 'TEST ok=%' then 'TEST {name} ' || substr(sqlerrm, 6)
                       else 'TEST {name} ok=0 problems=stopped: ' || sqlerrm end;""") + "  reset role;\n"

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
        if cur and (name in ALONE or cur[-1][1] in ALONE or base + sum(len(p.encode()) for p, _ in cur) + len(part.encode()) > limit):
            chunks.append(cur); cur = []
        cur.append((part, name))
    if cur: chunks.append(cur)
    for i, c in enumerate(chunks, 1):
        path = os.path.join(out, f'block_{i:02d}.sql')
        sql = block([p for p, _ in c])
        open(path, 'w').write(sql)
        big = ' (over the limit: one test alone)' if len(sql.encode()) > limit else ''
        if c[0][1] in ALONE: big += ' (alone on purpose: see ALONE in suite.py)'
        print(f'{path}  {len(sql.encode()) // 1024} KB  {", ".join(n for _, n in c)}{big}')
    print(f'{len(chosen)} tests in {len(chunks)} blocks. Run each with execute_sql on staging, then --summary on the answers.')
    return 0

if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
