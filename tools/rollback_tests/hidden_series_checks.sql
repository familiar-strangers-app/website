-- Checks for the hidden_series migration (hidden events 05): a series can be hidden, its nights take its two settings,
-- and only its readers read it, its nights and its regulars' count, or become a regular.
-- The cast: Zzhv Main with its admin Ada and Tess on its team; Zzhv Other with its admin Xia and Yan on its team; Ivo,
-- invited to one night; Rex, a regular; Gus, going to one night; Oto, organizer of one night; Jill, an email guest who
-- joined through her invite; Una, a member nobody invited; an app admin.
-- pg_temp.zzhv(member, series) answers as that member (their claims, role authenticated): how many rows of the series
-- they read, the regulars' count they get, how many of its hidden and of its open nights they read, and whether they
-- can become a regular (tried for real, then undone). Every series is made, edited and ended by Ada as a member. As the
-- owner: invites, answers and past nights that set the scene, private.fill_series (cron's call), and reading results.
-- declare: a uuid; t uuid; x uuid; y uuid; inv uuid; reg uuid; g uuid; o uuid; jg uuid; un uuid; adm uuid; bz uuid; bx uuid; srm uuid; sra uuid; srb uuid; src uuid; srj uuid; sre uuid; srf uuid; n1 uuid; n2 uuid; n3 uuid; n4 uuid; n5 uuid; nl uuid; nl2 uuid; b1 uuid; b2 uuid; b4 uuid; p1 uuid; p2 uuid; p3 uuid; c_ann uuid; gi uuid; j jsonb; r record; cnt int; cnt2 int; txt text; st text; bad text; fp text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  create or replace function pg_temp.zzhv(p uuid, s uuid) returns text language plpgsql as $zz$
  declare nr int; nc int; nh int; no_ int; jn text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
    set local role authenticated;
    if current_user <> 'authenticated' or (select auth.uid()) is distinct from p then raise exception 'zzhv: not run as the member'; end if;
    select count(*) into nr from public.event_series where id = s;
    nc := public.series_regular_count(s);
    select count(*) filter (where visibility = 'hidden'), count(*) filter (where visibility <> 'hidden') into nh, no_ from public.events where series_id = s;
    begin
      insert into public.series_regulars (series_id, profile_id) values (s, p);
      raise exception 'undo' using errcode = 'ZZ001';
    exception when insufficient_privilege then jn := 'no'; when unique_violation then jn := 'already'; when sqlstate 'ZZ001' then jn := 'yes'; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return format('row %s regulars %s hidden %s open %s join %s', nr, nc, nh, no_, jn);
  end $zz$;
  -- how many rows there are of everything a message starts from or lands in
  create or replace function pg_temp.zzhv_sent() returns text language plpgsql as $zz$
  declare q int := 0;
  begin
    if to_regclass('net.http_request_queue') is not null and has_table_privilege('net.http_request_queue', 'select') then
      execute 'select count(*) from net.http_request_queue' into q;
    end if;
    return concat_ws(' ', (select count(*) from public.event_invites), (select count(*) from public.guest_invites), (select count(*) from public.notifications),
      (select count(*) from public.reminders_sent), (select count(*) from private.email_tries), (select count(*) from private.job_calls), q);
  end $zz$;

  -- people, made through the real doors
  a := pg_temp.test_member('zzhv.a', 'Ada', p_business => 'Zzhv Main');
  select business_id into bz from public.business_members where profile_id = a;
  x := pg_temp.test_member('zzhv.x', 'Xia', p_business => 'Zzhv Other');
  select business_id into bx from public.business_members where profile_id = x;
  t := pg_temp.test_member('zzhv.t', 'Tess'); y := pg_temp.test_member('zzhv.y', 'Yan'); inv := pg_temp.test_member('zzhv.inv', 'Ivo');
  reg := pg_temp.test_member('zzhv.reg', 'Rex'); g := pg_temp.test_member('zzhv.g', 'Gus'); o := pg_temp.test_member('zzhv.o', 'Oto');
  jg := pg_temp.test_member('zzhv.jg', 'Jill'); un := pg_temp.test_member('zzhv.un', 'Una');
  select a_.user_id into adm from private.admins a_ join public.profiles p on p.id = a_.user_id
    join private.admin_kind_can k on k.kind = a_.kind and k.can in ('signups', '*') order by a_.user_id limit 1;
  insert into public.business_members (business_id, profile_id, role) values (bz, t, 'team'), (bx, y, 'team');   -- as after accepted invites

  -- 1. the column, its grants, the check, the rules
  if exists (select 1 from pg_attribute where attrelid = 'public.event_series'::regclass and attname = 'email_guests' and not attisdropped
             and atttypid = 'boolean'::regtype and not attnotnull and not atthasdef)
     and has_column_privilege('authenticated', 'public.event_series', 'email_guests', 'SELECT') and has_column_privilege('authenticated', 'public.event_series', 'email_guests', 'INSERT')
     and has_column_privilege('authenticated', 'public.event_series', 'email_guests', 'UPDATE') and not has_column_privilege('anon', 'public.event_series', 'email_guests', 'SELECT')
     and not has_column_privilege('anon', 'public.event_series', 'title', 'SELECT')
  then ok := ok + 1; else problems := problems || 'event_series.email_guests: missing, not a nullable boolean with no default, or its grants are wrong'::text; end if;
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.event_series'::regclass and conname = 'event_series_visibility_check')
       ~ 'members.*public.*hidden' then ok := ok + 1; else problems := problems || 'event_series_visibility_check is missing or doesn''t allow hidden'::text; end if;
  if exists (select 1 from pg_proc where oid = 'private.can_see_series(uuid)'::regprocedure and prosecdef and provolatile = 's' and array_to_string(proconfig, ',') like 'search_path=%')
     and not has_function_privilege('anon', 'private.can_see_series(uuid)', 'execute')
     and (select qual from pg_policies where schemaname = 'public' and tablename = 'event_series' and policyname = 'members read series') like '%can_see_series(id)%'
     and (select with_check from pg_policies where schemaname = 'public' and tablename = 'series_regulars' and policyname = 'become a regular') like '%can_see_series(series_id)%'
  then ok := ok + 1; else problems := problems || 'can_see_series or the rules that ask it are not as they should be'::text; end if;

  -- 2. an admin, as a member, makes a hidden series in the app only and gets its id back; its nights take both settings
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  bad := '';
  begin
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, address, visibility, email_guests)
    values (bz, a, 'Zzhv Lanternfish', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 42, 'Lima', '5 Zzhv Street', 'hidden', false) returning id into srm;
  exception when others then bad := sqlstate || ' ' || sqlerrm; end;
  reset role;
  if srm is null then raise exception 'an admin couldn''t make a hidden series and read its id back: %', bad; end if;
  ok := ok + 1;
  select count(*), count(*) filter (where visibility = 'hidden' and email_guests is false and not detached) into cnt, cnt2 from public.events where series_id = srm;
  if cnt = 6 and cnt2 = 6 then ok := ok + 1; else problems := problems || format('a hidden series made %s nights, %s with its settings (6 expected)', cnt, cnt2); end if;
  select id into n1 from public.events where series_id = srm order by occurs_on limit 1;
  select id into n2 from public.events where series_id = srm order by occurs_on offset 1 limit 1;
  select id into n3 from public.events where series_id = srm order by occurs_on offset 2 limit 1;
  select id into n4 from public.events where series_id = srm order by occurs_on offset 3 limit 1;
  select id into n5 from public.events where series_id = srm order by occurs_on offset 4 limit 1;
  select id into nl from public.events where series_id = srm order by occurs_on offset 5 limit 1;
  -- nobody else makes or changes one; a value that isn't a level is refused
  bad := '';
  for r in select * from (values ('team member', t), ('another business''s admin', x), ('member', un)) v(label, pid) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, visibility) values (bz, r.pid, 'Zzhv sneaky', 'UTC', '19:00', current_date + 7, 'hidden');
      bad := bad || format(' %s made one;', r.label);
    exception when insufficient_privilege then null; end;
    update public.event_series set visibility = 'public', email_guests = true where id = srm; get diagnostics cnt = row_count;
    if cnt <> 0 then bad := bad || format(' %s changed one;', r.label); end if;
    reset role;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin update public.event_series set visibility = 'secret' where id = srm; bad := bad || ' a level that isn''t one was saved;'; exception when check_violation then null; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if bad = '' then ok := ok + 1; else problems := problems || ('who sets it:' || bad); end if;

  -- 3. Rex is invited, ticks the box himself, and his invite is then taken away, so only the tick is left; Ivo is
  -- invited to night one
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n1, reg, a, bz);
  perform set_config('request.jwt.claims', json_build_object('sub', reg, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.series_regulars (series_id, profile_id) values (srm, reg);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  delete from public.event_invites where event_id = n1 and profile_id = reg;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n1, inv, a, bz);
  -- cron makes a night after that: it has the settings, and no message starts
  delete from public.events where id = nl;
  fp := pg_temp.zzhv_sent();
  perform private.fill_series(srm);
  st := pg_temp.zzhv_sent();
  select id into nl2 from public.events e where e.series_id = srm and e.occurs_on = current_date + 42 and e.visibility = 'hidden' and e.email_guests is false;
  if nl2 is not null and nl2 <> nl then ok := ok + 1; else problems := problems || 'fill_series didn''t make the night again with the series'' settings'::text; end if;
  if st = fp then ok := ok + 1; else problems := problems || format('a night made by fill_series started a message: %s -> %s', fp, st); end if;
  -- the ticket's own cases, by the night's id: invited to night one, reads night five; a regular, the night made later
  for r in select * from (values ('invited to night one', inv, n5, 1), ('invited to night one, a later night', inv, nl2, 1), ('regular, a night made after they ticked', reg, nl2, 1),
      ('uninvited member, night one', un, n1, 0), ('uninvited member, night five', un, n5, 0), ('uninvited member, a later night', un, nl2, 0)) v(label, pid, ev, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.events where id = r.ev;
    st := coalesce(public.public_event(r.ev) ->> 'private', 'false');
    reset role;
    if cnt = r.n and st = (case when r.n = 1 then 'false' else 'true' end) then ok := ok + 1; else problems := problems || format('%s: reads %s, page private %s', r.label, cnt, st); end if;
  end loop;
  -- everyone, on the whole series
  for r in select * from (values ('admin', a, 'row 1 regulars 1 hidden 6 open 0 join yes'), ('team member', t, 'row 1 regulars 1 hidden 6 open 0 join yes'),
      ('invited to one night', inv, 'row 1 regulars 1 hidden 6 open 0 join yes'), ('regular', reg, 'row 1 regulars 1 hidden 6 open 0 join already'),
      ('uninvited member', un, 'row 0 regulars 0 hidden 0 open 0 join no'), ('another business''s admin', x, 'row 0 regulars 0 hidden 0 open 0 join no'),
      ('another business''s team', y, 'row 0 regulars 0 hidden 0 open 0 join no'), ('app admin', adm, 'row 0 regulars 0 hidden 0 open 0 join no')) v(label, pid, want) loop
    st := pg_temp.zzhv(r.pid, srm);
    if st = r.want then ok := ok + 1; else problems := problems || format('hidden series, %s: %s (expected %s)', r.label, st, r.want); end if;
  end loop;
  -- search finds its nights for a reader and not for anyone else
  for r in select * from (values ('invited', inv, true), ('uninvited member', un, false)) v(label, pid, finds) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    st := concat_ws(' ', public.find_events('Lanternfish')::text like '%' || srm || '%', public.search_v2('Lanternfish', 'events')::text like '%Zzhv Lanternfish%', public.search_all('Lanternfish')::text like '%Zzhv Lanternfish%');
    reset role;
    if st = (case when r.finds then 't t t' else 'f f f' end) then ok := ok + 1; else problems := problems || format('search, %s: %s', r.label, st); end if;
  end loop;

  -- 4. in the app only: a night refuses someone not on the app, and names them. On a series where an email link is
  -- enough they are invited; once they join through that invite they read the whole series
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.offline_contacts (name, email) values ('Ann Zzhv', 'zzhv.jg@example.test') returning id into c_ann;   -- Jill's own address: joining counts only by an invite sent to one of hers (hidden events 11)
  j := public.invite_people_to_event(n3, null, array[c_ann]);
  if j ->> 'guests' = '0' and j -> 'skipped' ->> 'app_only' = '1' and j -> 'left_out' = '["Ann Zzhv"]'::jsonb then ok := ok + 1;
  else problems := problems || ('a night in the app only: ' || j::text); end if;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility, email_guests)
  values (bz, a, 'Zzhv link series', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 21, 'Lima', 'hidden', true) returning id into srj;
  j := public.invite_people_to_event((select id from public.events where series_id = srj order by occurs_on limit 1), null, array[c_ann]);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if j ->> 'guests' = '1' and j -> 'skipped' ->> 'app_only' = '0' then ok := ok + 1; else problems := problems || ('a night where a link is enough: ' || j::text); end if;
  st := pg_temp.zzhv(jg, srj);
  -- the recorded link, as the join form writes it from the invite's token (hidden_events_helper walks that whole door)
  select gi_.id into gi from public.guest_invites gi_ join public.events e on e.id = gi_.event_id where e.series_id = srj;
  update public.signups set guest_invite_id = gi where id = (select joined_signup from public.profiles where id = jg);
  txt := pg_temp.zzhv(jg, srj);
  if st = 'row 0 regulars 0 hidden 0 open 0 join no' and txt = 'row 1 regulars 0 hidden 3 open 0 join yes' then ok := ok + 1;
  else problems := problems || format('an email guest who joined: before %s, after %s', st, txt); end if;

  -- 5. (a) a hidden series with one night opened to all members on its own: that night only
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility, email_guests)
  values (bz, a, 'Zzhv one open night', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 28, 'Lima', 'hidden', null) returning id into sra;
  select id into n2 from public.events where series_id = sra order by occurs_on limit 1;
  update public.events set visibility = 'members', detached = true where id = n2; get diagnostics cnt = row_count;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n2, un, 'going', 'public');   -- going to the open night, uninvited
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) select id, inv, a, bz from public.events where series_id = sra order by occurs_on offset 1 limit 1;
  insert into public.rsvps (event_id, profile_id, status, visibility) select id, g, 'going', 'public' from public.events where series_id = sra order by occurs_on offset 2 limit 1;
  insert into public.event_organizers (event_id, profile_id, added_by) select id, o, a from public.events where series_id = sra order by occurs_on offset 3 limit 1;
  if cnt = 1 then ok := ok + 1; else problems := problems || 'an admin couldn''t open one night of a hidden series'::text; end if;
  for r in select * from (values ('another uninvited member', y, 'row 0 regulars 0 hidden 0 open 1 join no'), ('going to the open night, uninvited', un, 'row 0 regulars 0 hidden 0 open 1 join no'),
      ('going to one hidden night', g, 'row 0 regulars 0 hidden 1 open 1 join no'), ('organizer of one hidden night', o, 'row 0 regulars 0 hidden 1 open 1 join no'),
      ('invited to a night', inv, 'row 1 regulars 0 hidden 3 open 1 join yes')) v(label, pid, want) loop
    st := pg_temp.zzhv(r.pid, sra);
    if st = r.want then ok := ok + 1; else problems := problems || format('one open night, %s: %s (expected %s)', r.label, st, r.want); end if;
  end loop;
  -- (c) a hidden series with no nights yet
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, city, visibility)
  values (bz, a, 'Zzhv later on', 'Pacific/Auckland', '19:00', current_date + 100, 'Lima', 'hidden') returning id into src;
  reset role;
  if not exists (select 1 from public.events where series_id = src) and pg_temp.zzhv(un, src) = 'row 0 regulars 0 hidden 0 open 0 join no'
     and pg_temp.zzhv(a, src) = 'row 1 regulars 0 hidden 0 open 0 join yes' then ok := ok + 1;
  else problems := problems || format('a hidden series with no nights: member %s; admin %s', pg_temp.zzhv(un, src), pg_temp.zzhv(a, src)); end if;

  -- 6. (b) an open series, made as today's form makes it, with a past night, a night edited on its own, Rex a regular,
  -- Gus going to one night and Ivo invited to it; then closed as the form will close it
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhv closing', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 28, 'Lima', 'members') returning id into srb;
  select id into b1 from public.events where series_id = srb order by occurs_on limit 1;
  select id into b2 from public.events where series_id = srb order by occurs_on offset 1 limit 1;
  update public.events set title = 'Zzhv closing, special', detached = true where id = b2;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone, city, visibility)
  values (a, bz, srb, current_date - 7, 'Zzhv closing', now() - interval '7 days', 'Pacific/Auckland', 'Lima', 'members') returning id into p1;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (b1, inv, a, bz);
  perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (b1, g, 'going', 'public');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', reg, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.series_regulars (series_id, profile_id) values (srb, reg);
  reset role;
  st := pg_temp.zzhv(un, srb);
  if st = 'row 1 regulars 1 hidden 0 open 5 join yes' then ok := ok + 1; else problems := problems || ('an open series, any member: ' || st); end if;
  fp := pg_temp.zzhv_sent();
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.event_series set visibility = 'hidden', email_guests = false where id = srb;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  select string_agg(concat_ws(' ', e.occurs_on - current_date, e.visibility, coalesce(e.email_guests::text, 'unset')), ', ' order by e.occurs_on) into txt from public.events e where e.series_id = srb;
  if txt = '-7 members unset, 7 hidden false, 14 members unset, 21 hidden false, 28 hidden false' and exists (select 1 from public.events where id = b1)
     and exists (select 1 from public.events where id = b2 and title = 'Zzhv closing, special') and pg_temp.zzhv_sent() = fp
  then ok := ok + 1; else problems := problems || ('closing a series: ' || coalesce(txt, 'no nights')); end if;
  for r in select * from (values ('uninvited member', un, 'row 0 regulars 0 hidden 0 open 2 join no'), ('going to one night', g, 'row 0 regulars 0 hidden 1 open 2 join no'),
      ('a regular from before', reg, 'row 1 regulars 1 hidden 3 open 2 join already'), ('invited to a night', inv, 'row 1 regulars 1 hidden 3 open 2 join yes')) v(label, pid, want) loop
    st := pg_temp.zzhv(r.pid, srb);
    if st = r.want then ok := ok + 1; else problems := problems || format('a closed series, %s: %s (expected %s)', r.label, st, r.want); end if;
  end loop;

  -- 7. the second setting changes alone, then the series is opened up. Two past nights from while it was hidden, and
  -- the last night edited on its own while hidden, keep what they have
  insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone, city, visibility, email_guests)
  values (a, bz, srb, current_date - 14, 'Zzhv closing', now() - interval '14 days', 'Pacific/Auckland', 'Lima', 'hidden', false) returning id into p2;
  insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone, city, visibility, email_guests)
  values (a, bz, srb, current_date - 21, 'Zzhv closing', now() - interval '21 days', 'Pacific/Auckland', 'Lima', 'hidden', false) returning id into p3;
  select id into b4 from public.events where series_id = srb and occurs_on = current_date + 28;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.events set title = 'Zzhv closing, last', detached = true where id = b4;
  update public.event_series set email_guests = true where id = srb;
  reset role;
  select string_agg(concat_ws(' ', e.occurs_on - current_date, e.visibility, coalesce(e.email_guests::text, 'unset')), ', ' order by e.occurs_on) into txt from public.events e where e.series_id = srb;
  if txt = '-21 hidden false, -14 hidden false, -7 members unset, 7 hidden true, 14 members unset, 21 hidden true, 28 hidden false' then ok := ok + 1;
  else problems := problems || ('changing the second setting: ' || coalesce(txt, 'no nights')); end if;
  set local role authenticated;
  update public.event_series set visibility = 'public', email_guests = null where id = srb;
  reset role;
  select string_agg(concat_ws(' ', e.occurs_on - current_date, e.visibility, coalesce(e.email_guests::text, 'unset')), ', ' order by e.occurs_on) into txt from public.events e where e.series_id = srb;
  if txt = '-21 hidden false, -14 hidden false, -7 members unset, 7 public unset, 14 members unset, 21 public unset, 28 hidden false' then ok := ok + 1;
  else problems := problems || ('opening a series up: ' || coalesce(txt, 'no nights')); end if;
  st := pg_temp.zzhv(un, srb);
  if st = 'row 1 regulars 1 hidden 0 open 4 join yes' then ok := ok + 1; else problems := problems || ('an opened series, any member: ' || st); end if;
  -- a past hidden night of it still takes the night form's save, and a cancel
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  bad := '';
  begin
    update public.events set title = 'Zzhv edited', visibility = 'hidden', email_guests = false, detached = true where id = p2; get diagnostics cnt = row_count;
    update public.events set cancelled = true where id = p3; get diagnostics cnt2 = row_count;
  exception when others then bad := sqlerrm; end;
  reset role;
  if bad = '' and cnt = 1 and cnt2 = 1 then ok := ok + 1; else problems := problems || format('a past hidden night of an opened series: edited %s, cancelled %s %s', cnt, cnt2, bad); end if;

  -- 8. cancelling one night; then ending a hidden series and an open one set up the same way
  -- (begun three days ago, since a series can't end before it starts)
  set local role authenticated;
  update public.events set cancelled = true where id = n4; get diagnostics cnt = row_count;
  reset role;
  if cnt = 1 and (select cancelled and visibility = 'hidden' from public.events where id = n4) and pg_temp.zzhv(reg, srm) = 'row 1 regulars 1 hidden 6 open 0 join already'
     and pg_temp.zzhv(un, srm) = 'row 0 regulars 0 hidden 0 open 0 join no' then ok := ok + 1; else problems := problems || 'cancelling a night of a hidden series'::text; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhv ending', 'Pacific/Auckland', '19:00', current_date - 3, current_date + 25, 'Lima', 'hidden') returning id into sre;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhv ending', 'Pacific/Auckland', '19:00', current_date - 3, current_date + 25, 'Lima', 'members') returning id into srf;
  update public.events set detached = true where series_id in (sre, srf) and occurs_on = current_date + 25;
  reset role;
  insert into public.rsvps (event_id, profile_id, status, visibility) select id, g, 'going', 'public' from public.events where series_id in (sre, srf) and occurs_on = current_date + 4;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) select id, inv, a, bz from public.events where series_id in (sre, srf) and occurs_on = current_date + 11;
  set local role authenticated;
  update public.event_series set ends_on = current_date where id in (sre, srf); get diagnostics cnt = row_count;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  select string_agg(concat_ws(' ', e.occurs_on - current_date, e.cancelled), ', ' order by e.occurs_on) into txt from public.events e where e.series_id = sre;
  select string_agg(concat_ws(' ', e.occurs_on - current_date, e.cancelled), ', ' order by e.occurs_on) into st from public.events e where e.series_id = srf;
  if cnt = 2 and txt = st and txt = '4 t, 11 t, 25 t' and not exists (select 1 from public.events where series_id = sre and visibility <> 'hidden') then ok := ok + 1;
  else problems := problems || format('ending: the hidden series %s; the open one %s', txt, st); end if;
  st := pg_temp.zzhv(un, sre);
  if st = 'row 0 regulars 0 hidden 0 open 0 join no' then ok := ok + 1; else problems := problems || ('an ended hidden series, uninvited member: ' || st); end if;

  -- 9. the day-before reminder of a night: the regular, not the invited who hasn't answered, nor anyone else
  update public.events set starts_at = now() + interval '23 hours' where id = n5;
  if not private.may_send(reg, null, null, null, 'reminders', 'email') then
    skipped := skipped || 'the day-before reminder: the one check sends no reminder to these test members here'::text;
  else
    select string_agg(case c.profile_id when reg then 'reg' else 'other' end, ' ') into txt from private.reminders_claim(null) c where c.event_id = n5;
    if txt = 'reg' then ok := ok + 1; else problems := problems || ('the reminder: ' || coalesce(txt, 'nobody')); end if;
  end if;

  -- 10. the checks above can fail: with the helper as it was before this migration, an uninvited member becomes a
  -- regular in each of the three cases. Put back by the undo
  txt := '';
  begin
    create or replace function private.can_see_series(s uuid) returns boolean
    language sql stable security definer set search_path to '' as $zz$
      select not exists (select 1 from public.events n where n.series_id = s and n.visibility = 'hidden')
          or exists (select 1 from public.events n where n.series_id = s and private.can_see_event(n.id));
    $zz$;
    update public.event_series set visibility = 'hidden' where id = srb;
    txt := concat_ws('; ', pg_temp.zzhv(y, sra), pg_temp.zzhv(y, srb), pg_temp.zzhv(y, src));
    raise exception 'undo' using errcode = 'ZZ001';
  exception when sqlstate 'ZZ001' then null; end;
  if txt like '%join yes;%join yes;%join yes' and pg_temp.zzhv(y, sra) = 'row 0 regulars 0 hidden 0 open 1 join no' then ok := ok + 1;
  else problems := problems || format('the old helper: %s; back again: %s', txt, pg_temp.zzhv(y, sra)); end if;
  perform set_config('request.jwt.claims', '{}', true);
