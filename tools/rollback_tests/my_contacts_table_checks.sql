-- Checks for 20261207062001_my_contacts_table.sql: saved contacts (save, remove, save again, office account refused, never written
-- directly), person follows carried over, the Contacts table (kinds and counts, someone you have no link with left out, email
-- rules, search, filters, sort, paging), column choices kept on the server (own only), and strangers and other members refused.
-- 04: still uses writes to the tables groups and group_members (column group_id), and the row key groups from my_contacts_table.
-- declare: a uuid; b uuid; c uuid; d uuid; e uuid; x uuid; off_id uuid; lst uuid; ca text; cx text; j jsonb; n int; folls int; carried int; bo uuid;
  -- six test members: a (the one looking), b connected, c saved, d asked a to connect, e no link at all, x someone else
  a := gen_random_uuid(); b := gen_random_uuid(); c := gen_random_uuid(); d := gen_random_uuid(); e := gen_random_uuid(); x := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.em, now(), '{}', '{}', now(), now()
  from (values (a, 'zz7c.a@example.test'), (b, 'zz7c.b@example.test'), (c, 'zz7c.c@example.test'), (d, 'zz7c.d@example.test'),
               (e, 'zz7c.e@example.test'), (x, 'zz7c.x@example.test')) v(id, em);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  values (a, 'zz7c_a_' || substr(replace(a::text, '-', ''), 1, 8), 'Ann', 'Zz7cqa', 'Lima', 'Artist', true, 'en'),
         (b, 'zz7c_b_' || substr(replace(b::text, '-', ''), 1, 8), 'Bea', 'Zz7cqa', 'Oslo', 'Manager', true, 'en'),
         (c, 'zz7c_c_' || substr(replace(c::text, '-', ''), 1, 8), 'Cal', 'Zz7cqa', 'Bonn', 'Agent', true, 'en'),
         (d, 'zz7c_d_' || substr(replace(d::text, '-', ''), 1, 8), 'Dee', 'Zz7cqa', 'Lima', 'Producer', true, 'en'),
         (e, 'zz7c_e_' || substr(replace(e::text, '-', ''), 1, 8), 'Eve', 'Zz7cqa', 'Kyiv', 'DJ', true, 'en'),
         (x, 'zz7c_x_' || substr(replace(x::text, '-', ''), 1, 8), 'Xan', 'Zz7cqa', 'Rome', 'Writer', true, 'en');
  insert into public.connections (requester, addressee, status, source, accepted_at) values (a, b, 'accepted', 'app', now());
  insert into public.connections (requester, addressee, status, source) values (d, a, 'pending', 'app');
  insert into public.profile_private (id, channels, card_shows) values (b, '{"whatsapp":"+64 21 000 000"}', '{"email":false}'), (c, '{"whatsapp":"+1 555"}', '{"email":false}')
  on conflict (id) do update set channels = excluded.channels, card_shows = excluded.card_shows;
  insert into public.contact_notes (owner, contact, how_met) values (a, b, 'At the Lima showcase');
  insert into public.offline_contacts (owner, name, company, roles, email) values (a, 'Olga Zz7cqa', 'Radio Sur', 'Host', 'olga@example.test') returning id into off_id;
  insert into public.groups (owner, name, created_by) values (a, 'Zz7c friends', a) returning id into lst;
  insert into public.group_members (group_id, profile_id, added_by) values (lst, b, a);
  -- a person follow from before, which the migration should have carried over: check the backfill on real rows
  select count(*) into folls from public.person_follows f join public.profiles p1 on p1.id = f.follower and not p1.backoffice
    join public.profiles p2 on p2.id = f.followed and not p2.backoffice where f.follower <> f.followed;
  select count(*) into carried from public.person_follows f join public.saved_contacts s on s.owner = f.follower and s.member = f.followed
    join public.profiles p1 on p1.id = f.follower and not p1.backoffice join public.profiles p2 on p2.id = f.followed and not p2.backoffice;
  if carried = folls then ok := ok + 1; else problems := problems || format('person follows carried over: %s of %s', carried, folls); end if;
  select id into bo from public.profiles where backoffice limit 1;

  -- 1. nothing written directly; strangers locked out; column choices not readable by contacts
  if not has_table_privilege('authenticated', 'public.saved_contacts', 'insert') and not has_table_privilege('authenticated', 'public.saved_contacts', 'update')
     and not has_table_privilege('authenticated', 'public.saved_contacts', 'delete') then ok := ok + 1; else problems := problems || 'members can write saved_contacts'::text; end if;
  if not has_table_privilege('anon', 'public.saved_contacts', 'select')
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'saved_contacts' and grantee = 'anon')
  then ok := ok + 1; else problems := problems || 'strangers can read saved_contacts'::text; end if;
  if not has_table_privilege('authenticated', 'public.member_prefs', 'select') and not has_table_privilege('anon', 'public.member_prefs', 'select')
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'member_prefs' and grantee in ('anon', 'authenticated'))
  then ok := ok + 1; else problems := problems || 'member_prefs readable directly'::text; end if;
  if not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'saved_contacts' and grantee in ('anon', 'authenticated') and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'))
  then ok := ok + 1; else problems := problems || 'saved_contacts has truncate, references, trigger or maintain'::text; end if;
  if not has_function_privilege('anon', 'public.my_contacts_table(text, text, jsonb, text, text, int, int)', 'execute')
     and not has_function_privilege('anon', 'public.contact_save(uuid, text, uuid)', 'execute')
     and not has_function_privilege('anon', 'public.set_table_prefs(text, jsonb)', 'execute')
  then ok := ok + 1; else problems := problems || 'strangers can call the functions'::text; end if;
  if has_function_privilege('authenticated', 'public.my_contacts_table(text, text, jsonb, text, text, int, int)', 'execute')
     and has_function_privilege('authenticated', 'public.contact_save(uuid, text, uuid)', 'execute')
     and has_function_privilege('authenticated', 'public.contact_unsave(uuid)', 'execute')
     and has_function_privilege('authenticated', 'public.my_table_prefs(text)', 'execute')
     and has_function_privilege('authenticated', 'public.set_table_prefs(text, jsonb)', 'execute')
     and has_column_privilege('authenticated', 'public.saved_contacts', 'member', 'select')
  then ok := ok + 1; else problems := problems || 'members cannot call the functions'::text; end if;

  ca := json_build_object('sub', a, 'role', 'authenticated')::text;
  cx := json_build_object('sub', x, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', ca, true);
  set local role authenticated;

  -- 2. save, then save again, then the office account and yourself are refused
  if public.contact_save(c, 'member_page', null) and public.contact_save(c, 'search', null) then ok := ok + 1; else problems := problems || 'save'::text; end if;
  if (bo is null or not public.contact_save(bo, 'member_page', null)) and not public.contact_save(a, 'member_page', null) then ok := ok + 1; else problems := problems || 'office account or self saved'::text; end if;
  begin
    insert into public.saved_contacts (owner, member) values (a, x);
    problems := problems || 'saved_contacts written directly'::text;
  exception when insufficient_privilege then ok := ok + 1; end;

  -- 3. kinds and counts: b connected, c saved, d asked (on the app), e not linked (left out), Olga not on the app
  j := public.my_contacts_table('all', 'zz7cqa', '{}', 'name', 'asc', 50, 0);
  if j -> 'counts' = '{"all": 4, "connected": 1, "on_app": 2, "not_on_app": 1}'::jsonb and (j ->> 'total')::int = 4 then ok := ok + 1;
  else problems := problems || ('counts ' || (j -> 'counts')::text); end if;
  if (select array_agg(r ->> 'name' order by ord) from jsonb_array_elements(j -> 'rows') with ordinality t(r, ord)) = array['Bea Zz7cqa', 'Cal Zz7cqa', 'Dee Zz7cqa', 'Olga Zz7cqa']
  then ok := ok + 1; else problems := problems || ('rows ' || (j -> 'rows')::text); end if;
  if (select r ->> 'request' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = d::text) = 'received' then ok := ok + 1; else problems := problems || 'request waiting'::text; end if;

  -- 4. email and private details follow each person's settings
  if (select r ->> 'email' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text) = 'zz7c.b@example.test'
     and (select (r ->> 'email') is null and (r ->> 'email_hidden')::boolean from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = c::text)
     and (select r ->> 'email' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = off_id::text) = 'olga@example.test'
     and (select r ->> 'phone' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text) = '+64 21 000 000'
     and (select r ->> 'phone' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = c::text) is null
     and (select r ->> 'how_met' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text) = 'At the Lima showcase'
  then ok := ok + 1; else problems := problems || 'email, phone or how you met shown wrongly'::text; end if;
  reset role;
  update public.profile_private set card_shows = '{"email":true}' where id = c;
  set local role authenticated;
  j := public.my_contacts_table('on_app', 'zz7cqa', '{}', 'name', 'asc', 50, 0);
  if (select r ->> 'email' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = c::text) = 'zz7c.c@example.test' and (j ->> 'total')::int = 2
  then ok := ok + 1; else problems := problems || 'email shown on the card'::text; end if;

  -- 5. filters, sort and paging
  j := public.my_contacts_table('all', 'zz7cqa', jsonb_build_object('list', lst), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = b::text and j -> 'rows' -> 0 -> 'groups' -> 0 ->> 'name' = 'Zz7c friends' then ok := ok + 1; else problems := problems || 'list filter'::text; end if;
  j := public.my_contacts_table('all', 'zz7cqa', '{"city":"lima"}', 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = d::text and j -> 'facets' -> 'cities' @> '["Bonn","Lima","Oslo"]' then ok := ok + 1; else problems := problems || 'city filter'::text; end if;
  j := public.my_contacts_table('all', 'zz7cqa', '{}', 'city', 'desc', 2, 1);
  if (select array_agg(r ->> 'city' order by ord) from jsonb_array_elements(j -> 'rows') with ordinality t(r, ord)) = array['Lima', 'Bonn'] and (j ->> 'total')::int = 4
  then ok := ok + 1; else problems := problems || ('sort and paging ' || (j -> 'rows')::text); end if;
  j := public.my_contacts_table('all', 'zz7cqa', '{}', 'kind', 'asc', 50, 0);
  if j -> 'rows' -> 0 ->> 'kind' = 'connected' and j -> 'rows' -> 3 ->> 'kind' = 'not_on_app' then ok := ok + 1; else problems := problems || 'sort by kind'::text; end if;
  j := public.my_contacts_table('all', 'bea zz7cqa', '{}', 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 then ok := ok + 1; else problems := problems || ('search ' || (j ->> 'total')); end if;

  -- 6. remove: kept as a record, gone from the list; save again brings them back
  if public.contact_unsave(c) then ok := ok + 1; else problems := problems || 'remove said nothing changed'::text; end if;
  if (public.my_contacts_table('on_app', 'zz7cqa', '{}', 'name', 'asc', 50, 0) ->> 'total')::int = 1
     and (select removed_at is not null and source = 'member_page' from public.saved_contacts where owner = a and member = c)
  then ok := ok + 1; else problems := problems || 'remove'::text; end if;
  perform public.contact_save(c, 'contacts', null);
  if (public.my_contacts_table('on_app', 'zz7cqa', '{}', 'name', 'asc', 50, 0) ->> 'total')::int = 2
  then ok := ok + 1; else problems := problems || 'save again'::text; end if;

  -- 7. column choices on the server, own only
  perform public.set_table_prefs('contacts', '{"hidden":["email"],"widths":{"city":140}}');
  if public.my_table_prefs('contacts') -> 'widths' ->> 'city' = '140'
     and not public.set_table_prefs('Bad Name!', '{}') and not public.set_table_prefs('contacts', '[1]')
  then ok := ok + 1; else problems := problems || 'table prefs'::text; end if;

  -- 8. someone else sees none of it
  perform set_config('request.jwt.claims', cx, true);
  if (select count(*) from public.saved_contacts where owner = a) = 0 and (public.my_contacts_table('all', 'zz7cqa', '{}', 'name', 'asc', 50, 0) ->> 'total')::int = 0
     and public.my_table_prefs('contacts') = '{}'::jsonb
  then ok := ok + 1; else problems := problems || 'another member sees your contacts'::text; end if;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform public.my_contacts_table('all', null, '{}', 'name', 'asc', 50, 0);
    problems := problems || 'a stranger can list contacts'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
