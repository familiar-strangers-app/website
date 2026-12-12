"""What build.py and suite.py share: how one test's body is put together, and how it is run as its own DO inside the
outer rolled-back block, so nothing in the body (a RETURN, a COMMIT) can end the outer block before its final raise.

A checks file may have:
  -- declare: <variables>           extra variables for the block
  -- before: … -- end before        lines that run before the migration (old rows for a fix-up to find)
  -- migration again                the migration runs a second time there (it must be safe to run twice)
"""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from blockcheck import refuse
from migfile import migration, migration_path

PRELUDE = "ok int := 0; problems text[] := '{}'; skipped text[] := '{}'; sid uuid; rid bigint; u text; has_secret boolean; tmo int;"
# A checks body ends with this; skipped checks (nothing to test them on here) are listed, never counted in ok
FINAL = ("  raise exception 'TEST ok=% problems=%', ok, case when cardinality(problems) = 0 then 'none' else array_to_string(problems, '; ') end\n"
         "    || case when cardinality(skipped) = 0 then '' else ' skipped=' || array_to_string(skipped, '; ') end;")

def helper():
    return open(os.path.join(HERE, 'test_member.sql')).read()

def checks_file(name):
    path = os.path.join(HERE, f'{name}_checks.sql')
    if not os.path.exists(path):
        raise SystemExit(f'no checks file for {name!r}: expected {os.path.relpath(path, ROOT)}')
    return path

def has_before(name):
    return re.search(r'^-- before:$', open(checks_file(name)).read(), re.M) is not None

def checks_body(name, with_migration):
    """The test as one plpgsql block: declare … begin [before] [migration] checks FINAL end;"""
    path = checks_file(name)
    checks = open(path).read()
    refuse(checks, path)
    mig = ''
    if with_migration:
        mig = migration(name)
        refuse(mig, migration_path(name))
        mig = re.sub(r'^select (cron\.schedule|cron\.unschedule|set_config|private\.carry_guest_stops)', r'perform \1', mig, flags=re.M)
    before = re.search(r'^-- before:\n(.*?)^-- end before\n', checks, re.M | re.S)
    if before: checks = checks.replace(before.group(0), '')
    checks = re.sub(r'^-- migration again$', lambda _: mig, checks, flags=re.M)
    decl = re.search(r'^-- declare: (.*)$', checks, re.M)
    return (f"declare {PRELUDE}{(' ' + decl.group(1)) if decl else ''}\nbegin\n"
            f"{before.group(1) if before else ''}{mig}\n{checks}\n{FINAL}\nend;")

def run_inner(name, body, catch):
    """The body as its own DO, EXECUTEd inside begin/exception. A body that ends without its TEST raise is reported.
    catch is the plpgsql run in the handler, with sqlerrm available."""
    t, x = f'$t_{name}$', f'$x_{name}$'
    if t in body or x in body:
        raise SystemExit(f'{name}: its SQL contains the tag {t} or {x}, which the block needs for itself')
    return f"""  begin
    execute {x}
do {t}
{body}
{t}
{x};
    raise exception 'TEST ok=0 problems=ended without its result line';
  exception when others then
{catch}
  end;
"""
