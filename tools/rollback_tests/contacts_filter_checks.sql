-- Checks for 20261231221523_contacts_filter.sql (new-look 105 part 1): several picks under one heading of the Contacts filter, and a count
-- beside every choice.
-- Lee's contacts: Ana, Ted, Jo and Kit connected; Mia saved, seen in full; Hid saved, not seen in full; Pia, who asked Lee; Ben,
-- not on the app. Oda is another member, with a list of her own that has Ana on it.
--   1. a call as a page sends it without choices: its answer before the migration and after it, the same whole
--   2. picks under one heading widen, headings narrow each other; one value answers as an array of one
--   3. the counts, written out for three sets of picks; then every choice's count against the list you get by picking it
--   4. whom Lee blocks, someone on hold, someone Lee doesn't see in full, an ask put off: in the rows and in the counts
--   5. somebody else's list; what isn't given; who can call it
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: lee uuid; ana uuid; ted uuid; jo uuid; kit uuid; mia uuid; hid uuid; pia uuid; oda uuid; ben uuid; ven uuid; emp uuid; oth uuid; ev uuid; cid uuid; j jsonb; k jsonb; p jsonb; h text; c jsonb; got text; want text; n int; m int; bad text; r record;

-- before:
  perform set_config('request.jwt.claims', '{}', true);
  -- one call as one member: its answer, or its error
  create or replace function pg_temp.cf_call(p_me uuid, p_f jsonb default '{}', p_kind text default 'all', p_q text default null, p_sort text default 'name', p_dir text default 'asc', p_lim int default 50, p_off int default 0, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_me, 'role', 'authenticated')::text, true); set local role authenticated;
      o := public.my_contacts_table(p_kind, p_q, p_f, p_sort, p_dir, p_lim, p_off);
    exception when others then o := jsonb_build_object('error', sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  lee := pg_temp.test_member('zz105.lee', 'Zzlee', p_city => 'Zzhome', p_searchable => true); oda := pg_temp.test_member('zz105.oda', 'Zzoda', p_city => 'Zzhome');
  ana := pg_temp.test_member('zz105.ana', 'Zzana', p_city => 'Auckzz'); ted := pg_temp.test_member('zz105.ted', 'Zzted', p_city => 'Auckzz');
  jo := pg_temp.test_member('zz105.jo', 'Zzjo', p_city => 'Londzz'); kit := pg_temp.test_member('zz105.kit', 'Zzkit', p_city => 'Limzz');
  mia := pg_temp.test_member('zz105.mia', 'Zzmia', p_city => 'Londzz', p_searchable => true); hid := pg_temp.test_member('zz105.hid', 'Zzhid', p_city => 'Hidzz');
  pia := pg_temp.test_member('zz105.pia', 'Zzpia', p_city => 'Auckzz', p_searchable => true);
  perform set_config('request.jwt.claims', '{}', true);
  update public.profiles set roles = 'A&R' where id in (ana, mia);
  update public.profiles set roles = 'Booker' where id in (ted, kit);
  update public.profiles set roles = 'booker, DJ' where id = jo;
  update public.profiles set roles = 'Hidrole105' where id = hid;
  update public.profile_private set birth_day = 7, birth_month = 3, birthday_shown = true where id = ana;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (lee, ana, 'accepted', 'app', now()), (ted, lee, 'accepted', 'app', now()), (lee, jo, 'accepted', 'app', now()), (kit, lee, 'accepted', 'app', now());
  insert into public.connections (requester, addressee, status, source) values (pia, lee, 'pending', 'app') returning id into cid;
  insert into public.connection_requests (connection_id, requester, addressee, source) select cid, pia, lee, 'app' where not exists (select 1 from public.connection_requests where connection_id = cid);
  insert into public.saved_contacts (owner, member, source) values (lee, mia, 'member_page'), (lee, hid, 'member_page');
  insert into public.offline_contacts (owner, name, roles) values (lee, 'Zzben Zzmember', 'Booker') returning id into ben;
  insert into public.lists (owner, name, created_by) values (lee, 'Zzvenues', lee) returning id into ven;
  insert into public.lists (owner, name, created_by) values (lee, 'Zzempty', lee) returning id into emp;
  insert into public.lists (owner, name, created_by) values (oda, 'Zzodas', oda) returning id into oth;
  insert into public.list_members (list_id, profile_id, added_by) values (ven, ted, lee), (ven, kit, lee), (oth, ana, oda);
  insert into public.list_members (list_id, offline_id, added_by) values (ven, ben, lee);
  insert into public.events (host_id, title, starts_at, visibility) values (lee, 'Zznight', now() - interval '3 days', 'members') returning id into ev;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, ana, 'going', 'public'), (ev, jo, 'going', 'public'), (ev, kit, 'going', 'public'), (ev, hid, 'going', 'public');
  insert into public.met_at (owner, offline_id, event_id) values (lee, ben, ev);

  -- what a page without the new filter sends: each heading, alone and together, the chips, a search, sorting and paging
  create temp table cf_old (what text primary key, f jsonb, kind text default 'all', q text, sort text default 'name', dir text default 'asc', lim int default 50, off_ int default 0, was jsonb);
  insert into cf_old (what, f) values ('nothing', '{}'), ('a city', '{"city": "auckzz"}'), ('a city nobody has', '{"city": "Nowhere"}'), ('a role', '{"role": "BOOKER"}'),
    ('a list', jsonb_build_object('list', ven)), ('someone else''s list', jsonb_build_object('list', oth)), ('no real list', '{"list": "x"}'), ('an event met at', jsonb_build_object('event', ev)),
    ('an event attended', jsonb_build_object('attended', ev)), ('a blank', '{"city": " ", "role": "", "list": null}'),
    ('all of them', jsonb_build_object('city', 'Auckzz', 'role', 'Booker', 'list', ven)), ('a city and an event', jsonb_build_object('city', 'Londzz', 'attended', ev));
  insert into cf_old (what, f, kind, q, sort, dir, lim, off_) values ('connected', '{}', 'connected', null, 'name', 'asc', 50, 0), ('not on the app, in a list', jsonb_build_object('list', ven), 'not_on_app', null, 'name', 'asc', 50, 0),
    ('connected, in a city', '{"city": "Auckzz"}', 'connected', null, 'name', 'asc', 50, 0), ('a search', '{}', 'all', 'zzana', 'name', 'asc', 50, 0), ('a search in a city', '{"city": "Auckzz"}', 'on_app', 'zz', 'name', 'asc', 50, 0),
    ('by city, down, a page', '{}', 'all', null, 'city', 'desc', 2, 1), ('by role', '{}', 'all', null, 'role', 'asc', 50, 0), ('by kind', '{}', 'all', null, 'kind', 'desc', 50, 0), ('by when added', '{}', 'all', null, 'added', 'desc', 50, 0),
    ('no kind given', '{}', null, null, 'name', 'asc', 50, 0), ('no filters given', null, 'all', null, 'name', 'asc', 50, 0);
  for r in select * from cf_old loop
    j := pg_temp.cf_call(lee, r.f, r.kind, r.q, r.sort, r.dir, r.lim, r.off_);
    update cf_old set was = j where what = r.what;
  end loop;
