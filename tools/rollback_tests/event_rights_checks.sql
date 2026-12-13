-- Checks for the event_rights migration (tickets 14 and 15, review fixes B 8 and B 9): only a series' own business adds
-- its nights; a removed or demoted host loses the business's events; the business can hand an event on.
-- People: Ada (admin of Zzer Records), Hal (made an admin there, hosts its events and a weekly series, then removed),
-- Dan (an admin there who hosts a night, then demoted), Ben (a second admin), Tia (on the team as 'team', an organizer
-- Hal added), Oli (an organizer Hal added, not on the team), Pam (a member Oli added as organizer; also a plain member
-- for the "can't"s), Gus (a guest with an anonymous RSVP), Xia (admin of another business), Quinn (hosts a personal
-- event, no business). Every check catches its own error, so run without the migration it lists what fails. A "can't"
-- that the old rules already refused by a row rule (also code 42501) is told apart by its message: the new refusals
-- are by column ("permission denied for table events"), the old ones by row ("violates row-level security").
-- declare: a uuid; hh uuid; d uuid; bn uuid; ti uuid; o uuid; pm uuid; g uuid; x uuid; qn uuid; bz uuid; bx uuid; sr uuid; ev_h uuid; ev_d uuid; ev_p uuid; ev_x uuid; ev_a uuid; night uuid; nights uuid[]; cl_a text; cl_h text; cl_d text; cl_b text; cl_t text; cl_o text; cl_p text; cl_g text; cl_x text; cl_q text; cnt int; j jsonb; nh text; pre_h uuid; pre_o uuid; pre_ev uuid; pre_b uuid; bad text; cl_rm text;
-- before:
  -- an organizer row from before the migration: Pre hosts an event at his business and added Pro as organizer. Written
  -- with Pre signed in, so on a database that already has the migration (the suite) the trigger credits him as it would
  -- in the app; without it, the migration's backfill must.
  pre_h := pg_temp.test_member('zzer.pre', 'Pre', p_business => 'Zzer Before');
  pre_o := pg_temp.test_member('zzer.pro', 'Pro');
  select business_id into pre_b from public.business_members where profile_id = pre_h;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.events (host_id, business_id, title, starts_at, timezone, city)
  values (pre_h, pre_b, 'Zzer before night', now() + interval '9 days', 'Pacific/Auckland', 'Lima') returning id into pre_ev;
  perform set_config('request.jwt.claims', json_build_object('sub', pre_h, 'role', 'authenticated')::text, true);
  insert into public.event_organizers (event_id, profile_id) values (pre_ev, pre_o);
  perform set_config('request.jwt.claims', '{}', true);
