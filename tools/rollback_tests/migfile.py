"""Finds a migration file by its name, with or without a date in front: 'wire_1_inbound' finds
supabase/migrations/20261206012238_wire_1_inbound.sql or supabase/migrations/20261203_wire_1_inbound.sql (any leading run of digits,
'-' and '_'). Works from any folder."""
import glob, os, re

def migration_path(name):
    pat = re.compile(r'^(?:\d[\d_-]*[_-])?' + re.escape(name) + r'\.sql$')
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    found = sorted(p for p in glob.glob(os.path.join(root, 'supabase', 'migrations', '*.sql')) if pat.match(os.path.basename(p)))
    if len(found) != 1:
        raise SystemExit(f'migration {name!r}: expected one file in supabase/migrations, found {found or "none"}')
    return found[0]

def migration(name):
    return open(migration_path(name)).read()
