"""Builds a rolled-back test: the migration, then its checks, in a block that always raises, so nothing is kept.
Usage: python3 tools/rollback_tests/build.py <name> [--checks-only]
Reads the migration by its short name (supabase/migrations/<version>_<name>.sql or <name>.sql) and
tools/rollback_tests/<name>_checks.sql. Run the output with execute_sql; it must end 'TEST ok=… problems=none'.
--checks-only leaves the migration out, for a database that already has it.
Lines between '-- before:' and '-- end before' in the checks run before the migration (old rows for a fix-up to find).
A line '-- migration again' in the checks runs the migration a second time there (safe to run twice; rows fixed by hand).
The migration and checks run as their own DO inside the outer block, and the outer block's last statement is the raise,
outside every handler: a RETURN can't skip it, and a COMMIT or ROLLBACK fails ("invalid transaction termination").
The shared test member (test_member.sql) is available as pg_temp.test_member(...)."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rbtest import checks_body, helper, run_inner

args = [a for a in sys.argv[1:] if not a.startswith('--')]
if len(args) != 1:
    raise SystemExit('usage: python3 tools/rollback_tests/build.py <name> [--checks-only]')
name = args[0]
body = checks_body(name, with_migration='--checks-only' not in sys.argv)
catch = ("    get stacked diagnostics ctx = pg_exception_context;\n"
         "    res := case when sqlerrm like 'TEST ok=%' then sqlerrm else 'TEST ok=0 problems=stopped: ' || sqlerrm || ' (where: ' || ctx || ')' end;")
print(f"""do $wrap$
declare res text; ctx text;
begin
  execute $member$
{helper()}
$member$;
{run_inner('build', body, catch)}  raise exception '%', res;
end $wrap$;""")
