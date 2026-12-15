-- Checks for ticket 59: a series regular is handed one reminder per night, even when the host edits the series inside
-- the reminder window. private.series_changed makes again, with a new id, the future nights with no RSVPs and no
-- invites; reminders_sent and the email ledger are keyed by the night's id, so a new id must not mean a new reminder.
-- People (all through pg_temp.test_member): Han (admin of Zzse Records, the host), Reg (a regular of Han's weekly
-- series, with no RSVP). The series' night is 22 hours away (UTC), so it is inside the 20 to 26 hour window.
-- Covered: the regular is handed the reminder once and the edge function's email_sent marks it; after a title edit,
-- and after a start time edit, nothing more is handed out for that series and date. The result names whether the
-- night's id changed across each edit.
-- Every check catches its own error. Runs with --checks-only (no migration of its own).
-- declare: han uuid; hb uuid; reg uuid; ser uuid; t timestamp; d date; ev1 uuid; ev2 uuid; ev3 uuid; j jsonb; n1 int; n2 int; n3 int;

  perform set_config('request.jwt.claims', '{}', true);
  han := pg_temp.test_member('zzse.han', 'Han', p_business => 'Zzse Records');
  select bm.business_id into hb from public.business_members bm where bm.profile_id = han and bm.role = 'admin' limit 1;
  reg := pg_temp.test_member('zzse.reg', 'Reg');
  t := date_trunc('minute', (now() + interval '22 hours') at time zone 'UTC');
  d := t::date;

  -- the host makes a weekly series as the app does; the member ticks "I'm a regular" as the app does
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', han, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
    values (hb, han, 'Zzse weekly', 'UTC', t::time, 120, 1, d, 'members', 'Lima', 'Bar') returning id into ser;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', reg, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.series_regulars (series_id, profile_id) values (ser, reg);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select e.id into ev1 from public.events e where e.series_id = ser and e.occurs_on = d;
    if ev1 is not null then ok := ok + 1; else problems := problems || 'setup: the series made no night 22 hours away'::text; end if;
  exception when others then problems := problems || ('setup: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 1. the reminders job: the regular is handed the reminder once, and the edge function marks it sent
  begin
    j := public.reminder_emails_due(500);
    select count(*) into n1 from jsonb_array_elements(j) r where r ->> 'profile_id' = reg::text and r ->> 'series_id' = ser::text;
    if n1 = 1 then ok := ok + 1; else problems := problems || ('first run: the regular was handed ' || n1 || ' reminders, not 1'); end if;
    perform public.email_sent('reminder', jsonb_build_object('p_event', ev1, 'p_profile', reg), 'zzse-test');
  exception when others then problems := problems || ('first run: ' || sqlerrm); end;

  -- 2. the host edits the title, as the series form does; the job runs again
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', han, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.event_series set title = 'Zzse weekly, new name' where id = ser;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select e.id into ev2 from public.events e where e.series_id = ser and e.occurs_on = d;
    select count(*) into n2 from jsonb_array_elements(public.reminder_emails_due(500)) r
    where r ->> 'profile_id' = reg::text and r ->> 'series_id' = ser::text;
    if n2 = 0 then ok := ok + 1;
    else problems := problems || ('title edit: handed again=' || n2 || ' night_id_changed=' || (ev2 is distinct from ev1)); end if;
  exception when others then problems := problems || ('title edit: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 3. the host moves the start time a minute (still inside the window); the job runs again
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', han, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.event_series set start_time = (t + interval '1 minute')::time where id = ser;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select e.id into ev3 from public.events e where e.series_id = ser and e.occurs_on = d;
    select count(*) into n3 from jsonb_array_elements(public.reminder_emails_due(500)) r
    where r ->> 'profile_id' = reg::text and r ->> 'series_id' = ser::text;
    if n3 = 0 then ok := ok + 1;
    else problems := problems || ('time edit: handed again=' || n3 || ' night_id_changed=' || (ev3 is distinct from ev2)); end if;
  exception when others then problems := problems || ('time edit: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
