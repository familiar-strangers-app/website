-- Checks for 20261221045728_hidden_events_follow.sql (hidden events 02): everything that hangs off an event follows
-- ticket 01's helper. The cast is ticket 01's: Zzhf Main with admins Ada and Abe and Tess on its team, an office with
-- its own admin and team, a hidden dinner with an invited member, a guest going and one maybe without an invite, one
-- who said "not going" without an invite, two organizers, and a hidden series with someone invited to one night and a
-- regular. Each read and write on the work list is tried as a reader and as someone who isn't one; an invited member
-- gets of the hidden dinner exactly what they get of a members event set up the same way. With no hidden event,
-- every changed read answers as before (the before section reads them before the migration). The boxes that need no
-- change are tried too: business contacts count a hidden event's guests, the day-before reminder goes to going, maybe
-- and a series' regulars, an invite is recorded as any invite, and an uninvited team member's answer as any answer.
-- declare: a uuid; a2 uuid; t uuid; o uuid; o2 uuid; inv uuid; g uuid; mb uuid; ng uuid; un uuid; gh uuid; oa uuid; ot uuid; sinv uuid; sreg uuid; adm uuid; bz uuid; bo uuid; ev_p uuid; ev_m uuid; ev_h uuid; ev_oh uuid; ev_rm uuid; ev_rh uuid; ev_pm uuid; ev_ph uuid; sr uuid; sr2 uuid; n1 uuid; n2 uuid; cv uuid; cnt int; cnt2 int; txt text; bad text; r record; st text; j jsonb; j2 jsonb; b_un text; a_un text; b_bn text; a_bn text; bz0 uuid; a0 uuid;

-- before:
  -- what an ordinary member reads of everything this migration changes, before it (nothing hidden exists yet)
  un := pg_temp.test_member('zzhf.un', 'Una');
  a0 := pg_temp.test_member('zzhf.a0', 'Ari', p_business => 'Zzhf Before');
  select business_id into bz0 from public.business_members where profile_id = a0;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select concat_ws(' ',
      (select count(*) || md5(coalesce(string_agg(r_.event_id::text || r_.profile_id::text || r_.status, ',' order by r_.event_id, r_.profile_id), '')) from public.rsvps r_),
      (select count(*) || md5(coalesce(string_agg(o_.event_id::text || o_.profile_id::text, ',' order by o_.event_id, o_.profile_id), '')) from public.event_organizers o_),
      (select count(*) || md5(coalesce(string_agg(s_.id::text, ',' order by s_.id), '')) from public.event_series s_),
      (select md5(coalesce(string_agg(public.series_regular_count(s_.id)::text, ',' order by s_.id), '')) from public.event_series s_),
      md5(public.find_events('e', 100)::text), md5(public.find_events('zzhf', 100)::text),
      md5(public.search_v2('', 'events', '{}'::jsonb, null, 0, 50)::text), md5(public.search_v2('e', 'all')::text),
      md5(public.search_all('e')::text), md5(public.search_all('a')::text))
    into b_un;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a0, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select md5(public.business_network(bz0)::text) into b_bn;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
-- end before

  perform set_config('request.jwt.claims', '{}', true);
  -- 0. with no hidden event, every changed read answers as before
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select concat_ws(' ',
      (select count(*) || md5(coalesce(string_agg(r_.event_id::text || r_.profile_id::text || r_.status, ',' order by r_.event_id, r_.profile_id), '')) from public.rsvps r_),
      (select count(*) || md5(coalesce(string_agg(o_.event_id::text || o_.profile_id::text, ',' order by o_.event_id, o_.profile_id), '')) from public.event_organizers o_),
      (select count(*) || md5(coalesce(string_agg(s_.id::text, ',' order by s_.id), '')) from public.event_series s_),
      (select md5(coalesce(string_agg(public.series_regular_count(s_.id)::text, ',' order by s_.id), '')) from public.event_series s_),
      md5(public.find_events('e', 100)::text), md5(public.find_events('zzhf', 100)::text),
      md5(public.search_v2('', 'events', '{}'::jsonb, null, 0, 50)::text), md5(public.search_v2('e', 'all')::text),
      md5(public.search_all('e')::text), md5(public.search_all('a')::text))
    into a_un;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a0, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select md5(public.business_network(bz0)::text) into a_bn;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if a_un = b_un and a_bn = b_bn and not exists (select 1 from public.events where visibility = 'hidden') then ok := ok + 1;
  elsif exists (select 1 from public.events where visibility = 'hidden') then
    skipped := skipped || 'reads as before: this database already holds a hidden event'::text;
  else problems := problems || format('reads changed with no hidden event: member %s -> %s; network %s -> %s', b_un, a_un, b_bn, a_bn); end if;

  -- the migration is safe to run twice
