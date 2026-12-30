-- Checks for the admin_event_open migration (hidden events 12): the office account opens a hidden event, and it's logged.
-- The cast: Zzod Main, run by Ada (the host), with Olu organizing. On its hidden dinner: Ivy invited with no answer, Gus
-- going with no invite, Quilla invited and maybe, without her name; three email guests: Hal (going), one with no name, one
-- whose typed name is an address. An open event for members, a public one, a cancelled hidden one and a past hidden one.
-- The callers: the office account (made here by make_backoffice_admin), Sue, a super admin who isn't the office account,
-- Stan, a staff admin, Ada and Gus as members, and a stranger. Every refusal is asked of both functions.
-- Nothing here is kept.
-- declare: a uuid; o uuid; i uuid; g uuid; q uuid; su uuid; sf uuid; bo uuid; bz uuid; ev_h uuid; ev_m uuid; ev_p uuid; ev_c uuid; ev_past uuid; srs uuid; n_ev uuid; gt uuid[]; cl_bo text; cl_su text; r record; x jsonb; y jsonb; l jsonb; e jsonb; n0 bigint; n1 bigint; id0 bigint; msg text; says text; bad text; t0 timestamptz := date_trunc('day', now()) + interval '401 days'; d1 date := current_date + 401;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- one call as someone: its answer, or 'refused: <message>' (cl null is a stranger)
  create or replace function pg_temp.zzod_call(cl text, fn text, ev uuid default null) returns jsonb language plpgsql as $zz$
  declare r jsonb;
  begin
    begin
      perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
      if cl is null then set local role anon; else set local role authenticated; end if;
      if fn = 'open' then r := public.admin_event_open(ev); else r := public.admin_hidden_events(); end if;
      reset role;
    exception when raise_exception or insufficient_privilege then r := jsonb_build_object('refused', sqlerrm); end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return r;
  end $zz$;
  -- claims: signed in, with an authenticator code this many hours old, or none
  create or replace function pg_temp.zzod_claims(who uuid, hours int) returns text language sql as $zz$
    select case when hours is null then json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal1',
        'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))
      else json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal2',
        'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint - hours * 3600))) end::text $zz$;

  a := pg_temp.test_member('zzod.a', 'Ada', 'Zzodhost', p_business => 'Zzod Main');
  select business_id into bz from public.business_members where profile_id = a;
  o := pg_temp.test_member('zzod.o', 'Olu', 'Zzodorg');
  i := pg_temp.test_member('zzod.i', 'Ivy', 'Zzodinvited');
  g := pg_temp.test_member('zzod.g', 'Gus', 'Zzodgoing');
  q := pg_temp.test_member('zzod.q', 'Quilla', 'Zzodsecret');
  su := pg_temp.test_member('zzod.su', 'Sue', 'Zzodsuper');
  sf := pg_temp.test_member('zzod.sf', 'Stan', 'Zzodstaff');
  insert into private.admins (user_id, kind) values (su, 'super'), (sf, 'staff');
  bo := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', bo, 'authenticated', 'authenticated', 'zzod.office@example.test', now(), '{}', '{}', now(), now());
  perform private.make_backoffice_admin(bo);
  cl_bo := pg_temp.zzod_claims(bo, 0);
  cl_su := pg_temp.zzod_claims(su, 0);

  insert into public.events (host_id, business_id, title, description, starts_at, ends_at, timezone, city, venue, address, visibility, email_guests)
  values (a, bz, 'Zzod Lanternfish dinner', 'Zzod bring a lamp', t0 + interval '19 hours', t0 + interval '23 hours', 'Pacific/Auckland', 'Lima', 'Zzod cellar', '1 Zzod Lane', 'hidden', false)
  returning id into ev_h;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility) values (a, bz, 'Zzod Members night', t0 + interval '20 hours', 'UTC', 'members') returning id into ev_m;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility) values (a, bz, 'Zzod Public night', t0 + interval '21 hours', 'UTC', 'public') returning id into ev_p;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, cancelled) values (a, bz, 'Zzod Cancelled dinner', t0 + interval '2 days', 'UTC', 'hidden', true) returning id into ev_c;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility) values (a, bz, 'Zzod Past dinner', now() - interval '2 days', 'UTC', 'hidden') returning id into ev_past;
  insert into public.event_organizers (event_id, profile_id) values (ev_h, o);
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, i, a, bz), (ev_h, q, a, bz);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, g, 'going', 'public'), (ev_h, q, 'maybe', 'anonymous');
  with ins as (insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, rsvp) values
      (ev_h, 'Hal Zzodguest', 'zzod.hal@guest.test', a, bz, 'going'), (ev_h, null, 'zzod.noname@guest.test', a, bz, 'not_going'),
      (ev_h, 'zzod.typed@guest.test', 'zzod.typed@guest.test', a, bz, null) returning link_token)
  select array_agg(link_token) into gt from ins;

  -- 8. who may call them at all
  if not has_function_privilege('anon', 'public.admin_event_open(uuid)', 'execute') and not has_function_privilege('anon', 'public.admin_hidden_events()', 'execute')
     and has_function_privilege('authenticated', 'public.admin_event_open(uuid)', 'execute') and has_function_privilege('authenticated', 'public.admin_hidden_events()', 'execute')
  then ok := ok + 1; else problems := problems || 'grants: strangers may call one, or members may not'::text; end if;

  -- 1. the office account opens it: the answer
  select count(*), coalesce(max(id), 0) into n0, id0 from private.admin_audit;
  x := pg_temp.zzod_call(cl_bo, 'open', ev_h);
  e := x -> 'event';
  if x ->> 'status' = 'ok' and array(select jsonb_object_keys(x) order by 1) = array['event', 'guests', 'opened_at', 'organizers', 'people', 'status']
     and array(select jsonb_object_keys(e) order by 1) = array['address', 'business', 'cancelled', 'city', 'description', 'email_guests', 'ends_at', 'id', 'series_id', 'starts_at', 'timezone', 'title', 'venue', 'visibility']
  then ok := ok + 1; else problems := problems || ('the open''s answer hasn''t the agreed keys: ' || coalesce(x::text, 'null')); end if;
  if e ->> 'id' = ev_h::text and e ->> 'title' = 'Zzod Lanternfish dinner' and e ->> 'description' = 'Zzod bring a lamp'
     and (e ->> 'starts_at')::timestamptz = t0 + interval '19 hours' and (e ->> 'ends_at')::timestamptz = t0 + interval '23 hours'
     and e ->> 'timezone' = 'Pacific/Auckland' and e ->> 'city' = 'Lima' and e ->> 'venue' = 'Zzod cellar' and e ->> 'address' = '1 Zzod Lane'
     and e -> 'cancelled' = 'false'::jsonb and e ->> 'visibility' = 'hidden' and e -> 'email_guests' = 'false'::jsonb and e -> 'series_id' = 'null'::jsonb
     and e -> 'business' = jsonb_build_object('id', bz, 'name', 'Zzod Main')
  then ok := ok + 1; else problems := problems || ('the open''s event is wrong: ' || coalesce(e::text, 'null')); end if;
  if x -> 'organizers' = '[{"first_name": "Ada", "last_name": "Zzodhost"}, {"first_name": "Olu", "last_name": "Zzodorg"}]'::jsonb
  then ok := ok + 1; else problems := problems || ('the open''s organizers: ' || coalesce((x -> 'organizers')::text, 'null')); end if;
  if x -> 'people' = '[{"first_name": "Gus", "last_name": "Zzodgoing", "status": "going"}, {"first_name": "Ivy", "last_name": "Zzodinvited", "status": "invited"},
      {"first_name": null, "last_name": null, "status": "maybe", "anonymous": true}]'::jsonb
  then ok := ok + 1; else problems := problems || ('the open''s people: ' || coalesce((x -> 'people')::text, 'null')); end if;
  if x -> 'guests' = '[{"name": "Hal Zzodguest", "status": "going"}, {"name": null, "status": "invited"}, {"name": null, "status": "not_going"}]'::jsonb
  then ok := ok + 1; else problems := problems || ('the open''s guests: ' || coalesce((x -> 'guests')::text, 'null')); end if;

  -- ... and its row
  select count(*) into n1 from private.admin_audit;
  if n1 = n0 + 1 and (select count(*) from private.admin_audit t where t.id > id0 and t.actor = bo and t.action = 'event_open'
       and t.args = jsonb_build_object('event', ev_h) and t.at = (x ->> 'opened_at')::timestamptz) = 1
  then ok := ok + 1; else problems := problems || format('one open wrote %s rows, or not the right one', n1 - n0); end if;
  y := pg_temp.zzod_call(cl_bo, 'open', ev_h);
  if y ->> 'status' = 'ok' and (select count(*) from private.admin_audit t where t.id > id0) = 2
     and (select count(*) from private.admin_audit t where t.id > id0 and t.actor = bo and t.action = 'event_open' and t.args = jsonb_build_object('event', ev_h)) = 2
  then ok := ok + 1; else problems := problems || 'two opens didn''t leave two rows'::text; end if;
  -- a cancelled event opens too, and a night of a hidden series carries its series
  x := pg_temp.zzod_call(cl_bo, 'open', ev_c);
  if x ->> 'status' = 'ok' and x -> 'event' -> 'cancelled' = 'true'::jsonb and x -> 'event' -> 'email_guests' = 'null'::jsonb
     and x -> 'people' = '[]'::jsonb and x -> 'guests' = '[]'::jsonb and jsonb_array_length(x -> 'organizers') = 1
  then ok := ok + 1; else problems := problems || ('a cancelled hidden event with nobody on it: ' || coalesce(x::text, 'null')); end if;

  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzod Viperfish nights', 'UTC', '12:00', current_date + 7, current_date + 14, 'Lima', 'hidden') returning id into srs;
  select id into n_ev from public.events where series_id = srs order by occurs_on limit 1;
  x := pg_temp.zzod_call(cl_bo, 'open', n_ev);
  if n_ev is not null and x ->> 'status' = 'ok' and x -> 'event' ->> 'series_id' = srs::text
  then ok := ok + 1; else problems := problems || ('a night of a hidden series: ' || coalesce(x::text, 'null')); end if;

  -- no row, no event: the log refuses the row, so the call gives nothing
  says := 'answered';
  begin
    alter table private.admin_audit add constraint zzod_shut check (action <> 'event_open') not valid;
    perform set_config('request.jwt.claims', cl_bo, true);
    set local role authenticated;
    x := public.admin_event_open(ev_h);
    raise exception using errcode = 'P0099', message = 'undo';
  exception when check_violation then says := 'nothing'; when sqlstate 'P0099' then null; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if says = 'nothing' then ok := ok + 1; else problems := problems || 'an open whose row can''t be written still gave the event'::text; end if;

  -- 2. everyone else, on both functions: refused, and no row
  if not exists (select 1 from private.admins where user_id = su and kind = 'super') or private.is_backoffice(su)
     or not exists (select 1 from private.admins where user_id = sf and kind = 'staff') then raise exception 'the callers aren''t what they should be'; end if;
  select count(*) into n0 from private.admin_audit;
  for r in select * from (values ('a staff admin', pg_temp.zzod_claims(sf, 0)), ('a super admin who isn''t the office account', cl_su),
      ('the office account with no code', pg_temp.zzod_claims(bo, null)), ('the office account with an old code', pg_temp.zzod_claims(bo, 13)),
      ('a member going to it', pg_temp.zzod_claims(g, 0)), ('the event''s own host', pg_temp.zzod_claims(a, 0)), ('a stranger', null)) v(who, cl) loop
    for says in select unnest(array['open', 'list']) loop
      x := pg_temp.zzod_call(r.cl, says, ev_h);
      if (r.cl is null and x ->> 'refused' like 'permission denied%') or (r.cl is not null and x = '{"refused": "not allowed"}'::jsonb)
      then ok := ok + 1; else problems := problems || format('%s wasn''t refused (%s): %s', r.who, says, coalesce(left(x::text, 200), 'null')); end if;
    end loop;
  end loop;
  -- refused before the event is looked at, so a refusal never says whether an event exists
  if pg_temp.zzod_call(cl_su, 'open', gen_random_uuid()) = '{"refused": "not allowed"}'::jsonb and pg_temp.zzod_call(cl_su, 'open', ev_m) = '{"refused": "not allowed"}'::jsonb
  then ok := ok + 1; else problems := problems || 'a refusal says something about the event'::text; end if;
  select count(*) into n1 from private.admin_audit;
  if n1 = n0 then ok := ok + 1; else problems := problems || format('the refused calls wrote %s rows', n1 - n0); end if;

  -- 3. missing, and not hidden: their own answers, and no row
  bad := '';
  for r in select * from (values ('missing', gen_random_uuid(), 'not_found'), ('no id', null, 'not_found'), ('a members event', ev_m, 'not_hidden'), ('a public event', ev_p, 'not_hidden')) v(label, ev, want) loop
    x := pg_temp.zzod_call(cl_bo, 'open', r.ev);
    if x = jsonb_build_object('status', r.want) then ok := ok + 1; else problems := problems || format('%s: %s', r.label, x); end if;
  end loop;
  select count(*) into n1 from private.admin_audit;
  if n1 = n0 then ok := ok + 1; else problems := problems || format('not_found and not_hidden wrote %s rows', n1 - n0); end if;

  -- 4. what must not be in the open's text: each address, each guest's link, the name behind an answer without one
  x := pg_temp.zzod_call(cl_bo, 'open', ev_h);
  if (select count(*) from auth.users u where u.id in (a, o, i, g, q) and u.email like 'zzod.%@example.test') <> 5 or cardinality(gt) <> 3 or array_position(gt, null) is not null
  then raise exception 'the addresses or link tokens to look for aren''t there'; end if;
  select string_agg(w.what, ', ') into bad from (
    select 'a member''s address' as what, u.email::text as v from auth.users u where u.id in (a, o, i, g, q)
    union all select 'a guest''s address', gi.guest_email from public.guest_invites gi where gi.event_id = ev_h
    union all select 'a guest''s link', t::text from unnest(gt) t
    union all select 'any address', '@'
    union all select 'a name behind an answer without one', v from unnest(array['Quilla', 'Zzodsecret', q::text]) v
    union all select 'a handle', p.handle from public.profiles p where p.id in (a, o, i, g, q)) w
  where position(lower(w.v) in lower(x::text)) > 0;
  if x ->> 'status' = 'ok' and bad is null then ok := ok + 1; else problems := problems || ('the open''s answer holds ' || coalesce(bad, 'nothing, and wasn''t ok')); end if;

  -- 5. the list
  select count(*) into n0 from private.admin_audit;
  l := pg_temp.zzod_call(cl_bo, 'list');
  select v into y from jsonb_array_elements(l) v where v ->> 'id' = ev_h::text;
  if y - 'starts_at' = jsonb_build_object('id', ev_h, 'timezone', 'Pacific/Auckland', 'cancelled', false, 'business', 'Zzod Main') and (y ->> 'starts_at')::timestamptz = t0 + interval '19 hours'
  then ok := ok + 1; else problems := problems || ('the list''s row for the hidden event: ' || coalesce(y::text, 'not there')); end if;
  if l::text not like '%Lanternfish%' and l::text not like '%Zzod Cancelled%' and l::text not like '%cellar%' and l::text not like '%Zzodhost%'
     and not exists (select 1 from jsonb_array_elements(l) v where array(select jsonb_object_keys(v) order by 1) <> array['business', 'cancelled', 'id', 'starts_at', 'timezone'])
  then ok := ok + 1; else problems := problems || 'the list names an event, a place or a person'::text; end if;
  if not exists (select 1 from jsonb_array_elements(l) v where v ->> 'id' in (ev_m::text, ev_p::text))
     and not exists (select 1 from jsonb_array_elements(l) v join public.events ee on ee.id = (v ->> 'id')::uuid where ee.visibility <> 'hidden')
  then ok := ok + 1; else problems := problems || 'the list holds an event that isn''t hidden'::text; end if;
  if exists (select 1 from jsonb_array_elements(l) v where v ->> 'id' = ev_c::text and v -> 'cancelled' = 'true'::jsonb)
     and jsonb_array_length(l) = least((select count(*) from public.events where visibility = 'hidden'), 200)
     and (jsonb_array_length(l) = 200 or exists (select 1 from jsonb_array_elements(l) v where v ->> 'id' = ev_past::text))
  then ok := ok + 1; else problems := problems || 'the list leaves out a cancelled or a past hidden event'::text; end if;
  if not exists (select 1 from (select (v ->> 'starts_at')::timestamptz as at, lag((v ->> 'starts_at')::timestamptz) over (order by nr) as before
       from jsonb_array_elements(l) with ordinality z(v, nr)) s where s.at > s.before)
  then ok := ok + 1; else problems := problems || 'the list isn''t newest date first'::text; end if;
  select count(*) into n1 from private.admin_audit;
  if n1 = n0 + 1 and exists (select 1 from private.admin_audit t where t.actor = bo and t.action = 'admin_hidden_events' and t.args = '{}') then ok := ok + 1;
  else problems := problems || format('the list wrote %s rows, or not the right one', n1 - n0); end if;

  -- 6. nothing else changed for the office account
  perform set_config('request.jwt.claims', cl_bo, true);
  if not private.can_see_event(ev_h) then ok := ok + 1; else problems := problems || 'can_see_event lets the office account in'::text; end if;
  set local role authenticated;
  x := public.admin_stats(d1 - 3, d1 + 3, null);
  select count(*) into n1 from public.events where id = ev_h;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if x::text not like '%' || ev_h || '%' and x::text not like '%Lanternfish%' and exists (select 1 from jsonb_array_elements(x -> 'events') v where v ->> 'id' = ev_m::text)
  then ok := ok + 1; else problems := problems || ('admin_stats names the hidden event to the office account, or lost the open one: ' || (x -> 'events')::text); end if;
  if n1 = 0 then ok := ok + 1; else problems := problems || 'the office account reads the hidden event''s row'::text; end if;

  -- 7. a super admin reads the row in the log
  perform set_config('request.jwt.claims', cl_su, true);
  set local role authenticated;
  x := public.admin_audit(null, 50);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if (select count(*) from jsonb_array_elements(x) v where v ->> 'action' = 'event_open' and v -> 'args' = jsonb_build_object('event', ev_h)
        and v -> 'actor' ->> 'id' = bo::text and v ->> 'at' is not null) = 3
  then ok := ok + 1; else problems := problems || ('the opens aren''t in public.admin_audit: ' || left(x::text, 300)); end if;
