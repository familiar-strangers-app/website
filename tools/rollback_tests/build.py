"""Builds a rolled-back test: the migration, then its checks, in one do-block that always raises, so nothing
is kept. Usage: python3 tools/rollback_tests/build.py <name>  (reads the migration by its short name,
supabase/migrations/<version>_<name>.sql or <name>.sql, and tools/rollback_tests/<name>_checks.sql).
Run the output with execute_sql; it must end 'TEST ok=… problems=none'.
Lines between '-- before:' and '-- end before' in the checks run before the migration (old rows for a fix-up to find).
A line '-- migration again' in the checks runs the migration a second time there (safe to run twice; rows fixed by hand)."""
import glob, re, sys
name = sys.argv[1]
found = [p for p in glob.glob('supabase/migrations/*.sql') if re.fullmatch(r'(\d{14}_)?' + re.escape(name) + r'\.sql', p.split('/')[-1])]
if len(found) != 1:
    sys.exit(f'no single migration named {name} in supabase/migrations (found {found or "none"})')
mig = open(found[0]).read()
checks = open(f'tools/rollback_tests/{name}_checks.sql').read()
mig = re.sub(r'^select (cron\.schedule|cron\.unschedule|set_config)', r'perform \1', mig, flags=re.M)
before = re.search(r'^-- before:\n(.*?)^-- end before\n', checks, re.M | re.S)
if before:
    checks = checks.replace(before.group(0), '')
checks = re.sub(r'^-- migration again$', lambda _: mig, checks, flags=re.M)
decl = re.search(r'^-- declare: (.*)$', checks, re.M)
print(f"""do $wrap$
declare ok int := 0; problems text[] := '{{}}'; sid uuid; rid bigint; u text; has_secret boolean; tmo int;{(' ' + decl.group(1)) if decl else ''}
begin
{before.group(1) if before else ''}{mig}
{checks}
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(problems) = 0 then 'none' else array_to_string(problems, '; ') end;
end $wrap$;""")
