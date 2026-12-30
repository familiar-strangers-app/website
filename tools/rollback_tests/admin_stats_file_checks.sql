-- Checks for the admin_stats_file migration (new-look 126 part 20a): what the Stats file is made from, for the super admin
-- only, each download a row in the admin log.
-- The cast: Zzsf Main, run by Ada, with three events 401 days out: a dinner for members in Zzsf Town, a public night in
-- another city, and a private dinner (visibility 'hidden') in Zzsf Town with Gus going. The callers: Sue, a super admin who
-- isn't one of the private dinner's readers until check 6; Stan, a staff admin; Gus, a member; and a stranger.
--   1. who may call it at all
--   2. refused, each with its own words, and no row: a member, a stranger, a staff admin, a super admin with no code and
--      one with an old code; a missing date
--   3. the super admin's answer: the parts named and no others, the same numbers as admin_stats, and one row; a second
--      download is a second row
--   4. with a city, with spaces round it, and with a blank one
--   5. a private event: counted in the totals, not among the events
--   6. the same once she is one of its readers: among them, as on the page
--   7. the log can't take the row: no answer
-- Nothing here is kept.
-- declare: a uuid; bz uuid; g uuid; sf uuid; su uuid; ev_h uuid; cl_su text; d0 date := current_date - 30; d1 date := current_date + 401; d2 date := current_date + 404; r record; k text; x jsonb; s jsonb; b0 jsonb; n0 bigint; n1 bigint; id0 bigint; says text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- one call as someone: its answer, or {"refused": <message>} (cl null is a stranger)
  create or replace function pg_temp.zzsf_call(cl text, fn text, f date, t date, city text default null) returns jsonb language plpgsql as $zz$
  declare r jsonb;
  begin
    begin
      perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
      if cl is null then set local role anon; else set local role authenticated; end if;
      if fn = 'file' then r := public.admin_stats_file(f, t, city); else r := public.admin_stats(f, t, city); end if;
      reset role;
    exception when raise_exception or insufficient_privilege or undefined_function then r := jsonb_build_object('refused', sqlerrm); end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return r;
  end $zz$;
  -- claims: signed in, with an authenticator code this many hours old, or none
  create or replace function pg_temp.zzsf_claims(who uuid, hours int) returns text language sql as $zz$
    select case when hours is null then json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal1',
        'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))
      else json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal2',
        'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint - hours * 3600))) end::text $zz$;
  -- what the file should hold, worked out from the page's answer: its own parts, the events in order without their ids
  create or replace function pg_temp.zzsf_want(s jsonb) returns jsonb language sql as $zz$
    select (s - array['opens', 'feedback', 'cities']) || jsonb_build_object('events',
      coalesce((select jsonb_agg(v - 'id' order by n) from jsonb_array_elements(s -> 'events') with ordinality e(v, n)), '[]'::jsonb)) $zz$;

  a := pg_temp.test_member('zzsf.a', 'Ada', 'Zzsfhost', p_business => 'Zzsf Main');
  select business_id into bz from public.business_members where profile_id = a;
  g := pg_temp.test_member('zzsf.g', 'Gus', 'Zzsfgoing');
  sf := pg_temp.test_member('zzsf.sf', 'Stan', 'Zzsfstaff');
  su := pg_temp.test_member('zzsf.su', 'Sue', 'Zzsfsuper');
  insert into private.admins (user_id, kind) values (su, 'super'), (sf, 'staff');
  cl_su := pg_temp.zzsf_claims(su, 0);
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility) values
    (a, bz, 'Zzsf Members dinner', d1 + time '12:00', 'UTC', 'Zzsf Town', 'members'),
    (a, bz, 'Zzsf Public night', d1 + time '18:00', 'UTC', 'Zzsf Elsewhere', 'public');
  b0 := pg_temp.zzsf_call(cl_su, 'page', d0, d2);
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzsf Lanternfish dinner', d1 + time '20:00', 'UTC', 'Zzsf Town', 'hidden') returning id into ev_h;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, g, 'going', 'public');
  if not exists (select 1 from private.admins where user_id = su and kind = 'super') or not exists (select 1 from private.admins where user_id = sf and kind = 'staff')
     or exists (select 1 from private.admins where user_id = g) or b0 -> 'tiles' is null then raise exception 'the callers aren''t what they should be'; end if;

  -- 1. who may call it at all
  if to_regprocedure('public.admin_stats_file(date, date, text)') is not null
     and not has_function_privilege('anon', to_regprocedure('public.admin_stats_file(date, date, text)')::oid, 'execute')
     and has_function_privilege('authenticated', to_regprocedure('public.admin_stats_file(date, date, text)')::oid, 'execute')
  then ok := ok + 1; else problems := problems || 'grants: it isn''t there, strangers may call it, or signed-in people may not'::text; end if;

  -- 2. refused, and no row
  select coalesce(max(id), 0) into id0 from private.admin_audit;
  for r in select * from (values ('a member', pg_temp.zzsf_claims(g, 0), d0, d2, 'super admin only'), ('a stranger', null, d0, d2, 'permission denied for function admin_stats_file'),
      ('a staff admin', pg_temp.zzsf_claims(sf, 0), d0, d2, 'super admin only'), ('a staff admin with no dates', pg_temp.zzsf_claims(sf, 0), null, null, 'super admin only'),
      ('a super admin with no code', pg_temp.zzsf_claims(su, null), d0, d2, 'super admin only'), ('a super admin with an old code', pg_temp.zzsf_claims(su, 13), d0, d2, 'super admin only'),
      ('no first date', cl_su, null, d2, 'both dates are needed'), ('no last date', cl_su, d0, null, 'both dates are needed')) v(who, cl, f, t, want) loop
    x := pg_temp.zzsf_call(r.cl, 'file', r.f, r.t);
    if x = jsonb_build_object('refused', r.want) then ok := ok + 1; else problems := problems || format('%s: %s', r.who, coalesce(left(x::text, 200), 'null')); end if;
  end loop;
  select count(*) into n1 from private.admin_audit t where t.id > id0 and (t.action = 'stats_download' or t.actor in (g, sf, su));
  if to_regprocedure('public.admin_stats_file(date, date, text)') is not null and n1 = 0
  then ok := ok + 1; else problems := problems || format('the refused calls wrote %s rows, or there is nothing to call', n1); end if;
  -- the staff admin still reads the page
  if jsonb_typeof(pg_temp.zzsf_call(pg_temp.zzsf_claims(sf, 0), 'page', d0, d2) -> 'tiles') = 'object'
  then ok := ok + 1; else problems := problems || 'a staff admin can''t read the totals'::text; end if;

  -- 3. the super admin's answer and its row
  s := pg_temp.zzsf_call(cl_su, 'page', d0, d2);
  x := pg_temp.zzsf_call(cl_su, 'file', d0, d2);
  if array(select jsonb_object_keys(x) order by 1) = array['after', 'events', 'help', 'members_by_month', 'missed', 'shares', 'tiles', 'weeks']
  then ok := ok + 1; else problems := problems || ('the answer''s parts: ' || array_to_string(array(select jsonb_object_keys(x) order by 1), ' ')); end if;
  if jsonb_array_length(s -> 'events') >= 2 and (s -> 'tiles' ->> 'members')::int >= 4 and x = pg_temp.zzsf_want(s)
  then ok := ok + 1; else
    select string_agg(w.key, ', ') into k from jsonb_each(pg_temp.zzsf_want(s)) w where x -> w.key is distinct from w.value;
    problems := problems || ('the file and the page differ in: ' || coalesce(k, 'nothing, but there is too little to compare')); end if;
  if jsonb_array_length(x -> 'events') >= 2 and not exists (select 1 from jsonb_array_elements(x -> 'events') v
       where array(select jsonb_object_keys(v) order by 1) <> array['business', 'checked_in', 'connections', 'rsvps', 'starts_at', 'timezone', 'title'])
  then ok := ok + 1; else problems := problems || ('the events'' parts: ' || coalesce(x -> 'events' -> 0, 'null')::text); end if;
  select count(*) into n1 from private.admin_audit t where t.id > id0 and (t.action = 'stats_download' or t.actor = su) and t.action <> 'admin_stats';   -- the page's own read is a row too
  if n1 = 1 and exists (select 1 from private.admin_audit t where t.id > id0 and t.actor = su and t.action = 'stats_download'
       and t.args = jsonb_build_object('from', d0, 'to', d2, 'city', null) and t.at = now())
  then ok := ok + 1; else problems := problems || format('one download wrote %s rows, or not the right one', n1); end if;
  x := pg_temp.zzsf_call(cl_su, 'file', d0, d2);
  select count(*) into n1 from private.admin_audit t where t.id > id0 and t.actor = su and t.action = 'stats_download' and t.args = jsonb_build_object('from', d0, 'to', d2, 'city', null);
  if x ? 'tiles' and n1 = 2 then ok := ok + 1; else problems := problems || format('two downloads left %s rows', n1); end if;

  -- 4. a city, a city with spaces round it, a blank one: the answer, and in the row only that there was one
  for r in select * from (values ('a city', 'Zzsf Town', 'Zzsf Town'), ('a city with spaces', '  Zzsf Town ', 'Zzsf Town'), ('a blank city', '   ', null), ('an empty city', '', null)) v(label, city, logged) loop
    select coalesce(max(id), 0) into n0 from private.admin_audit;
    s := pg_temp.zzsf_call(cl_su, 'page', d1, d2, r.logged);
    x := pg_temp.zzsf_call(cl_su, 'file', d1, d2, r.city);
    if x = pg_temp.zzsf_want(s) and x -> 'events' @> '[{"title": "Zzsf Members dinner"}]'::jsonb
       and (x -> 'events' @> '[{"title": "Zzsf Public night"}]'::jsonb) = (r.logged is null)
    then ok := ok + 1; else problems := problems || format('%s: the answer is wrong: %s', r.label, coalesce(left((x -> 'events')::text, 200), 'null')); end if;
    if (select count(*) from private.admin_audit t where t.id > n0 and t.actor = su and t.action <> 'admin_stats') = 1
       and exists (select 1 from private.admin_audit t where t.id > n0 and t.actor = su and t.action = 'stats_download' and t.args = jsonb_build_object('from', d1, 'to', d2, 'city', case when r.logged is not null then true end))
    then ok := ok + 1; else problems := problems || format('%s: the row is wrong', r.label); end if;
  end loop;

  -- 5. the private dinner, Sue not one of its readers
  x := pg_temp.zzsf_call(cl_su, 'file', d0, d2);
  if x ? 'tiles' and x::text not like '%Lanternfish%' and x::text not like '%' || ev_h || '%' and x -> 'events' @> '[{"title": "Zzsf Members dinner"}]'::jsonb
  then ok := ok + 1; else problems := problems || 'the private dinner is named, or the open one is gone'::text; end if;
  if (x -> 'tiles' ->> 'events')::int = (b0 -> 'tiles' ->> 'events')::int + 1 and (x -> 'tiles' ->> 'rsvps')::int = (b0 -> 'tiles' ->> 'rsvps')::int + 1
  then ok := ok + 1; else problems := problems || format('the private dinner in the totals: %s, then %s', b0 -> 'tiles', x -> 'tiles'); end if;

  -- 6. ... and once she is invited to it
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, su, a, bz);
  x := pg_temp.zzsf_call(cl_su, 'file', d0, d2);
  if x = pg_temp.zzsf_want(pg_temp.zzsf_call(cl_su, 'page', d0, d2)) and x -> 'events' @> '[{"title": "Zzsf Lanternfish dinner", "rsvps": 1}]'::jsonb
  then ok := ok + 1; else problems := problems || 'one of its readers doesn''t get the private dinner as the page gives it'::text; end if;

  -- 7. no row, no file
  says := 'answered';
  begin
    alter table private.admin_audit add constraint zzsf_shut check (action <> 'stats_download') not valid;
    perform set_config('request.jwt.claims', cl_su, true);
    set local role authenticated;
    x := public.admin_stats_file(d0, d2, null);
    raise exception using errcode = 'P0099', message = 'undo';
  exception when check_violation then says := 'nothing'; when undefined_function then says := 'not there'; when sqlstate 'P0099' then null; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if says = 'nothing' then ok := ok + 1; else problems := problems || ('a download whose row can''t be written: ' || says); end if;