-- migration again

  -- people, made through the real doors (as in ticket 01's test)
  a := pg_temp.test_member('zzhf.a', 'Ada', p_business => 'Zzhf Main');
  select business_id into bz from public.business_members where profile_id = a;
  a2 := pg_temp.test_member('zzhf.a2', 'Abe'); t := pg_temp.test_member('zzhf.t', 'Tess');
  o := pg_temp.test_member('zzhf.o', 'Oto'); o2 := pg_temp.test_member('zzhf.o2', 'Ola');
  inv := pg_temp.test_member('zzhf.inv', 'Ivo'); g := pg_temp.test_member('zzhf.g', 'Gus'); mb := pg_temp.test_member('zzhf.mb', 'Mae');
  ng := pg_temp.test_member('zzhf.ng', 'Ned'); gh := pg_temp.test_member('zzhf.gh', 'Gil');
  sinv := pg_temp.test_member('zzhf.sinv', 'Sid'); sreg := pg_temp.test_member('zzhf.sreg', 'Rex');
  oa := pg_temp.test_member('zzhf.oa', 'Oona'); ot := pg_temp.test_member('zzhf.ot', 'Otis');
  select a_.user_id into adm from private.admins a_ join public.profiles p on p.id = a_.user_id
    join private.admin_kind_can k on k.kind = a_.kind and k.can in ('signups', '*') order by a_.user_id limit 1;
  insert into public.business_members (business_id, profile_id, role) values (bz, a2, 'admin'), (bz, t, 'team');
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.businesses (name, handle, parent_id) values ('Zzhf Office', 'zzhfo' || substr(md5(random()::text), 1, 8), bz) returning id into bo;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.business_members (business_id, profile_id, role) values (bo, oa, 'admin'), (bo, ot, 'team');

  -- events: a public one, a members one and a hidden one set up the same way; the office's hidden one, alone in its town
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility)
  values (a, bz, 'Zzhf open night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', '1 Zzhf Street', 'Lima', 'public') returning id into ev_p;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility)
  values (a, bz, 'Zzhf members night', now() + interval '6 days', 'Pacific/Auckland', 'Bar', '2 Zzhf Street', 'Lima', 'members') returning id into ev_m;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, email_guests)
  values (a, bz, 'Zzhf private dinner', now() + interval '7 days', 'Pacific/Auckland', 'Bar', '3 Zzhf Street', 'Lima', 'hidden', true) returning id into ev_h;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (oa, bo, 'Zzhf office dinner', now() + interval '8 days', 'Pacific/Auckland', 'Zzhftown', 'hidden') returning id into ev_oh;
  -- the hidden dinner and the members night get the same guests and organizers; only the dinner has an invite
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, inv, a, bz);
  insert into public.rsvps (event_id, profile_id, status, visibility) values
    (ev_h, g, 'going', 'public'), (ev_h, mb, 'maybe', 'anonymous'), (ev_h, ng, 'not_going', 'public'), (ev_h, gh, 'going', 'public'),
    (ev_m, g, 'going', 'public'), (ev_m, mb, 'maybe', 'anonymous'), (ev_m, ng, 'not_going', 'public'),
    (ev_oh, g, 'going', 'public');
  insert into public.event_organizers (event_id, profile_id, added_by) values (ev_h, o, a), (ev_h, o2, un), (ev_m, o, a), (ev_m, o2, un);
  -- a hidden series (two nights; before ticket 05 the series' own check allowed no hidden one, so it comes off in here)
  -- and an ordinary one
  alter table public.event_series drop constraint if exists event_series_visibility_check;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhf Thursdays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 15, 'Lima', 'hidden') returning id into sr;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city)
  values (bz, a, 'Zzhf Fridays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 15, 'Lima') returning id into sr2;
  select min(id::text)::uuid into n1 from public.events where series_id = sr and occurs_on = (select min(occurs_on) from public.events where series_id = sr);
  select min(id::text)::uuid into n2 from public.events where series_id = sr and occurs_on = (select max(occurs_on) from public.events where series_id = sr);
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n1, sinv, a, bz);
  insert into public.series_regulars (series_id, profile_id) values (sr, sreg);
  if n1 is not null and n2 is not null and n1 <> n2 and exists (select 1 from public.events where series_id = sr2) then ok := ok + 1;
  else problems := problems || 'the series made too few nights'::text; end if;

  -- 1. the helpers and the rules
  if exists (select 1 from pg_proc where oid = to_regprocedure('private.can_see_series(uuid)') and prosecdef and provolatile = 's'
             and prorettype = 'boolean'::regtype and array_to_string(proconfig, ',') like 'search_path=%')
     and not has_function_privilege('anon', to_regprocedure('private.can_see_series(uuid)'), 'execute')
     and has_function_privilege('authenticated', to_regprocedure('private.can_see_series(uuid)'), 'execute')
     and pg_get_functiondef(to_regprocedure('private.can_see_series(uuid)')) like '%public.event_series%'
  then ok := ok + 1; else problems := problems || 'private.can_see_series(uuid) missing, not a stable security definer reading the series itself (ticket 05), or callable by strangers'::text; end if;
  bad := '';
  for r in select * from (values
      ('rsvps', 'see own and public rsvps', 'q', 'can_see_event(event_id)'), ('event_organizers', 'members read organizers', 'q', 'can_see_event(event_id)'),
      ('event_series', 'members read series', 'q', 'can_see_series(id)'), ('rsvps', 'rsvp yourself', 'c', 'can_see_event(event_id)'),
      ('rsvps', 'change own rsvp', 'c', 'can_see_event(event_id)'), ('series_regulars', 'become a regular', 'c', 'can_see_series(series_id)')) v(tb, pol, part, want) loop
    select case when r.part = 'q' then qual else with_check end into txt from pg_policies
    where schemaname = 'public' and tablename = r.tb and policyname = r.pol;
    if txt is null or txt not like '%' || r.want || '%' then bad := bad || format(' %s.%s;', r.tb, r.pol); end if;
  end loop;
  -- what already narrowed them stays
  if (select qual from pg_policies where schemaname = 'public' and tablename = 'rsvps' and policyname = 'see own and public rsvps')
       not like '%is_member()%visibility = ''public''::text%is_event_host(event_id)%' then bad := bad || ' rsvps narrowing;'; end if;
  if (select qual from pg_policies where schemaname = 'public' and tablename = 'series_regulars' and policyname = 'see own regular status')
       <> '(profile_id = ( SELECT auth.uid() AS uid))' then bad := bad || ' see own regular status changed;'; end if;
  -- one's own records: a trigger asks, not their rules (which stay as they were)
  for r in select * from (values ('met_at', 'met_at_event_check'), ('conversations', 'conversations_event_check'),
      ('conversation_links', 'conversation_links_event_check')) v(tb, tg) loop
    if not exists (select 1 from pg_trigger where tgrelid = ('public.' || r.tb)::regclass and tgname = r.tg and not tgisinternal
                   and tgfoid = to_regprocedure('private.own_record_event_check()')) then bad := bad || ' trigger ' || r.tg || ';'; end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = r.tb and coalesce(with_check, '') like '%can_see_event%')
    then bad := bad || ' ' || r.tb || '''s rule asks the helper on every write;'; end if;
  end loop;
  if pg_get_functiondef(to_regprocedure('private.own_record_event_check()')) not like '%private.can_see_event(ev)%'
     or (select prosecdef from pg_proc where oid = to_regprocedure('private.own_record_event_check()'))
  then bad := bad || ' own_record_event_check;'; end if;
  if bad = '' then ok := ok + 1; else problems := problems || ('rules that don''t ask the helper:' || bad); end if;
  -- the changed functions: each asks the helper, keeps its settings and grants
  bad := '';
  for r in select * from (values
      ('public.find_events(text,integer)', 'can_see_event(e.id)', true), ('private.sv_events(uuid,text[],jsonb,text)', 'can_see_event(e.id)', false),
      ('public.search_v2(text,text,jsonb,text,integer,integer)', 'can_see_event(id)', true), ('public.search_all(text)', 'can_see_event(x.id)', true),
      ('public.business_network(uuid)', 'can_see_event(e.id)', true), ('public.contact_save(uuid,text,uuid)', 'can_see_event(e.id)', true),
      ('private.holiday_notes_due()', 'visibility <> ''hidden''', false), ('public.series_regular_count(uuid)', 'can_see_series(p)', true)) v(fn, want, members) loop
    if to_regprocedure(r.fn) is null then bad := bad || ' ' || r.fn || ' missing;'; continue; end if;
    select prosrc into txt from pg_proc where oid = to_regprocedure(r.fn);
    if txt not like '%' || r.want || '%' then bad := bad || ' ' || r.fn || ' doesn''t ask;'; end if;
    if not (select prosecdef from pg_proc where oid = to_regprocedure(r.fn)) then bad := bad || ' ' || r.fn || ' not definer;'; end if;
    if has_function_privilege('anon', to_regprocedure(r.fn), 'execute')
       or has_function_privilege('authenticated', to_regprocedure(r.fn), 'execute') <> r.members then bad := bad || ' ' || r.fn || ' grants;'; end if;
  end loop;
  if bad = '' then ok := ok + 1; else problems := problems || ('functions:' || bad); end if;

  -- 2. RSVPs: readers read the hidden dinner's as they read the members night's; nobody else reads any
  for r in select * from (values
      ('business admin', a, true), ('team member', t, true), ('organizer', o, true), ('invited member', inv, true),
      ('member going without an invite', g, true), ('member maybe without an invite', mb, true),
      ('member who said not going without an invite', ng, false), ('uninvited member', un, false), ('app admin', adm, false),
      ('office admin', oa, false), ('office team', ot, false), ('organizer who doesn''t hold their place', o2, false)) v(label, pid, reads) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.rsvps where event_id = ev_h and profile_id <> gh;   -- gh is on the dinner only
    select count(*) into cnt2 from public.rsvps where event_id = ev_m;
    reset role;
    if (r.reads and cnt = cnt2 and cnt > 0) or (not r.reads and cnt = 0 and cnt2 > 0) then ok := ok + 1;
    else problems := problems || format('rsvps, %s: read %s of the dinner''s, %s of the members night''s', r.label, cnt, cnt2); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  -- anonymous answers stay hidden from a reader who doesn't run it; those who run it see them
  perform set_config('request.jwt.claims', json_build_object('sub', inv, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into cnt from public.rsvps where event_id = ev_h and profile_id = mb;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into cnt2 from public.rsvps where event_id = ev_h and profile_id = mb;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if cnt = 0 and cnt2 = 1 then ok := ok + 1; else problems := problems || format('an anonymous answer: invited read %s, admin read %s', cnt, cnt2); end if;

  -- 3. organizers and invites
  for r in select * from (values ('invited member', inv, true), ('team member', t, true), ('member going', g, true),
      ('uninvited member', un, false), ('not going, uninvited', ng, false), ('office admin', oa, false), ('app admin', adm, false)) v(label, pid, reads) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.event_organizers where event_id = ev_h;
    select count(*) into cnt2 from public.event_organizers where event_id = ev_m;
    reset role;
    if cnt2 = 2 and cnt = (case when r.reads then 2 else 0 end) then ok := ok + 1;
    else problems := problems || format('organizers, %s: read %s of the dinner''s, %s of the members night''s', r.label, cnt, cnt2); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  for r in select * from (values ('invited member (own)', inv, 1), ('business admin', a, 1), ('uninvited member', un, 0), ('member going', g, 0),
      ('team member', t, 0)) v(label, pid, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.event_invites where event_id = ev_h;
    reset role;
    if cnt = r.n then ok := ok + 1; else problems := problems || format('invites, %s: read %s (expected %s)', r.label, cnt, r.n); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);

  -- 4. series: the hidden one, its regulars' count, becoming a regular
  for r in select * from (values ('invited to a night', sinv, true), ('regular', sreg, true), ('team member', t, true), ('business admin', a, true),
      ('invited to the dinner only', inv, false), ('uninvited member', un, false), ('app admin', adm, false), ('office team', ot, false)) v(label, pid, reads) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) filter (where id = sr), count(*) filter (where id = sr2) into cnt, cnt2 from public.event_series where id in (sr, sr2);
    st := public.series_regular_count(sr)::text || '/' || public.series_regular_count(sr2)::text;
    reset role;
    if cnt2 = 1 and cnt = (case when r.reads then 1 else 0 end) and st = (case when r.reads then '1/0' else '0/0' end) then ok := ok + 1;
    else problems := problems || format('series, %s: read %s of the hidden one, %s of the other, regulars %s', r.label, cnt, cnt2, st); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  bad := '';
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.series_regulars (series_id, profile_id) values (sr, un);
    bad := bad || ' an uninvited member became a regular of the hidden series;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.series_regulars (series_id, profile_id) values (sr2, un);
  exception when others then bad := bad || ' becoming a regular of an ordinary series: ' || sqlerrm || ';'; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', sinv, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.series_regulars (series_id, profile_id) values (sr, sinv);
  exception when others then bad := bad || ' someone invited to a night couldn''t become a regular: ' || sqlerrm || ';'; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if bad = '' and (select count(*) from public.series_regulars where series_id = sr) = 2 then ok := ok + 1;
  else problems := problems || ('becoming a regular:' || bad); end if;

  -- 5. answering: anyone who can see it can answer it; nobody else can make themselves a reader
  -- (an invite first, as the app sends it, so the team member is still uninvited when they answer)
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    j := public.invite_people_to_event(ev_h, null, array[a2]);
  exception when others then problems := problems || ('inviting to the hidden dinner: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if exists (select 1 from public.event_invites i where i.event_id = ev_h and i.profile_id = a2 and i.invited_by = a and i.business_id = bz
             and i.created_at is not null) then ok := ok + 1;
  else problems := problems || format('an invite to the hidden dinner was not recorded as any invite (%s)', j); end if;
  bad := '';
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, un, 'going', 'public');
    bad := bad || ' an uninvited member said going;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_m, un, 'going', 'public');
  exception when others then bad := bad || ' going to the members night: ' || sqlerrm || ';'; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ng, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.rsvps set status = 'going' where event_id = ev_h and profile_id = ng;
  exception when insufficient_privilege then null; end;
  reset role;
  if (select status from public.rsvps where event_id = ev_h and profile_id = ng) <> 'not_going' then bad := bad || ' not going turned into going;'; end if;
  -- the invited member and an uninvited team member answer, and change their answer, as on any event
  for r in select * from (values ('invited member', inv), ('uninvited team member', t)) v(label, pid) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, r.pid, 'not_going', 'public');
      update public.rsvps set status = 'going' where event_id = ev_h and profile_id = r.pid;
      get diagnostics cnt = row_count;
      if cnt <> 1 then bad := bad || format(' %s: going changed nothing;', r.label); end if;
    exception when others then bad := bad || format(' %s: %s;', r.label, sqlerrm); end;
    reset role;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  if (select count(*) from public.rsvps where event_id = ev_h and profile_id in (inv, t) and status = 'going' and checked_in_at is null
      and created_at is not null) <> 2 then bad := bad || ' the answers were not recorded as any answer;'; end if;
  if bad = '' then ok := ok + 1; else problems := problems || ('answering:' || bad); end if;

  -- 6. one's own records: met-at, notes and their links take a hidden event only from someone who can see it
  bad := '';
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.met_at (owner, member_id, event_id) values (un, g, ev_h);
    bad := bad || ' met-at;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.conversations (owner, body, happened_on, event_id) values (un, 'Zzhf note', current_date, ev_h);
    bad := bad || ' a note on it;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.met_at (owner, member_id, event_id) values (un, g, ev_m);
    insert into public.conversations (owner, body, happened_on, event_id) values (un, 'Zzhf note', current_date, ev_m) returning id into cv;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, un, 'member', g);
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, un, 'event', ev_m);
  exception when others then bad := bad || ' the members night: ' || sqlerrm || ';'; end;
  begin
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, un, 'event', ev_h);
    bad := bad || ' a link to it;';
  exception when insufficient_privilege then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.met_at (owner, member_id, event_id) values (g, mb, ev_h);
    insert into public.conversations (owner, body, happened_on, event_id) values (g, 'Zzhf note', current_date, ev_h) returning id into cv;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, g, 'event', ev_h);
    update public.conversations set body = 'Zzhf note, again' where id = cv;
  exception when others then bad := bad || ' a guest going: ' || sqlerrm || ';'; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if bad = '' then ok := ok + 1; else problems := problems || ('own records:' || bad); end if;

  -- 6b. a record already on an event that then becomes hidden to its owner stays theirs to edit and delete; it can't be
  -- moved onto another hidden event they can't see, and nothing new can be put on that event
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhf closing night', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_pm;
  bad := '';
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.met_at (owner, member_id, event_id) values (un, mb, ev_pm);
    insert into public.conversations (owner, body, happened_on, event_id) values (un, 'Zzhf closing note', current_date, ev_pm) returning id into cv;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, un, 'event', ev_pm);
  exception when others then bad := bad || ' writing them while it was open: ' || sqlerrm || ';'; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  update public.events set visibility = 'hidden' where id = ev_pm;   -- closed (as the owner: members can't yet)
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    -- as the app saves an edit: every field sent, the event unchanged; then the note's links sent again
    update public.conversations set body = 'Zzhf closing note, edited', happened_on = current_date, event_id = ev_pm, log_event_id = null,
      updated_at = now() where id = cv;
    get diagnostics cnt = row_count;
    if cnt <> 1 then bad := bad || ' the edit changed nothing;'; end if;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, un, 'event', ev_pm) on conflict do nothing;
  exception when others then bad := bad || ' editing: ' || sqlerrm || ';'; end;
  begin
    update public.conversations set event_id = ev_h where id = cv;
    bad := bad || ' moved onto another hidden event;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.met_at (owner, member_id, event_id) values (un, g, ev_pm);
    bad := bad || ' a new met-at;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.conversations (owner, body, happened_on, event_id) values (un, 'Zzhf new note', current_date, ev_pm);
    bad := bad || ' a new note;';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.conversation_links (conversation_id, owner, kind, target)
    select c.id, un, 'event', ev_pm from public.conversations c where c.owner = un and c.id <> cv limit 1;
    get diagnostics cnt = row_count;
    if cnt > 0 then bad := bad || ' a new link;'; end if;
  exception when insufficient_privilege then null; end;
  begin
    update public.conversations set event_id = null where id = cv;   -- taking the event off passes
    delete from public.conversation_links where conversation_id = cv and kind = 'event' and target = ev_pm;
    get diagnostics cnt = row_count;
    if cnt <> 1 then bad := bad || ' the link wasn''t deleted;'; end if;
    delete from public.met_at where owner = un and event_id = ev_pm;
    get diagnostics cnt = row_count;
    if cnt <> 1 then bad := bad || ' the met-at wasn''t deleted;'; end if;
    delete from public.conversations where id = cv;
    get diagnostics cnt = row_count;
    if cnt <> 1 then bad := bad || ' the note wasn''t deleted;'; end if;
  exception when others then bad := bad || ' taking off and deleting: ' || sqlerrm || ';'; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if (select body from public.conversations where id = cv) is not null then bad := bad || ' the note is still there;'; end if;
  if bad = '' then ok := ok + 1; else problems := problems || ('a record on an event that became hidden:' || bad); end if;

  -- 7. search: no word of a hidden event, its business's name, or a browse finds it for someone who can't see it
  for r in select * from (values ('invited member', inv, 1), ('team member', t, 1), ('uninvited member', un, 0), ('not going, uninvited', ng, 0),
      ('app admin', adm, 0), ('office admin', oa, 0)) v(label, pid, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select concat_ws(',',
        (select count(*) from jsonb_array_elements(public.find_events('zzhf private dinner')) x where x->>'id' = ev_h::text),
        (select count(*) from jsonb_array_elements(public.find_events('3 zzhf street')) x where x->>'id' = ev_h::text),
        (select count(*) from jsonb_array_elements(public.find_events('zzhf main', 100)) x where x->>'id' = ev_h::text),
        (select count(*) from jsonb_array_elements(public.search_v2('zzhf private dinner', 'events')->'results'->'events') x where x->>'id' = ev_h::text),
        (public.search_v2('zzhf private dinner', 'all')->'counts'->>'events'),
        (select count(*) from jsonb_array_elements(public.search_v2('', 'events', jsonb_build_object('host', bz), null, 0, 50)->'results'->'events') x where x->>'id' = ev_h::text),
        (select count(*) from jsonb_array_elements(public.search_all('zzhf private dinner')->'events') x where x->>'id' = ev_h::text),
        (select count(*) from jsonb_array_elements(public.search_all('zzhf main')->'events') x where x->>'id' = ev_h::text))
      into st;
    -- the members night is found the same way by everyone
    select concat_ws(',',
        (select count(*) from jsonb_array_elements(public.find_events('zzhf members night')) x where x->>'id' = ev_m::text),
        (select count(*) from jsonb_array_elements(public.search_v2('', 'events', jsonb_build_object('host', bz), null, 0, 50)->'results'->'events') x where x->>'id' = ev_m::text),
        (select count(*) from jsonb_array_elements(public.search_all('zzhf main')->'events') x where x->>'id' = ev_m::text))
      into txt;
    reset role;
    if st = repeat(r.n::text || ',', 7) || r.n::text and txt = '1,1,1' then ok := ok + 1;
    else problems := problems || format('search, %s: the hidden dinner found %s (expected %s each), the members night %s', r.label, st, r.n, txt); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  -- a hidden series' nights don't show in a browse either
  for r in select * from (values ('invited to a night', sinv, 2), ('uninvited member', un, 0)) v(label, pid, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from jsonb_array_elements(public.search_v2('', 'events', jsonb_build_object('host', bz), null, 0, 50)->'results'->'events') x
      where x->>'id' in (n1::text, n2::text);
    reset role;
    if cnt = r.n then ok := ok + 1; else problems := problems || format('browse, %s: %s of the hidden series'' nights (expected %s)', r.label, cnt, r.n); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  -- the filters offered: the office's hidden dinner is its town's only event, and the office's only event
  for r in select * from (values ('office admin', oa, true), ('member going to it', g, true), ('uninvited member', un, false),
      ('main business admin', a2, false)) v(label, pid, sees) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := public.search_v2('', 'events')->'facets';
    reset role;
    if (j->'cities' ? 'Zzhftown') = r.sees and (exists (select 1 from jsonb_array_elements(j->'hosts') x where x->>'id' = bo::text)) = r.sees
       and exists (select 1 from jsonb_array_elements(j->'hosts') x where x->>'id' = bz::text) and j->'cities' ? 'Lima'
    then ok := ok + 1; else problems := problems || format('events filters, %s: town %s, office %s (expected %s)', r.label,
      j->'cities' ? 'Zzhftown', exists (select 1 from jsonb_array_elements(j->'hosts') x where x->>'id' = bo::text), r.sees); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);

  -- 8. the network view: a main business's admins don't get an office's hidden event or its guests
  for r in select * from (values ('main business admin, not the office''s', a2, bz, 0), ('office admin', oa, bo, 1), ('maker, admin of both', a, bo, 1)) v(label, pid, biz, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := public.business_network(r.biz);
    reset role;
    select count(*) into cnt from jsonb_array_elements(j->'events') x where x->>'id' = ev_oh::text;
    select count(*) into cnt2 from jsonb_array_elements(j->'came') x where x->>'event' = ev_oh::text;
    if cnt = r.n and cnt2 = r.n then ok := ok + 1;
    else problems := problems || format('network, %s: %s office dinner, %s of its guests (expected %s)', r.label, cnt, cnt2, r.n); end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', a2, 'role', 'authenticated')::text, true);
  set local role authenticated;
  j := public.business_network(bz);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if exists (select 1 from jsonb_array_elements(j->'events') x where x->>'id' = ev_h::text)
     and exists (select 1 from jsonb_array_elements(j->'came') x where x->>'event' = ev_h::text and x->>'person' = gh::text)
  then ok := ok + 1; else problems := problems || 'network: the business''s own admin doesn''t get its own hidden dinner and its guests'::text; end if;

  -- 9. saving a contact from an event: a hidden one the caller can't see is kept as no event, like an id that isn't there
  bad := '';
  for r in select * from (values ('uninvited member', un, ev_h, false), ('uninvited member, no such event', ng, gen_random_uuid(), false),
      ('invited member', inv, ev_h, true)) v(label, pid, ev, kept) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      if not public.contact_save(gh, 'event', r.ev) then bad := bad || format(' %s: not saved;', r.label); end if;
    exception when others then bad := bad || format(' %s: %s;', r.label, sqlerrm); end;
    reset role;
    select event_id::text into st from public.saved_contacts where owner = r.pid and member = gh;
    if (st is not null) <> r.kept or (r.kept and st <> r.ev::text) then bad := bad || format(' %s: kept event %s;', r.label, coalesce(st, 'none')); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  if bad = '' then ok := ok + 1; else problems := problems || ('contact_save:' || bad); end if;

  -- 10. the holiday note counts only events that aren't hidden (a members night and a hidden one while Una was away)
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhf past members night', now() - interval '3 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_pm;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhf past dinner', now() - interval '2 days', 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev_ph;
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at)
  values (un, 'business', bz, 'all', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '10 days');
  perform private.holiday_notes_due();
  select detail into j from public.notifications where profile_id = un and kind = 'holiday_over' and business_id = bz;
  if (j->>'events')::int = 1 then ok := ok + 1;
  else problems := problems || format('the holiday note: %s (expected 1 event: the members night, not the hidden one)', coalesce(j::text, 'no note')); end if;

  -- 11. what doesn't change: business contacts count a hidden event's guests; the day-before reminder goes to going,
  -- maybe and the series' regulars, through the one check
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  select count(*) into cnt from private.business_contact_links(bz) l where l.member_id = gh and l.event_id = ev_h;
  perform set_config('request.jwt.claims', '{}', true);
  if cnt >= 1 then ok := ok + 1; else problems := problems || 'business contacts: a guest of the hidden dinner only is not counted as a guest'::text; end if;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhf soon members', now() + interval '23 hours', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_rm;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhf soon dinner', now() + interval '23 hours', 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev_rh;
  insert into public.rsvps (event_id, profile_id, status, visibility) values
    (ev_rm, g, 'going', 'public'), (ev_rm, mb, 'maybe', 'anonymous'), (ev_rm, ng, 'not_going', 'public'),
    (ev_rh, g, 'going', 'public'), (ev_rh, mb, 'maybe', 'anonymous'), (ev_rh, ng, 'not_going', 'public');
  update public.events set starts_at = now() + interval '23 hours' where id = n1;
  -- claimed once (a second claim finds them already sent); the hidden dinner's must be the members night's, and the
  -- hidden series' night goes to its regulars (Rex, and Sid, who became one above), each as the one check says
  select coalesce(jsonb_agg(jsonb_build_object('e', x.event_id, 'p', x.profile_id, 'r', x.regular)), '[]'::jsonb) into j2
  from private.reminders_claim(null) x where x.event_id in (ev_rm, ev_rh, n1);
  select coalesce(string_agg((x->>'p') || (x->>'r'), ',' order by x->>'p'), '') into txt from jsonb_array_elements(j2) x where x->>'e' = ev_rh::text;
  select coalesce(string_agg((x->>'p') || (x->>'r'), ',' order by x->>'p'), '') into st from jsonb_array_elements(j2) x where x->>'e' = ev_rm::text;
  select coalesce(string_agg(x->>'p', ',' order by x->>'p'), '') into bad from jsonb_array_elements(j2) x where x->>'e' = n1::text and (x->>'r')::boolean;
  if st = '' then skipped := skipped || 'the day-before reminder: the one check sends no reminder to these test members here'::text;
  elsif txt = st and position(ng::text in st) = 0
     and bad = (select coalesce(string_agg(p::text, ',' order by p::text), '') from unnest(array[sreg, sinv]) p
                where private.may_send(p, null, null, null, 'reminders', 'email'))
     and pg_get_functiondef(to_regprocedure('private.reminders_claim(integer)')) like '%private.may_send(%''reminders''%'
  then ok := ok + 1;
  else problems := problems || format('the day-before reminder: hidden dinner %s, members night %s, hidden series'' regulars %s', txt, st, bad); end if;
  perform set_config('request.jwt.claims', '{}', true);
