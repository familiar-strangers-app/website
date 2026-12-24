-- Checks for the series_end migration (review-fixes 65): a business admin ends a series, before its first night or after.
-- The cast: Zzse Main with its admin Ada and Tess on its team; Xia, admin of Zzse Other; Gus, who answers; Una, a member.
-- pg_temp.zzse(member, sql) runs one statement as that member (their claims, role authenticated) and answers the rows it
-- changed, or the SQLSTATE it was refused with. pg_temp.zzse_nights(series) lists its nights: days from today in the
-- series' own zone, 'on' or 'off' (cancelled). pg_temp.zzse_row(series) answers the row: is ended_at set, and ends_on in
-- days from today. Every series is made, ended and edited by Ada as a member. As the owner: past nights, a guest's invite
-- and a sent reminder that set the scene, the daily job's calls, and reading results.
-- The zones: Kiritimati (UTC+14) and Pago Pago (UTC-11) are never on the same date, so one of them always differs from the
-- server's: "today" must be the series' own.
-- declare: a uuid; t uuid; x uuid; g uuid; un uuid; bz uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; n uuid[]; k uuid[]; c_ann uuid; r record; st text; fp text; fp2 text; was integer; d0 date; j jsonb;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  create or replace function pg_temp.zzse(p uuid, q text) returns text language plpgsql as $zz$
  declare c int; res text;
  begin
    perform set_config('request.jwt.claims', case when p is null then '{"role":"anon"}' else json_build_object('sub', p, 'role', 'authenticated')::text end, true);
    if p is null then set local role anon; else set local role authenticated; end if;
    begin execute q; get diagnostics c = row_count; res := c::text; exception when others then res := sqlstate; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return res;
  end $zz$;
  create or replace function pg_temp.zzse_nights(s uuid) returns text language sql as $zz$
    select coalesce(string_agg((e.occurs_on - (now() at time zone es.timezone)::date) || case when e.cancelled then ' off' else ' on' end, ', ' order by e.occurs_on), 'none')
    from public.events e join public.event_series es on es.id = e.series_id where e.series_id = s $zz$;
  create or replace function pg_temp.zzse_row(s uuid) returns text language sql as $zz$
    select case when es.ended_at is null then 'runs' else 'ended' end || ' ' || coalesce((es.ends_on - (now() at time zone es.timezone)::date)::text, 'open') from public.event_series es where es.id = s $zz$;
  -- a weekly series of Ada's: its first night in days from today, its zone, who sees it, its start time
  create or replace function pg_temp.zzse_new(p uuid, biz uuid, nm text, first int, tz text, vis text, at time) returns uuid language plpgsql as $zz$
  declare res text; id_ uuid;
  begin
    res := pg_temp.zzse(p, format('insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, starts_on, city, visibility) values (%L, %L, %L, %L, %L, 60, %L, %L, %L)',
      biz, p, nm, tz, at, (now() at time zone tz)::date + first, 'Lima', vis));
    select id into id_ from public.event_series where business_id = biz and title = nm;
    if res <> '1' or id_ is null then raise exception 'setup: % was not made: %', nm, res; end if;
    return id_;
  end $zz$;

  a := pg_temp.test_member('zzse.a', 'Ada', p_business => 'Zzse Main');
  select business_id into bz from public.business_members where profile_id = a;
  x := pg_temp.test_member('zzse.x', 'Xia', p_business => 'Zzse Other');
  t := pg_temp.test_member('zzse.t', 'Tess'); g := pg_temp.test_member('zzse.g', 'Gus'); un := pg_temp.test_member('zzse.un', 'Una');
  insert into public.business_members (business_id, profile_id, role) values (bz, t, 'team');   -- as after an accepted invite

  -- 1. the column, its grants, the check, the function's rights
  if exists (select 1 from pg_attribute where attrelid = 'public.event_series'::regclass and attname = 'ended_at' and not attisdropped and not attnotnull and not atthasdef and atttypid = 'timestamptz'::regtype)
     and not exists (select 1 from unnest(array['anon', 'authenticated']) w(who) where has_column_privilege(w.who, 'public.event_series', 'ended_at', 'SELECT') <> has_column_privilege(w.who, 'public.event_series', 'ends_on', 'SELECT')
       or has_column_privilege(w.who, 'public.event_series', 'ended_at', 'INSERT') or has_column_privilege(w.who, 'public.event_series', 'ended_at', 'UPDATE'))
     and has_column_privilege('authenticated', 'public.event_series', 'ended_at', 'SELECT')
  then ok := ok + 1; else problems := problems || 'ended_at: missing, not a plain nullable time, or its grants are wrong'::text; end if;
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.event_series'::regclass and conname = 'event_series_check' and convalidated) = 'CHECK (((ends_on IS NULL) OR (ends_on >= starts_on)))'
  then ok := ok + 1; else problems := problems || 'event_series_check is gone or changed'::text; end if;
  if (select prosecdef and array_to_string(proconfig, ',') like 'search_path=%' from pg_proc where oid = 'public.series_end(uuid)'::regprocedure)
     and has_function_privilege('authenticated', 'public.series_end(uuid)', 'execute') and not has_function_privilege('anon', 'public.series_end(uuid)', 'execute')
  then ok := ok + 1; else problems := problems || 'series_end: its rights are wrong'::text; end if;

  -- 2. a series that hasn't started, open and hidden alike. First night in 10 days, seven nights made (10 to 52). Gus answers
  -- the first, Ann is invited by email to the second, Una is invited to the third, a reminder has gone for the fourth, and
  -- the fifth was edited on its own; the last two nobody has touched
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.offline_contacts (name, email) values ('Ann Zzse', 'zzse.ann@example.test') returning id into c_ann;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  for r in select * from (values ('open', 'members', 'Pacific/Kiritimati'), ('hidden', 'hidden', 'Pacific/Pago_Pago')) v(label, vis, tz) loop
    s1 := pg_temp.zzse_new(a, bz, 'Zzse ' || r.label, 10, r.tz, r.vis, '19:00');
    select array_agg(id order by occurs_on) into n from public.events where series_id = s1;
    if cardinality(n) <> 7 then raise exception 'setup: % nights, not 7', cardinality(n); end if;
    insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n[3], un, a, bz);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (n[1], g, 'going', 'public');
    perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := public.invite_people_to_event(n[2], null, array[c_ann]);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if j ->> 'guests' <> '1' then raise exception 'setup: the email guest was not invited: %', j; end if;
    insert into public.reminders_sent (event_id, profile_id) values (n[4], un);
    st := pg_temp.zzse(a, format('update public.events set title = %L, detached = true where id = %L', 'Zzse own', n[5]));
    -- not before today's way: an end date of today is refused still, and nothing changes
    fp := pg_temp.zzse_nights(s1);
    st := pg_temp.zzse(a, format('update public.event_series set ends_on = %L where id = %L', (now() at time zone r.tz)::date, s1));
    if st = '23514' and pg_temp.zzse_nights(s1) = fp and pg_temp.zzse_row(s1) = 'runs open' then ok := ok + 1; else problems := problems || format('%s: an end date before the first night, saved directly: %s', r.label, st); end if;
    -- nobody else ends it
    st := concat_ws(' ', pg_temp.zzse(t, format('select public.series_end(%L)', s1)), pg_temp.zzse(x, format('select public.series_end(%L)', s1)), pg_temp.zzse(un, format('select public.series_end(%L)', s1)),
      pg_temp.zzse(null, format('select public.series_end(%L)', s1)), pg_temp.zzse(a, format('select public.series_end(%L)', gen_random_uuid())), pg_temp.zzse(a, 'select public.series_end(null)'));
    if st = '42501 42501 42501 42501 42501 42501' and pg_temp.zzse_nights(s1) = fp and pg_temp.zzse_row(s1) = 'runs open' then ok := ok + 1;
    else problems := problems || format('%s: ended by a teammate, another business''s admin, a member, a stranger; no such series, none named: %s', r.label, st); end if;
    -- Ada ends it
    perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := public.series_end(p => s1);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if j = '{"status":"ended"}'::jsonb and pg_temp.zzse_row(s1) = 'ended 10' then ok := ok + 1; else problems := problems || format('%s: ended before its first night: %s, %s', r.label, j, pg_temp.zzse_row(s1)); end if;
    if pg_temp.zzse_nights(s1) = '10 off, 17 off, 24 off, 31 off, 38 off' and (select count(*) from public.events where id = any (n[1:5]) and series_id = s1) = 5
       and not exists (select 1 from public.events where id = any (n[6:7])) then ok := ok + 1;
    else problems := problems || format('%s: its nights after that: %s', r.label, pg_temp.zzse_nights(s1)); end if;
    -- what was kept still opens, answers and all
    if exists (select 1 from public.rsvps where event_id = n[1] and profile_id = g and status = 'going') and exists (select 1 from public.guest_invites where event_id = n[2])
       and exists (select 1 from public.event_invites where event_id = n[3] and profile_id = un) and exists (select 1 from public.reminders_sent where event_id = n[4] and profile_id = un)
       and pg_temp.zzse(g, format('do $q$ begin if (select cancelled from public.events where id = %L) is not true or public.public_event(%L) ->> ''cancelled'' is distinct from ''true'' then raise exception using errcode = ''ZZ001''; end if; end $q$', n[1], n[1])) = '0'
    then ok := ok + 1; else problems := problems || format('%s: a kept night lost its answer, invite or reminder, or doesn''t open as cancelled for the one who answered', r.label); end if;
    -- the daily job makes nothing, today or (as if weeks had gone by) with the first night still inside its eight weeks
    fp := pg_temp.zzse_nights(s1);
    perform private.fill_series(s1); perform private.fill_all_series();
    if pg_temp.zzse_nights(s1) = fp then ok := ok + 1; else problems := problems || format('%s: the daily job made nights: %s', r.label, pg_temp.zzse_nights(s1)); end if;
    -- a second call, and one from the stale form's side, change nothing
    select rev into was from public.event_series where id = s1;
    select string_agg(concat_ws(' ', id, rev, cancelled), ',' order by id) into fp from public.events where series_id = s1;
    st := pg_temp.zzse(a, format('select public.series_end(%L)', s1));
    select string_agg(concat_ws(' ', id, rev, cancelled), ',' order by id) into fp2 from public.events where series_id = s1;
    if st = '1' and fp = fp2 and (select rev from public.event_series where id = s1) is not distinct from was and pg_temp.zzse_row(s1) = 'ended 10' then ok := ok + 1; else problems := problems || format('%s: ended twice: %s', r.label, st); end if;
    -- an ordinary save that sends the same end date leaves it ended, and makes nothing
    st := pg_temp.zzse(a, format('update public.event_series set title = title || %L, ends_on = ends_on, rev = rev where id = %L', ' 2', s1));
    if st = '1' and pg_temp.zzse_row(s1) = 'ended 10' and pg_temp.zzse_nights(s1) = '10 off, 17 off, 24 off, 31 off, 38 off' then ok := ok + 1; else problems := problems || format('%s: a save after the end: %s, %s, %s', r.label, st, pg_temp.zzse_row(s1), pg_temp.zzse_nights(s1)); end if;
    -- nobody writes ended_at straight
    st := concat_ws(' ', pg_temp.zzse(a, format('update public.event_series set ended_at = null where id = %L', s1)), pg_temp.zzse(a, format('update public.event_series set ended_at = now() where id = %L', s1)),
      pg_temp.zzse(a, format('insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ended_at) values (%L, %L, %L, %L, %L, current_date + 7, now())', bz, a, 'Zzse sneaky', 'UTC', '19:00')));
    if st = '42501 42501 42501' then ok := ok + 1; else problems := problems || format('%s: ended_at written by a member: %s', r.label, st); end if;
    -- a later end date brings it back: nights are made again up to it, the cancelled ones stay cancelled
    st := pg_temp.zzse(a, format('update public.event_series set ends_on = %L where id = %L', (now() at time zone r.tz)::date + 52, s1));
    if st = '1' and pg_temp.zzse_row(s1) = 'runs 52' and pg_temp.zzse_nights(s1) = '10 off, 17 off, 24 off, 31 off, 38 off, 45 on, 52 on' then ok := ok + 1;
    else problems := problems || format('%s: brought back with a later end date: %s, %s, %s', r.label, st, pg_temp.zzse_row(s1), pg_temp.zzse_nights(s1)); end if;
    -- ended again, then brought back by clearing the end date
    st := pg_temp.zzse(a, format('select public.series_end(%L)', s1)) || ' ' || pg_temp.zzse_nights(s1);
    st := st || ' ' || pg_temp.zzse(a, format('update public.event_series set ends_on = null where id = %L', s1));
    if st = '1 10 off, 17 off, 24 off, 31 off, 38 off 1' and pg_temp.zzse_row(s1) = 'runs open' and pg_temp.zzse_nights(s1) = '10 off, 17 off, 24 off, 31 off, 38 off, 45 on, 52 on' then ok := ok + 1;
    else problems := problems || format('%s: ended again, then its end date cleared: %s, %s, %s', r.label, st, pg_temp.zzse_row(s1), pg_temp.zzse_nights(s1)); end if;
  end loop;

  -- 3. a first night more than eight weeks out: no nights yet, and none once it comes within them. The weeks going by
  -- are played by a row as it will stand 30 days on: ended 30 days ago, its first night now 40 days away
  s2 := pg_temp.zzse_new(a, bz, 'Zzse far', 70, 'Pacific/Auckland', 'members', '19:00');
  st := pg_temp.zzse_nights(s2) || ' ' || pg_temp.zzse(a, format('select public.series_end(%L)', s2)) || ' ' || pg_temp.zzse_row(s2);
  perform private.fill_all_series();
  if st = 'none 1 ended 70' and pg_temp.zzse_nights(s2) = 'none' then ok := ok + 1; else problems := problems || format('a first night 70 days out: %s, then %s', st, pg_temp.zzse_nights(s2)); end if;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, ended_at, city, visibility)
  select business_id, host_id, 'Zzse far, later', timezone, start_time, starts_on - 30, ends_on - 30, ended_at - interval '30 days', city, visibility
  from public.event_series where id = s2 returning id into s2;
  perform private.fill_series(s2); perform private.fill_all_series();
  if pg_temp.zzse_row(s2) = 'ended 40' and pg_temp.zzse_nights(s2) = 'none' then ok := ok + 1; else problems := problems || format('the same series 30 days on: %s, %s', pg_temp.zzse_row(s2), pg_temp.zzse_nights(s2)); end if;

  -- 4. a series that has started, with a night today at one minute to midnight: past nights untouched, tonight kept, the
  -- next one (answered) cancelled, the rest removed. The nights before today are made as the owner, as cron made them
  s3 := pg_temp.zzse_new(a, bz, 'Zzse started', -14, 'Pacific/Kiritimati', 'members', '23:59');
  insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone, city, visibility)
  select a, bz, s3, d, 'Zzse started', (d + time '23:59') at time zone 'Pacific/Kiritimati', 'Pacific/Kiritimati', 'Lima', 'members'
  from (select (now() at time zone 'Pacific/Kiritimati')::date - i as d from unnest(array[14, 7]) i) q;
  select array_agg(id order by occurs_on) into n from public.events where series_id = s3;
  st := pg_temp.zzse_nights(s3);
  if st <> '-14 on, -7 on, 0 on, 7 on, 14 on, 21 on, 28 on, 35 on, 42 on, 49 on, 56 on' then raise exception 'setup: the started series has %', st; end if;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n[3], g, 'going', 'public'), (n[4], g, 'maybe', 'public');
  st := pg_temp.zzse(a, format('select public.series_end(%L)', s3));
  perform private.fill_all_series();
  select array_agg(id order by occurs_on) into k from public.events where series_id = s3;
  if st = '1' and pg_temp.zzse_row(s3) = 'ended 0' and pg_temp.zzse_nights(s3) = '-14 on, -7 on, 0 on, 7 off' and k = n[1:4] then ok := ok + 1;
  else problems := problems || format('a started series: %s, %s, %s', st, pg_temp.zzse_row(s3), pg_temp.zzse_nights(s3)); end if;
  -- the same, ended the way the live app still does it (an end date of today): the same nights
  s4 := pg_temp.zzse_new(a, bz, 'Zzse old way', -14, 'Pacific/Kiritimati', 'members', '23:59');
  insert into public.rsvps (event_id, profile_id, status, visibility) select id, g, 'going', 'public' from public.events where series_id = s4 order by occurs_on offset 1 limit 1;
  st := pg_temp.zzse(a, format('update public.event_series set ends_on = %L where id = %L', (now() at time zone 'Pacific/Kiritimati')::date, s4));
  if st = '1' and pg_temp.zzse_row(s4) = 'runs 0' and pg_temp.zzse_nights(s4) = '0 on, 7 off' then ok := ok + 1; else problems := problems || format('a started series ended by its end date: %s, %s, %s', st, pg_temp.zzse_row(s4), pg_temp.zzse_nights(s4)); end if;
  -- ... and the button pressed after it: marked ended, the same nights
  st := pg_temp.zzse(a, format('select public.series_end(%L)', s4));
  if st = '1' and pg_temp.zzse_row(s4) = 'ended 0' and pg_temp.zzse_nights(s4) = '0 on, 7 off' then ok := ok + 1; else problems := problems || format('and then with the button: %s, %s, %s', st, pg_temp.zzse_row(s4), pg_temp.zzse_nights(s4)); end if;

  -- 5. the first night is today: tonight stays, answered or not, everything after goes
  s5 := pg_temp.zzse_new(a, bz, 'Zzse tonight', 0, 'Pacific/Pago_Pago', 'members', '23:59');
  st := pg_temp.zzse(a, format('select public.series_end(%L)', s5));
  perform private.fill_all_series();
  if st = '1' and pg_temp.zzse_row(s5) = 'ended 0' and pg_temp.zzse_nights(s5) = '0 on' then ok := ok + 1; else problems := problems || format('a first night today: %s, %s, %s', st, pg_temp.zzse_row(s5), pg_temp.zzse_nights(s5)); end if;

  -- 6. a series whose end date has gone by is over already: the button writes nothing, and makes no night today
  s6 := pg_temp.zzse_new(a, bz, 'Zzse over', -14, 'Pacific/Auckland', 'members', '23:59');
  st := pg_temp.zzse(a, format('update public.event_series set ends_on = %L where id = %L', (now() at time zone 'Pacific/Auckland')::date - 3, s6));
  delete from public.events where series_id = s6;
  st := st || ' ' || pg_temp.zzse(a, format('select public.series_end(%L)', s6));
  if st = '1 1' and pg_temp.zzse_row(s6) = 'runs -3' and pg_temp.zzse_nights(s6) = 'none' then ok := ok + 1; else problems := problems || format('a series already over: %s, %s, %s', st, pg_temp.zzse_row(s6), pg_temp.zzse_nights(s6)); end if;

  -- 6b. a series already over, with a kept night brought back since ("Bring this night back"): the button cancels that night
  -- again, writes nothing on the series' row and makes no night. First two series ended two days ago (the owner moves the
  -- day back, since now() stands still in here): one that has started, with a night due today, and one that hasn't
  for r in select * from (values ('started', -14, 2, '7 on', '7 off', 'ended -2'), ('not started', 10, 1, '10 on', '10 off', 'ended 10')) v(label, first, nth, back, want, wrow) loop
    s8 := pg_temp.zzse_new(a, bz, 'Zzse back, ' || r.label, r.first, 'Pacific/Auckland', 'members', '23:59');
    select array_agg(id order by occurs_on) into n from public.events where series_id = s8;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (n[r.nth], g, 'going', 'public');
    st := pg_temp.zzse(a, format('select public.series_end(%L)', s8));
    update public.event_series set ended_at = ended_at - interval '2 days', ends_on = greatest(ends_on - 2, starts_on) where id = s8;
    st := st || ' ' || pg_temp.zzse(a, format('update public.events set cancelled = false where id = %L', n[r.nth]));
    if st <> '1 1' or pg_temp.zzse_nights(s8) <> r.back or pg_temp.zzse_row(s8) <> r.wrow then raise exception 'setup: a night brought back (%): %, %, %', r.label, st, pg_temp.zzse_row(s8), pg_temp.zzse_nights(s8); end if;
    select to_jsonb(es)::text into fp from public.event_series es where es.id = s8;
    st := pg_temp.zzse(a, format('select public.series_end(%L)', s8));
    select to_jsonb(es)::text into fp2 from public.event_series es where es.id = s8;
    if st = '1' and pg_temp.zzse_nights(s8) = r.want and fp = fp2 and exists (select 1 from public.events where id = n[r.nth]) then ok := ok + 1;
    else problems := problems || format('ended (%s), a night brought back, ended again: %s, %s, row unchanged %s', r.label, st, pg_temp.zzse_nights(s8), fp = fp2); end if;
  end loop;
  -- then one never ended with the button, whose end date passed three days ago; today is one of its days
  s9 := pg_temp.zzse_new(a, bz, 'Zzse back, over', -14, 'Pacific/Auckland', 'members', '23:59');
  select array_agg(id order by occurs_on) into n from public.events where series_id = s9;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n[2], g, 'going', 'public');
  st := concat_ws(' ', pg_temp.zzse(a, format('update public.event_series set ends_on = %L where id = %L', (now() at time zone 'Pacific/Auckland')::date - 3, s9)),
    pg_temp.zzse(a, format('update public.events set cancelled = false where id = %L', n[2])));
  if st <> '1 1' or pg_temp.zzse_nights(s9) <> '7 on' then raise exception 'setup: a night brought back after the end date: %, %', st, pg_temp.zzse_nights(s9); end if;
  select to_jsonb(es)::text into fp from public.event_series es where es.id = s9;
  st := pg_temp.zzse(a, format('select public.series_end(%L)', s9));
  select to_jsonb(es)::text into fp2 from public.event_series es where es.id = s9;
  if st = '1' and pg_temp.zzse_nights(s9) = '7 off' and pg_temp.zzse_row(s9) = 'runs -3' and fp = fp2 then ok := ok + 1;
  else problems := problems || format('end date gone by, a night brought back, then ended: %s, %s, row unchanged %s', st, pg_temp.zzse_nights(s9), fp = fp2); end if;

  -- 7. a change of host alone leaves an ended series ended and its nights as they are
  s7 := pg_temp.zzse_new(a, bz, 'Zzse handed', 10, 'Pacific/Auckland', 'members', '19:00');
  select array_agg(id order by occurs_on) into n from public.events where series_id = s7;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n[1], g, 'going', 'public');
  st := pg_temp.zzse(a, format('select public.series_end(%L)', s7));
  update public.event_series set host_id = t where id = s7;
  if st = '1' and pg_temp.zzse_row(s7) = 'ended 10' and pg_temp.zzse_nights(s7) = '10 off' then ok := ok + 1; else problems := problems || format('an ended series with a new host: %s, %s, %s', st, pg_temp.zzse_row(s7), pg_temp.zzse_nights(s7)); end if;

  -- 8. each function holds its one new condition, and no more after a second run
  st := concat_ws(' ', (select count(*) from regexp_matches(pg_get_functiondef('private.fill_series(uuid)'::regprocedure), 's\.ended_at at time zone', 'g')),
    (select count(*) from regexp_matches(pg_get_functiondef('private.series_changed()'::regprocedure), 'new\.ended_at at time zone', 'g')));
  if st = '1 1' then ok := ok + 1; else problems := problems || format('the condition is in fill_series and series_changed: %s', st); end if;
