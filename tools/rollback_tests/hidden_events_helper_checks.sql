-- Checks for 20261221000001_hidden_events_helper.sql (hidden events 01). Who can see what, at three levels: a public
-- event, a members event and a hidden one, all of one business (Zzhe Main). Readers of the hidden one: the invited, the
-- going or maybe, an organizer who holds their place, the business's admins and team, and an email guest who joined
-- through their invite link. Not readers: a stranger, an uninvited member, someone who answered "not going" without an
-- invite, an organizer who doesn't hold their place, an app admin, the office's team (an office of Zzhe Main), and a
-- member whose address matches a guest invite but who joined by another door. An office's hidden event is read by
-- the office's own team, not the main business's. On a hidden series, an invite to one night (in the app, or as an
-- email guest who joined) and being a regular open every night. Every event that was there before is exactly as
-- visible as before. Members can't set the hidden value by any path; the database owner can (as these tests do).
-- declare: a uuid; a2 uuid; t uuid; o uuid; o2 uuid; inv uuid; g uuid; mb uuid; ng uuid; un uuid; jg uuid; jo uuid; sinv uuid; sreg uuid; oa uuid; ot uuid; adm uuid; bz uuid; bo uuid; ev_p uuid; ev_m uuid; ev_h uuid; ev_oh uuid; ev_x uuid; sr uuid; n1 uuid; n2 uuid; gi uuid; gtok uuid; jsid uuid; em_g text; cl text; cnt int; cnt2 int; txt text; bad text; r record; st text; b_un text; b_an text; b_ad text; a_un text; a_an text; a_ad text;

-- before:
  -- what an ordinary member, an app admin and a stranger read of the events already there, before the migration
  un := pg_temp.test_member('zzhe.un', 'Una');
  select a_.user_id into adm from private.admins a_ join public.profiles p on p.id = a_.user_id
    join private.admin_kind_can k on k.kind = a_.kind and k.can in ('signups', '*') order by a_.user_id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) || ' ' || md5(coalesce(string_agg(id::text || visibility, ',' order by id), '')) into b_un from public.events;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) || ' ' || md5(coalesce(string_agg(id::text || visibility, ',' order by id), '')) into b_ad from public.events;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  select count(*) || ' ' || md5(coalesce(string_agg(id::text, ',' order by id), '')) into b_an from public.events;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
