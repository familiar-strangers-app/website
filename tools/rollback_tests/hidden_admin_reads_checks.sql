-- Checks for the hidden_admin_reads migration (hidden events 07): Tim's admin screens count a hidden event and name it
-- only to its readers, and link_health() watches a hidden event's link.
-- The cast: Zzha Main with its admin Ada; Gus, going to what's hidden; an app admin (two-factor claims, role
-- authenticated, as the app calls). Four people send the join form signed out: through the hidden event's link, through
-- a guest's own link to it, through a hidden night's link, and through an open event's link.
--   1. admin_stats, the app admin not a reader: a hidden event raises the totals (events, RSVPs, check-ins) and is
--      nowhere in the answer, by title, id or guest; every key is still there. An open event is listed as before.
--   2. admin_signups_page, not a reader: the row is there, how it came in and who brought them too, 'event' is null; an
--      open event is named as before.
--   3. The same event and sign-ups once the admin is invited to it: listed, named.
--   4. A hidden series' nights, the same way: not a reader, then invited to another night of it.
--   5. link_health(): beside a copy of itself without the new part, one check more and the same problems; nothing left
--      behind; its cache as before. Then public_event is broken five ways (and put back): each gives its own problem.
-- The scene is set as the owner (events, answers, invites). Nothing here is kept.
-- declare: a uuid; g uuid; adm uuid; cl_adm text; bz uuid; ev_h uuid; ev_o uuid; srs uuid; n1 uuid; n2 uuid; gt uuid; d1 date := current_date + 400; nd date; s0 jsonb; s1 jsonb; s2 jsonb; s3 jsonb; r record; x jsonb; bad text; def text; pe text; h0 jsonb; h1 jsonb; h2 jsonb; fp text; fp2 text; cut int; upto int;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- admin_stats over these days, and one join request, as the app admin
  create or replace function pg_temp.zzha_stats(cl text, f date, t date) returns jsonb language plpgsql as $zz$
  declare r jsonb;
  begin
    perform set_config('request.jwt.claims', cl, true);
    set local role authenticated;
    r := public.admin_stats(f, t, null);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return r;
  end $zz$;
  create or replace function pg_temp.zzha_signup(cl text, em text) returns jsonb language plpgsql as $zz$
  declare r jsonb;
  begin
    perform set_config('request.jwt.claims', cl, true);
    set local role authenticated;
    r := public.admin_signups_page('waiting', em);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if jsonb_array_length(r -> 'rows') <> 1 then raise exception 'zzha_signup: % rows for %', jsonb_array_length(r -> 'rows'), em; end if;
    return r -> 'rows' -> 0;
  end $zz$;
  -- link_health() afresh (its answer is kept for a minute)
  create or replace function pg_temp.zzha_health() returns jsonb language plpgsql as $zz$
  begin
    update private.health_runs set at = now() - interval '1 hour' where id = 1;
    return public.link_health();
  end $zz$;
  -- everything link_health's test members and events could leave
  create or replace function pg_temp.zzha_left() returns text language sql as $zz$
    select concat_ws(' ', (select count(*) from public.events), (select count(*) from public.businesses), (select count(*) from public.business_members),
      (select count(*) from private.business_handles), (select count(*) from public.profiles), (select count(*) from auth.users),
      (select count(*) from public.rsvps), (select count(*) from private.search_text), current_setting('request.jwt.claims', true)) $zz$;

  a := pg_temp.test_member('zzha.a', 'Ada', p_business => 'Zzha Main');
  select business_id into bz from public.business_members where profile_id = a;
  g := pg_temp.test_member('zzha.g', 'Gus', 'Zzhaguest');
  select a_.user_id into adm from private.admins a_ join public.profiles p on p.id = a_.user_id
    join private.admin_kind_can k on k.kind = a_.kind and k.can in ('signups', '*') order by a_.user_id limit 1;
  cl_adm := json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  perform set_config('request.jwt.claims', '{}', true);

  -- the functions keep their grants
  if not has_function_privilege('anon', 'public.admin_stats(date, date, text)', 'execute') and has_function_privilege('authenticated', 'public.admin_stats(date, date, text)', 'execute')
     and not has_function_privilege('anon', 'public.admin_signups_page(text, text, text, text, text, text, integer, integer)', 'execute')
     and has_function_privilege('authenticated', 'public.admin_signups_page(text, text, text, text, text, text, integer, integer)', 'execute')
     and not has_function_privilege('anon', 'public.link_health()', 'execute') and not has_function_privilege('authenticated', 'public.link_health()', 'execute')
     and has_function_privilege('service_role', 'public.link_health()', 'execute')
  then ok := ok + 1; else problems := problems || 'admin_stats, admin_signups_page or link_health: who may call it changed'::text; end if;

  -- 1. admin_stats, the admin not a reader
  s0 := pg_temp.zzha_stats(cl_adm, d1 - 3, d1 + 3);
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (a, bz, 'Zzha Anglerfish supper', d1 + time '12:00', 'UTC', 'Zzha cellar', 'Lima', 'hidden') returning id into ev_h;
  insert into public.rsvps (event_id, profile_id, status, visibility, checked_in_at) values (ev_h, g, 'going', 'public', now());
  s1 := pg_temp.zzha_stats(cl_adm, d1 - 3, d1 + 3);
  if (s1 -> 'tiles' ->> 'events')::int = (s0 -> 'tiles' ->> 'events')::int + 1 and (s1 -> 'tiles' ->> 'rsvps')::int = (s0 -> 'tiles' ->> 'rsvps')::int + 1
     and (s1 -> 'tiles' ->> 'checked_in')::int = (s0 -> 'tiles' ->> 'checked_in')::int + 1
     and (s1 -> 'tiles' ->> 'event_businesses')::int = (s0 -> 'tiles' ->> 'event_businesses')::int + 1
  then ok := ok + 1; else problems := problems || format('a hidden event in the totals: %s, then %s', s0 -> 'tiles', s1 -> 'tiles'); end if;
  if s1 -> 'events' = s0 -> 'events' and s1::text not like '%Anglerfish%' and s1::text not like '%' || ev_h || '%' and s1::text not like '%Zzhaguest%' and s1::text not like '%Zzha%'
  then ok := ok + 1; else problems := problems || ('a hidden event is named in admin_stats to an admin who isn''t a reader: ' || (s1 -> 'events')::text); end if;
  if array(select jsonb_object_keys(s1) order by 1) = array['after', 'cities', 'events', 'feedback', 'help', 'members_by_month', 'missed', 'opens', 'shares', 'tiles', 'weeks']
     and jsonb_typeof(s1 -> 'events') = 'array'
  then ok := ok + 1; else problems := problems || ('admin_stats'' keys changed: ' || array_to_string(array(select jsonb_object_keys(s1) order by 1), ' ')); end if;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (a, bz, 'Zzha Open mackerel', d1 + time '18:00', 'UTC', 'Bar', 'Lima', 'members') returning id into ev_o;
  s2 := pg_temp.zzha_stats(cl_adm, d1 - 3, d1 + 3);
  select e into x from jsonb_array_elements(s2 -> 'events') e where e ->> 'id' = ev_o::text;
  if x ->> 'title' = 'Zzha Open mackerel' and array(select jsonb_object_keys(x) order by 1) = array['business', 'checked_in', 'connections', 'id', 'rsvps', 'starts_at', 'timezone', 'title']
     and jsonb_array_length(s2 -> 'events') = jsonb_array_length(s0 -> 'events') + 1 and s2::text not like '%Anglerfish%'
  then ok := ok + 1; else problems := problems || ('an open event isn''t listed as before: ' || (s2 -> 'events')::text); end if;

  -- 2. join requests: through the hidden event's link, a guest's own link to it, and the open event's
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev_h, 'Hal Zzha', 'zzha.hal@example.test', a, bz) returning link_token into gt;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_event) values ('Hana', 'Zz', 'zzha.s1@example.test', 'Lima', true, 'ok', ev_h);
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_event, src_invite) values ('Hal', 'Zz', 'zzha.s2@example.test', 'Lima', true, 'ok', ev_h, gt);
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_event) values ('Olga', 'Zz', 'zzha.s3@example.test', 'Lima', true, 'ok', ev_o);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  for r in select * from (values ('the hidden event''s link', 'zzha.s1@example.test', 'event', null), ('a guest''s own link to the hidden event', 'zzha.s2@example.test', 'event_invite', null),
      ('an open event''s link', 'zzha.s3@example.test', 'event', 'Zzha Open mackerel')) v(label, em, via, title) loop
    x := pg_temp.zzha_signup(cl_adm, r.em);
    if x ->> 'came_via' = r.via and x -> 'brought_by' ->> 'name' = 'Ada Zzmember' and x ? 'event' and (x -> 'event' ->> 'title') is not distinct from r.title
       and (r.title is not null or (x -> 'event' = 'null'::jsonb and x::text not like '%Anglerfish%' and x::text not like '%' || ev_h || '%'))
    then ok := ok + 1; else problems := problems || format('a join request through %s, admin not a reader: %s', r.label, x); end if;
  end loop;
  -- the stored rows still know their event
  if (select count(*) from public.signups where email in ('zzha.s1@example.test', 'zzha.s2@example.test') and event_id = ev_h) = 2
  then ok := ok + 1; else problems := problems || 'a join request lost the event it came through'::text; end if;

  -- 3. the admin is invited to it, so a reader
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, adm, a, bz);
  s3 := pg_temp.zzha_stats(cl_adm, d1 - 3, d1 + 3);
  select e into x from jsonb_array_elements(s3 -> 'events') e where e ->> 'id' = ev_h::text;
  if x ->> 'title' = 'Zzha Anglerfish supper' and (x ->> 'rsvps')::int = 1 and (x ->> 'checked_in')::int = 1 and s3 -> 'tiles' = s2 -> 'tiles'
  then ok := ok + 1; else problems := problems || ('a hidden event isn''t listed to an admin invited to it, or the totals moved: ' || coalesce(x::text, 'not there')); end if;
  bad := '';
  for r in select * from (values ('zzha.s1@example.test'), ('zzha.s2@example.test')) v(em) loop
    x := pg_temp.zzha_signup(cl_adm, r.em);
    if x -> 'event' is distinct from jsonb_build_object('id', ev_h, 'title', 'Zzha Anglerfish supper') then bad := bad || ' ' || (x -> 'event')::text; end if;
  end loop;
  if bad = '' then ok := ok + 1; else problems := problems || ('a join request''s hidden event isn''t named to an admin who reads it:' || bad); end if;

  -- 4. a hidden series' night
  nd := current_date + 7;
  s0 := pg_temp.zzha_stats(cl_adm, nd - 2, nd + 2);
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzha Viperfish nights', 'UTC', '12:00', nd, nd + 7, 'Lima', 'hidden') returning id into srs;
  select id into n1 from public.events where series_id = srs order by occurs_on limit 1;
  select id into n2 from public.events where series_id = srs order by occurs_on offset 1 limit 1;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n1, g, 'going', 'public');
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_event) values ('Nia', 'Zz', 'zzha.s4@example.test', 'Lima', true, 'ok', n1);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  s1 := pg_temp.zzha_stats(cl_adm, nd - 2, nd + 2);
  x := pg_temp.zzha_signup(cl_adm, 'zzha.s4@example.test');
  if n2 is not null and (s1 -> 'tiles' ->> 'events')::int = (s0 -> 'tiles' ->> 'events')::int + 1 and (s1 -> 'tiles' ->> 'rsvps')::int = (s0 -> 'tiles' ->> 'rsvps')::int + 1
     and s1 -> 'events' = s0 -> 'events' and s1::text not like '%Viperfish%' and s1::text not like '%' || n1 || '%'
     and x -> 'event' = 'null'::jsonb and x::text not like '%Viperfish%'
  then ok := ok + 1; else problems := problems || format('a hidden series'' night, admin not a reader: totals %s then %s, list %s, join request %s', s0 -> 'tiles', s1 -> 'tiles', s1 -> 'events', x -> 'event'); end if;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n2, adm, a, bz);
  s2 := pg_temp.zzha_stats(cl_adm, nd - 2, nd + 2);
  x := pg_temp.zzha_signup(cl_adm, 'zzha.s4@example.test');
  if exists (select 1 from jsonb_array_elements(s2 -> 'events') e where e ->> 'id' = n1::text and e ->> 'title' = 'Zzha Viperfish nights')
     and s2 -> 'tiles' = s1 -> 'tiles' and x -> 'event' ->> 'id' = n1::text
  then ok := ok + 1; else problems := problems || ('a hidden series'' night isn''t named to an admin invited to another night: ' || (s2 -> 'events')::text); end if;

  -- 5. link_health(), beside a copy without the new part
  def := pg_get_functiondef('public.link_health()'::regprocedure);
  cut := position('    -- a hidden event, opened by a stranger' in def);
  upto := position('    raise exception using errcode = ''P0099''' in def);
  if cut = 0 or upto <= cut or (length(def) - length(replace(def, '-- a hidden event, opened by a stranger', ''))) <> length('-- a hidden event, opened by a stranger') then
    raise exception 'link_health hasn''t the hidden event''s part once, before its rollback'; end if;
  execute replace(left(def, cut - 1) || substr(def, upto), 'FUNCTION public.link_health()', 'FUNCTION pg_temp.zzha_old_health()');
  fp := pg_temp.zzha_left();
  update private.health_runs set at = now() - interval '1 hour' where id = 1;
  execute 'select pg_temp.zzha_old_health()' into h0;
  h1 := pg_temp.zzha_health();
  fp2 := pg_temp.zzha_left();
  if (h0 ->> 'sampled')::boolean then
    skipped := skipped || 'link_health is one check higher (it samples cards here, so two runs can differ)'::text;
  elsif (h1 ->> 'checks')::int = (h0 ->> 'checks')::int + 1 then ok := ok + 1;
  else problems := problems || format('link_health made %s checks, %s without the hidden event''s', h1 ->> 'checks', h0 ->> 'checks'); end if;
  if h1 -> 'problems' = h0 -> 'problems' and h1 -> 'ok' = h0 -> 'ok' and not (h1 ? 'cached') then ok := ok + 1;
  else problems := problems || format('link_health has other problems than without the hidden event''s check: %s, was %s', h1 -> 'problems', h0 -> 'problems'); end if;
  if (h1 ->> 'ok')::boolean then ok := ok + 1; else problems := problems || ('link_health isn''t healthy here: ' || (h1 -> 'problems')::text); end if;
  if fp = fp2 then ok := ok + 1; else problems := problems || format('link_health left something behind: %s, then %s', fp, fp2); end if;
  h2 := public.link_health();
  if (h2 ->> 'cached')::boolean and h2 - 'cached' = h1 then ok := ok + 1; else problems := problems || 'link_health didn''t answer from its cache'::text; end if;
  -- broken five ways, one at a time: each its own problem, and only that one
  pe := pg_get_functiondef('public.public_event(uuid)'::regprocedure);
  for r in select * from (values
      ('no answer, as if missing', 'return null;', 'a hidden event''s link says there is no such event'),
      ('an error', 'raise exception ''zzha broken'';', 'a hidden event''s link check broke: zzha broken'),
      ('the whole event', 'return private.event_page_json(p_id);', 'a hidden event''s link shows the event to a stranger'),
      ('the private answer with a title in it', 'return jsonb_build_object(''private'', true, ''title'', (select e.title from public.events e where e.id = p_id));', 'a hidden event''s link shows the event to a stranger'),
      ('strangers may not ask', null, 'strangers cannot open event links')) v(label, body, says) loop
    if r.body is null then execute 'revoke execute on function public.public_event(uuid) from public, anon';
    else execute 'create or replace function public.public_event(p_id uuid) returns jsonb language plpgsql stable security definer set search_path to '''' as $zz$ begin ' || r.body || ' end $zz$'; end if;
    h2 := pg_temp.zzha_health();
    if (h2 -> 'problems') - array(select jsonb_array_elements_text(h1 -> 'problems')) = jsonb_build_array(r.says) and not (h2 ->> 'ok')::boolean and pg_temp.zzha_left() = fp
    then ok := ok + 1; else problems := problems || format('public_event broken (%s): link_health says %s', r.label, h2 -> 'problems'); end if;
    execute pe;
  end loop;
  execute 'grant execute on function public.public_event(uuid) to anon';
  h2 := pg_temp.zzha_health();
  if h2 -> 'problems' = h1 -> 'problems' then ok := ok + 1; else problems := problems || 'link_health isn''t healthy again once public_event is put back'::text; end if;
