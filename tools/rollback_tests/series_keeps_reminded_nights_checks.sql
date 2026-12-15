-- Checks for the series_keeps_reminded_nights migration (ticket 59): a series regular is handed one reminder per night,
-- even when the host edits the series inside the reminder window. private.series_changed used to make again, with a
-- new id, every future night with no RSVPs and no invites; reminders_sent (and the email ledger) are keyed by the
-- night's id and went with the old night, so a new id meant a second reminder. Now a reminded night is kept.
-- People (all through pg_temp.test_member): Han (admin of Zzsk Records, the host of two weekly series, A and B), Reg (a
-- regular of A, with no RSVP), Gus (not a regular of either: RSVPed going to A's night in a week and to B's night).
-- A's first night is 22 hours away and B's 23 hours away (UTC), both inside the 20 to 26 hour window.
-- Covered: Reg is handed A's reminder once and Gus B's once, marked sent as the edge function does; after a title edit
-- and after a start time edit nothing more is handed out; the reminded night keeps its id and carries both edits; a
-- night with nothing on it is still remade with the edit; a night with an RSVP keeps its id and carries the edit; the
-- migration a second time changes nothing.
-- Every check catches its own error.
-- declare: han uuid; hb uuid; reg uuid; gus uuid; ser uuid; ser2 uuid; t timestamp; t2 timestamp; d date; ev1 uuid; ev7 uuid; ev14 uuid; evb uuid; x uuid; j jsonb; n int; n2 int; md0 text;

  -- the migration made the one condition
  begin
    if (length(pg_get_functiondef('private.series_changed()'::regprocedure))
        - length(replace(pg_get_functiondef('private.series_changed()'::regprocedure), 'from reminders_sent s', '')))
       = length('from reminders_sent s')
    then ok := ok + 1; else problems := problems || 'series_changed: the reminders_sent condition is not there once'::text; end if;
  exception when others then problems := problems || ('the condition: ' || sqlerrm); end;

  perform set_config('request.jwt.claims', '{}', true);
  han := pg_temp.test_member('zzsk.han', 'Han', p_business => 'Zzsk Records');
  select bm.business_id into hb from public.business_members bm where bm.profile_id = han and bm.role = 'admin' limit 1;
  reg := pg_temp.test_member('zzsk.reg', 'Reg');
  gus := pg_temp.test_member('zzsk.gus', 'Gus');
  t := date_trunc('minute', (now() + interval '22 hours') at time zone 'UTC');
  t2 := date_trunc('minute', (now() + interval '23 hours') at time zone 'UTC');
  d := t::date;

  -- the host makes two weekly series as the app does; Reg ticks "I'm a regular" of A; Gus RSVPs as the app does
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', han, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
    values (hb, han, 'Zzsk A', 'UTC', t::time, 120, 1, d, 'members', 'Lima', 'Bar') returning id into ser;
    insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
    values (hb, han, 'Zzsk B', 'UTC', t2::time, 120, 1, t2::date, 'members', 'Lima', 'Bar') returning id into ser2;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select e.id into ev1 from public.events e where e.series_id = ser and e.occurs_on = d;
    select e.id into ev7 from public.events e where e.series_id = ser and e.occurs_on = d + 7;
    select e.id into ev14 from public.events e where e.series_id = ser and e.occurs_on = d + 14;
    select e.id into evb from public.events e where e.series_id = ser2 and e.occurs_on = t2::date;
    perform set_config('request.jwt.claims', json_build_object('sub', reg, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.series_regulars (series_id, profile_id) values (ser, reg);
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', gus, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.rsvps (event_id, profile_id, status) values (ev7, gus, 'going'), (evb, gus, 'going');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if ev1 is not null and ev7 is not null and ev14 is not null and evb is not null then ok := ok + 1;
    else problems := problems || 'setup: the series made no nights where expected'::text; end if;
  exception when others then problems := problems || ('setup: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 1. the reminders job: Reg is handed A's reminder once and Gus B's once; the edge function marks each sent
  begin
    j := public.reminder_emails_due(500);
    select count(*) into n from jsonb_array_elements(j) r where r ->> 'profile_id' = reg::text and r ->> 'series_id' = ser::text;
    select count(*) into n2 from jsonb_array_elements(j) r where r ->> 'profile_id' = gus::text and r ->> 'event_id' = evb::text;
    if n = 1 and n2 = 1 then ok := ok + 1;
    else problems := problems || ('first run: the regular was handed ' || n || ', the RSVP ' || n2 || ', not 1 each'); end if;
    perform public.email_sent('reminder', jsonb_build_object('p_event', ev1, 'p_profile', reg), 'zzsk-test-1');
    perform public.email_sent('reminder', jsonb_build_object('p_event', evb, 'p_profile', gus), 'zzsk-test-2');
  exception when others then problems := problems || ('first run: ' || sqlerrm); end;

  -- 2. the host edits both titles, as the series form does; the job runs again
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', han, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.event_series set title = 'Zzsk A renamed' where id = ser;
    update public.event_series set title = 'Zzsk B renamed' where id = ser2;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    j := public.reminder_emails_due(500);
    select count(*) into n from jsonb_array_elements(j) r where r ->> 'profile_id' = reg::text and r ->> 'series_id' = ser::text;
    select count(*) into n2 from jsonb_array_elements(j) r where r ->> 'profile_id' = gus::text and r ->> 'series_id' = ser2::text;
    if n = 0 and n2 = 0 then ok := ok + 1;
    else problems := problems || ('title edit: the regular was handed ' || n || ' more, the RSVP ' || n2 || ' more'); end if;
    -- the reminded night keeps its id and carries the edit
    select e.id into x from public.events e where e.series_id = ser and e.occurs_on = d;
    if x = ev1 and (select title from public.events where id = ev1) = 'Zzsk A renamed' then ok := ok + 1;
    else problems := problems || ('title edit: the reminded night lost its id or the edit, id kept=' || (x is not distinct from ev1)); end if;
    -- a night with nothing on it is remade with the edit, as before
    select e.id into x from public.events e where e.series_id = ser and e.occurs_on = d + 14;
    if x is not null and x is distinct from ev14 and (select title from public.events where id = x) = 'Zzsk A renamed' then ok := ok + 1;
    else problems := problems || ('title edit: a night with nothing on it wasn''t remade with the edit, remade=' || (x is distinct from ev14)); end if;
    ev14 := x;
    -- a night with an RSVP keeps its id, its RSVP and carries the edit, as before
    if exists (select 1 from public.events where id = ev7 and title = 'Zzsk A renamed')
       and exists (select 1 from public.events where id = evb and title = 'Zzsk B renamed')
       and (select count(*) from public.rsvps where profile_id = gus and event_id in (ev7, evb)) = 2
    then ok := ok + 1; else problems := problems || 'title edit: a night with an RSVP lost its id, its RSVP or the edit'::text; end if;
  exception when others then problems := problems || ('title edit: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 3. the host moves A's start time a minute (still inside the window); the job runs again
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', han, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.event_series set start_time = (t + interval '1 minute')::time where id = ser;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select count(*) into n from jsonb_array_elements(public.reminder_emails_due(500)) r
    where r ->> 'profile_id' in (reg::text, gus::text) and r ->> 'series_id' in (ser::text, ser2::text);
    if n = 0 then ok := ok + 1; else problems := problems || ('time edit: ' || n || ' more reminders handed out'); end if;
    select e.id into x from public.events e where e.series_id = ser and e.occurs_on = d;
    if x = ev1 and (select starts_at from public.events where id = ev1) = (d + (t + interval '1 minute')::time) at time zone 'UTC'
    then ok := ok + 1; else problems := problems || ('time edit: the reminded night lost its id or the new time, id kept=' || (x is not distinct from ev1)); end if;
    select e.id into x from public.events e where e.series_id = ser and e.occurs_on = d + 14;
    if x is distinct from ev14 and (select starts_at from public.events where id = x) = (d + 14 + (t + interval '1 minute')::time) at time zone 'UTC'
       and (select starts_at from public.events where id = ev7) = (d + 7 + (t + interval '1 minute')::time) at time zone 'UTC'
    then ok := ok + 1; else problems := problems || 'time edit: the other nights didn''t take the new time as before'::text; end if;
  exception when others then problems := problems || ('time edit: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 4. safe to run twice: the migration again leaves series_changed exactly as it was
  md0 := md5(pg_get_functiondef('private.series_changed()'::regprocedure));
-- migration again
  begin
    if md5(pg_get_functiondef('private.series_changed()'::regprocedure)) = md0 then ok := ok + 1;
    else problems := problems || 'running the migration twice changed series_changed'::text; end if;
  exception when others then problems := problems || ('twice: ' || sqlerrm); end;
