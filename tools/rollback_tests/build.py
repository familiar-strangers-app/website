"""Builds a rolled-back test: the migration, then its checks, in one do-block that always raises, so nothing
is kept. Usage: python3 tools/rollback_tests/build.py <name> [--checks-only]  (reads the migration <name>.sql, with or
without a date in front, and tools/rollback_tests/<name>_checks.sql). Run the output with execute_sql; it must end
'TEST ok=… problems=none'. --checks-only leaves the migration out, for a database that already has it (suite.py runs
every test that way). The shared test member (test_member.sql) is available as pg_temp.test_member(...)."""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from migfile import migration
name = sys.argv[1]
checks_only = '--checks-only' in sys.argv
mig = '' if checks_only else migration(name)
checks = open(f'tools/rollback_tests/{name}_checks.sql').read()
helper = open('tools/rollback_tests/test_member.sql').read()
mig = re.sub(r'^select (cron\.schedule|cron\.unschedule|set_config)', r'perform \1', mig, flags=re.M)
decl = re.search(r'^-- declare: (.*)$', checks, re.M)
print(f"""do $wrap$
declare ok int := 0; problems text[] := '{{}}'; sid uuid; rid bigint; u text; has_secret boolean; tmo int;{(' ' + decl.group(1)) if decl else ''}
begin
  execute $member$
{helper}
$member$;
{mig}
{checks}
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(problems) = 0 then 'none' else array_to_string(problems, '; ') end;
end $wrap$;""")
