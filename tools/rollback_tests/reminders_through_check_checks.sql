-- Checks for the reminders_through_check migration (ticket 35, review fixes B 11): event reminders are their own kind of
-- message, on by default, decided by the one check, with a stop link and a claim before sending.
-- People (all through pg_temp.test_member): Ana (admin of Zzrm Records, the host), Eve (the control), Bea (all emails
-- off), Hal (emails snoozed), Gina (her address complained), Bo (his address bounced), Cal (account being deleted, so
-- hidden for 30 days), Rex (reminders off in Settings), Uma (pressed the stop link in a reminder), Fay (a former
-- member), Ola (RSVPed to a second event, sent through the old reminders_due()). Everyone but Ana RSVPed going to
-- Ana's event 22 hours away.
-- Covered: the kind is registered (chosen, on by default); only Eve's reminder is handed out, with her stop token;
-- refused reminders aren't claimed, so turning emails back on brings them back while the event is in the window; a
-- claimed reminder never goes twice, through either function; Settings shows the switch (on with no choice made) and
-- saves it; the stop link turns reminders off with no sign-in, once, and is closed to the choices page; invite stop links
-- still work; the functions are closed to members and strangers.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ana uuid; ab uuid; eve uuid; bea uuid; hal uuid; gina uuid; bo uuid; cal uuid; rex uuid; uma uuid; fay uuid; ola uuid; ev uuid; ev2 uuid; j jsonb; tk uuid; emails text[]; n int; st text;

  perform set_config('request.jwt.claims', '{}', true);
  ana := pg_temp.test_member('zzrm.ana', 'Ana', p_business => 'Zzrm Records');
  select bm.business_id into ab from public.business_members bm where bm.profile_id = ana and bm.role = 'admin' limit 1;
  eve := pg_temp.test_member('zzrm.eve', 'Eve');
  bea := pg_temp.test_member('zzrm.bea', 'Bea');
  hal := pg_temp.test_member('zzrm.hal', 'Hal');
  gina := pg_temp.test_member('zzrm.gina', 'Gina');
  bo := pg_temp.test_member('zzrm.bo', 'Bo');
  cal := pg_temp.test_member('zzrm.cal', 'Cal');
  rex := pg_temp.test_member('zzrm.rex', 'Rex');
  uma := pg_temp.test_member('zzrm.uma', 'Uma');
  fay := pg_temp.test_member('zzrm.fay', 'Fay', p_work_email => true);
  ola := pg_temp.test_member('zzrm.ola', 'Ola');

  -- the event, and everyone's RSVP (written by nobody signed in)
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ana, ab, 'Zzrm night', now() + interval '22 hours', 'America/Lima', 'Bar', 'Lima') returning id into ev;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ana, ab, 'Zzrm second night', now() + interval '23 hours', 'America/Lima', 'Bar', 'Lima') returning id into ev2;
  insert into public.rsvps (event_id, profile_id, status)
  select ev, x, 'going' from unnest(array[eve, bea, hal, gina, bo, cal, rex, uma, fay]) x;
  insert into public.rsvps (event_id, profile_id, status) values (ev2, ola, 'going');
  insert into public.email_blocks (email, reason) values ('zzrm.gina@example.test', 'complained'), ('zzrm.bo@example.test', 'bounced')
  on conflict (email) do nothing;

  -- each member's own choice, through their own Settings functions
  perform set_config('request.jwt.claims', json_build_object('sub', bea, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_kind('all', false); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', hal, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_snooze(now() + interval '7 days'); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', cal, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_account_deleting(true); reset role;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', rex, 'role', 'authenticated')::text, true);
    set local role authenticated; perform public.set_email_kind('reminders', false); reset role;
  exception when others then problems := problems || ('Settings can''t turn reminders off: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- Fay deletes her account, the way account-delete does it
  perform public.prepare_account_delete(fay);
  delete from auth.users where id = fay;

  -- 1. the kind is registered once: chosen, its own consent, on by default; closed to members and strangers
  begin
    if exists (select 1 from private.message_kinds where kind = 'reminders' and class = 'chosen' and consent_scope = 'reminders' and default_on)
    then ok := ok + 1; else problems := problems || 'message_kinds: no reminders kind, or not chosen and on by default'::text; end if;
    if has_function_privilege('service_role', 'public.reminder_emails_due(integer)', 'execute')
       and not exists (select 1 from (values ('authenticated'), ('anon')) r(rl), (values
             ('public.reminder_emails_due(integer)'), ('public.reminders_due()'), ('public.mark_reminder_sent(uuid, uuid)'),
             ('private.reminder_link(uuid)'), ('private.reminders_claim(integer)')) f(fn)
           where has_function_privilege(r.rl, f.fn, 'execute'))
    then ok := ok + 1; else problems := problems || 'the reminder functions are open to members or strangers, or closed to the job'::text; end if;
  exception when others then problems := problems || ('kinds: ' || sqlerrm); end;

  -- 2. the one check answers for each of them
  begin
    if private.send_verdict(eve, null, null, null, 'reminders', 'email') = 'ok'
       and private.send_verdict(bea, null, null, null, 'reminders', 'email') = 'off'
       and private.send_verdict(rex, null, null, null, 'reminders', 'email') = 'off'
       and private.send_verdict(hal, null, null, null, 'reminders', 'email') = 'snoozed'
       and private.send_verdict(gina, null, null, null, 'reminders', 'email') = 'blocked'
       and private.send_verdict(bo, null, null, null, 'reminders', 'email') = 'blocked'
       and private.send_verdict(cal, null, null, null, 'reminders', 'email') = 'gone'
       and not private.may_send(fay, null, null, null, 'reminders', 'email')
    then ok := ok + 1; else problems := problems || 'send_verdict: a wrong answer for reminders'::text; end if;
  exception when others then problems := problems || ('send_verdict for reminders: ' || sqlerrm); end;

  -- 3. the stop link: no sign-in, one press turns reminders off (once), and its token opens nothing else
  begin
    tk := private.reminder_link(uma);
    if tk is null or private.reminder_link(uma) is distinct from tk then problems := problems || 'a member''s reminder link isn''t one stable token'::text; end if;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.email_stop(tk);
    perform public.email_stop(tk);   -- a second press (a mail app's one-click, then the link) changes nothing more
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (j ->> 'ok')::boolean and j ->> 'kind' = 'reminders'
       and private.send_verdict(uma, null, null, null, 'reminders', 'email') = 'off'
       and private.send_verdict(uma, null, 'business', ab, 'invites', 'app') = 'ok'
       and (select count(*) from public.email_consents where profile_id = uma and scope = 'reminders') = 1
       and (select source from public.email_consents where profile_id = uma and scope = 'reminders') = 'email_link'
    then ok := ok + 1; else problems := problems || ('the stop link didn''t turn reminders off once: ' || coalesce(j::text, 'null')); end if;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    if not coalesce((public.email_choices(tk) ->> 'ok')::boolean, false)
       and not coalesce((public.email_choice_set(tk, 'invites', true) ->> 'ok')::boolean, false)
       and not coalesce((public.email_choice_set(tk, 'all', false) ->> 'ok')::boolean, false)
    then ok := ok + 1; else problems := problems || 'a reminder stop token opens the choices page'::text; end if;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if coalesce(private.newest_consent(uma, 'all'), true) then ok := ok + 1;
    else problems := problems || 'a reminder stop token turned all emails off'::text; end if;
  exception when others then problems := problems || ('reminder stop link: ' || sqlerrm); end;
  reset role;

  -- 4. only Eve's reminder is handed out, with her own stop token, and claimed
  begin
    perform set_config('request.jwt.claims', '{}', true);
    j := public.reminder_emails_due(500);
    select coalesce(array_agg(r ->> 'email' order by r ->> 'email'), '{}') into emails
    from jsonb_array_elements(j) r where r ->> 'event_id' in (ev::text, ev2::text);
    if emails = array['zzrm.eve@example.test', 'zzrm.ola@example.test'] then ok := ok + 1;
    else problems := problems || ('reminders handed out: ' || array_to_string(emails, ', ')); end if;
    if exists (select 1 from jsonb_array_elements(j) r where r ->> 'profile_id' = eve::text and r ->> 'event_id' = ev::text
               and (r ->> 'stop_token')::uuid = private.reminder_link(eve) and r ->> 'title' = 'Zzrm night' and r ->> 'first_name' = 'Eve'
               and r ? 'starts_at' and r ? 'timezone' and r ? 'locale' and r ? 'regular')
    then ok := ok + 1; else problems := problems || ('Eve''s reminder lacks its stop token or event: ' || left(j::text, 400)); end if;
    if (select count(*) from public.reminders_sent where event_id = ev) = 1
       and exists (select 1 from public.reminders_sent where event_id = ev and profile_id = eve)
    then ok := ok + 1; else problems := problems || 'only Eve''s reminder should be claimed'::text; end if;
  exception when others then problems := problems || ('reminders handed out: ' || sqlerrm); end;

  -- 5. a claimed reminder never goes twice, through either function (the old one is what the deployed job calls)
  begin
    select count(*) into n from jsonb_array_elements(public.reminder_emails_due(500)) r where r ->> 'event_id' in (ev::text, ev2::text);
    if n = 0 and not exists (select 1 from public.reminders_due() d where d.event_id in (ev, ev2))
    then ok := ok + 1; else problems := problems || 'a claimed reminder was handed out again'::text; end if;
  exception when others then problems := problems || ('claim: ' || sqlerrm); end;

  -- 6. the old reminders_due() asks the check and claims too: Bea turns emails back on, and gets hers once
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', bea, 'role', 'authenticated')::text, true);
    set local role authenticated; perform public.set_email_kind('all', true); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select coalesce(array_agg(d.email order by d.email), '{}') into emails from public.reminders_due() d where d.event_id in (ev, ev2);
    if emails = array['zzrm.bea@example.test'] then ok := ok + 1;
    else problems := problems || ('the old function handed out: ' || array_to_string(emails, ', ')); end if;
    if not exists (select 1 from public.reminders_due() d where d.event_id in (ev, ev2))
       and exists (select 1 from public.reminders_sent where event_id = ev and profile_id = bea)
    then ok := ok + 1; else problems := problems || 'the old function doesn''t claim what it hands out'::text; end if;
    perform public.mark_reminder_sent(ev, bea);   -- the deployed job still calls it after sending: harmless
  exception when others then problems := problems || ('old reminders_due: ' || sqlerrm); end;
  reset role;

  -- 7. Settings: the switch is on with no choice made, and shows what was chosen
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', eve, 'role', 'authenticated')::text, true);
    set local role authenticated; j := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', rex, 'role', 'authenticated')::text, true);
    set local role authenticated; st := public.my_email_prefs() ->> 'reminders'; reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if (j ->> 'reminders')::boolean and st = 'false' and j ? 'invites' and j ? 'senders'
    then ok := ok + 1; else problems := problems || ('Settings: reminders not shown, or wrong: ' || coalesce(j ->> 'reminders', 'null') || ' / ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('Settings: ' || sqlerrm); end;
  reset role;

  -- 8. an invite's stop link still works as before
  begin
    tk := private.email_link(eve, 'business', ab, 'invites');
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.email_stop(tk);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (j ->> 'ok')::boolean and j ->> 'kind' = 'invites' and j ->> 'sender' = 'Zzrm Records'
       and private.send_verdict(eve, null, 'business', ab, 'invites', 'email') = 'stopped'
       and private.send_verdict(eve, null, null, null, 'reminders', 'email') = 'ok'
    then ok := ok + 1; else problems := problems || ('an invite stop link broke: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('invite stop link: ' || sqlerrm); end;
  reset role;

-- migration again

  -- 9. after the migration runs a second time: nothing claimed comes back, and the kind is still one row
  begin
    if (select count(*) from private.message_kinds where kind = 'reminders') = 1
       and (select count(*) from jsonb_array_elements(public.reminder_emails_due(500)) r where r ->> 'event_id' in (ev::text, ev2::text)) = 0
       and private.send_verdict(uma, null, null, null, 'reminders', 'email') = 'off'
    then ok := ok + 1; else problems := problems || 'running the migration twice changed something'::text; end if;
  exception when others then problems := problems || ('twice: ' || sqlerrm); end;
