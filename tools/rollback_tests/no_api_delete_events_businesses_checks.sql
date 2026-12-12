-- Checks for 20261213000130_no_api_delete_events_businesses.sql (ticket 30, the simple version): nobody deletes an
-- event, a series or a business through the API, so guests keep their RSVPs and "met at"; a series edit still rebuilds
-- its nights; a sole admin's business goes to the office account when the admin deletes their account; a business's
-- handle is never freed.
-- Runs on top of tickets 27, 28 and 29 (20261212200000_former_member.sql, 20261213000128_deletion_works.sql,
-- 20261213000129_contacts_no_longer_on_app.sql).
-- People, all made by pg_temp.test_member:
--   Hal: admin of Zz30 Hal Co; hosts a past event (Gus went and met Oli there) and a weekly series (Gus answered a night).
--   Org: an outside organizer Hal added to the past event. Gus: the guest. Oli: another member.
--   Sol: sole admin of Zz30 Sol Co, who deletes her account. Nod: sole admin of Zz30 Nod Co, deleted with no office.
--   The office account: the one profile with backoffice = true; if this database has none, Ofc is made one for the
--   block (rolled back with everything else). With more than one, the office checks are skipped.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ser2 uuid; gn uuid[]; oc uuid; hal uuid; org uuid; gus uuid; oli uuid; sol uuid; nod uuid; ofc uuid; hb uuid; sb uuid; nb uuid; sh text; e_past uuid; ser uuid; n1 uuid; se uuid; sser uuid; sn uuid; ne uuid; cl_hal text; cl_org text; cl_gus text; cl_oli text; cl_sol text; cl_ofc text; n int; n0 int; j jsonb; miss text; who text; cl text; before_ text; after_ text;

  -- ---------- set up ----------
  hal := pg_temp.test_member('zz30.hal', 'Hal', p_business => 'Zz30 Hal Co');
  org := pg_temp.test_member('zz30.org', 'Org');
  gus := pg_temp.test_member('zz30.gus', 'Gus');
  oli := pg_temp.test_member('zz30.oli', 'Oli');
  sol := pg_temp.test_member('zz30.sol', 'Sol', p_business => 'Zz30 Sol Co');
  nod := pg_temp.test_member('zz30.nod', 'Nod', p_business => 'Zz30 Nod Co');
  hb := (select id from public.businesses where created_by = hal);
  sb := (select id from public.businesses where created_by = sol);
  nb := (select id from public.businesses where created_by = nod);
  sh := (select handle from public.businesses where id = sb);
  cl_hal := json_build_object('sub', hal, 'role', 'authenticated')::text;
  cl_org := json_build_object('sub', org, 'role', 'authenticated')::text;
  cl_gus := json_build_object('sub', gus, 'role', 'authenticated')::text;
  cl_oli := json_build_object('sub', oli, 'role', 'authenticated')::text;
  cl_sol := json_build_object('sub', sol, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', '{}', true);
  if (select count(*) from public.profiles where backoffice and deleted_at is null) = 0 then
    ofc := pg_temp.test_member('zz30.ofc', 'Ofc');
    update public.profiles set backoffice = true where id = ofc;
  elsif (select count(*) from public.profiles where backoffice and deleted_at is null) = 1 then
    ofc := (select id from public.profiles where backoffice and deleted_at is null);
  end if;
  cl_ofc := json_build_object('sub', ofc, 'role', 'authenticated')::text;
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
      values (hal, hb, 'Zz30s past night', now() - interval '10 days', 'UTC', 'Zz30s Room', 'Lima', 'public') returning id into e_past;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e_past, gus, 'going', 'public'), (e_past, oli, 'going', 'public');
    insert into public.met_at (owner, member_id, event_id, source) values (gus, oli, e_past, 'manual');
    perform set_config('request.jwt.claims', cl_hal, true); set local role authenticated;
    insert into public.event_organizers (event_id, profile_id) values (e_past, org);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, venue, city)
      values (hb, hal, 'Zz30s weekly', 'UTC', '19:00', current_date + 3, 'Zz30s Bar', 'Lima') returning id into ser;
    select id into n1 from public.events where series_id = ser order by starts_at limit 1;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (n1, gus, 'going', 'public');
    insert into public.events (host_id, business_id, title, starts_at, timezone, visibility)
      values (sol, sb, 'Zz30s Sol night', now() + interval '5 days', 'UTC', 'public') returning id into se;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (se, gus, 'going', 'public');
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on)
      values (sb, sol, 'Zz30s Sol weekly', 'UTC', '21:00', current_date + 2) returning id into sser;
    select id into sn from public.events where series_id = sser order by starts_at limit 1;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (sn, gus, 'going', 'public');
    insert into public.events (host_id, business_id, title, starts_at, timezone) values (nod, nb, 'Zz30s Nod night', now() + interval '6 days', 'UTC') returning id into ne;
  exception when others then problems := problems || ('setup: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if e_past is not null and n1 is not null and se is not null and sn is not null and ne is not null
     and exists (select 1 from public.event_organizers where event_id = e_past and profile_id = org)
  then ok := ok + 1; else problems := problems || 'setup: events, series nights or the organizer are missing'::text; end if;
  before_ := (select string_agg(x, ',' order by x) from (
      select 'r/' || event_id || '/' || profile_id || '/' || status x from public.rsvps where event_id in (e_past, n1)
      union all select 'm/' || event_id || '/' || owner || '/' || member_id from public.met_at where event_id = e_past) q);

  -- ---------- 1. no DELETE right on the three tables, for anon or authenticated, by grant or by rule ----------
  begin
    select string_agg(t || ' ' || r, ', ') into miss
    from unnest(array['public.events', 'public.event_series', 'public.businesses']) t, unnest(array['anon', 'authenticated']) r
    where has_table_privilege(r, t, 'DELETE');
    select string_agg(tablename || ': ' || policyname, ', ') into who from pg_policies
    where schemaname = 'public' and tablename in ('events', 'event_series', 'businesses') and cmd in ('DELETE', 'ALL');
    if miss is null and who is null then ok := ok + 1;
    else problems := problems || ('a delete right is left: ' || concat_ws('; ', miss, who)); end if;
  exception when others then problems := problems || ('delete rights: ' || sqlerrm); end;

  -- ---------- 2. host, organizer, another member and a stranger each try to delete the event: refused ----------
  foreach cl in array array[cl_hal, cl_org, cl_oli, '{"role":"anon"}'] loop
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl = '{"role":"anon"}' then set local role anon; else set local role authenticated; end if;
      begin
        delete from public.events where id = e_past;
        get diagnostics n = row_count;
        who := 'deleted ' || n;
      exception when insufficient_privilege then who := 'refused'; end;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if who = 'refused' and exists (select 1 from public.events where id = e_past) then ok := ok + 1;
      else problems := problems || ('deleting the event as ' || coalesce(cl, '?') || ': ' || who); end if;
    exception when others then problems := problems || ('deleting the event: ' || sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end loop;

  -- ---------- 3. the admin and a stranger try to delete the series and the business: refused ----------
  foreach cl in array array[cl_hal, cl_oli, '{"role":"anon"}'] loop
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl = '{"role":"anon"}' then set local role anon; else set local role authenticated; end if;
      who := '';
      begin delete from public.event_series where id = ser; get diagnostics n = row_count; who := who || 'series deleted ' || n || ' ';
      exception when insufficient_privilege then who := who || 'series refused '; end;
      begin delete from public.businesses where id = hb; get diagnostics n = row_count; who := who || 'business deleted ' || n;
      exception when insufficient_privilege then who := who || 'business refused'; end;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if who = 'series refused business refused' and exists (select 1 from public.event_series where id = ser)
         and exists (select 1 from public.businesses where id = hb) then ok := ok + 1;
      else problems := problems || ('deleting the series and business as ' || coalesce(cl, '?') || ': ' || who); end if;
    exception when others then problems := problems || ('deleting the series and business: ' || sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end loop;

  -- 4. every guest record is exactly as it was: RSVPs and "met at" for the event and the answered night
  after_ := (select string_agg(x, ',' order by x) from (
      select 'r/' || event_id || '/' || profile_id || '/' || status x from public.rsvps where event_id in (e_past, n1)
      union all select 'm/' || event_id || '/' || owner || '/' || member_id from public.met_at where event_id = e_past) q);
  if before_ is not null and after_ = before_ and before_ like '%m/%' then ok := ok + 1;
  else problems := problems || 'a guest''s RSVP or "met at" changed after the delete attempts'::text; end if;

  -- ---------- 5. the admin's series edit still rebuilds the nights nobody answered (series_changed runs as its owner) ----------
  begin
    select count(*) into n0 from public.events where series_id = ser and starts_at > now();
    perform set_config('request.jwt.claims', cl_hal, true); set local role authenticated;
    update public.event_series set start_time = '19:30' where id = ser;
    get diagnostics n = row_count;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if n = 1 and n0 > 1 and (select count(*) from public.events where series_id = ser and starts_at > now()) = n0
       and not exists (select 1 from public.events where series_id = ser and starts_at > now() and starts_at::time <> '19:30')
       and exists (select 1 from public.events where id = n1)
       and exists (select 1 from public.rsvps where event_id = n1 and profile_id = gus)
       and exists (select 1 from public.events where series_id = ser and id <> n1 and starts_at > now())
    then ok := ok + 1; else problems := problems || ('a series edit didn''t rebuild its nights (' || coalesce(n, 0) || ' row, ' || n0 || ' nights)'); end if;
  exception when others then problems := problems || ('series edit: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 5b. a series edit keeps a night with an email guest's answer (guest_invites.rsvp) or a member's invite, moved to
  --     the new time with one night per date; a night nobody has a record of is still rebuilt
  begin
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on)
      values (hb, hal, 'Zz30s guests weekly', 'UTC', '18:00', current_date + 3) returning id into ser2;
    select array_agg(id order by occurs_on) into gn from public.events where series_id = ser2;
    insert into public.offline_contacts (owner, name, email) values (hal, 'Zz30s Guest', 'zz30s.guest@example.test') returning id into oc;
    insert into public.guest_invites (event_id, offline_id, invited_by, business_id, emailed_at, rsvp, rsvp_at)
      values (gn[1], oc, hal, hb, now(), 'going', now());
    insert into public.event_invites (event_id, profile_id, invited_by) values (gn[2], oli, hal);
    perform set_config('request.jwt.claims', cl_hal, true); set local role authenticated;
    update public.event_series set start_time = '20:15' where id = ser2;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    who := concat_ws(' ',
      case when exists (select 1 from public.guest_invites where event_id = gn[1] and offline_id = oc and rsvp = 'going') then 'guest-kept' else 'guest-GONE' end,
      case when exists (select 1 from public.event_invites where event_id = gn[2] and profile_id = oli) then 'invite-kept' else 'invite-GONE' end,
      case when exists (select 1 from public.events where id = gn[3]) then 'empty-night-kept' else 'empty-night-rebuilt' end,
      case when (select bool_and(starts_at::time = '20:15') from public.events where series_id = ser2 and starts_at > now()) then 'new-time' else 'old-time-left' end,
      case when (select count(*) = count(distinct occurs_on) from public.events where series_id = ser2) then 'one-per-date' else 'two-on-a-date' end);
    if who = 'guest-kept invite-kept empty-night-rebuilt new-time one-per-date' then ok := ok + 1;
    else problems := problems || ('a series edit and its invited nights: ' || who); end if;
  exception when others then problems := problems || ('series edit with invites: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- ---------- 6. Settings tells Sol whether the office takes her business ----------
  begin
    perform set_config('request.jwt.claims', cl_sol, true); set local role authenticated;
    j := public.my_delete_check();
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if j -> 'only_admin' @> jsonb_build_array(jsonb_build_object('handle', sh))
       and (j ->> 'office')::boolean is not distinct from (ofc is not null)
    then ok := ok + 1; else problems := problems || ('my_delete_check doesn''t say whether the office takes it: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('my_delete_check: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  if ofc is null then
    skipped := skipped || 'office hand-over (this database has more than one office account)'::text;
  else
    -- ---------- 7. Sol, sole admin, deletes her account: her business goes to the office; its events stay cancelled ----------
    begin
      delete from auth.users where id = sol;
      if exists (select 1 from public.profiles where id = sol and deleted_at is not null)
         and exists (select 1 from public.business_members where business_id = sb and profile_id = ofc and role = 'admin')
         and not exists (select 1 from public.business_members where business_id = sb and profile_id = sol)
         and exists (select 1 from public.events where id = se and cancelled)
         and exists (select 1 from public.events where id = sn and cancelled)
         and exists (select 1 from public.rsvps where event_id = se and profile_id = gus)
      then ok := ok + 1; else problems := problems || 'a sole admin''s business isn''t handed to the office account with its events left cancelled'::text; end if;
    exception when others then problems := problems || ('deleting the sole admin: ' || sqlerrm); end;

    -- 8. the office, as its admin, may bring an event back (the app's own control; its app doesn't reach it today)
    begin
      perform set_config('request.jwt.claims', cl_ofc, true); set local role authenticated;
      update public.events set cancelled = false where id in (se, sn);
      get diagnostics n = row_count;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if n = 2 then ok := ok + 1; else problems := problems || ('the office couldn''t bring the events back (' || coalesce(n, 0) || ' of 2)'); end if;
    exception when others then problems := problems || ('bringing events back: ' || sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);

    -- 9. nobody else teams up with the office account
    begin
      insert into public.business_members (business_id, profile_id, role) values (hb, ofc, 'team');
      problems := problems || 'the office account was put on a team outside a hand-over'::text;
    exception when insufficient_privilege then ok := ok + 1;
              when others then problems := problems || ('office team-up: ' || sqlerrm); end;

    -- 10. with no office account, the deletion still goes ahead, the business left as ticket 28 leaves it
    begin
      update public.profiles set backoffice = false where id = ofc;
      delete from auth.users where id = nod;
      if exists (select 1 from public.profiles where id = nod and deleted_at is not null)
         and not exists (select 1 from public.business_members where business_id = nb)
         and exists (select 1 from public.events where id = ne and cancelled)
      then ok := ok + 1; else problems := problems || 'with no office account, a sole admin''s deletion didn''t go ahead as before'::text; end if;
      update public.profiles set backoffice = true where id = ofc;
    exception when others then problems := problems || ('deleting a sole admin with no office account: ' || sqlerrm); end;
  end if;

  -- ---------- 11. a business's handle is never freed: the business stays, so nobody else can take it ----------
  begin
    perform set_config('request.jwt.claims', cl_oli, true); set local role authenticated;
    begin
      insert into public.businesses (name, handle, created_by) values ('Zz30 Copy', sh, oli);
      who := 'taken';
    exception when unique_violation then who := 'kept'; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if who = 'kept' and exists (select 1 from public.businesses where id = sb and handle = sh) then ok := ok + 1;
    else problems := problems || 'a business''s handle was given to another business'::text; end if;
  exception when others then problems := problems || ('handle: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- ---------- 12. grants of what this adds ----------
  begin
    if (select count(*) from pg_proc where pronamespace = 'private'::regnamespace and proname = 'office_takes_businesses') = 1
       and not has_function_privilege('authenticated', 'private.office_takes_businesses(uuid)', 'execute')
       and not has_function_privilege('anon', 'private.office_takes_businesses(uuid)', 'execute')
       and has_function_privilege('authenticated', 'public.my_delete_check()', 'execute')
       and not has_function_privilege('anon', 'public.my_delete_check()', 'execute')
       and position('private.office_takes_businesses' in pg_get_functiondef('public.prepare_account_delete(uuid)'::regprocedure)) > 0
    then ok := ok + 1; else problems := problems || 'grants: office_takes_businesses, my_delete_check or the hook in prepare_account_delete'::text; end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;

  -- 13. safe to run twice: the migration again changes nothing above
-- migration again
  if not has_table_privilege('authenticated', 'public.events', 'DELETE')
     and (select count(*) from pg_policies where schemaname = 'public' and tablename in ('events', 'event_series', 'businesses') and cmd = 'DELETE') = 0
     and (length(pg_get_functiondef('public.prepare_account_delete(uuid)'::regprocedure))
          - length(replace(pg_get_functiondef('public.prepare_account_delete(uuid)'::regprocedure), 'perform private.office_takes_businesses', '')))
         = length('perform private.office_takes_businesses')
     and (length(pg_get_functiondef('private.series_changed()'::regprocedure))
          - length(replace(pg_get_functiondef('private.series_changed()'::regprocedure), 'from guest_invites gi', '')))
         = length('from guest_invites gi')
  then ok := ok + 1; else problems := problems || 'running the migration twice changed something'::text; end if;

  -- 14. the database owner still deletes (BY_HAND.md's erase), and it takes the guests' records with it
  begin
    delete from public.events where id = e_past;
    if not exists (select 1 from public.events where id = e_past) and not exists (select 1 from public.rsvps where event_id = e_past)
    then ok := ok + 1; else problems := problems || 'the owner''s erase by hand didn''t erase'::text; end if;
  exception when others then problems := problems || ('erase by hand: ' || sqlerrm); end;