-- end before

  perform set_config('request.jwt.claims', '{}', true);
  -- 0. every existing event is exactly as visible as before (the before section read them before the migration)
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) || ' ' || md5(coalesce(string_agg(id::text || visibility, ',' order by id), '')) into a_un from public.events;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) || ' ' || md5(coalesce(string_agg(id::text || visibility, ',' order by id), '')) into a_ad from public.events;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  select count(*) || ' ' || md5(coalesce(string_agg(id::text, ',' order by id), '')) into a_an from public.events;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if a_un = b_un and a_ad = b_ad and a_an = b_an and b_un not like '0 %' then ok := ok + 1;
  else problems := problems || format('existing events read differently: member %s -> %s, app admin %s -> %s, stranger %s -> %s',
                                      b_un, a_un, b_ad, a_ad, b_an, a_an); end if;
  if not exists (select 1 from public.events where visibility = 'hidden') then ok := ok + 1;
  else problems := problems || 'a hidden event exists before the tests made one'::text; end if;

  -- people, made through the real doors
  a := pg_temp.test_member('zzhe.a', 'Ada', p_business => 'Zzhe Main');
  select business_id into bz from public.business_members where profile_id = a;
  a2 := pg_temp.test_member('zzhe.a2', 'Abe'); t := pg_temp.test_member('zzhe.t', 'Tess');
  o := pg_temp.test_member('zzhe.o', 'Oto'); o2 := pg_temp.test_member('zzhe.o2', 'Ola');
  inv := pg_temp.test_member('zzhe.inv', 'Ivo'); g := pg_temp.test_member('zzhe.g', 'Gus'); mb := pg_temp.test_member('zzhe.mb', 'Mae');
  ng := pg_temp.test_member('zzhe.ng', 'Ned'); jo := pg_temp.test_member('zzhe.jo', 'Jo');
  sinv := pg_temp.test_member('zzhe.sinv', 'Sid'); sreg := pg_temp.test_member('zzhe.sreg', 'Rex');
  oa := pg_temp.test_member('zzhe.oa', 'Oona'); ot := pg_temp.test_member('zzhe.ot', 'Otis');
  insert into public.business_members (business_id, profile_id, role) values (bz, a2, 'admin'), (bz, t, 'team');   -- as after accepted invites
  -- the office: made by Ada (an admin of the main page; that makes her its admin too), with its own admin and team
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.businesses (name, handle, parent_id) values ('Zzhe Office', 'zzheo' || substr(md5(random()::text), 1, 8), bz) returning id into bo;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.business_members (business_id, profile_id, role) values (bo, oa, 'admin'), (bo, ot, 'team');

  -- the three events, and the office's hidden one (made as the database owner: members can't make a hidden one yet)
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility)
  values (a, bz, 'Zzhe open night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', '1 Zzhe Street', 'Lima', 'public') returning id into ev_p;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility)
  values (a, bz, 'Zzhe members night', now() + interval '6 days', 'Pacific/Auckland', 'Bar', '2 Zzhe Street', 'Lima', 'members') returning id into ev_m;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, email_guests)
  values (a, bz, 'Zzhe private dinner', now() + interval '7 days', 'Pacific/Auckland', 'Bar', '3 Zzhe Street', 'Lima', 'hidden', true) returning id into ev_h;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (oa, bo, 'Zzhe office dinner', now() + interval '8 days', 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev_oh;
  -- readers and non-readers of the hidden dinner
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, inv, a, bz);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, g, 'going', 'public'), (ev_h, mb, 'maybe', 'anonymous'),
    (ev_h, ng, 'not_going', 'public');
  insert into public.event_organizers (event_id, profile_id, added_by) values (ev_h, o, a), (ev_h, o2, un);   -- o2: added by someone who isn't an admin
  -- an address on the guest list that belongs to a member who joined by another door (no recorded link)
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev_h, 'Jo Zzmember', 'zzhe.jo@example.test', a, bz);

  -- a hidden series: two nights (made by fill_series as 'members', then made hidden by the owner)
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city)
  values (bz, a, 'Zzhe Thursdays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 15, 'Lima') returning id into sr;
  select min(id::text)::uuid into n1 from public.events where series_id = sr and occurs_on = (select min(occurs_on) from public.events where series_id = sr);
  select min(id::text)::uuid into n2 from public.events where series_id = sr and occurs_on = (select max(occurs_on) from public.events where series_id = sr);
  if n1 is not null and n2 is not null and n1 <> n2 then ok := ok + 1; else problems := problems || 'the series made fewer than two nights'::text; end if;
  update public.events set visibility = 'hidden' where series_id = sr;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n1, sinv, a, bz);
  insert into public.series_regulars (series_id, profile_id) values (sr, sreg);

  -- an email guest of night 1 who joins through their own invite link: the join form (as a stranger, with the link's
  -- token), approval, the sign-in account and the profile form, as test_member does it
  em_g := 'zzhe.jg.' || substr(md5(random()::text), 1, 6) || '@example.test';
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (n1, 'Jill Zzmember', em_g, a, bz)
  returning id, link_token into gi, gtok;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, linkedin, host_interest, share_interest, topics, consent,
    consent_text, invited_by, heard_about, invite_code, src_card_code, src_tag, src_event, src_wire_sender, src_wire_promo,
    first_source, first_landing, referrer, utm, language, src_invite)
  values ('Jill', 'Zzmember', em_g, 'Lima', null, 'no', 'busy', '{}', true,
    'I’m happy for Familiar Strangers to keep these details to send me invites and news. I can ask to be removed at any time.',
    null, null, null, null, null, null, null, null, null, '/join.html', null, '{}', 'en', gtok);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  select id into jsid from public.signups where lower(email) = em_g;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  perform public.admin_signup_decide(array[jsid], 'approve');
  reset role;
  jg := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', jg, 'authenticated', 'authenticated', em_g, now(), now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now());
  update public.signups set welcome_sent_at = now() where id = jsid;
  perform set_config('request.jwt.claims', json_build_object('sub', jg, 'role', 'authenticated', 'email', em_g)::text, true);
  set local role authenticated;
  insert into public.profiles (id, handle, first_name, last_name, city, roles, company, linkedin, about, locale, interests,
    host_interest, share_interest, searchable, card_photo, auto_accept)
  values (jg, 'zzhe_jg_' || substr(md5(random()::text), 1, 6), 'Jill', 'Zzmember', 'Lima', 'Producer', null, null, '{}', 'en', '{}', 'no', 'busy', false, false, false);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- the recorded link the helper reads: the sign-up that recorded the invite, and the door kept with the member's id
  if (select p.joined_signup from public.profiles p where p.id = jg) = jsid
     and (select s.guest_invite_id from public.signups s where s.id = jsid) = gi
     and exists (select 1 from public.signup_doors d where d.member_id = jg and d.guest_invite_id = gi)
  then ok := ok + 1; else problems := problems || 'the joined email guest has no recorded link to their invite'::text; end if;

  -- 1. the helper, the rule, the setting
  if exists (select 1 from pg_proc where oid = to_regprocedure('private.can_see_event(uuid)') and prosecdef and provolatile = 's'
             and prorettype = 'boolean'::regtype and array_to_string(proconfig, ',') like 'search_path=%')
     and not has_function_privilege('anon', to_regprocedure('private.can_see_event(uuid)'), 'execute')
     and has_function_privilege('authenticated', to_regprocedure('private.can_see_event(uuid)'), 'execute')
  then ok := ok + 1; else problems := problems || 'private.can_see_event(uuid) missing, not a stable security definer, or callable by strangers'::text; end if;
  txt := pg_get_functiondef(to_regprocedure('private.can_see_event(uuid)'));
  if txt not like '%business_members%' and txt like '%is_business_staff%' and txt like '%is_business_admin%'
     and txt like '%event_organizer_holds%' and txt not like '%private.admins%' and txt like '%(select auth.uid())%'
  then ok := ok + 1; else problems := problems || 'can_see_event reads business_members or the app admins, or misses a helper'::text; end if;
  select qual into txt from pg_policies where schemaname = 'public' and tablename = 'events' and policyname = 'members read events';
  if txt like '%is_member()%' and txt like '%can_see_event(id)%' and txt like '%hidden%' then ok := ok + 1;
  else problems := problems || ('the members'' rule on events: ' || coalesce(txt, 'missing')); end if;
  if (select qual from pg_policies where schemaname = 'public' and tablename = 'events' and policyname = 'anyone reads public events') = '(visibility = ''public''::text)'
  then ok := ok + 1; else problems := problems || 'the strangers'' rule on events changed'::text; end if;
  if exists (select 1 from pg_attribute where attrelid = 'public.events'::regclass and attname = 'email_guests' and not attisdropped
             and atttypid = 'boolean'::regtype and not attnotnull and not atthasdef)
     and not has_column_privilege('anon', 'public.events', 'email_guests', 'SELECT')
     and not has_column_privilege('authenticated', 'public.events', 'email_guests', 'INSERT')
     and not has_column_privilege('authenticated', 'public.events', 'email_guests', 'UPDATE')
     and has_column_privilege('authenticated', 'public.events', 'email_guests', 'SELECT')
  then ok := ok + 1; else problems := problems || 'events.email_guests: missing, not a nullable boolean with no default, or its grants are wrong'::text; end if;
  -- a member reads it; a stranger can't
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    select count(*) into cnt from public.events where id = ev_p and email_guests is null;
    if cnt = 1 then ok := ok + 1; else problems := problems || 'a member doesn''t read email_guests'::text; end if;
  exception when others then problems := problems || ('a member reading email_guests: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    select count(*) into cnt from public.events where id = ev_p and email_guests is null;
    problems := problems || 'a stranger reads email_guests'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 2. who sees what: public, members and the hidden dinner
  for r in select * from (values
      ('business admin', a, true), ('second admin', a2, true), ('team member', t, true), ('organizer added by an admin', o, true),
      ('organizer who doesn''t hold their place', o2, false), ('invited member', inv, true), ('member going without an invite', g, true),
      ('member maybe without an invite', mb, true), ('member who said not going without an invite', ng, false),
      ('uninvited member', un, false), ('app admin', adm, false), ('office admin', oa, false), ('office team', ot, false),
      ('member whose address is on the guest list but who joined by another door', jo, false),
      ('series invitee (another night)', sinv, false), ('series regular', sreg, false), ('joined email guest of a night', jg, false)
    ) v(label, pid, sees_h) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) filter (where id in (ev_p, ev_m)), count(*) filter (where id = ev_h) into cnt, cnt2
    from public.events where id in (ev_p, ev_m, ev_h);
    reset role;
    if cnt = 2 and cnt2 = (case when r.sees_h then 1 else 0 end) then ok := ok + 1;
    else problems := problems || format('%s: read %s of public and members, %s of the hidden one (expected %s)', r.label, cnt, cnt2,
                                        case when r.sees_h then 1 else 0 end); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  -- a stranger: the public one only
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  select count(*) into cnt from public.events where id in (ev_p, ev_m, ev_h, ev_oh, n1, n2);
  select count(*) into cnt2 from public.events where id = ev_p;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if cnt = 1 and cnt2 = 1 then ok := ok + 1; else problems := problems || format('stranger: read %s events (only the public one expected)', cnt); end if;

  -- 3. an office's hidden event: its own admins and team, not the main business's
  for r in select * from (values ('office admin', oa, true), ('office team', ot, true), ('office maker (admin of both)', a, true),
      ('main business admin', a2, false), ('main business team', t, false), ('app admin', adm, false), ('uninvited member', un, false)) v(label, pid, sees) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.events where id = ev_oh;
    reset role;
    if cnt = (case when r.sees then 1 else 0 end) then ok := ok + 1;
    else problems := problems || format('office''s hidden event, %s: read %s', r.label, cnt); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);

  -- 4. a hidden series: an invite to one night (in the app, or as an email guest who joined) and a regular see every night
  for r in select * from (values ('invited to night 1', sinv, 2), ('regular', sreg, 2), ('email guest of night 1, joined', jg, 2),
      ('team member', t, 2), ('invited to the dinner only', inv, 0), ('uninvited member', un, 0), ('app admin', adm, 0)) v(label, pid, nights) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.events where id in (n1, n2);
    reset role;
    if cnt = r.nights then ok := ok + 1; else problems := problems || format('hidden series, %s: read %s of 2 nights (expected %s)', r.label, cnt, r.nights); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);

  -- 5. the helper answers the same way when asked directly (as a security-definer function would ask it)
  perform set_config('request.jwt.claims', json_build_object('sub', inv, 'role', 'authenticated')::text, true);
  if private.can_see_event(ev_h) and private.can_see_event(ev_p) and private.can_see_event(ev_m) and not private.can_see_event(n1) then ok := ok + 1;
  else problems := problems || 'can_see_event asked directly: wrong for the invited member'::text; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  if not private.can_see_event(ev_h) and private.can_see_event(ev_m) and not coalesce(private.can_see_event(gen_random_uuid()), false) then ok := ok + 1;
  else problems := problems || 'can_see_event asked directly: wrong for an uninvited member, or for no event'::text; end if;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  if private.can_see_event(ev_p) and not private.can_see_event(ev_m) and not private.can_see_event(ev_h) then ok := ok + 1;
  else problems := problems || 'can_see_event asked directly: wrong for a stranger'::text; end if;
  perform set_config('request.jwt.claims', '{}', true);

  -- 6. held shut: nobody signed in (or calling through the API) sets 'hidden', by insert or update; members and public
  -- writes go on as before. The database owner, with no sign-in, can (as above).
  bad := '';
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
    values (a, bz, 'Zzhe sneaky', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'hidden');
    bad := bad || ' insert hidden;';
  exception when insufficient_privilege then null; when others then bad := bad || ' insert hidden: ' || sqlerrm || ';'; end;
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
    values (a, bz, 'Zzhe ordinary', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_x;
    update public.events set visibility = 'public' where id = ev_x;
    get diagnostics cnt = row_count;
    update public.events set visibility = 'members' where id = ev_x;
    get diagnostics cnt2 = row_count;
    if ev_x is null or cnt <> 1 or cnt2 <> 1 then bad := bad || ' members/public writes changed nothing;'; end if;
  exception when others then bad := bad || ' members/public writes: ' || sqlerrm || ';'; end;
  begin
    update public.events set visibility = 'hidden' where id = ev_m;
    bad := bad || ' update to hidden;';
  exception when insufficient_privilege then null; when others then bad := bad || ' update to hidden: ' || sqlerrm || ';'; end;
  begin
    update public.events set title = 'Zzhe private dinner, again', visibility = 'hidden' where id = ev_h;   -- already hidden: an edit is fine
    get diagnostics cnt = row_count;
    if cnt <> 1 then bad := bad || ' an edit of a hidden event changed nothing;'; end if;
  exception when others then bad := bad || ' an edit of a hidden event: ' || sqlerrm || ';'; end;
  begin
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, visibility)
    values (bz, a, 'Zzhe hidden weekly', 'Pacific/Auckland', '19:00', current_date + 7, 'hidden');
    bad := bad || ' a hidden series;';
  exception when check_violation then null; when others then bad := bad || ' a hidden series: ' || sqlerrm || ';'; end;
  reset role;
  -- as a security-definer function runs it: the owner's role, a member's sign-in
  begin
    update public.events set visibility = 'hidden' where id = ev_m;
    bad := bad || ' update to hidden inside a function;';
  exception when insufficient_privilege then null; when others then bad := bad || ' update inside a function: ' || sqlerrm || ';'; end;
  -- the service role (an edge function)
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  begin
    update public.events set visibility = 'hidden' where id = ev_m;
    bad := bad || ' update to hidden as the service role;';
  exception when insufficient_privilege then null; when others then bad := bad || ' update as the service role: ' || sqlerrm || ';'; end;
  perform set_config('request.jwt.claims', '{}', true);
  if bad = '' then ok := ok + 1; else problems := problems || ('held shut:' || bad); end if;
  select visibility into st from public.events where id = ev_m;
  if st = 'members' then ok := ok + 1; else problems := problems || ('the members event became ' || coalesce(st, 'nothing')); end if;
  -- a hidden event must have a business; the owner can't make one without
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
    values (a, null, 'Zzhe no business', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'hidden');
    problems := problems || 'a hidden event with no business was saved'::text;
  exception when check_violation then ok := ok + 1; end;
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
    values (a, bz, 'Zzhe nonsense', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'secret');
    problems := problems || 'a visibility outside the three was saved'::text;
  exception when check_violation then ok := ok + 1; end;
  if not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'events'
                 and grantee in ('anon', 'authenticated') and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'))
  then ok := ok + 1; else problems := problems || 'events: truncate/references/trigger/maintain granted'::text; end if;
  perform set_config('request.jwt.claims', '{}', true);
