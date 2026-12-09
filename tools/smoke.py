"""Build a SQL check from the app's own code.
Every select, insert, update and rpc the app makes is tried against the real
database as a signed-in member, inside a transaction that is always rolled back.
Usage: python3 tools/smoke.py > /tmp/smoke.sql, then run the SQL."""
import re, sys, json
import glob
src = ''.join(open(f).read() for f in sorted(glob.glob('docs/app/*.js')))   # every app file, so new modules are checked too
consts = dict(re.findall(r"const (\w+) = '([^']+)';", src))
MEMBER = sys.argv[1] if len(sys.argv) > 1 else 'd213d6df-e263-4d50-ab71-2fd0d4f0eceb'

selects, writes, rpcs = set(), {}, set()
for m in re.finditer(r"\.from\('(\w+)'\)\.select\(('([^']*)'|(\w+))", src):
    cols = m.group(3) if m.group(3) is not None else consts.get(m.group(4))
    if cols: selects.add((m.group(1), cols))

def top_keys(s, i):
    # keys of the object literal starting at s[i] == '{'
    depth, keys, j, start = 0, [], i, i
    while j < len(s):
        c = s[j]
        if c in '{[(': depth += 1
        elif c in '}])':
            depth -= 1
            if depth == 0: break
        elif depth == 1:
            k = re.match(r"[{,]\s*(?:\[\w+\]|(\w+))\s*:", s[j-1:] if c != ',' else s[j:])
        j += 1
    body = s[i:j+1]
    # walk again collecting depth-1 keys
    depth, out = 0, []
    for k in re.finditer(r"[{}\[\]()]|(?:(?<=[{,])|(?<=[{,]\s))\s*(\w+)\s*:", body):
        t = k.group(0)
        if t in '{[(': depth += 1
        elif t in '}])': depth -= 1
        elif depth == 1 and k.group(1): out.append(k.group(1))
    return out

for m in re.finditer(r"\.from\('(\w+)'\)\.(insert|update|upsert)\(", src):
    i = m.end()
    while src[i] in ' \n': i += 1
    if src[i] == '[': i += 1
    while src[i] in ' \n': i += 1
    if src[i] == '{':
        for k in top_keys(src, i): writes.setdefault((m.group(1), 'UPDATE' if m.group(2) == 'update' else 'INSERT'), set()).add(k)
        if m.group(2) == 'upsert':
            for k in top_keys(src, i): writes.setdefault((m.group(1), 'UPDATE'), set()).add(k)
for m in re.finditer(r"\brpc\w*\('(\w+)'", src): rpcs.add(m.group(1))   # sb.rpc('…') and the modules' retrying rpc('…') / rpcRetry('…') helpers
# functions the database offers members before every screen calls them (batch 2: Business contacts and business notes)
rpcs.update({'business_contacts_table', 'business_contact_remove', 'business_notes_list', 'business_note_add', 'business_note_delete'})
# saves the parser can't see because the row is built first
EXTRA = {('profiles', 'INSERT'): 'id handle first_name last_name city roles company linkedin about auto_accept searchable avatar_path card_photo locale interests host_interest share_interest',
         ('profiles', 'UPDATE'): 'handle first_name last_name city roles company linkedin about auto_accept searchable avatar_path card_photo pass_on locale interests host_interest share_interest',
         ('conversations', 'INSERT'): 'owner body happened_on event_id log_event_id', ('conversations', 'UPDATE'): 'body happened_on event_id log_event_id updated_at',
         ('conversation_links', 'INSERT'): 'conversation_id owner kind target',
         ('events', 'INSERT'): 'host_id business_id title description starts_at ends_at timezone venue address city capacity visibility links cover_path poster_path partners look poster_line',
         ('events', 'UPDATE'): 'title description starts_at ends_at timezone venue address city capacity visibility links detached cancelled cover_path poster_path partners look poster_line',
         ('event_series', 'UPDATE'): 'cover_path poster_path partners look poster_line', ('businesses', 'UPDATE'): 'logo_path',
         ('offline_contacts', 'INSERT'): 'name company roles email notes links', ('offline_contacts', 'UPDATE'): 'name company roles email notes links',
         ('rsvps', 'INSERT'): 'event_id profile_id status visibility', ('met_at', 'INSERT'): 'owner member_id offline_id event_id log_event_id',
         ('business_follows', 'INSERT'): 'business_id profile_id event_invites news jobs creative', ('business_follows', 'UPDATE'): 'business_id profile_id event_invites news jobs creative'}   # the follow upsert updates the key too