-- end before

  a := pg_temp.test_member('zzer.ada', 'Ada', p_business => 'Zzer Records');
  hh := pg_temp.test_member('zzer.hal', 'Hal');
  d := pg_temp.test_member('zzer.dan', 'Dan');
  bn := pg_temp.test_member('zzer.ben', 'Ben');
  ti := pg_temp.test_member('zzer.tia', 'Tia');
  o := pg_temp.test_member('zzer.oli', 'Oli');
  pm := pg_temp.test_member('zzer.pam', 'Pam');
  g := pg_temp.test_member('zzer.gus', 'Gus');
  x := pg_temp.test_member('zzer.xia', 'Xia', p_business => 'Zzer Other');
  qn := pg_temp.test_member('zzer.qin', 'Quinn');
  select business_id into bz from public.business_members where profile_id = a;
  select business_id into bx from public.business_members where profile_id = x;
  cl_a := json_build_object('sub', a, 'role', 'authenticated')::text; cl_h := json_build_object('sub', hh, 'role', 'authenticated')::text;
  cl_d := json_build_object('sub', d, 'role', 'authenticated')::text; cl_b := json_build_object('sub', bn, 'role', 'authenticated')::text;
  cl_t := json_build_object('sub', ti, 'role', 'authenticated')::text; cl_o := json_build_object('sub', o, 'role', 'authenticated')::text;
  cl_p := json_build_object('sub', pm, 'role', 'authenticated')::text; cl_g := json_build_object('sub', g, 'role', 'authenticated')::text;
  cl_x := json_build_object('sub', x, 'role', 'authenticated')::text; cl_q := json_build_object('sub', qn, 'role', 'authenticated')::text;
  -- the team as it would be after accepted invites (setup, by nobody signed in)
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.business_members (business_id, profile_id, role) values (bz, hh, 'admin'), (bz, d, 'admin'), (bz, bn, 'admin'), (bz, ti, 'team');
  -- a personal event from before businesses (members can't post these any more; made by nobody signed in)
  insert into public.events (host_id, title, starts_at, timezone, city) values (qn, 'Zzer Quinn night', now() + interval '8 days', 'Pacific/Auckland', 'Lima')
  returning id into ev_p;

  -- 0. the pre-migration organizer row is kept and counted as added by the event's host
  begin
    if exists (select 1 from public.event_organizers where event_id = pre_ev and profile_id = pre_o and added_by = pre_h)
    then ok := ok + 1; else problems := problems || 'an organizer row from before isn''t kept as added by the host'::text; end if;
  exception when others then problems := problems || ('old organizer row: ' || sqlerrm); end;

  -- 1. grants on events: inserts by column; no id, created_at, series_id, occurs_on, detached or cancelled
  begin
    bad := '';
    if has_table_privilege('authenticated', 'public.events', 'INSERT') then bad := bad || ' table-wide insert'; end if;
    select string_agg(c, ' ') into nh from unnest(array['host_id', 'business_id', 'title', 'description', 'starts_at', 'ends_at', 'timezone', 'venue',
      'address', 'city', 'capacity', 'visibility', 'links', 'cover_path', 'poster_path', 'partners', 'look', 'poster_line', 'venue_business_id',
      'lat', 'lng']) c where not has_column_privilege('authenticated', 'public.events', c, 'INSERT');
    if nh is not null then bad := bad || ' missing insert: ' || nh; end if;
    select string_agg(c, ' ') into nh from unnest(array['id', 'created_at', 'series_id', 'occurs_on', 'detached', 'cancelled']) c
      where has_column_privilege('authenticated', 'public.events', c, 'INSERT') or has_column_privilege('anon', 'public.events', c, 'INSERT');
    if nh is not null then bad := bad || ' may insert: ' || nh; end if;
    if has_column_privilege('authenticated', 'public.events', 'id', 'UPDATE') or has_column_privilege('authenticated', 'public.events', 'series_id', 'UPDATE')
       or has_column_privilege('authenticated', 'public.events', 'host_id', 'UPDATE') or has_column_privilege('authenticated', 'public.events', 'business_id', 'UPDATE')
    then bad := bad || ' may update id, series, host or business'; end if;
    if exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name in ('events', 'event_organizers', 'event_handovers')
               and grantee in ('anon', 'authenticated') and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'))
    then bad := bad || ' truncate/references/trigger/maintain'; end if;
    if bad = '' then ok := ok + 1; else problems := problems || ('events grants:' || bad); end if;
  exception when others then problems := problems || ('events grants: ' || sqlerrm); end;

  -- 2. the series' own team: Hal (admin) starts a weekly series the way the app does; its nights are made
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    insert into public.event_series (business_id, host_id, title, description, venue, address, city, venue_business_id, lat, lng, links, visibility,
      capacity, timezone, start_time, duration_minutes, every_weeks, starts_on, ends_on, look, poster_line)
    values (bz, hh, 'Zzer Thursdays', null, 'Bar', '3 Zzer Street', 'Lima', null, null, null, '[]', 'members', null, 'Pacific/Auckland', '19:00', 180, 1,
      current_date + 3, null, '{}', null) returning id into sr;
    reset role;
    select array_agg(id order by occurs_on) into nights from public.events where series_id = sr;
    night := nights[1];
    if cardinality(nights) >= 7 and (select bool_and(host_id = hh and business_id = bz) from public.events where series_id = sr)
    then ok := ok + 1; else problems := problems || ('series nights: ' || coalesce(cardinality(nights), 0)); end if;
  exception when others then problems := problems || ('starting a series: ' || sqlerrm); end;
  reset role;

  -- 3. "can't": another business's admin plants a night in the series (the hole, B 8)
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone)
    values (x, bx, sr, current_date + 80, 'Zzer planted', now() + interval '80 days', 'Pacific/Auckland');
    problems := problems || 'another business''s admin planted a night in a series'::text;
  exception when insufficient_privilege then
      if sqlerrm like 'permission denied%' then ok := ok + 1; else problems := problems || ('refused by a row rule, not by column: ' || sqlerrm); end if;
    when others then problems := problems || ('planting (other admin): ' || sqlerrm); end;
  reset role;
  begin   -- and a night already due, which fill_series would then never make
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone, detached)
    values (x, bx, sr, current_date + 10, 'Zzer planted', now() + interval '10 days', 'Pacific/Auckland', true);
    problems := problems || 'another business''s admin planted a detached night'::text;
  exception when insufficient_privilege then
      if sqlerrm like 'permission denied%' then ok := ok + 1; else problems := problems || ('refused by a row rule, not by column: ' || sqlerrm); end if;
    when others then problems := problems || ('planting detached: ' || sqlerrm); end;
  reset role;
  -- "can't": a plain member does the same
  begin
    perform set_config('request.jwt.claims', cl_p, true); set local role authenticated;
    insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone)
    values (pm, bz, sr, current_date + 81, 'Zzer planted', now() + interval '81 days', 'Pacific/Auckland');
    problems := problems || 'a plain member planted a night in a series'::text;
  exception when insufficient_privilege then
      if sqlerrm like 'permission denied%' then ok := ok + 1; else problems := problems || ('refused by a row rule, not by column: ' || sqlerrm); end if;
    when others then problems := problems || ('planting (member): ' || sqlerrm); end;
  reset role;
  -- "can't": an event chooses its own id or date stamp
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    insert into public.events (id, host_id, business_id, title, starts_at, timezone) values (gen_random_uuid(), x, bx, 'Zzer own id', now() + interval '5 days', 'Pacific/Auckland');
    problems := problems || 'a member chose an event''s id'::text;
  exception when insufficient_privilege then
      if sqlerrm like 'permission denied%' then ok := ok + 1; else problems := problems || ('refused by a row rule, not by column: ' || sqlerrm); end if;
    when others then problems := problems || ('own id: ' || sqlerrm); end;
  reset role;
  -- another business's admin posts its own event, then "can't" move it into the series or change its id. The two
  -- "can't"s are guards: the old column grants on update already refused both (they pass before the migration too).
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    insert into public.events (host_id, business_id, title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility, links,
      venue_business_id, lat, lng, look, poster_line)
    values (x, bx, 'Zzer Xia night', null, now() + interval '12 days', null, 'Pacific/Auckland', 'Club', '9 Zzer Road', 'Lima', null, 'members', '[]',
      null, null, null, '{}', null) returning id into ev_x;
    reset role;
    if ev_x is not null then ok := ok + 1; else problems := problems || 'another business can''t post its own event'::text; end if;
  exception when others then problems := problems || ('posting own event (other business): ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    update public.events set series_id = sr where id = ev_x;
    problems := problems || 'an event was moved into another business''s series'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('moving into a series: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    update public.events set id = gen_random_uuid() where id = ev_x;
    problems := problems || 'a member changed an event''s id'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('changing id: ' || sqlerrm); end;
  reset role;
  if not exists (select 1 from public.events where title = 'Zzer planted') and (select count(*) from public.events where series_id = sr) = cardinality(nights)
  then ok := ok + 1; else problems := problems || 'a planted night is in the series'::text; end if;

  -- 4. the series' own team still edits a night, edits the series (nights follow) and ends it
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.events set title = 'Zzer special', detached = true where id = night;
    get diagnostics cnt = row_count;
    update public.event_series set title = 'Zzer Thursdays two', address = '4 Zzer Street' where id = sr;
    reset role;
    if cnt = 1 and (select title from public.events where id = night) = 'Zzer special'
       and (select bool_and(title = 'Zzer Thursdays two' and address = '4 Zzer Street') from public.events where series_id = sr and not detached)
       and (select count(*) from public.events where series_id = sr) = cardinality(nights)
    then ok := ok + 1; else problems := problems || 'the series'' own admin couldn''t edit a night or the series'::text; end if;
    -- a series edit remakes the nights nobody has RSVPed to (as it always has): these are the nights from here on
    select array_agg(id order by occurs_on) into nights from public.events where series_id = sr;
  exception when others then problems := problems || ('series team edits: ' || sqlerrm); end;
  reset role;

  -- 5. the app's own one-off post, as a business admin (every column the app sends), and its picture update
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility, links, venue_business_id,
      lat, lng, look, poster_line, host_id, business_id)
    values ('Zzer Hal night', 'Bring a friend', now() + interval '6 days', now() + interval '6 days 3 hours', 'Pacific/Auckland', 'Bar', '1 Zzer Street',
      'Lima', 40, 'public', '[]', null, -12.05, -77.04, '{}', null, hh, bz) returning id into ev_h;
    update public.events set poster_path = 'e/' || ev_h || '/poster.jpg', partners = '[]' where id = ev_h;
    reset role;
    perform set_config('request.jwt.claims', cl_d, true); set local role authenticated;
    insert into public.events (title, starts_at, timezone, host_id, business_id) values ('Zzer Dan night', now() + interval '7 days', 'Pacific/Auckland', d, bz)
    returning id into ev_d;
    reset role;
    if ev_h is not null and ev_d is not null then ok := ok + 1; else problems := problems || 'the app''s event post failed'::text; end if;
  exception when others then problems := problems || ('the app''s event post: ' || sqlerrm); end;
  reset role;

  -- organizers, the app's way: Hal adds Oli (not on the team) and Tia (on the team); Oli adds Pam
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    insert into public.event_organizers (event_id, profile_id) values (ev_h, o);
    insert into public.event_organizers (event_id, profile_id) values (ev_h, ti);
    reset role;
    perform set_config('request.jwt.claims', cl_o, true); set local role authenticated;
    insert into public.event_organizers (event_id, profile_id) values (ev_h, pm);
    reset role;
    ok := ok + 1;
  exception when others then problems := problems || ('adding organizers: ' || sqlerrm); end;
  reset role;
  begin
    if (select added_by from public.event_organizers where event_id = ev_h and profile_id = o) = hh
       and (select added_by from public.event_organizers where event_id = ev_h and profile_id = pm) = o
       and (select added_at from public.event_organizers where event_id = ev_h and profile_id = pm) is not null
    then ok := ok + 1; else problems := problems || 'an organizer row doesn''t say who added them'::text; end if;
  exception when others then problems := problems || ('who added an organizer: ' || sqlerrm); end;
  begin   -- "can't": an organizer row in someone else's name
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    insert into public.event_organizers (event_id, profile_id, added_by) values (ev_h, g, a);
    reset role;
    if (select added_by from public.event_organizers where event_id = ev_h and profile_id = g) = hh then ok := ok + 1;
    else problems := problems || 'an organizer row was put in someone else''s name'::text; end if;
    delete from public.event_organizers where event_id = ev_h and profile_id = g;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('organizer in another name: ' || sqlerrm); end;
  reset role;
  -- Gus RSVPs anonymously, and met Ada there
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, g, 'going', 'anonymous');
  insert into public.met_at (owner, member_id, event_id) values (g, a, ev_h);
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.event_organizers (event_id, profile_id) values (ev_p, o);   -- Oli also organizes Quinn's personal event

  -- 6. today's rights, while Hal is an admin: host and organizers all run the event
  begin
    nh := '';
    foreach cnt in array array[1, 2, 3, 4] loop
      perform set_config('request.jwt.claims', (array[cl_h, cl_o, cl_t, cl_p])[cnt], true);
      nh := nh || case when private.can_manage_event(ev_h) then 't' else 'f' end;
    end loop;
    perform set_config('request.jwt.claims', cl_q, true); nh := nh || case when private.can_manage_event(ev_p) then 't' else 'f' end;
    perform set_config('request.jwt.claims', cl_o, true); nh := nh || case when private.can_manage_event(ev_p) then 't' else 'f' end;
    if nh = 'tttttt' then ok := ok + 1; else problems := problems || ('rights before removal (Hal Oli Tia Pam Quinn Oli-personal): ' || nh); end if;
  exception when others then problems := problems || ('rights before removal: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);

  -- Ada takes Hal off the team, and demotes Dan
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    perform public.team_remove(bz, hh);
    update public.business_members set role = 'team' where business_id = bz and profile_id = d;
    reset role;
  exception when others then problems := problems || ('removing Hal: ' || sqlerrm); end;
  reset role;

  -- 7. "can't" (removed host): edit, delete, check in, see the anonymous RSVP, change pictures, edit or end the series
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    update public.events set title = 'Zzer taken' where id = ev_h;
    get diagnostics cnt = row_count;
    reset role;
    if cnt = 0 then ok := ok + 1; else problems := problems || 'a removed host edited the business''s event'::text; end if;
  exception when others then problems := problems || ('removed host edit: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    begin   -- since ticket 30 no member deletes an event through the API: refused counts as nothing deleted
      delete from public.events where id = ev_h;
      get diagnostics cnt = row_count;
    exception when insufficient_privilege then cnt := 0; end;
    reset role;
    if cnt = 0 and exists (select 1 from public.events where id = ev_h) then ok := ok + 1; else problems := problems || 'a removed host deleted the business''s event'::text; end if;
  exception when others then problems := problems || ('removed host delete: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    perform public.check_in(ev_h, g);
    reset role;
    problems := problems || 'a removed host checked a guest in'::text;
  exception when others then
    if sqlerrm like '%not the host%' then ok := ok + 1; else problems := problems || ('removed host check-in: ' || sqlerrm); end if;
  end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    select count(*) into cnt from public.rsvps where event_id = ev_h and profile_id = g;
    j := public.public_event(ev_h);
    reset role;
    if cnt = 0 and j ->> 'address' is null then ok := ok + 1; else problems := problems || 'a removed host sees the anonymous RSVP or the address'::text; end if;
  exception when others then problems := problems || ('removed host RSVPs: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    nh := case when private.can_write_media('e/' || ev_h || '/x.jpg') then 't' else 'f' end || case when private.can_write_media('s/' || sr || '/x.jpg') then 't' else 'f' end;
    update public.event_series set title = 'Zzer taken' where id = sr;
    get diagnostics cnt = row_count;
    nh := nh || cnt;
    begin   -- since ticket 30 no member deletes a series through the API: refused counts as nothing deleted
      delete from public.event_series where id = sr;
      get diagnostics cnt = row_count;
    exception when insufficient_privilege then cnt := 0; end;
    nh := nh || cnt;
    reset role;
    if nh = 'ff00' then ok := ok + 1; else problems := problems || ('a removed host still writes pictures or the series (e s edit end): ' || nh); end if;
  exception when others then problems := problems || ('removed host series: ' || sqlerrm); end;
  reset role;
  begin   -- and can't hand control on through a new organizer
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    insert into public.event_organizers (event_id, profile_id) values (ev_h, g);
    problems := problems || 'a removed host added an organizer'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('removed host adds organizer: ' || sqlerrm); end;
  reset role;

  -- 8. "can't" (demoted host): Dan edits his night
  begin
    perform set_config('request.jwt.claims', cl_d, true); set local role authenticated;
    update public.events set title = 'Zzer taken' where id = ev_d;
    get diagnostics cnt = row_count;
    reset role;
    if cnt = 0 and not private.can_manage_event(ev_d) then ok := ok + 1;
    else problems := problems || 'a demoted host still runs the business''s event'::text; end if;
  exception when others then problems := problems || ('demoted host: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 9. organizers the former host added lose their rights, unless on the team; the business and personal events keep theirs
  begin
    nh := '';
    foreach cnt in array array[1, 2, 3, 4, 5] loop
      perform set_config('request.jwt.claims', (array[cl_o, cl_p, cl_t, cl_a, cl_b])[cnt], true);
      nh := nh || case when private.can_manage_event(ev_h) then 't' else 'f' end;
    end loop;
    perform set_config('request.jwt.claims', cl_q, true); nh := nh || case when private.can_manage_event(ev_p) then 't' else 'f' end;
    perform set_config('request.jwt.claims', cl_o, true); nh := nh || case when private.can_manage_event(ev_p) then 't' else 'f' end;
    perform set_config('request.jwt.claims', cl_p, true); nh := nh || case when private.can_manage_event(ev_p) then 't' else 'f' end;
    if nh = 'fftttttf' then ok := ok + 1;
    else problems := problems || ('rights after removal (Oli Pam Tia Ada Ben | Quinn Oli Pam on the personal event): ' || nh); end if;
  exception when others then problems := problems || ('rights after removal: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
  begin
    perform set_config('request.jwt.claims', cl_o, true); set local role authenticated;
    update public.events set title = 'Zzer taken' where id = ev_h;
    get diagnostics cnt = row_count;
    reset role;
    perform set_config('request.jwt.claims', cl_q, true); set local role authenticated;
    update public.events set title = 'Zzer Quinn night two' where id = ev_p;
    nh := cnt::text;
    get diagnostics cnt = row_count;
    reset role;
    if nh || cnt = '01' then ok := ok + 1; else problems := problems || ('organizer edit after removal / personal host edit: ' || nh || cnt); end if;
  exception when others then problems := problems || ('organizer edit after removal: ' || sqlerrm); end;
  reset role;

  -- 10. only the business's admins remove organizers (a member may take themselves off); nobody but them changes the host.
  --     Since first_days_write_grants (ticket 47) members hold no direct delete on event_organizers (no screen removes
  --     one), so then all three are refused outright.
  if not has_table_privilege('authenticated', 'public.event_organizers', 'DELETE') then
    nh := '';
    foreach cl_rm in array array[cl_t, cl_p, cl_b] loop
      begin
        perform set_config('request.jwt.claims', cl_rm, true); set local role authenticated;
        delete from public.event_organizers where event_id = ev_h;
        nh := nh || 'd';
      exception when insufficient_privilege then nh := nh || 'r'; end;
      reset role;
    end loop;
    if nh = 'rrr' then ok := ok + 1; else problems := problems || ('removing organizers with no delete grant: ' || nh); end if;
    delete from public.event_organizers where event_id = ev_h and profile_id in (o, pm);   -- as below, for the checks after
  else
  begin
    perform set_config('request.jwt.claims', cl_t, true); set local role authenticated;
    delete from public.event_organizers where event_id = ev_h and profile_id = o;
    get diagnostics cnt = row_count;
    reset role;
    nh := cnt::text;
    perform set_config('request.jwt.claims', cl_p, true); set local role authenticated;
    delete from public.event_organizers where event_id = ev_h and profile_id = pm;   -- herself
    get diagnostics cnt = row_count;
    reset role;
    nh := nh || cnt;
    perform set_config('request.jwt.claims', cl_b, true); set local role authenticated;
    delete from public.event_organizers where event_id = ev_h and profile_id = o;
    get diagnostics cnt = row_count;
    reset role;
    nh := nh || cnt;
    if nh = '011' then ok := ok + 1; else problems := problems || ('removing organizers (Tia removes Oli, Pam herself, Ben removes Oli): ' || nh); end if;
  exception when others then problems := problems || ('removing organizers: ' || sqlerrm); end;
  reset role;
  end if;
  begin   -- guard: host_id was never in the update grant, so this passes before the migration too
    perform set_config('request.jwt.claims', cl_t, true); set local role authenticated;
    update public.events set host_id = ti where id = ev_h;
    problems := problems || 'an organizer changed the host'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('organizer changes host: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_t, true); set local role authenticated;
    j := public.event_hand_on(ev_h, ti);
    reset role;
    problems := problems || 'a team member who isn''t an admin handed an event on'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('team member hands on: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    j := public.event_hand_on(ev_h, x);
    reset role;
    problems := problems || 'another business''s admin handed an event on'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('other admin hands on: ' || sqlerrm); end;
  reset role;

  -- 11. the business hands the event on: to a teammate who isn't an admin it's refused; to Ben it moves, and nothing
  --     else about the event changes
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := public.event_hand_on(ev_h, ti) ->> 'status';
    nh := nh || ' ' || (public.event_hand_on(ev_h, pm) ->> 'status');
    nh := nh || ' ' || (public.event_hand_on(ev_h, bn) ->> 'status');
    nh := nh || ' ' || (public.event_hand_on(ev_h, bn) ->> 'status');
    reset role;
    if nh = 'not_admin not_admin handed unchanged'
       and (select host_id from public.events where id = ev_h) = bn
       and exists (select 1 from public.rsvps where event_id = ev_h and profile_id = g and visibility = 'anonymous')
       and exists (select 1 from public.met_at where event_id = ev_h and owner = g)
       and (select title from public.events where id = ev_h) = 'Zzer Hal night'
       and (select count(*) from public.event_handovers where event_id = ev_h) = 1
       and exists (select 1 from public.event_handovers where event_id = ev_h and from_host = hh and to_host = bn and handed_by = a and business_id = bz
                   and handed_at <= now())
    then ok := ok + 1; else problems := problems || ('handing on: ' || coalesce(nh, 'null')); end if;
    perform set_config('request.jwt.claims', cl_b, true); set local role authenticated;
    nh := case when private.can_manage_event(ev_h) then 't' else 'f' end;
    reset role;
    perform set_config('request.jwt.claims', cl_h, true); set local role authenticated;
    nh := nh || case when private.can_manage_event(ev_h) then 't' else 'f' end;
    reset role;
    if nh = 'tf' then ok := ok + 1; else problems := problems || ('after handing on (Ben Hal): ' || nh); end if;
  exception when others then problems := problems || ('handing on: ' || sqlerrm); end;
  reset role;

  -- 12. handing on a series night hands on the series and its nights still to come; no night is remade or lost
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := public.event_hand_on(nights[2], a) ->> 'status';
    reset role;
    if nh = 'handed' and (select host_id from public.event_series where id = sr) = a
       and (select array_agg(id order by occurs_on) from public.events where series_id = sr) = nights
       and not exists (select 1 from public.events where series_id = sr and starts_at > now() and host_id <> a)
       and (select count(*) from public.event_handovers where series_id = sr and event_id is null) = 1
       and (select count(*) from public.event_handovers where series_id = sr and event_id is not null) = cardinality(nights)
    then ok := ok + 1; else problems := problems || ('handing on a series night: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('handing on a series night: ' || sqlerrm); end;
  reset role;
  begin   -- a personal event (no business) can't be handed on
    perform set_config('request.jwt.claims', cl_q, true); set local role authenticated;
    j := public.event_hand_on(ev_p, a);
    reset role;
    problems := problems || 'a personal event was handed on'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('personal hand on: ' || sqlerrm); end;
  reset role;

  -- 12b. leaving means leaving: a teammate an admin made an organizer loses the place when taken off the team; someone
  --      never on the team, added by a current admin, keeps theirs
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    insert into public.event_organizers (event_id, profile_id) values (ev_d, ti), (ev_d, g);
    reset role;
    perform set_config('request.jwt.claims', cl_t, true);
    nh := case when private.can_manage_event(ev_d) then 't' else 'f' end;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    perform public.team_remove(bz, ti);
    reset role;
    perform set_config('request.jwt.claims', cl_t, true);
    nh := nh || case when private.can_manage_event(ev_d) then 't' else 'f' end || case when private.can_manage_event(ev_h) then 't' else 'f' end;
    perform set_config('request.jwt.claims', cl_g, true);
    nh := nh || case when private.can_manage_event(ev_d) then 't' else 'f' end;
    if nh = 'tfft' then ok := ok + 1;
    else problems := problems || ('leaving means leaving (Tia before, Tia after on both events, Gus): ' || nh); end if;
  exception when others then problems := problems || ('leaving means leaving: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 13. strangers can call none of it; the record is closed to members; the helpers stay private
  begin
    if has_function_privilege('authenticated', 'public.event_hand_on(uuid,uuid)', 'execute')
       and not has_function_privilege('anon', 'public.event_hand_on(uuid,uuid)', 'execute')
       and not has_function_privilege('anon', 'private.event_organizer_holds(uuid,uuid,uuid)', 'execute')
       and not has_function_privilege('authenticated', 'private.event_organizer_holds(uuid,uuid,uuid)', 'execute')
       and (select relrowsecurity from pg_class where oid = 'public.event_handovers'::regclass)
       and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'event_handovers' and grantee in ('anon', 'authenticated', 'PUBLIC'))
       and (select count(*) from pg_index ix join pg_attribute at on at.attrelid = ix.indrelid and at.attnum = ix.indkey[0]
            where ix.indrelid = 'public.event_handovers'::regclass and at.attname in ('event_id', 'series_id', 'business_id', 'from_host', 'to_host', 'handed_by')) >= 6
       and exists (select 1 from pg_index ix join pg_attribute at on at.attrelid = ix.indrelid and at.attnum = ix.indkey[0]
            where ix.indrelid = 'public.event_organizers'::regclass and at.attname = 'added_by')
    then ok := ok + 1; else problems := problems || 'hand-on grants, the record''s grants, or a foreign key without an index'::text; end if;
  exception when others then problems := problems || ('hand-on grants: ' || sqlerrm); end;
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.event_hand_on(ev_h, a);
    problems := problems || 'a stranger handed an event on'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('stranger: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 14. safe to run twice: the migration again changes no organizer row, host or record, including an old row whose
  --     adder's account has gone since (added_by blank again: it stays blank, not credited to the host a second time)
  begin
  update public.event_organizers set added_by = null where event_id = pre_ev and profile_id = pre_o;
  cnt := (select count(*) from public.event_handovers where business_id = bz);
  nh := (select string_agg(profile_id::text || coalesce(added_by::text, '-'), ',' order by profile_id) from public.event_organizers where event_id in (ev_h, pre_ev, ev_p));
-- migration again
  if (select count(*) from public.event_handovers where business_id = bz) = cnt
     and (select string_agg(profile_id::text || coalesce(added_by::text, '-'), ',' order by profile_id) from public.event_organizers where event_id in (ev_h, pre_ev, ev_p)) = nh
     and (select host_id from public.events where id = ev_h) = bn
     and (select added_by from public.event_organizers where event_id = pre_ev and profile_id = pre_o) is null
     and not has_table_privilege('authenticated', 'public.events', 'INSERT')
     and has_column_privilege('authenticated', 'public.events', 'title', 'INSERT')
  then ok := ok + 1; else problems := problems || 'running the migration twice changed something'::text; end if;
  exception when others then problems := problems || ('running twice: ' || sqlerrm); end;

  -- 15. the hand-on record outlives the event it names: deleting the event neither deletes nor blanks it
  begin
    nh := (select string_agg(concat_ws('/', id, event_id, series_id, business_id, from_host, to_host, handed_by, handed_at), ',' order by id)
           from public.event_handovers where event_id = ev_h);
    delete from public.events where id = ev_h;
    if nh is not null and not exists (select 1 from public.events where id = ev_h)
       and (select string_agg(concat_ws('/', id, event_id, series_id, business_id, from_host, to_host, handed_by, handed_at), ',' order by id)
            from public.event_handovers where event_id = ev_h) = nh
    then ok := ok + 1; else problems := problems || 'deleting an event deleted or changed its hand-on record'::text; end if;
  exception when others then problems := problems || ('hand-on record after deleting the event: ' || sqlerrm); end;
