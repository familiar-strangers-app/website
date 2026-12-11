"""Builds a rolled-back test: the migration, then its checks, in one do-block that always raises, so nothing
is kept. Usage: python3 tools/rollback_tests/build.py <name> [--checks-only]  (reads the migration <name>.sql, with or
without a date in front, and tools/rollback_tests/<name>_checks.sql). Run the output with execute_sql; it must end
'TEST ok=… problems=none'. --checks-only leaves the migration out, for a database that already has it (suite.py runs
every test that way). The shared test member (test_member.sql) is available as pg_temp.test_member(...)."""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from migfile import migration, migration_path
from blockcheck import refuse
from suite import PRELUDE, FINAL
name = sys.argv[1]
checks_only = '--checks-only' in sys.argv
mig = '' if checks_only else migration(name)
checks_file = os.path.join(HERE, f'{name}_checks.sql')
checks = open(checks_file).read()
helper = open(os.path.join(HERE, 'test_member.sql')).read()
refuse(checks, checks_file)                  # a RETURN would end the block without its raise and keep what it wrote
if mig: refuse(mig, migration_path(name))
mig = re.sub(r'^select (cron\.schedule|cron\.unschedule|set_config)', r'perform \1', mig, flags=re.M)
decl = re.search(r'^-- declare: (.*)$', checks, re.M)
print(f"""do $wrap$
declare {PRELUDE}{(' ' + decl.group(1)) if decl else ''}
begin
  execute $member$
{helper}
$member$;
{mig}
{checks}
{FINAL}
end $wrap$;""")
