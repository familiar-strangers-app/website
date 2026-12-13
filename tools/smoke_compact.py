# Packs the SQL printed by an older smoke.py into a shorter query with exactly the same checks, so it fits the
# database tool comfortably. Usage: python3 tools/smoke.py | python3 tools/smoke_compact.py
import re, sys
src = sys.stdin.read()
if '-- smoke: loops' in src:   # smoke.py prints the short form itself since ticket 26: nothing to pack
    sys.stdout.write(src); sys.exit(0)
selects = re.findall(r"begin perform 1 from \(select (.+?) from public\.(\w+) limit 1\) x;", src)
privs = re.findall(r"has_column_privilege\('authenticated', 'public\.(\w+)', '(\w+)', '(\w+)'\)", src)
rpcs = re.findall(r"p\.proname = '(\w+)'", src)
head, tail = src.split('\n', 3)[:3], src[src.index('  -- actually call the things a stranger hits'):]
member = re.search(r"json_build_object\('sub', '([0-9a-f-]{36})'", src).group(1)   # whoever smoke.py was given
esc = lambda s: s.replace("'", "''")
out = ["do $$", "declare ok int := 0; bad text := ''; r record;", "begin",
  "  perform set_config('request.jwt.claims', json_build_object('sub', '%s', 'role', 'authenticated')::text, true);" % member,
  "  set local role authenticated;",
  "  for r in select * from (values " + ",".join("('%s','%s')" % (t, esc(c)) for c, t in selects) + ") v(t, c) loop",
  "    begin execute format('select 1 from (select %s from public.%I limit 1) x', r.c, r.t); ok := ok + 1;",
  "    exception when others then bad := bad || ' | select ' || r.t || '(' || left(r.c, 40) || '): ' || sqlerrm; end;",
  "  end loop;",
  "  for r in select * from (values " + ",".join("('%s','%s','%s')" % p for p in privs) + ") v(t, c, p) loop",
  "    if not has_column_privilege('authenticated', 'public.' || r.t, r.c, r.p) then bad := bad || ' | ' || lower(r.p) || ' ' || r.t || '.' || r.c; else ok := ok + 1; end if;",
  "  end loop;",
  "  for r in select unnest(array[" + ",".join("'%s'" % f for f in rpcs) + "]) as fn loop",
  "    if not exists (select 1 from pg_proc p where p.proname = r.fn and p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'EXECUTE')) then bad := bad || ' | rpc ' || r.fn; else ok := ok + 1; end if;",
  "  end loop;"]
print("\n".join(out) + "\n" + tail, end='')