for k, v in EXTRA.items(): writes.setdefault(k, set()).update(v.split())

lines = []
for t, cols in sorted(selects):
    cl = cols.replace("'", "''")
    lines.append(f"  begin perform 1 from (select {cols} from public.{t} limit 1) x; ok := ok + 1; exception when others then bad := bad || ' | select {t}({cl[:60]}): ' || sqlerrm; end;")
for (t, op), keys in sorted(writes.items()):
    for k in sorted(keys):
        lines.append(f"  if not has_column_privilege('authenticated', 'public.{t}', '{k}', '{op}') then bad := bad || ' | {op.lower()} {t}.{k}'; else ok := ok + 1; end if;")
for r in sorted(rpcs):
    lines.append(f"  if not exists (select 1 from pg_proc p where p.proname = '{r}' and p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'EXECUTE')) then bad := bad || ' | rpc {r}'; else ok := ok + 1; end if;")
print(f"""do $$
declare ok int := 0; bad text := '';
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '{MEMBER}', 'role', 'authenticated')::text, true);
  set local role authenticated;
{chr(10).join(lines)}
  -- actually call the things a stranger hits: your card link, with and without a face
  declare hh text; tk uuid; fc uuid; bh text; ev uuid; begin
    reset role;
    select handle, card_token into hh, tk from public.profiles where id = '{MEMBER}';
    select id into fc from public.work_emails where profile_id = '{MEMBER}' limit 1;
    select handle into bh from public.businesses order by created_at limit 1;
    set local role anon;
    if public.public_card(hh, tk, null) is null then bad := bad || ' | card link (personal) empty'; else ok := ok + 1; end if;
    if fc is not null and public.public_card(hh, tk, fc) is null then bad := bad || ' | card link (face) empty'; else ok := ok + 1; end if;
    if bh is null or public.public_business(bh) is not null then ok := ok + 1; else bad := bad || ' | business page empty'; end if;
    -- the public event page, as a real stranger (no sign-in): it opens, and never shows the street address
    reset role;
    select id into ev from public.events where address is not null order by starts_at desc limit 1;
    perform set_config('request.jwt.claims', '{{"role":"anon"}}', true);
    set local role anon;
    if ev is null or (public.public_event(ev) is not null and public.public_event(ev)->>'address' is null) then ok := ok + 1; else bad := bad || ' | event page shows the address or is empty'; end if;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', '{MEMBER}', 'role', 'authenticated')::text, true);
    set local role authenticated;
  exception when others then bad := bad || ' | card link: ' || sqlerrm; end;
  -- RSVP as the member, the way the app does it: add, or change if it's already there. Rolled back with everything else.
  declare e uuid; st text; begin
    select id into e from public.events order by starts_at desc limit 1;
    if e is not null then
      begin insert into public.rsvps (event_id, profile_id, status, visibility) values (e, '{MEMBER}', 'going', 'public');
      exception when unique_violation then update public.rsvps set status = 'going' where event_id = e and profile_id = '{MEMBER}'; end;
      update public.rsvps set status = 'maybe', visibility = 'anonymous' where event_id = e and profile_id = '{MEMBER}';
      select status into st from public.rsvps where event_id = e and profile_id = '{MEMBER}';
      if st = 'maybe' then ok := ok + 1; else bad := bad || ' | rsvp not kept'; end if;
    end if;
  exception when others then bad := bad || ' | rsvp: ' || sqlerrm; end;
  -- People filters and Last invited (ticket 09), as the member: they run and answer in the shape the app reads
  declare j jsonb; rl text; ev uuid; begin
    j := public.my_contacts_table('all', null, '{{}}', 'name', 'asc', 5, 0);
    if jsonb_typeof(j -> 'facets' -> 'roles') = 'array' and jsonb_typeof(j -> 'facets' -> 'attended') = 'array' then ok := ok + 1; else bad := bad || ' | contacts: no role or events-attended facets'; end if;
    rl := j -> 'facets' -> 'roles' ->> 0; ev := (j -> 'facets' -> 'attended' -> 0 ->> 'id')::uuid;
    j := public.my_contacts_table('all', null, jsonb_strip_nulls(jsonb_build_object('role', rl, 'attended', ev, 'city', 'Nowhere')), 'name', 'asc', 5, 0);
    if (j ->> 'total') is not null then ok := ok + 1; else bad := bad || ' | contacts filters'; end if;
    j := public.my_groups(null);
    if jsonb_typeof(j) = 'array' and (jsonb_array_length(j) = 0 or (j -> 0) ? 'last_invited') then ok := ok + 1; else bad := bad || ' | groups: no last invited'; end if;
  exception when others then bad := bad || ' | people filters: ' || sqlerrm; end;
  -- Business contacts and business notes (batch 2), as the member, on the first business they're on the team of
  declare j jsonb; b uuid; pid uuid; nt jsonb; begin
    reset role;
    select m.business_id into b from public.business_members m where m.profile_id = '{MEMBER}' order by m.business_id limit 1;
    set local role authenticated;
    if b is null then ok := ok + 1; else
      j := public.business_contacts_table(b, null, '{{}}', 'name', 'asc', 50, 0);
      if j ?& array['counts', 'total', 'rows', 'facets'] and jsonb_typeof(j -> 'rows') = 'array' then ok := ok + 1; else bad := bad || ' | business contacts: wrong shape'; end if;
      -- the test note goes on the first row (of 50) that hasn't taken themselves out and has a name; none: skip it
      select (x.v ->> 'id')::uuid into pid from jsonb_array_elements(j -> 'rows') x(v)
      where not coalesce((x.v ->> 'left')::boolean, false) and nullif(trim(x.v ->> 'name'), '') is not null
      order by (x.v ->> 'kind') = 'member' desc limit 1;
      j := public.business_contacts_table(b, null, '{{"link":"follower"}}', 'since', 'desc', 5, 0);
      if (j ->> 'total') is not null then ok := ok + 1; else bad := bad || ' | business contacts filter'; end if;
      if pid is null then ok := ok + 1; else
        nt := public.business_note_add(b, pid, 'Smoke test note', null);
        if jsonb_typeof(public.business_notes_list(b, pid)) = 'array' and public.business_note_delete((nt ->> 'id')::uuid) then ok := ok + 1;
        else bad := bad || ' | business notes'; end if;
      end if;
    end if;
  exception when others then bad := bad || ' | business contacts: ' || sqlerrm; end;
  -- the database's own link checks
  -- run as the database owner: members and strangers can't call link_health() (security baseline, 6 Dec)
  reset role;
  declare lh jsonb; begin lh := public.link_health();
    if (lh->>'ok')::boolean then ok := ok + (lh->>'checks')::int; else bad := bad || ' | ' || (lh->'problems')::text; end if;
  exception when others then bad := bad || ' | link_health: ' || sqlerrm; end;
  raise exception 'SMOKE ok=% problems=%', ok, coalesce(nullif(bad, ''), 'none');
end $$;""")

# Compact grant check: prints one query listing anything the app writes that members aren't allowed to
if '--grants' in sys.argv:
    vals = ',\n'.join(f"('{t}','{k}','{op}')" for (t, op), keys in sorted(writes.items()) for k in sorted(keys))
    print(f"select t, c, op from (values\n{vals}\n) v(t, c, op) where not has_column_privilege('authenticated', 'public.' || t, c, op);")
