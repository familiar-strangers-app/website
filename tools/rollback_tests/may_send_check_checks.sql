-- Checks for the may_send_check migration (ticket 34, review fixes NP 8 and B 10): one "may we send this to them" check.
-- People (all through pg_temp.test_member): Ana (admin of Zzms Records, the host), Bea (all emails off, with a work
-- email), Cal (account being deleted), Dee (stopped Zzms Records), Fay (muted everything from it), Hal (emails snoozed),
-- Eve (says yes to everything: the control), Kim (muted Ana as a person), Joy (stopped the business as a guest, then
-- joined). Addresses not on the app: Gus (the control), Gina (complained), Gil (stopped the business by its link), Fio
-- (a former member whose "all off" row is kept by address).
-- Covered: Ana invites all of them from her own contacts, and (hidden events 11) the members among them become member
-- invites; with all of them as guests, the host's list and numbers are the same for every address; only Eve's and Gus's addresses are handed to the email job; the member rules apply to a member's
-- sign-in address (any case), while a work email, which nobody proves, is a plain address; all off and snooze are email only, sender stops apply in the app too (a person
-- stop now covers a personal invite); a guest's stop follows them into the account; blocks and deletion hold for the
-- transactional kinds (wire approval and claim, confirm, thank-you) but not for sign-in links; can_email and
-- can_email_guest answer through the check; the kinds table and the check are closed to members and strangers.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ana uuid; bea uuid; cal uuid; dee uuid; eve uuid; fay uuid; hal uuid; kim uuid; joy uuid; ab uuid; ev uuid; cl text; cl_a text; j jsonb; o_ids uuid[]; ws1 uuid; ws2 uuid; ws3 uuid; ivy uuid; st text; n int; emails text[]; gis uuid[];

  perform set_config('request.jwt.claims', '{}', true);
  ana :=pg_temp.test_member('zzms.ana', 'Ana', p_business => 'Zzms Records');
  select bm.business_id into ab from public.business_members bm where bm.profile_id = ana and bm.role = 'admin' limit 1;
  -- Joy stopped the business by its link as a guest, before she joined (test_member below)
  insert into public.guest_email_stops (email, sender_kind, sender_id, created_at) values ('zzms.joy@example.test', 'business', ab, now() - interval '1 day');
  bea := pg_temp.test_member('zzms.bea', 'Bea');
  -- Bea adds a work email in the app and never confirms it (ticket 51): before that ticket a plain row, after it a
  -- request waiting to be confirmed; either way nobody proved the address is hers
  perform set_config('request.jwt.claims', json_build_object('sub', bea, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.work_emails (profile_id, email, title, business_id, position) values (bea, 'zzms.bea@work.example.test', 'Freelance', null, 0);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  cal := pg_temp.test_member('zzms.cal', 'Cal');
  dee := pg_temp.test_member('zzms.dee', 'Dee');
  eve := pg_temp.test_member('zzms.eve', 'Eve');
  fay := pg_temp.test_member('zzms.fay', 'Fay');
  hal := pg_temp.test_member('zzms.hal', 'Hal');
  kim := pg_temp.test_member('zzms.kim', 'Kim');
  joy := pg_temp.test_member('zzms.joy', 'Joy');
  cl_a := json_build_object('sub', ana, 'role', 'authenticated')::text;

  -- each member's own choice, made through their own Settings functions
  perform set_config('request.jwt.claims', json_build_object('sub', bea, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_kind('all', false); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', cal, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_account_deleting(true); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', dee, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_hear_from('business', ab, 'invites', 'muted'); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_hear_from('business', ab, 'all', 'muted'); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', hal, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_snooze(now() + interval '7 days'); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', kim, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_hear_from('person', ana, 'invites', 'muted'); reset role;

  -- setup written by nobody signed in: links, the event, blocks, a former member's kept "no", Ana's contacts
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.connections (requester, addressee, status, source, accepted_at)
  select ana, x, 'accepted', 'app', now() from unnest(array[bea, dee, hal, kim, eve]) x;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ana, ab, 'Zzms night', now() + interval '22 hours', 'America/Lima', 'Bar', 'Lima') returning id into ev;
  insert into public.email_blocks (email, reason) values ('zzms.gina@example.test', 'complained'), ('zzms.promo1@example.test', 'complained');
  insert into public.email_consents (profile_id, email, scope, granted, source) values (null, 'zzms.fio@example.test', 'all', false, 'settings');
  insert into public.guest_email_stops (email, sender_kind, sender_id) values ('zzms.gil@example.test', 'business', ab);
  with c as (
    insert into public.offline_contacts (owner, name, email)
    select ana, v.nm, v.em from (values ('Bea Zzmsqa', 'zzms.bea@example.test'), ('Bea Work', 'zzms.bea@work.example.test'),
      ('Cal Zzmsqa', 'zzms.cal@example.test'), ('Dee Zzmsqa', 'ZZMS.Dee@Example.test'), ('Fay Zzmsqa', 'zzms.fay@example.test'),
      ('Hal Zzmsqa', 'zzms.hal@example.test'), ('Eve Zzmsqa', 'zzms.eve@example.test'), ('Gus Zzmsqa', 'zzms.gus@example.test'),
      ('Gina Zzmsqa', 'zzms.gina@example.test'), ('Gil Zzmsqa', 'zzms.gil@example.test'), ('Fio Zzmsqa', 'zzms.fio@example.test'),
      ('Joy Zzmsqa', 'zzms.joy@example.test')) v(nm, em)
    returning id)
  select array_agg(id) into o_ids from c;

  -- 1. the kinds are registered once each, and the check is closed to members and strangers
  begin
    if (select count(*) from private.message_kinds) >= 8
       and not exists (select 1 from private.message_kinds where class not in ('sign_in', 'transactional', 'chosen')
                       or (class = 'chosen') <> (consent_scope is not null))
       and (select class from private.message_kinds where kind = 'sign_in') = 'sign_in'
       and (select class from private.message_kinds where kind = 'invites') = 'chosen'
       and (select class from private.message_kinds where kind = 'wire_approval') = 'transactional'
       and not (select default_on from private.message_kinds where kind = 'invites')
    then ok := ok + 1; else problems := problems || 'message_kinds: missing a kind, or a kind with the wrong class'::text; end if;
    if not has_function_privilege('authenticated', 'private.send_verdict(uuid, text, text, uuid, text, text)', 'execute')
       and not has_function_privilege('anon', 'private.send_verdict(uuid, text, text, uuid, text, text)', 'execute')
       and not has_function_privilege('authenticated', 'private.may_send(uuid, text, text, uuid, text, text)', 'execute')
       and not has_table_privilege('authenticated', 'private.message_kinds', 'SELECT')
       and not has_table_privilege('anon', 'private.message_kinds', 'SELECT')
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'guest_invites'
                       and column_name = 'email_held_at' and grantee in ('anon', 'authenticated', 'PUBLIC'))
    then ok := ok + 1; else problems := problems || 'the check or its kinds are open to members or strangers'::text; end if;
    -- the new columns, and anything that says an address is blocked or stopped, are closed to members and strangers
    if not exists (select 1 from (values ('authenticated'), ('anon')) r(rl), (values
             ('private.message_kinds', 'follow_switch'), ('public.wire_senders', 'approval_email_held_at'),
             ('public.wire_claims', 'email_held_at'), ('public.guest_invites', 'email_held_at'),
             ('public.guest_email_stops', 'carried_at'), ('public.guest_email_stops', 'email'), ('public.email_blocks', 'email')) c(tb, col)
           where has_column_privilege(r.rl, c.tb, c.col, 'SELECT'))
       and not exists (select 1 from (values ('authenticated'), ('anon')) r(rl), (values
             ('private.address_member(text)'), ('private.can_email_guest(text, text, uuid)'), ('private.can_email(uuid, text, text, uuid)'),
             ('private.carry_guest_stops(uuid)'), ('private.guest_stop_to_member()'), ('private.sender_muted(uuid, text, uuid, text, boolean)')) f(fn)
           where has_function_privilege(r.rl, f.fn, 'execute'))
    then ok := ok + 1; else problems := problems || 'a new column, a block or a stop can be read by members or strangers'::text; end if;
  exception when others then problems := problems || ('kinds: ' || sqlerrm); end;

  -- 2. Ana invites all twelve. Since hidden events 11 (guest_link_member) a member's sign-in address is that member's
  --    invite: Bea, Eve and Hal are invited, Dee, Fay and Joy have stopped the business, Cal is going. The five that are
  --    no member's go on as guests, and the answer says nothing about which of those is blocked or stopped
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    j := public.invite_people_to_event(ev, null, o_ids);
    reset role;
    if (j ->> 'guests')::int = 5 and (j ->> 'invited')::int = 3 and (j ->> 'total')::int = 8 and (j -> 'skipped' ->> 'stopped')::int = 3
       and (j -> 'skipped' ->> 'unavailable')::int = 1 and (j -> 'skipped' ->> 'daily_limit')::int = 0 and (j -> 'skipped' ->> 'not_linked')::int = 0
       and (select count(*) from public.guest_invites where event_id = ev) = 5
       and (select count(*) from public.event_invites where event_id = ev and profile_id in (bea, eve, hal)) = 3
    then ok := ok + 1; else problems := problems || ('the host''s answer: ' || coalesce(j::text, 'null')); end if;
    -- a guest invite made to a member's address before that isn't converted, so the checks on held ones go on with all
    -- twelve as guests: the seven members' put straight in, and the three member invites taken away
    delete from public.event_invites where event_id = ev;
    insert into public.guest_invites (event_id, offline_id, invited_by, business_id)
    select ev, o, ana, ab from unnest(o_ids) o where not exists (select 1 from public.guest_invites g where g.event_id = ev and g.offline_id = o);
  exception when others then problems := problems || ('inviting: ' || sqlerrm); end;
  reset role;

  -- 3. only Eve's, Gus's and Bea's unproven work address go to the email job; the rest are held, and marked so
  begin
    perform set_config('request.jwt.claims', '{}', true);
    j := public.guest_invite_emails_due(100);
    select coalesce(array_agg(r ->> 'email' order by r ->> 'email'), '{}'), coalesce(array_agg((r ->> 'guest_invite_id')::uuid), '{}')
      into emails, gis from jsonb_array_elements(j) r where r ->> 'event_id' = ev::text;
    if emails = array['zzms.bea@work.example.test', 'zzms.eve@example.test', 'zzms.gus@example.test'] then ok := ok + 1;
    else problems := problems || ('guest emails handed out: ' || array_to_string(emails, ', ')); end if;
    if (select count(*) from public.guest_invites where event_id = ev and email_held_at is not null and emailed_at is null) = 9
    then ok := ok + 1; else problems := problems || 'held guest invites not marked'::text; end if;
    -- the two that went: sent and delivered, as the email job and the webhook would record them
    n := 0;
    foreach ws1 in array gis loop
      n := n + 1;
      perform public.guest_invite_email_sent(ws1, 're_zzms_' || n);
      perform public.record_email_event('re_zzms_' || n, 'email.delivered', 'x@example.test');
    end loop;
  exception when others then problems := problems || ('guest emails: ' || sqlerrm); end;

  -- 4. the host's list and numbers: every row looks like an email that went
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    j := public.event_invite_people(ev);
    reset role;
    if jsonb_array_length(j) = 12
       and not exists (select 1 from jsonb_array_elements(j) r where (r ->> 'emailed_at') is null or (r ->> 'delivered_at') is null
                       or (r ->> 'bounced')::boolean or not (r ->> 'guest')::boolean)
       and (select count(distinct (select string_agg(k, ',' order by k) from jsonb_object_keys(r) k)) from jsonb_array_elements(j) r) = 1
       and position('example.test' in lower(j::text)) = 0 and position('held' in lower(j::text)) = 0
    then ok := ok + 1; else problems := problems || ('the host''s list tells held addresses apart: ' || left(j::text, 400)); end if;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    j := public.event_invite_stats(ev);
    reset role;
    if (j ->> 'invited')::int = 12 and (j ->> 'emailed')::int = 12 and (j ->> 'delivered')::int = 12 and (j ->> 'bounced')::int = 0
    then ok := ok + 1; else problems := problems || ('the host''s numbers tell held addresses apart: ' || j::text); end if;
  exception when others then problems := problems || ('host view: ' || sqlerrm); end;
  reset role;

  -- 5. the member email check (can_email) answers as before, through the one check
  begin
    if not private.can_email(bea, 'invites', 'business', ab) and private.can_email(eve, 'invites', 'business', ab)
       and not private.can_email(cal, 'invites', 'business', ab) and not private.can_email(dee, 'invites', 'business', ab)
       and not private.can_email(fay, 'invites', 'business', ab) and not private.can_email(hal, 'invites', 'business', ab)
       and not private.can_email(kim, 'invites', 'person', ana) and private.can_email(kim, 'invites', 'business', ab)
       and position('send_verdict' in pg_get_functiondef('private.can_email(uuid, text, text, uuid)'::regprocedure)) > 0
    then ok := ok + 1; else problems := problems || 'can_email: wrong answer, or it doesn''t ask the one check'::text; end if;
  exception when others then problems := problems || ('can_email: ' || sqlerrm); end;

  -- 6. the guest email check: a member's sign-in address gets the member's rules; a kept "no" holds; a work email
  --    nobody proved is a plain address (Bea's all off doesn't reach it)
  begin
    if private.can_email_guest('zzms.bea@work.example.test', 'business', ab)
       and not private.can_email_guest('Zzms.Bea@Example.Test', 'business', ab)
       and private.can_email_guest('zzms.gus@example.test', 'business', ab)
       and not private.can_email_guest('zzms.fio@example.test', 'business', ab)
       and not private.can_email_guest('zzms.gil@example.test', 'business', ab) and private.can_email_guest('zzms.gil@example.test', 'person', ana)
       and not private.can_email_guest('not an address', 'business', ab)
    then ok := ok + 1; else problems := problems || 'can_email_guest: a member''s address or a kept no gets through'::text; end if;
  exception when others then problems := problems || ('can_email_guest: ' || sqlerrm); end;

  -- 7. the check itself: channels, kinds, blocks and deletion
  begin
    if private.send_verdict(bea, null, 'business', ab, 'invites', 'app') = 'ok'
       and private.send_verdict(bea, null, 'business', ab, 'invites', 'email') = 'off'
       and private.send_verdict(hal, null, 'business', ab, 'invites', 'app') = 'ok'
       and private.send_verdict(hal, null, 'business', ab, 'invites', 'email') = 'snoozed'
       and private.send_verdict(dee, null, 'business', ab, 'invites', 'app') = 'stopped'
       and private.send_verdict(cal, null, 'business', ab, 'invites', 'app') = 'gone'
       and private.send_verdict(null, 'zzms.gina@example.test', null, null, 'sign_in', 'email') = 'ok'
       and private.send_verdict(null, 'zzms.gina@example.test', null, null, 'wire_approval', 'email') = 'blocked'
       and private.send_verdict(null, 'zzms.cal@example.test', null, null, 'signup_thanks', 'email') = 'gone'
       and private.send_verdict(bea, null, null, null, 'email_confirm', 'email') = 'ok'
       and private.may_send(eve, null, 'business', ab, 'invites', 'email')
    then ok := ok + 1; else problems := problems || 'send_verdict: a wrong answer for a channel, a kind, a block or deletion'::text; end if;
  exception when others then problems := problems || ('send_verdict: ' || sqlerrm); end;
  begin
    perform private.send_verdict(eve, null, null, null, 'zzms_no_such_kind', 'email');
    problems := problems || 'a kind nobody registered was answered'::text;
  exception when others then ok := ok + 1; end;

  -- 8. in the app: all off and snooze don't stop an invite, a stop does (a person stop now too)
  begin
    perform set_config('request.jwt.claims', cl_a, true);
    if (select verdict from private.invite_check(ab, array[bea])) = 'ok'
       and (select verdict from private.invite_check(ab, array[hal])) = 'ok'
       and (select verdict from private.invite_check(ab, array[dee])) = 'stopped'
       and (select verdict from private.invite_check(null, array[kim])) = 'unavailable'
       and (select verdict from private.invite_check(null, array[eve])) = 'ok'
    then ok := ok + 1; else problems := problems || 'invite_check: all off or snooze stops an in-app invite, or a person stop doesn''t'::text; end if;
    perform set_config('request.jwt.claims', '{}', true);
  exception when others then problems := problems || ('invite_check: ' || sqlerrm); end;

  -- 9. a guest's stop (pressed a day before joining) follows them into the account, where Settings can lift it
  begin
    if exists (select 1 from public.hear_from where profile_id = joy and sender_kind = 'business' and sender_id = ab and kind = 'invites' and state = 'muted')
       and not private.can_email(joy, 'invites', 'business', ab) and private.can_email(joy, 'invites', 'person', ana)
    then ok := ok + 1; else problems := problems || 'a guest''s stop was lost when they joined'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', joy, 'role', 'authenticated')::text, true);
    set local role authenticated; perform public.set_hear_from('business', ab, 'invites', null); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if private.can_email(joy, 'invites', 'business', ab) and private.send_verdict(joy, null, 'business', ab, 'invites', 'app') = 'ok'
    then ok := ok + 1; else problems := problems || 'lifting a stop carried in at joining changed nothing'::text; end if;
  exception when others then problems := problems || ('guest stop on joining: ' || sqlerrm); end;

  -- 10. News wire approval and claim emails: none to a blocked address
  begin
    perform set_config('request.jwt.claims', '{}', true);
    insert into public.wire_senders (address, domain, status, approval_email_due_at)
    values ('zzms.promo1@example.test', 'example.test', 'remembered', now() - interval '1 minute') returning id into ws1;
    insert into public.wire_senders (address, domain, status, approval_email_due_at)
    values ('zzms.promo2@example.test', 'example.test', 'remembered', now() - interval '1 minute') returning id into ws2;
    insert into public.wire_claims (sender_id, business_id, claimant, method, status, email_due_at)
    values (ws1, ab, ana, 'email', 'waiting', now() - interval '1 minute'), (ws2, ab, ana, 'email', 'waiting', now() - interval '1 minute');
    select coalesce(array_agg(w.address order by w.address), '{}') into emails from public.wire_approval_emails_due(100) w where w.address like 'zzms.%';
    if emails = array['zzms.promo2@example.test'] then ok := ok + 1;
    else problems := problems || ('wire approval emails: ' || array_to_string(emails, ', ')); end if;
    select coalesce(array_agg(w.address order by w.address), '{}') into emails from public.wire_claim_emails_due(100) w where w.address like 'zzms.%';
    if emails = array['zzms.promo2@example.test'] then ok := ok + 1;
    else problems := problems || ('wire claim emails: ' || array_to_string(emails, ', ')); end if;
  exception when others then problems := problems || ('wire emails: ' || sqlerrm); end;

  -- 11. confirm emails and the thank-you: none to someone whose account is being deleted
  begin
    insert into public.email_confirms (profile_id, action) values (cal, '{"what": "all"}'), (eve, '{"what": "all"}');
    select coalesce(array_agg(r ->> 'email' order by r ->> 'email'), '{}') into emails
    from jsonb_array_elements(public.confirm_emails_due(100)) r where r ->> 'email' like 'zzms.%';
    if emails = array['zzms.eve@example.test'] then ok := ok + 1;
    else problems := problems || ('confirm emails: ' || array_to_string(emails, ', ')); end if;
    -- the thank-you waits thanks_delay (join_form_flood_brake): these sign-ups are made 10 minutes old
    update public.signups set created_at = now() - interval '10 minutes' where email like 'zzms.%@example.test';
    select coalesce(array_agg(r ->> 'email' order by r ->> 'email'), '{}') into emails
    from jsonb_array_elements(public.signup_thanks_due(50)) r where r ->> 'email' like 'zzms.%';
    if 'zzms.eve@example.test' = any(emails) and not ('zzms.cal@example.test' = any(emails)) then ok := ok + 1;
    else problems := problems || ('thank-you emails: ' || array_to_string(emails, ', ')); end if;
  exception when others then problems := problems || ('confirm and thanks: ' || sqlerrm); end;

  -- 12. a stop link pressed on a member's address after joining (Ivy joined yesterday) is her own stop: in Settings,
  --     by email and in the app like any mute, and lifting it there lifts it; the same for one carried over by the
  --     backfill, which carries each stop once (a lifted one stays lifted)
  begin
    ivy := pg_temp.test_member('zzms.ivy', 'Ivy');
    update public.profiles set created_at = now() - interval '1 day' where id = ivy;
    insert into public.guest_email_stops (email, sender_kind, sender_id, created_at) values ('zzms.ivy@example.test', 'business', ab, now());
    perform set_config('request.jwt.claims', json_build_object('sub', ivy, 'role', 'authenticated')::text, true);
    set local role authenticated; j := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if exists (select 1 from jsonb_array_elements(j -> 'senders') x where x ->> 'sender_id' = ab::text and not (x ->> 'invites')::boolean and (x ->> 'muted')::boolean)
       and not private.can_email(ivy, 'invites', 'business', ab) and not private.can_email_guest('zzms.ivy@example.test', 'business', ab)
       and private.send_verdict(ivy, null, 'business', ab, 'invites', 'app') = 'stopped'
       and private.can_email(ivy, 'invites', 'person', ana)
    then ok := ok + 1; else problems := problems || ('a stop pressed after joining isn''t her own stop in Settings: ' || left(coalesce(j::text, 'null'), 300)); end if;
    perform set_config('request.jwt.claims', json_build_object('sub', ivy, 'role', 'authenticated')::text, true);
    set local role authenticated; perform public.set_hear_from('business', ab, 'invites', null); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if private.can_email(ivy, 'invites', 'business', ab) and private.send_verdict(ivy, null, 'business', ab, 'invites', 'app') = 'ok'
       and exists (select 1 from public.guest_email_stops where email = 'zzms.ivy@example.test' and sender_id = ab)
    then ok := ok + 1; else problems := problems || 'lifting a stop pressed after joining changed nothing'::text; end if;
    -- as if she had joined before this migration: the stop not yet carried, then the backfill
    execute 'update public.guest_email_stops set carried_at = null where email = $1' using 'zzms.ivy@example.test';
    execute 'select private.carry_guest_stops()';
    if not private.can_email(ivy, 'invites', 'business', ab) then ok := ok + 1;
    else problems := problems || 'the backfill didn''t carry a member''s stop'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', ivy, 'role', 'authenticated')::text, true);
    set local role authenticated; perform public.set_hear_from('business', ab, 'invites', null); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    execute 'select private.carry_guest_stops()';
    if private.can_email(ivy, 'invites', 'business', ab) then ok := ok + 1;
    else problems := problems || 'a lifted backfilled stop came back, or lifting it changed nothing'::text; end if;
  exception when others then problems := problems || ('address stop after joining: ' || sqlerrm); end;
  reset role;
  -- 12b. a member who changes their sign-in email to an address that had stopped a sender as a guest: the stop is theirs
  begin
    insert into public.guest_email_stops (email, sender_kind, sender_id, created_at) values ('zzms.kim2@example.test', 'business', ab, now() - interval '1 day');
    update auth.users set email = 'zzms.kim2@example.test' where id = kim;
    if not private.can_email(kim, 'invites', 'business', ab) and private.send_verdict(kim, null, 'business', ab, 'invites', 'app') = 'stopped'
       and exists (select 1 from public.hear_from where profile_id = kim and sender_kind = 'business' and sender_id = ab and kind = 'invites' and state = 'muted')
    then ok := ok + 1; else problems := problems || 'a stop on the new sign-in address was ignored after an email change'::text; end if;
  exception when others then problems := problems || ('email change: ' || sqlerrm); end;

  -- 13. an unproven work email changes nothing for the address: Ana claims Fio's address (which said no), Bea (all off)
  --     claims Gus's
  begin
    -- each as the member, the way the app adds a work email (unconfirmed since ticket 51)
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    insert into public.work_emails (profile_id, email, title) values (ana, 'zzms.fio@example.test', 'Zzms');
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', bea, 'role', 'authenticated')::text, true); set local role authenticated;
    insert into public.work_emails (profile_id, email, title) values (bea, 'zzms.gus@example.test', 'Zzms');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if not private.can_email_guest('zzms.fio@example.test', 'business', ab) and private.can_email_guest('zzms.gus@example.test', 'business', ab)
       and private.send_verdict(null, 'zzms.fio@example.test', null, null, 'signup_thanks', 'email') = 'ok'
    then ok := ok + 1; else problems := problems || 'a work email nobody proved loosened or tightened what reaches that address'::text; end if;
    -- a stop pressed on an unproven work address holds for the address, and isn't Bea's
    insert into public.guest_email_stops (email, sender_kind, sender_id) values ('zzms.bea@work.example.test', 'business', ab);
    if not private.can_email_guest('zzms.bea@work.example.test', 'business', ab)
       and not exists (select 1 from public.hear_from where profile_id = bea and sender_kind = 'business' and sender_id = ab and state = 'muted')
    then ok := ok + 1; else problems := problems || 'a stop on an unproven work address didn''t hold, or became the member''s'::text; end if;
  exception when others then problems := problems || ('unproven work email: ' || sqlerrm); end;

  -- 14. team invites ask the check, with every answer as before: a stop of the business or of the inviter refuses;
  --     a holiday, email switches and the follow's event-invite switch don't
  begin
    insert into public.business_follows (business_id, profile_id) values (ab, eve) on conflict do nothing;
    update public.business_follows set event_invites = false where business_id = ab and profile_id = eve;
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (bea, 'business', ab, 'all', 'snoozed', now() + interval '3 days', 'settings');
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    emails := array[public.team_invite(ab, dee) ->> 'status', public.team_invite(ab, fay) ->> 'status', public.team_invite(ab, kim) ->> 'status',
                    public.team_invite(ab, hal) ->> 'status', public.team_invite(ab, eve) ->> 'status', public.team_invite(ab, bea) ->> 'status'];
    reset role;
    if emails = array['unavailable', 'unavailable', 'unavailable', 'invited', 'invited', 'invited']
       and (select class from private.message_kinds where kind = 'team_invite') = 'chosen'
       and position('send_verdict' in pg_get_functiondef('public.team_invite(uuid, uuid, text)'::regprocedure)) > 0
       and position('hear_from' in pg_get_functiondef('public.team_invite(uuid, uuid, text)'::regprocedure)) = 0
    then ok := ok + 1; else problems := problems || ('team_invite: decides on its own, or an answer changed: ' || array_to_string(emails, ', ')); end if;
  exception when others then problems := problems || ('team invites: ' || sqlerrm); end;
  reset role;

  -- 15. News wire emails to a blocked address: held and tried again, then given up after 3 days, visibly
  begin
    perform set_config('request.jwt.claims', '{}', true);
    insert into public.email_blocks (email, reason) values ('zzms.promo3@example.test', 'bounced');
    execute $q$insert into public.wire_senders (address, domain, status, approval_email_due_at, approval_email_held_at)
      values ('zzms.promo3@example.test', 'example.test', 'remembered', now() - interval '1 minute', now() - interval '4 days') returning id$q$ into ws3;
    execute $q$insert into public.wire_claims (sender_id, business_id, claimant, method, status, email_due_at, email_held_at)
      values ($1, $2, $3, 'email', 'waiting', now() - interval '1 minute', now() - interval '4 days')$q$ using ws3, ab, ana;
    perform count(*) from public.wire_approval_emails_due(100);
    perform count(*) from public.wire_claim_emails_due(100);
    execute $q$select (select approval_email_due_at is null and approval_email_held_at is not null and approval_email_at is null from public.wire_senders where id = $1)
       and (select email_due_at is null and email_held_at is not null and email_sent_at is null and status = 'waiting' from public.wire_claims where sender_id = $1)
       and (select approval_email_held_at is not null and approval_email_due_at > now() from public.wire_senders where id = $2)
       and (select email_held_at is not null and email_due_at > now() from public.wire_claims where sender_id = $2)
       and (select approval_email_held_at is null from public.wire_senders where id = $3)$q$ into st using ws3, ws1, ws2;
    if st::boolean then ok := ok + 1;
    else problems := problems || 'wire emails to a blocked address: not given up after 3 days, or held without a mark'::text; end if;
  exception when others then problems := problems || ('wire give-up: ' || sqlerrm); end;