-- end before

  -- the names in the rows, in order; and a heading's choices as "name count/whole"
  create or replace function pg_temp.cf_rows(p_j jsonb) returns text language sql as $f$
    select coalesce(string_agg(substr(split_part(x ->> 'name', ' ', 1), 3), ' ' order by o), coalesce(p_j ->> 'error', '')) from jsonb_array_elements(p_j -> 'rows') with ordinality t(x, o) $f$;
  create or replace function pg_temp.cf_choices(p_j jsonb, p_h text) returns text language sql as $f$
    select coalesce(string_agg(concat(lower(coalesce(x ->> 'name', x ->> 'title', x ->> 'value')), ' ', x ->> 'count', '/', x ->> 'whole'), ', ' order by o), coalesce(p_j ->> 'error', 'none'))
    from jsonb_array_elements(p_j -> 'choices' -> p_h) with ordinality t(x, o) $f$;

  -- 1. the same answer, whole
  for r in select * from cf_old order by what loop
    j := pg_temp.cf_call(lee, r.f, r.kind, r.q, r.sort, r.dir, r.lim, r.off_);
    if j = r.was and not r.was ? 'error' then ok := ok + 1; else problems := problems || format('1 %s: was %s, is %s', r.what, left(r.was::text, 200), left(j::text, 200)); end if;
  end loop;
  j := pg_temp.cf_call(lee);
  if (select array_agg(x order by x) from jsonb_object_keys(j) x) = '{counts,facets,rows,total}' and (j ->> 'total')::int = 8 then ok := ok + 1; else problems := problems || format('1 keys or total: %s', left(j::text, 200)); end if;

  -- 2. picks
  for r in select * from (values
      ('either city', '{"city": ["Auckzz", "LONDZZ"]}'::jsonb, 'all', 'ana jo mia pia ted'),
      ('either link', '{"kind": ["on_app", "not_on_app"]}', 'all', 'ben hid mia pia'),
      ('all three links', '{"kind": ["on_app", "not_on_app", "connected"]}', 'all', 'ana ben hid jo kit mia pia ted'),
      ('either role', '{"role": ["a&r", "DJ"]}', 'all', 'ana jo mia'),
      ('either list', jsonb_build_object('list', jsonb_build_array(ven, emp)), 'all', 'ben kit ted'),
      ('the empty list', jsonb_build_object('list', jsonb_build_array(emp)), 'all', ''),
      ('an event', jsonb_build_object('attended', jsonb_build_array(ev)), 'all', 'ana ben hid jo kit'),
      ('two cities and a role', '{"city": ["Auckzz", "Londzz"], "role": ["Booker"]}', 'all', 'jo ted'),
      ('a link and a city', '{"kind": ["connected"], "city": ["Auckzz"]}', 'all', 'ana ted'),
      ('the same by the chip', '{"city": ["Auckzz"]}', 'connected', 'ana ted'),
      ('every heading', jsonb_build_object('kind', jsonb_build_array('connected', 'not_on_app'), 'city', jsonb_build_array('Auckzz', 'Limzz'), 'role', jsonb_build_array('Booker', 'A&R'), 'list', jsonb_build_array(ven), 'attended', jsonb_build_array(ev)), 'all', 'kit'),
      ('nothing picked', '{"kind": [], "city": [], "role": [""], "list": [], "attended": []}', 'all', 'ana ben hid jo kit mia pia ted'),
      ('one value under link', '{"kind": "not_on_app"}', 'all', 'ben')) v(what, f, kind, want) loop
    got := pg_temp.cf_rows(pg_temp.cf_call(lee, r.f, r.kind));
    if got = r.want then ok := ok + 1; else problems := problems || format('2 %s: %s, not %s', r.what, got, r.want); end if;
  end loop;
  bad := '';
  for r in select o.what, o.f, (select jsonb_object_agg(e.key, case when e.key = 'event' or jsonb_typeof(e.value) = 'null' then e.value else jsonb_build_array(e.value) end) from jsonb_each(o.f) e) as many, o.kind, o.q
           from cf_old o where o.f <> '{}' and o.f is not null loop
    if pg_temp.cf_call(lee, r.f, r.kind, r.q) is distinct from pg_temp.cf_call(lee, r.many, r.kind, r.q) then bad := concat_ws(', ', nullif(bad, ''), r.what); end if;
  end loop;
  if bad = '' then ok := ok + 1; else problems := problems || ('2 one value, and an array of one: ' || bad); end if;

  -- 3. the counts
  for r in select * from (values
      ('nothing picked', '{}'::jsonb, 'connected 4/4, on_app 3/3, not_on_app 1/1', 'auckzz 3/3, limzz 1/1, londzz 2/2', 'a&r 2/2, booker 4/4, dj 1/1, producer 1/1', 'zzempty 0/0, zzvenues 3/3', 'zznight 5/5'),
      ('connected, in Auckzz', '{"kind": ["connected"], "city": ["Auckzz"]}', 'connected 2/4, on_app 1/3, not_on_app 0/1', 'auckzz 2/3, limzz 1/1, londzz 1/2', 'a&r 1/2, booker 1/4, dj 0/1, producer 0/1', 'zzempty 0/0, zzvenues 1/3', 'zznight 1/5'),
      ('two cities, on the list', jsonb_build_object('city', jsonb_build_array('Auckzz', 'Limzz'), 'list', jsonb_build_array(ven)), 'connected 2/4, on_app 0/3, not_on_app 0/1', 'auckzz 1/3, limzz 1/1, londzz 0/2', 'a&r 0/2, booker 2/4, dj 0/1, producer 0/1', 'zzempty 0/0, zzvenues 2/3', 'zznight 1/5')
      ) v(what, f, kind, city, role, list, attended) loop
    j := pg_temp.cf_call(lee, r.f || '{"choices": true}');
    got := concat_ws(' | ', pg_temp.cf_choices(j, 'kind'), pg_temp.cf_choices(j, 'city'), pg_temp.cf_choices(j, 'role'), pg_temp.cf_choices(j, 'list'), pg_temp.cf_choices(j, 'attended'));
    want := concat_ws(' | ', r.kind, r.city, r.role, r.list, r.attended);
    if got = want and j -> 'choices' ->> 'all' = '8' then ok := ok + 1; else problems := problems || format('3 %s: %s, not %s (all %s)', r.what, got, want, j -> 'choices' ->> 'all'); end if;
    -- asking for them changes nothing else
    if j - 'choices' = pg_temp.cf_call(lee, r.f) then ok := ok + 1; else problems := problems || format('3 %s: the rest of the answer differs', r.what); end if;
  end loop;
  -- the choices are the ones the lists in facets have
  j := pg_temp.cf_call(lee, '{"choices": true}');
  if (select jsonb_agg(x -> 'value') from jsonb_array_elements(j -> 'choices' -> 'city') x) = j -> 'facets' -> 'cities'
     and (select jsonb_agg(x -> 'value') from jsonb_array_elements(j -> 'choices' -> 'role') x) = j -> 'facets' -> 'roles'
     and (select jsonb_agg((x - 'value' - 'count' - 'whole') || jsonb_build_object('id', x -> 'value')) from jsonb_array_elements(j -> 'choices' -> 'list') x) = j -> 'facets' -> 'lists'
     and (select jsonb_agg((x - 'value' - 'count' - 'whole') || jsonb_build_object('id', x -> 'value')) from jsonb_array_elements(j -> 'choices' -> 'attended') x) = j -> 'facets' -> 'attended'
  then ok := ok + 1; else problems := problems || format('3 choices and facets differ: %s', left(coalesce(j -> 'choices', j)::text, 300)); end if;
  -- every choice: its count is the list's length once it is the one pick under its heading, and whole the same with nothing else picked
  n := 0; bad := '';
  for p in select x from (values ('{}'::jsonb), ('{"kind": ["connected"]}'), ('{"city": ["Auckzz", "Londzz"]}'), ('{"role": ["Booker", "DJ"], "kind": ["connected", "not_on_app"]}'),
      (jsonb_build_object('list', jsonb_build_array(ven), 'city', jsonb_build_array('Limzz'))), (jsonb_build_object('attended', jsonb_build_array(ev), 'role', jsonb_build_array('A&R'))),
      (jsonb_build_object('event', ev)), ('{"city": ["Nowhere"], "role": ["A&R"]}')) v(x) loop
    foreach m in array array[0, 1] loop   -- with a search too
      j := pg_temp.cf_call(lee, p || '{"choices": true}', p_q => case when m = 1 then 'booker' end);
      for h in select unnest(array['kind', 'city', 'role', 'list', 'attended']) loop
        for c in select x from jsonb_array_elements(j -> 'choices' -> h) x loop
          n := n + 1;
          k := pg_temp.cf_call(lee, p || jsonb_build_object(h, jsonb_build_array(c -> 'value')), p_q => case when m = 1 then 'booker' end);
          if k -> 'total' is distinct from c -> 'count' then bad := bad || format(' %s %s with %s: %s, the list has %s;', h, c ->> 'value', p, c ->> 'count', k ->> 'total'); end if;
          k := pg_temp.cf_call(lee, jsonb_build_object(h, jsonb_build_array(c -> 'value')), p_q => case when m = 1 then 'booker' end);
          if k -> 'total' is distinct from c -> 'whole' then bad := bad || format(' %s %s, whole: %s, the list has %s;', h, c ->> 'value', c ->> 'whole', k ->> 'total'); end if;
        end loop;
      end loop;
    end loop;
  end loop;
  if bad = '' and n > 100 then ok := ok + 1; else problems := problems || format('3 counts against the list, %s asked:%s', n, left(bad, 500)); end if;

  -- 4. each undone again
  -- not seen in full: a name, and no city or role to pick or count
  j := pg_temp.cf_call(lee, '{"choices": true}');
  if pg_temp.cf_rows(j) like '%hid%' and j ? 'choices' and j::text not like '%Hidzz%' and j::text not like '%Hidrole105%'
     and pg_temp.cf_rows(pg_temp.cf_call(lee, '{"city": ["Hidzz"]}')) = '' and pg_temp.cf_rows(pg_temp.cf_call(lee, '{"role": ["Hidrole105"]}')) = ''
  then ok := ok + 1; else problems := problems || format('4 not seen in full: %s', left(j::text, 300)); end if;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', lee, 'role', 'authenticated')::text, true); set local role authenticated;
    j := public.member_block(kit);
    reset role;
    want := j ->> 'state';
    j := pg_temp.cf_call(lee, '{"choices": true}');
    got := concat_ws(' | ', want, pg_temp.cf_rows(j), j -> 'choices' ->> 'all', pg_temp.cf_choices(j, 'kind'), pg_temp.cf_choices(j, 'city'), pg_temp.cf_choices(j, 'role'), pg_temp.cf_choices(j, 'list'), pg_temp.cf_choices(j, 'attended'));
    want := 'blocked | ana ben hid jo mia pia ted | 7 | connected 3/3, on_app 3/3, not_on_app 1/1 | auckzz 3/3, londzz 2/2 | a&r 2/2, booker 3/3, dj 1/1, producer 1/1 | zzempty 0/0, zzvenues 2/2 | zznight 4/4';
    if got <> want then raise exception 'cf_no %', got; end if;
    if j::text like '%' || kit::text || '%' or pg_temp.cf_rows(pg_temp.cf_call(lee, jsonb_build_object('list', jsonb_build_array(ven)))) <> 'ben ted' or pg_temp.cf_rows(pg_temp.cf_call(lee, '{"city": ["Limzz"]}')) <> '' then raise exception 'cf_no still there'; end if;
    raise exception 'cf_yes';
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); if sqlerrm = 'cf_yes' then ok := ok + 1; else problems := problems || ('4 blocked: ' || sqlerrm); end if; end;
  begin
    insert into private.account_holds (member, message) values (ted, 'Zz105');
    j := pg_temp.cf_call(lee, '{"choices": true}');
    got := concat_ws(' | ', pg_temp.cf_rows(j), j -> 'choices' ->> 'all', pg_temp.cf_choices(j, 'kind'), pg_temp.cf_choices(j, 'city'), pg_temp.cf_choices(j, 'role'), pg_temp.cf_choices(j, 'list'), pg_temp.cf_choices(j, 'attended'));
    want := 'ana ben hid jo kit mia pia ted | 8 | connected 4/4, on_app 3/3, not_on_app 1/1 | auckzz 2/2, limzz 1/1, londzz 2/2 | a&r 2/2, booker 3/3, dj 1/1, producer 1/1 | zzempty 0/0, zzvenues 3/3 | zznight 5/5';
    if got <> want then raise exception 'cf_no %', got; end if;
    select x into k from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = ted::text;
    if coalesce(k ->> 'handle', k ->> 'roles', k ->> 'city', k ->> 'email', k ->> 'phone', k ->> 'avatar_path', k ->> 'business') is not null then raise exception 'cf_no row %', k; end if;
    if pg_temp.cf_rows(pg_temp.cf_call(lee, '{"city": ["Auckzz"], "role": ["Booker", "A&R"]}')) <> 'ana' then raise exception 'cf_no found by a detail'; end if;
    raise exception 'cf_yes';
  exception when others then if sqlerrm = 'cf_yes' then ok := ok + 1; else problems := problems || ('4 on hold: ' || sqlerrm); end if; end;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', lee, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.connection_decline(cid);
    reset role;
    j := pg_temp.cf_call(lee, '{"choices": true}');
    got := concat_ws(' | ', pg_temp.cf_rows(j), j -> 'choices' ->> 'all', pg_temp.cf_choices(j, 'kind'), pg_temp.cf_choices(j, 'city'), pg_temp.cf_choices(j, 'role'));
    want := 'ana ben hid jo kit mia ted | 7 | connected 4/4, on_app 2/2, not_on_app 1/1 | auckzz 2/2, limzz 1/1, londzz 2/2 | a&r 2/2, booker 4/4, dj 1/1';
    if got <> want then raise exception 'cf_no %', got; end if;
    raise exception 'cf_yes';
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); if sqlerrm = 'cf_yes' then ok := ok + 1; else problems := problems || ('4 an ask put off: ' || sqlerrm); end if; end;

  -- 5. Oda's list is no choice of Lee's, and picking it finds nobody; Lee's contacts are none of Oda's
  j := pg_temp.cf_call(lee, '{"choices": true}');
  if j ? 'choices' and j::text not like '%' || oth::text || '%' and pg_temp.cf_rows(pg_temp.cf_call(lee, jsonb_build_object('list', jsonb_build_array(oth)))) = '' then ok := ok + 1; else problems := problems || '5 somebody else''s list'::text; end if;
  k := pg_temp.cf_call(oda, '{"choices": true}');
  if k -> 'choices' ->> 'all' = '0' and k -> 'choices' -> 'city' = '[]' and pg_temp.cf_choices(k, 'kind') = 'connected 0/0, on_app 0/0, not_on_app 0/0' and pg_temp.cf_choices(k, 'list') = 'zzodas 0/0'
  then ok := ok + 1; else problems := problems || format('5 another member: %s', left(k::text, 300)); end if;
  if j ? 'choices' and j::text not like '%birth%' then ok := ok + 1; else problems := problems || '5 a birthday is in the answer'::text; end if;
  if not has_function_privilege('anon', 'public.my_contacts_table(text, text, jsonb, text, text, int, int)', 'execute')
     and has_function_privilege('authenticated', 'public.my_contacts_table(text, text, jsonb, text, text, int, int)', 'execute')
     and to_regprocedure('private.filter_picks(jsonb)') is not null
     and not exists (select 1 from pg_proc f, unnest(array['anon', 'authenticated']) w(who) where f.oid = to_regprocedure('private.filter_picks(jsonb)') and has_function_privilege(w.who, f.oid, 'execute'))
  then ok := ok + 1; else problems := problems || '5 who can call it'::text; end if;
