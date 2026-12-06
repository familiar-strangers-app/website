"""Builds a rolled-back test: the migration, then its checks, in one do-block that always raises, so nothing
is kept. Usage: python3 tools/rollback_tests/build.py <name>  (reads supabase/migrations/<name>.sql and
tools/rollback_tests/<name>_checks.sql). Run the output with execute_sql; it must end 'TEST ok=… problems=none'."""
import re, sys
name = sys.argv[1]
mig = open(f'supabase/migrations/{name}.sql').read()
checks = open(f'tools/rollback_tests/{name}_checks.sql').read()
mig = re.sub(r'^select (cron\.schedule|cron\.unschedule)', r'perform \1', mig, flags=re.M)
decl = re.search(r'^-- declare: (.*)$', checks, re.M)
print(f"""do $wrap$
declare ok int := 0; problems text[] := '{{}}'; sid uuid; rid bigint; u text; has_secret boolean; tmo int;{(' ' + decl.group(1)) if decl else ''}
begin
{mig}
{checks}
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(problems) = 0 then 'none' else array_to_string(problems, '; ') end;
end $wrap$;""")
