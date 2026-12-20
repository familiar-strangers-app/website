-- Checks for the emails_retried_jobs_kept migration (tickets 16 and 17, review fixes B 12 and B 13): emails are tried
-- a set number of times and then listed as stuck; job answers are read and kept.
-- People (all through pg_temp.test_member): Ana (host, admin of Zz16 Records), Bob and Cal (row A and row B of each
-- queue that goes to a member), Dan (all emails off: refused), Kim and Lee (an invite tried before and after the email
-- function announced itself), Eve and Fay (reminders claimed before 'reminders' announced itself), Gus (reminders, all
-- off: refused), Hal, Ida and Jo (reminders after it), Adm (one of our admins).
-- Addresses not on the app: guest invites, two thank-yous, News wire senders and claims (zz16.*@example.test).
-- Covered, for each of the nine kinds: a hand-out counts a try and holds the row 10 minutes; a failure (the old
-- *_retry, and email_failed) brings it back after 1 minute, 10 minutes, 1 hour, 6 hours and not before; the 5th
-- failure gives up for good; *_sent and email_sent mark it sent for good, and a second result changes nothing. Before
-- the announcement a claimed row with no result never comes back (queues 1 to 5, reminders), after it it does; the
-- lease queues keep their lease. Refused rows and duplicates get no ledger row. Stuck rows, the error text, the
-- functions' shapes and grants. Ticket 17: job_problem_of on every shape, call_edge keeps its call, answers are
-- collected, one row per run of a problem, "no answer", a healthy answer clears; job_health, link_health on staging and
-- (as if) on production, admin_jobs for an admin, a member and a stranger; the deletion job's 60-second timeout.
-- Nothing is sent: call_edge's request is queued inside this rolled-back block, and pg_net sends only committed ones.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ana uuid; ab uuid; bob uuid; cal uuid; dan uuid; kim uuid; lee uuid; eve uuid; fay uuid; gus uuid; hal uuid; ida uuid; jo uuid; adm uuid; ev uuid; evr uuid; evs uuid; o1 uuid; o2 uuid; od1 uuid; od2 uuid; g1 uuid; g2 uuid; gd1 uuid; gd2 uuid; s1 uuid; s2 uuid; wa uuid; wb uuid; we uuid; wg uuid; ca uuid; cb uuid; ta uuid; tb uuid; rq uuid; wk1 uuid; wk2 uuid; kinds text[]; ka jsonb[]; kb jsonb[]; k text; a jsonb; b jsonb; j jsonb; i int; n int; n0 int; t0 int; t jsonb; err text; st text; x text; lh jsonb; cl_adm text; rid2 bigint; prod boolean; cover_off boolean;

  perform set_config('request.jwt.claims', '{}', true);
  ana := pg_temp.test_member('zz16.ana', 'Ana', p_business => 'Zz16 Records');
  select bm.business_id into ab from public.business_members bm where bm.profile_id = ana and bm.role = 'admin' limit 1;
  bob := pg_temp.test_member('zz16.bob', 'Bob');
  cal := pg_temp.test_member('zz16.cal', 'Cal');
  dan := pg_temp.test_member('zz16.dan', 'Dan');
  kim := pg_temp.test_member('zz16.kim', 'Kim');
  lee := pg_temp.test_member('zz16.lee', 'Lee');
  eve := pg_temp.test_member('zz16.eve', 'Eve');
  fay := pg_temp.test_member('zz16.fay', 'Fay');
  gus := pg_temp.test_member('zz16.gus', 'Gus');
  hal := pg_temp.test_member('zz16.hal', 'Hal');
  ida := pg_temp.test_member('zz16.ida', 'Ida');
  jo := pg_temp.test_member('zz16.jo', 'Jo');
  adm := pg_temp.test_member('zz16.adm', 'Adm');
  perform set_config('request.jwt.claims', json_build_object('sub', dan, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_kind('all', false); reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', gus, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_kind('all', false); reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- as if neither function had announced itself yet (a database where they have: their moment is set aside)
  begin update private.email_reporting set since = 'infinity';
  exception when others then null; end;
  -- the jobs' latest answers a day back, so this block's calls are the newest
  begin update private.job_latest set called_at = called_at - interval '1 day';
  exception when others then null; end;

  -- the rows, written by nobody signed in
  insert into public.events (host_id, title, starts_at, timezone, venue, city)
  values (ana, 'Zz16 night', now() + interval '3 days', 'America/Lima', 'Bar', 'Lima') returning id into ev;
  insert into public.events (host_id, title, starts_at, timezone, venue, city)
  values (ana, 'Zz16 tomorrow', now() + interval '22 hours', 'America/Lima', 'Bar', 'Lima') returning id into evr;
  insert into public.events (host_id, title, starts_at, timezone, venue, city)
  values (ana, 'Zz16 other', now() + interval '23 hours', 'America/Lima', 'Bar', 'Lima') returning id into evs;
  insert into public.event_invites (event_id, profile_id, invited_by) values (ev, bob, ana), (ev, cal, ana), (ev, dan, ana);
  insert into public.offline_contacts (owner, name, email) values (ana, 'Ga Zz16', 'zz16.ga@example.test') returning id into o1;
  insert into public.offline_contacts (owner, name, email) values (ana, 'Gb Zz16', 'zz16.gb@example.test') returning id into o2;
  insert into public.offline_contacts (owner, name, email) values (ana, 'Gd Zz16', 'zz16.gd@example.test') returning id into od1;
  insert into public.offline_contacts (owner, name, email) values (ana, 'Gd Again', 'ZZ16.gd@example.test') returning id into od2;
  insert into public.guest_invites (event_id, offline_id, invited_by) values (ev, o1, ana) returning id into g1;
  insert into public.guest_invites (event_id, offline_id, invited_by) values (ev, o2, ana) returning id into g2;
  insert into public.guest_invites (event_id, offline_id, invited_by) values (ev, od1, ana) returning id into gd1;
  -- the same address again on one event's guest list is refused since ticket 46 (one address, one place); gd2 stays null
  begin
    insert into public.guest_invites (event_id, offline_id, invited_by) values (ev, od2, ana) returning id into gd2;
  exception when unique_violation then gd2 := null; end;
  insert into public.email_confirms (profile_id, action) values (bob, '{"what": "all"}') returning token into ca;
  insert into public.email_confirms (profile_id, action) values (cal, '{"what": "all"}') returning token into cb;
  insert into public.work_email_requests (profile_id, email) values (bob, 'zz16.bob@work.example.test') returning id into rq;
  insert into public.work_email_messages (request_id, email) values (rq, 'zz16.bob@work.example.test') returning token into ta;
  insert into public.work_email_requests (profile_id, email) values (cal, 'zz16.cal@work.example.test') returning id into rq;
  insert into public.work_email_messages (request_id, email) values (rq, 'zz16.cal@work.example.test') returning token into tb;
  insert into public.signups (email, first_name, last_name, city, consent, consent_text) values ('zz16.tha@example.test', 'Tha', 'Zz16', 'Lima', true, 't') returning id into s1;
  insert into public.signups (email, first_name, last_name, city, consent, consent_text) values ('zz16.thb@example.test', 'Thb', 'Zz16', 'Lima', true, 't') returning id into s2;
  update public.signups set created_at = now() - interval '10 minutes' where id in (s1, s2);
  update public.wire_settings set weekly_on = true, weekly_from = '2000-01-03';
  insert into public.wire_cover_reminders (week, kind, profile_id) values ('2099-01-05', 'saturday', bob), ('2099-01-05', 'saturday', cal);
  insert into public.wire_senders (address, domain, status, approval_email_due_at) values ('zz16.wa@example.test', 'example.test', 'remembered', now() - interval '1 minute') returning id into wa;
  insert into public.wire_senders (address, domain, status, approval_email_due_at) values ('zz16.wb@example.test', 'example.test', 'remembered', now() - interval '1 minute') returning id into wb;
  insert into public.wire_claims (sender_id, business_id, claimant, method, status, email_due_at) values (wa, ab, ana, 'email', 'waiting', now() - interval '1 minute') returning id into wk1;
  insert into public.wire_claims (sender_id, business_id, claimant, method, status, email_due_at) values (wb, ab, ana, 'email', 'waiting', now() - interval '1 minute') returning id into wk2;
  insert into public.rsvps (event_id, profile_id, status) values (evr, eve, 'going'), (evr, fay, 'going'), (evr, gus, 'going');

  -- the driver: which keys a queue hands out (by the old functions' argument names), and how time passes for a row
  execute $f16$create or replace function pg_temp.w16_due(k text) returns jsonb language plpgsql as $q$
  declare j jsonb;
  begin
    case k
    when 'invite' then select jsonb_agg(jsonb_build_object('p_event', r -> 'event_id', 'p_profile', r -> 'profile_id')) into j from jsonb_array_elements(public.invite_emails_due(100)) r;
    when 'guest_invite' then select jsonb_agg(jsonb_build_object('p_id', r -> 'guest_invite_id')) into j from jsonb_array_elements(public.guest_invite_emails_due(100)) r;
    when 'confirm' then select jsonb_agg(jsonb_build_object('p_token', r -> 'token')) into j from jsonb_array_elements(public.confirm_emails_due(100)) r;
    when 'work_confirm' then select jsonb_agg(jsonb_build_object('p_token', r -> 'token')) into j from jsonb_array_elements(public.work_email_confirms_due(50)) r;
    when 'thanks' then select jsonb_agg(jsonb_build_object('p_signup', r -> 'signup_id')) into j from jsonb_array_elements(public.signup_thanks_due(50)) r;
    when 'cover_reminder' then select jsonb_agg(jsonb_build_object('p_week', r -> 'week', 'p_kind', r -> 'kind', 'p_profile', r -> 'profile_id')) into j from jsonb_array_elements(public.wire_cover_reminders_due(50)) r;
    when 'wire_approval' then select jsonb_agg(jsonb_build_object('p_sender', w.sender_id)) into j from public.wire_approval_emails_due(100) w;
    when 'wire_claim' then select jsonb_agg(jsonb_build_object('p_claim', w.claim_id)) into j from public.wire_claim_emails_due(100) w;
    when 'reminder' then select jsonb_agg(jsonb_build_object('p_event', r -> 'event_id', 'p_profile', r -> 'profile_id')) into j from jsonb_array_elements(public.reminder_emails_due(500)) r;
    end case;
    j := coalesce(j, '[]'::jsonb);
    return j;
  end $q$$f16$;
  execute $f16$create or replace function pg_temp.w16_rewind(k text, key jsonb) returns void language plpgsql as $q$
  begin
    update private.email_tries set next_try_at = now() - interval '1 second' where kind = k and ref = private.email_ref(k, key) and next_try_at is not null;
    if k = 'cover_reminder' then
      update public.wire_cover_reminders set email_due_at = now() - interval '1 second'
      where week = (key ->> 'p_week')::date and kind = key ->> 'p_kind' and profile_id = (key ->> 'p_profile')::uuid and email_sent_at is null;
    elsif k = 'wire_approval' then
      update public.wire_senders set approval_email_due_at = now() - interval '1 second' where id = (key ->> 'p_sender')::uuid and approval_email_at is null;
    elsif k = 'wire_claim' then
      update public.wire_claims set email_due_at = now() - interval '1 second' where id = (key ->> 'p_claim')::uuid and email_sent_at is null;
    end if;
  end $q$$f16$;
  execute $f16$create or replace function pg_temp.w16_old(k text, key jsonb, ok boolean) returns void language plpgsql as $q$
  begin
    case k
    when 'invite' then if ok then perform public.invite_email_sent((key ->> 'p_event')::uuid, (key ->> 'p_profile')::uuid, 're_zz16');
                       else perform public.invite_email_retry((key ->> 'p_event')::uuid, (key ->> 'p_profile')::uuid); end if;
    when 'guest_invite' then if ok then perform public.guest_invite_email_sent((key ->> 'p_id')::uuid, 're_zz16');
                       else perform public.guest_invite_email_retry((key ->> 'p_id')::uuid); end if;
    when 'confirm' then if ok then perform public.confirm_email_sent((key ->> 'p_token')::uuid, 're_zz16');
                       else perform public.confirm_email_retry((key ->> 'p_token')::uuid); end if;
    when 'work_confirm' then if ok then perform public.work_email_confirm_sent((key ->> 'p_token')::uuid, 're_zz16');
                       else perform public.work_email_confirm_retry((key ->> 'p_token')::uuid); end if;
    when 'thanks' then if ok then perform public.signup_thanks_sent((key ->> 'p_signup')::uuid, 're_zz16');
                       else perform public.signup_thanks_retry((key ->> 'p_signup')::uuid); end if;
    when 'cover_reminder' then if ok then perform public.wire_cover_reminder_sent((key ->> 'p_week')::date, key ->> 'p_kind', (key ->> 'p_profile')::uuid, 're_zz16');
                       else perform public.wire_cover_reminder_retry((key ->> 'p_week')::date, key ->> 'p_kind', (key ->> 'p_profile')::uuid); end if;
    when 'wire_approval' then if ok then perform public.wire_approval_email_sent((key ->> 'p_sender')::uuid, 're_zz16');
                       else perform public.wire_approval_email_retry((key ->> 'p_sender')::uuid); end if;
    when 'wire_claim' then if ok then perform public.wire_claim_email_sent((key ->> 'p_claim')::uuid, 're_zz16');
                       else perform public.wire_claim_email_retry((key ->> 'p_claim')::uuid); end if;
    end case;
  end $q$$f16$;
  execute $f16$create or replace function pg_temp.w16_row(k text, key jsonb) returns jsonb language plpgsql as $q$
  declare r jsonb;
  begin
    select to_jsonb(t) into r from private.email_tries t where t.kind = k and t.ref = private.email_ref(k, key);
    return r;
  end $q$$f16$;

  kinds := array['invite', 'guest_invite', 'confirm', 'work_confirm', 'thanks', 'cover_reminder', 'wire_approval', 'wire_claim'];
  ka := array[jsonb_build_object('p_event', ev, 'p_profile', bob), jsonb_build_object('p_id', g1), jsonb_build_object('p_token', ca),
              jsonb_build_object('p_token', ta), jsonb_build_object('p_signup', s1),
              jsonb_build_object('p_week', '2099-01-05'::date, 'p_kind', 'saturday', 'p_profile', bob),
              jsonb_build_object('p_sender', wa), jsonb_build_object('p_claim', wk1)];
  kb := array[jsonb_build_object('p_event', ev, 'p_profile', cal), jsonb_build_object('p_id', g2), jsonb_build_object('p_token', cb),
              jsonb_build_object('p_token', tb), jsonb_build_object('p_signup', s2),
              jsonb_build_object('p_week', '2099-01-05'::date, 'p_kind', 'saturday', 'p_profile', cal),
              jsonb_build_object('p_sender', wb), jsonb_build_object('p_claim', wk2)];
  err := 'Resend said 422: zz16.leak@example.test is not allowed (550e8400-e29b-41d4-a716-446655440000, key re_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123) ' || repeat('more ', 80);

  -- since 20261215082822_tries_forget_cover_in_app.sql (ticket 56) the cover queue hands out nothing (it no longer reads
  -- an address): its rows here are skipped where that is in. Read from the queue itself, so a build of this file with its
  -- own migration still runs them. Since 20261216103318_cover_queue_functions_dropped.sql (ticket 60) the queue is gone:
  -- skipped the same way.
  cover_off := coalesce(position('auth.users' in (select prosrc from pg_proc where oid = to_regprocedure('public.wire_cover_reminders_due(integer)'))) = 0, true);

  -- 1. the eight email kinds, before either function announced itself: row A fails five times, row B is sent
  for i in 1 .. 8 loop
    k := kinds[i]; a := ka[i]; b := kb[i];
    if k = 'cover_reminder' and cover_off then skipped := skipped || 'cover_reminder tries (the queue is retired, ticket 56)'::text; continue; end if;
    begin
      st := 'first hand-out';
      j := pg_temp.w16_due(k);
      if not (j @> jsonb_build_array(a) and j @> jsonb_build_array(b)) then raise exception 'A or B not handed out'; end if;
      t := pg_temp.w16_row(k, a);
      if (t ->> 'tries')::int is distinct from 1 or (t ->> 'next_try_at')::timestamptz is distinct from now() + interval '10 minutes' or (t ->> 'sent_at')::timestamptz is not null then raise exception 'no try counted'; end if;
      st := 'held while handed out';
      j := pg_temp.w16_due(k);
      if j @> jsonb_build_array(a) or j @> jsonb_build_array(b) then raise exception 'handed out twice'; end if;
      st := 'B sent';
      if i % 2 = 1 then perform pg_temp.w16_old(k, b, true); else perform public.email_sent(k, b, 're_zz16b'); end if;
      perform public.email_sent(k, b, 're_zz16b');            -- a second result for the same row (a retried result call)
      perform public.email_failed(k, b, 'late');               -- and a failure after it: changes nothing
      perform pg_temp.w16_old(k, b, false);
      t := pg_temp.w16_row(k, b);
      if (t ->> 'sent_at')::timestamptz is distinct from now() or (t ->> 'next_try_at')::timestamptz is not null or (t ->> 'gave_up_at')::timestamptz is not null or (t ->> 'tries')::int <> 1 then raise exception 'B not marked sent once'; end if;
      perform pg_temp.w16_rewind(k, b);
      if pg_temp.w16_due(k) @> jsonb_build_array(b) then raise exception 'B handed out after it was sent'; end if;
      st := '1st failure (old retry)';
      perform pg_temp.w16_old(k, a, false);
      t := pg_temp.w16_row(k, a);
      if (t ->> 'next_try_at')::timestamptz is distinct from now() + interval '1 minute' or (t ->> 'gave_up_at')::timestamptz is not null then raise exception 'next try %', (t ->> 'next_try_at')::timestamptz - now(); end if;
      if pg_temp.w16_due(k) @> jsonb_build_array(a) then raise exception 'handed out before its next try'; end if;
      for n in 2 .. 5 loop
        st := 'try ' || n;
        perform pg_temp.w16_rewind(k, a);
        if not pg_temp.w16_due(k) @> jsonb_build_array(a) then raise exception 'not handed out when due'; end if;
        t := pg_temp.w16_row(k, a);
        if (t ->> 'tries')::int <> n then raise exception 'tries %', (t ->> 'tries')::int; end if;
        perform public.email_failed(k, a, err);
        t := pg_temp.w16_row(k, a);
        if n < 5 and (t ->> 'next_try_at')::timestamptz is distinct from now() + (case n when 2 then interval '10 minutes' when 3 then interval '1 hour' else interval '6 hours' end)
        then raise exception 'next try %', (t ->> 'next_try_at')::timestamptz - now(); end if;
        if n < 5 and ((t ->> 'gave_up_at')::timestamptz is not null or pg_temp.w16_due(k) @> jsonb_build_array(a)) then raise exception 'handed out before its next try'; end if;
        if n = 5 and ((t ->> 'gave_up_at')::timestamptz is distinct from now() or (t ->> 'next_try_at')::timestamptz is not null) then raise exception 'did not give up'; end if;
      end loop;
      st := 'after giving up';
      perform pg_temp.w16_rewind(k, a);
      perform pg_temp.w16_old(k, a, false);
      if pg_temp.w16_due(k) @> jsonb_build_array(a) then raise exception 'handed out after giving up'; end if;
      st := 'the error kept';
      t := pg_temp.w16_row(k, a);
      if (t ->> 'last_error') is null or length((t ->> 'last_error')) > 200 or position('@' in (t ->> 'last_error')) > 0 or position('550e8400' in (t ->> 'last_error')) > 0
         or position('ABCDEFGHIJKLMNOP' in (t ->> 'last_error')) > 0 or position('Resend said 422' in (t ->> 'last_error')) = 0
      then raise exception 'last_error %', coalesce((t ->> 'last_error'), 'null'); end if;
      ok := ok + 1;
    exception when others then problems := problems || (k || ', ' || st || ': ' || sqlerrm);
    end;
  end loop;

  -- 2. what a queue lets go itself is no try: an invite to someone with all emails off. A guest invite to the same
  --    address twice for one event can no longer be made (ticket 46): the second insert is refused, so one row, one try
  begin
    if pg_temp.w16_row('invite', jsonb_build_object('p_event', ev, 'p_profile', dan)) is null
       and (select email_checked_at from public.event_invites where event_id = ev and profile_id = dan) is not null
    then ok := ok + 1; else problems := problems || 'an invite refused by the send check got a ledger row'::text; end if;
    if gd2 is null and (select count(*) from public.guest_invites where event_id = ev and lower(guest_email) = 'zz16.gd@example.test') = 1
       and (select count(*) from private.email_tries where kind = 'guest_invite' and ref = gd1::text) = 1
    then ok := ok + 1; else problems := problems || 'an address went on a guest list twice, or its one invite got no ledger row'::text; end if;
  exception when others then problems := problems || ('rows let go: ' || sqlerrm); end;

  -- 3. a lease queue keeps its lease: a wire approval handed out with no result comes back after 10 minutes, a try more
  begin
    insert into public.wire_senders (address, domain, status, approval_email_due_at) values ('zz16.we@example.test', 'example.test', 'remembered', now() - interval '1 minute') returning id into we;
    a := jsonb_build_object('p_sender', we);
    if not pg_temp.w16_due('wire_approval') @> jsonb_build_array(a) then raise exception 'not handed out'; end if;
    perform pg_temp.w16_rewind('wire_approval', a);
    if pg_temp.w16_due('wire_approval') @> jsonb_build_array(a) and (pg_temp.w16_row('wire_approval', a) ->> 'tries')::int = 2 then ok := ok + 1;
    else problems := problems || 'a wire approval whose run died did not come back after its lease'::text; end if;
  exception when others then problems := problems || ('lease: ' || sqlerrm); end;

  -- 4. reminders before 'reminders' announced itself: Eve and Fay are handed out once and never again (as today);
  --    Gus (all off) isn't claimed and gets no ledger row
  begin
    a := jsonb_build_object('p_event', evr, 'p_profile', eve); b := jsonb_build_object('p_event', evr, 'p_profile', fay);
    j := pg_temp.w16_due('reminder');
    if j @> jsonb_build_array(a) and j @> jsonb_build_array(b) and (pg_temp.w16_row('reminder', a) ->> 'tries')::int = 1
       and not j @> jsonb_build_array(jsonb_build_object('p_event', evr, 'p_profile', gus))
       and pg_temp.w16_row('reminder', jsonb_build_object('p_event', evr, 'p_profile', gus)) is null
       and not exists (select 1 from public.reminders_sent where event_id = evr and profile_id = gus)
    then ok := ok + 1; else problems := problems || 'reminders: not handed out once each, or the refused one was claimed'::text; end if;
    perform pg_temp.w16_rewind('reminder', a); perform pg_temp.w16_rewind('reminder', b);
    perform public.email_failed('reminder', b, 'failed in test');
    perform pg_temp.w16_rewind('reminder', b);
    j := pg_temp.w16_due('reminder');
    if not (j @> jsonb_build_array(a) or j @> jsonb_build_array(b)) then ok := ok + 1;
    else problems := problems || 'a claimed reminder was handed out again before the function announced itself'::text; end if;
  exception when others then problems := problems || ('reminders before: ' || sqlerrm); end;

  -- 5. an invite tried before 'emails' announced itself never comes back; Kim's was tried an hour before
  begin
    insert into public.event_invites (event_id, profile_id, invited_by) values (ev, kim, ana);
    a := jsonb_build_object('p_event', ev, 'p_profile', kim);
    if not pg_temp.w16_due('invite') @> jsonb_build_array(a) then raise exception 'Kim not handed out'; end if;
    perform pg_temp.w16_rewind('invite', a);
    if pg_temp.w16_due('invite') @> jsonb_build_array(a) then problems := problems || 'a claimed invite came back before the function announced itself'::text;
    else ok := ok + 1; end if;
    update private.email_tries set last_try_at = now() - interval '1 hour' where kind = 'invite' and ref = ev::text || ':' || kim::text;
  exception when others then problems := problems || ('invites before: ' || sqlerrm); end;

  -- 6. the functions announce themselves, once
  begin
    perform public.email_reporting_on('emails');
    perform public.email_reporting_on('reminders');
    if (select since from private.email_reporting where fn = 'emails') = 'infinity' then
      update private.email_reporting set since = now();
      skipped := skipped || 'the first announcement (already announced on this database)'::text;
    elsif (select count(*) from private.email_reporting where since = now()) = 2 then ok := ok + 1;
    else problems := problems || 'email_reporting_on did not record the moment'::text; end if;
    update private.email_reporting set since = now() - interval '1 minute';
    perform public.email_reporting_on('emails');
    if (select since from private.email_reporting where fn = 'emails') = now() - interval '1 minute' then ok := ok + 1;
    else problems := problems || 'a second announcement moved the moment'::text; end if;
    update private.email_reporting set since = now();
    begin perform public.email_reporting_on('welcome'); problems := problems || 'email_reporting_on took an unknown function'::text;
    exception when others then ok := ok + 1; end;
  exception when others then problems := problems || ('announcing: ' || sqlerrm); end;

  -- 7. after it: Kim's (tried before) still never comes back; Lee's, handed out with no result, comes back after
  --    10 minutes and costs a try
  begin
    insert into public.event_invites (event_id, profile_id, invited_by) values (ev, lee, ana);
    a := jsonb_build_object('p_event', ev, 'p_profile', lee);
    if not pg_temp.w16_due('invite') @> jsonb_build_array(a) then raise exception 'Lee not handed out'; end if;
    if pg_temp.w16_due('invite') @> jsonb_build_array(a) then raise exception 'Lee handed out twice in 10 minutes'; end if;
    perform pg_temp.w16_rewind('invite', a);
    perform pg_temp.w16_rewind('invite', jsonb_build_object('p_event', ev, 'p_profile', kim));
    j := pg_temp.w16_due('invite');
    if j @> jsonb_build_array(a) and (pg_temp.w16_row('invite', a) ->> 'tries')::int = 2
       and not j @> jsonb_build_array(jsonb_build_object('p_event', ev, 'p_profile', kim))
    then ok := ok + 1; else problems := problems || 'after the announcement: a dead run''s invite did not come back, or an older one did'::text; end if;
  exception when others then problems := problems || ('invites after: ' || sqlerrm); end;

  -- 8. reminders after it: Eve and Fay (tried before) stay claimed; Hal's run dies and his reminder comes back, then
  --    fails to the end; Ida's is sent; Jo's fails and comes back until her event starts, not after
  begin
    update private.email_tries set last_try_at = now() - interval '1 hour' where kind = 'reminder' and ref in (evr::text || ':' || eve::text, evr::text || ':' || fay::text);
    insert into public.rsvps (event_id, profile_id, status) values (evr, hal, 'going'), (evr, ida, 'going'), (evs, jo, 'going');
    a := jsonb_build_object('p_event', evr, 'p_profile', hal); b := jsonb_build_object('p_event', evr, 'p_profile', ida);
    j := pg_temp.w16_due('reminder');
    if not (j @> jsonb_build_array(a) and j @> jsonb_build_array(b) and j @> jsonb_build_array(jsonb_build_object('p_event', evs, 'p_profile', jo))) then raise exception 'Hal, Ida or Jo not handed out'; end if;
    perform public.email_sent('reminder', b, 're_zz16');
    perform pg_temp.w16_rewind('reminder', a); perform pg_temp.w16_rewind('reminder', b);
    j := pg_temp.w16_due('reminder');
    if not j @> jsonb_build_array(a) or (pg_temp.w16_row('reminder', a) ->> 'tries')::int <> 2 then raise exception 'a dead run''s reminder did not come back'; end if;
    if j @> jsonb_build_array(b) then raise exception 'a sent reminder came back'; end if;
    if j @> jsonb_build_array(jsonb_build_object('p_event', evr, 'p_profile', eve)) or j @> jsonb_build_array(jsonb_build_object('p_event', evr, 'p_profile', fay))
    then raise exception 'a reminder tried before the announcement came back'; end if;
    for n in 2 .. 5 loop
      perform public.email_failed('reminder', a, err);
      if n < 5 then
        if pg_temp.w16_due('reminder') @> jsonb_build_array(a) then raise exception 'handed out before its next try'; end if;
        perform pg_temp.w16_rewind('reminder', a);
        if not pg_temp.w16_due('reminder') @> jsonb_build_array(a) then raise exception 'not handed out when due (try %)', n + 1; end if;
      end if;
    end loop;
    perform pg_temp.w16_rewind('reminder', a);
    if (pg_temp.w16_row('reminder', a) ->> 'gave_up_at') is null or pg_temp.w16_due('reminder') @> jsonb_build_array(a) then raise exception 'did not give up'; end if;
    b := jsonb_build_object('p_event', evs, 'p_profile', jo);
    perform public.email_failed('reminder', b, 'failed in test');
    perform pg_temp.w16_rewind('reminder', b);
    if not pg_temp.w16_due('reminder') @> jsonb_build_array(b) then raise exception 'a failed reminder did not come back'; end if;
    perform public.email_failed('reminder', b, 'failed in test');
    perform pg_temp.w16_rewind('reminder', b);
    update public.events set starts_at = now() - interval '1 minute' where id = evs;
    if pg_temp.w16_due('reminder') @> jsonb_build_array(b) then raise exception 'a reminder came back after its event started'; end if;
    ok := ok + 1;
  exception when others then problems := problems || ('reminders after: ' || sqlerrm); end;

  -- 9. stuck: what gave up, and what was tried 13 hours ago with no result; not what a queue let go, not a reminder
  --    the old function handed out
  begin
    update private.email_tries set last_try_at = now() - interval '13 hours', next_try_at = now() - interval '13 hours' + interval '10 minutes'
    where kind = 'invite' and ref = ev::text || ':' || kim::text;
    update private.email_tries set last_try_at = now() - interval '13 hours', next_try_at = now() - interval '13 hours' + interval '10 minutes'
    where kind = 'reminder' and ref = evr::text || ':' || eve::text;
    -- Wg's approval fails once, then its address is blocked: the queue lets it go
    insert into public.wire_senders (address, domain, status, approval_email_due_at) values ('zz16.wg@example.test', 'example.test', 'remembered', now() - interval '1 minute') returning id into wg;
    a := jsonb_build_object('p_sender', wg);
    if not pg_temp.w16_due('wire_approval') @> jsonb_build_array(a) then raise exception 'Wg not handed out'; end if;
    perform public.email_failed('wire_approval', a, 'failed in test');
    insert into public.email_blocks (email, reason) values ('zz16.wg@example.test', 'complained') on conflict (email) do nothing;
    perform pg_temp.w16_rewind('wire_approval', a);
    if pg_temp.w16_due('wire_approval') @> jsonb_build_array(a) then raise exception 'a blocked address was handed out'; end if;
    update private.email_tries set last_try_at = now() - interval '13 hours' where kind = 'wire_approval' and ref = wg::text;
    if (select count(distinct s.kind) from private.emails_stuck(interval '24 hours') s where s.stuck_at = now() and s.tries = 5) = (case when cover_off then 8 else 9 end)
       and exists (select 1 from private.emails_stuck(interval '24 hours') s where s.kind = 'invite' and s.last_try_at = now() - interval '13 hours' and s.reason = 'no answer')
       and not exists (select 1 from private.emails_stuck(interval '24 hours') s where s.kind = 'reminder' and s.last_try_at = now() - interval '13 hours')
       and not exists (select 1 from private.emails_stuck(interval '24 hours') s where s.kind = 'wire_approval' and s.last_try_at = now() - interval '13 hours')
       and not exists (select 1 from private.emails_stuck(interval '30 days') s where position('@' in s.reason) > 0 or s.reason ~ '[0-9a-f]{8}-[0-9a-f]{4}-')
    then ok := ok + 1; else problems := problems || 'emails_stuck: the wrong rows, or a reason with an address or id'::text; end if;
    if (public.job_health() ->> 'stuck_emails')::int >= (case when cover_off then 9 else 10 end)
       and exists (select 1 from jsonb_array_elements_text(public.job_health() -> 'problems') p where p like 'stuck emails: %')
       and private.email_alarm_window() = interval '2 hours'
    then ok := ok + 1; else problems := problems || 'job_health does not count the stuck emails'::text; end if;
  exception when others then problems := problems || ('stuck: ' || sqlerrm); end;

  -- 10. results for the new functions: an unknown kind or a missing key is refused
  begin perform public.email_sent('welcome', '{}'::jsonb, 'x'); problems := problems || 'email_sent took an unknown kind'::text;
  exception when others then ok := ok + 1; end;
  begin perform public.email_failed('invite', jsonb_build_object('p_event', ev), 'x'); problems := problems || 'email_failed took a key with a part missing'::text;
  exception when others then ok := ok + 1; end;

  -- 11. every existing function keeps its arguments, result and grants; the new ones are closed
  begin
    select count(*) into n from (values
      ('public.confirm_email_retry(uuid)', 'p_token uuid', 'void'), ('public.confirm_email_sent(uuid,text)', 'p_token uuid, p_resend_id text', 'void'),
      ('public.confirm_emails_due(integer)', 'lim integer DEFAULT 40', 'jsonb'), ('public.guest_invite_email_retry(uuid)', 'p_id uuid', 'void'),
      ('public.guest_invite_email_sent(uuid,text)', 'p_id uuid, p_resend_id text', 'void'), ('public.guest_invite_emails_due(integer)', 'lim integer DEFAULT 40', 'jsonb'),
      ('public.invite_email_retry(uuid,uuid)', 'p_event uuid, p_profile uuid', 'void'), ('public.invite_email_sent(uuid,uuid,text)', 'p_event uuid, p_profile uuid, p_resend_id text', 'void'),
      ('public.invite_emails_due(integer)', 'lim integer DEFAULT 40', 'jsonb'), ('public.link_health()', '', 'jsonb'),
      ('public.reminder_emails_due(integer)', 'lim integer DEFAULT 200', 'jsonb'), ('public.signup_thanks_due(integer)', 'lim integer DEFAULT 20', 'jsonb'),
      ('public.signup_thanks_retry(uuid)', 'p_signup uuid', 'void'), ('public.signup_thanks_sent(uuid,text)', 'p_signup uuid, p_resend_id text', 'void'),
      ('public.wire_approval_email_retry(uuid)', 'p_sender uuid', 'void'), ('public.wire_approval_email_sent(uuid,text)', 'p_sender uuid, p_resend_id text', 'void'),
      ('public.wire_approval_emails_due(integer)', 'lim integer DEFAULT 20', 'TABLE(sender_id uuid, address text, name text, title text, token text)'),
      ('public.wire_claim_email_retry(uuid)', 'p_claim uuid', 'void'), ('public.wire_claim_email_sent(uuid,text)', 'p_claim uuid, p_resend_id text', 'void'),
      ('public.wire_claim_emails_due(integer)', 'lim integer DEFAULT 20', 'TABLE(claim_id uuid, address text, business text, claimant text, token text, locale text)'),
      ('public.wire_cover_reminder_retry(date,text,uuid)', 'p_week date, p_kind text, p_profile uuid', 'void'),
      ('public.wire_cover_reminder_sent(date,text,uuid,text)', 'p_week date, p_kind text, p_profile uuid, p_resend_id text', 'void'),
      ('public.wire_cover_reminders_due(integer)', 'lim integer DEFAULT 20', 'jsonb'), ('public.work_email_confirm_retry(uuid)', 'p_token uuid', 'void'),
      ('public.work_email_confirm_sent(uuid,text)', 'p_token uuid, p_resend_id text', 'void'), ('public.work_email_confirms_due(integer)', 'lim integer DEFAULT 20', 'jsonb')) v(fn, args, res)
    join pg_proc p on p.oid = to_regprocedure(v.fn)
    where pg_get_function_arguments(p.oid) = v.args and pg_get_function_result(p.oid) = v.res and p.prosecdef
      and p.proacl::text = '{postgres=X/postgres,service_role=X/postgres}';
    -- the cover queue's three are counted while they exist; dropped together by ticket 60, then skipped
    i := (select count(*) from unnest(array['public.wire_cover_reminder_retry(date,text,uuid)', 'public.wire_cover_reminder_sent(date,text,uuid,text)',
                                             'public.wire_cover_reminders_due(integer)']) f where to_regprocedure(f) is not null);
    if i = 0 then skipped := skipped || 'the cover queue''s three shapes (dropped, ticket 60)'::text;
    elsif i < 3 then problems := problems || ('the cover queue''s three are partly dropped: ' || i || ' of 3 left')::text; end if;
    if n = 23 + i then ok := ok + 1; else problems := problems || ('existing functions changed shape or grants: ' || (23 + i - n) || ' of ' || (23 + i))::text; end if;
    if (select pg_get_function_arguments(p.oid) = 'fn text, timeout_ms integer DEFAULT 5000' and pg_get_function_result(p.oid) = 'bigint'
          and p.proacl::text = '{postgres=X/postgres}' from pg_proc p where p.oid = to_regprocedure('private.call_edge(text,integer)'))
    then ok := ok + 1; else problems := problems || 'call_edge changed shape or grants'::text; end if;
    if not exists (select 1 from (values ('anon'), ('authenticated')) r(rl), (values
             ('public.email_sent(text,jsonb,text)'), ('public.email_failed(text,jsonb,text)'), ('public.email_reporting_on(text)'), ('public.job_health()'),
             ('private.email_mark(text,jsonb,boolean,text,text)'), ('private.email_result(text,text,boolean,text)'), ('private.email_try(text,text)'),
             ('private.emails_stuck(interval)'), ('private.job_collect()'), ('private.job_record(text,timestamptz,timestamptz,integer,boolean,text,jsonb)'),
             ('private.job_problem_of(text,integer,boolean,jsonb)')) f(fn)
           where has_function_privilege(r.rl, f.fn, 'execute'))
       and not has_function_privilege('anon', 'public.admin_jobs()', 'execute') and has_function_privilege('authenticated', 'public.admin_jobs()', 'execute')
       and (select bool_and(has_function_privilege('service_role', f, 'execute')) from unnest(array['public.email_sent(text,jsonb,text)', 'public.email_failed(text,jsonb,text)',
              'public.email_reporting_on(text)', 'public.job_health()']) f)
       and not exists (select 1 from (values ('anon'), ('authenticated')) r(rl), unnest(array['private.email_tries', 'private.email_reporting', 'private.job_calls',
             'private.job_latest', 'private.job_problems']) tn where has_table_privilege(r.rl, tn, 'select') or has_table_privilege(r.rl, tn, 'insert')
             or has_table_privilege(r.rl, tn, 'update'))
    then ok := ok + 1; else problems := problems || 'a new function or table is open to members or strangers, or closed to the jobs'::text; end if;
  exception when others then problems := problems || ('shapes and grants: ' || sqlerrm); end;

  -- 12. job_problem_of on every shape the jobs answer (the healthy ones from the live answers, audit D and E)
  begin
    select string_agg(v.n::text || ' ' || coalesce(private.job_problem_of(v.job, v.st, v.tmo, v.body::jsonb), 'null'), '; ') into x
    from (values
      (1, 'emails', 200, false, '{"invites":1,"invites_failed":0,"guests":0,"guests_failed":0,"confirms":0,"confirms_failed":0,"work_confirms":0,"work_confirms_failed":0,"thanks":0,"thanks_failed":0,"covers":0,"covers_failed":0,"errors":[],"wire":{"approvals":0,"approvals_failed":0,"claims":0,"claims_failed":0}}', null),
      (2, 'emails', 200, false, '{"skipped":"RESEND_API_KEY not set"}', 'skipped: RESEND_API_KEY not set'),
      (3, 'emails', 200, false, '{"invites":0,"invites_failed":0,"errors":[],"wire":"WIRE_FROM not set"}', 'wire: WIRE_FROM not set'),
      (4, 'emails', 200, false, '{"invites":1,"invites_failed":2,"errors":["422 zz16.x@example.test is not valid"],"wire":{"approvals":0,"approvals_failed":0}}', 'errors; invites_failed'),
      (5, 'emails', 200, false, '{"invites":0,"invites_failed":0,"errors":[],"wire":{"approvals":0,"approvals_failed":0,"claims":0,"claims_failed":1}}', 'wire claims_failed'),
      (6, 'emails', 401, false, '"no"', 'status 401'),
      (7, 'emails', null, true, null, 'timed out'),
      (8, 'emails', 200, false, '{"error":"boom"}', 'error'),
      (9, 'reminders', 200, false, '{"due":0,"sent":0}', null),
      (10, 'reminders', 200, false, '{"due":3,"sent":1}', 'sent fewer than due'),
      (11, 'reminders', 500, false, '{"error":"boom"}', 'status 500'),
      (12, 'reminders', 200, false, '{"skipped":"RESEND_API_KEY not set"}', 'skipped: RESEND_API_KEY not set'),
      (13, 'account-delete', 200, false, '{"due":0,"deleted":0,"failed":[],"pictures_left":[]}', null),
      (14, 'account-delete', 200, false, '{"due":0,"deleted":0,"failed":[]}', null),
      (15, 'account-delete', 200, false, '{"due":1,"deleted":0,"failed":["550e8400-e29b-41d4-a716-446655440000: boom"],"pictures_left":[]}', 'deletions failed'),
      (16, 'account-delete', 200, false, '{"due":1,"deleted":1,"failed":[],"pictures_left":["550e8400-e29b-41d4-a716-446655440000"]}', 'pictures left'),
      (17, 'account-delete', 401, false, '{"error":"no"}', 'status 401'),
      (18, 'wire-process', 200, false, '{}', null),
      (19, 'wire-process', 200, false, '{"550e8400-e29b-41d4-a716-446655440000":"parsed","images":2,"raw_deleted":1}', null),
      (20, 'wire-process', 200, false, '{"550e8400-e29b-41d4-a716-446655440000":"error"}', 'a wire message failed'),
      (21, 'wire-process', 200, false, '{"skipped":"no Resend key"}', 'skipped: no Resend key'),
      (22, 'wire-process', 200, false, '{"error":"wire_inbound_due failed"}', 'error'),
      (23, 'wire-process', 200, false, '{"550e8400-e29b-41d4-a716-446655440000":"retry"}', null),
      (24, 'emails', 200, false, '[1]', 'answer not understood')) v(n, job, st, tmo, body, want)
    where private.job_problem_of(v.job, v.st, v.tmo, v.body::jsonb) is distinct from v.want;
    if x is null then ok := ok + 1; else problems := problems || ('job_problem_of: ' || x); end if;
  exception when others then problems := problems || ('job_problem_of: ' || sqlerrm); end;

  -- 13. call_edge keeps its call (queued only: nothing here is committed, so nothing is sent)
  begin
    rid := private.call_edge('emails');
    if rid is null then skipped := skipped || 'call_edge keeps its call (no address or cron secret here)'::text;
    elsif exists (select 1 from private.job_calls where id = rid and job = 'emails' and called_at = now() and timeout_ms = 5000 and collected_at is null)
    then ok := ok + 1; else problems := problems || 'call_edge did not keep its request id'::text; end if;
    begin perform private.call_edge('welcome'); problems := problems || 'call_edge took an unknown function'::text;
    exception when others then ok := ok + 1; end;
  exception when others then problems := problems || ('call_edge: ' || sqlerrm); end;

  -- 14. answers are collected: the same problem twice is one run; a call with no answer is "no answer"; a healthy answer
  --     clears the job; "WIRE_FROM not set" is caught
  begin
    perform private.job_collect();   -- whatever was waiting first, so only this block's calls are counted below
    -- on a database where the jobs already run: their open calls are set aside and their latest answers moved a day
    -- back (updates, rolled back), so the answers planted below are the newest; an older answer never replaces a newer
    update private.job_calls set collected_at = now() where collected_at is null;
    update private.job_latest set called_at = called_at - interval '1 day';
    select count(*), coalesce(sum(times), 0) into n0, t0 from private.job_problems where job = 'emails' and problem = 'skipped: RESEND_API_KEY not set';
    insert into private.job_calls (id, job, called_at, timeout_ms) values (-1601, 'emails', now() - interval '3 minutes', 5000), (-1602, 'emails', now() - interval '2 minutes', 5000),
      (-1603, 'reminders', now() - interval '5 minutes', 5000);
    insert into net._http_response (id, status_code, content, timed_out, created)
    values (-1601, 200, '{"skipped":"RESEND_API_KEY not set"}', false, now()), (-1602, 200, '{"skipped":"RESEND_API_KEY not set"}', false, now());
    perform private.job_collect();
    select count(*) - n0, coalesce(sum(times), 0) - t0 into n, i from private.job_problems where job = 'emails' and problem = 'skipped: RESEND_API_KEY not set';
    if n <= 1 and i = 2 and (select problem from private.job_latest where job = 'emails') = 'skipped: RESEND_API_KEY not set'
       and not exists (select 1 from private.job_calls where id in (-1601, -1602) and collected_at is null)
    then ok := ok + 1; else problems := problems || ('the same problem twice: ' || n || ' new rows, ' || i || ' more times')::text; end if;
    if (select problem from private.job_latest where job = 'reminders') = 'no answer' then ok := ok + 1;
    else problems := problems || 'a call with no answer was not "no answer"'::text; end if;
    -- "WIRE_FROM not set" three times in a row, so job_health counts it (one or two would be a blip)
    insert into private.job_calls (id, job, called_at, timeout_ms) values (-1604, 'reminders', now() - interval '1 minute', 5000),
      (-1605, 'emails', now() - interval '80 seconds', 5000), (-1607, 'emails', now() - interval '70 seconds', 5000),
      (-1608, 'emails', now() - interval '1 minute', 5000), (-1606, 'wire-process', now() - interval '1 minute', 60000);
    x := '{"invites":0,"invites_failed":0,"guests":0,"guests_failed":0,"confirms":0,"confirms_failed":0,"work_confirms":0,"work_confirms_failed":0,"thanks":0,"thanks_failed":0,"covers":0,"covers_failed":0,"errors":[],"wire":"WIRE_FROM not set"}';
    insert into net._http_response (id, status_code, content, timed_out, created)
    values (-1604, 200, '{"due":0,"sent":0}', false, now()), (-1605, 200, x, false, now()), (-1607, 200, x, false, now()), (-1608, 200, x, false, now());
    perform private.job_collect();
    if (select problem from private.job_latest where job = 'reminders') is null and (select status from private.job_latest where job = 'reminders') = 200
    then ok := ok + 1; else problems := problems || 'a healthy answer did not clear the job'::text; end if;
    if (select problem from private.job_latest where job = 'emails') = 'wire: WIRE_FROM not set'
       and exists (select 1 from private.job_calls where id = -1606 and collected_at is null)
    then ok := ok + 1; else problems := problems || '"WIRE_FROM not set" not caught, or a call still in its time was closed'::text; end if;
    j := public.job_health();
    if not (j ->> 'ok')::boolean and j -> 'problems' ? 'emails: wire: WIRE_FROM not set' and (j ->> 'jobs')::int >= 2
       and j::text !~ '[0-9a-f]{8}-[0-9a-f]{4}-' and position('@' in j::text) = 0
    then ok := ok + 1; else problems := problems || ('job_health: ' || j::text); end if;
  exception when others then problems := problems || ('collecting answers: ' || sqlerrm); end;

  -- 15. link_health: on staging it stays as it is; on production it carries the jobs' problems
  begin
    prod := private.is_production();
    if not prod then
      update private.health_runs set at = now() - interval '1 hour' where id = 1;
      lh := public.link_health();
      if not exists (select 1 from jsonb_array_elements_text(lh -> 'problems') p where p like 'emails: %' or p like 'stuck emails: %')
      then ok := ok + 1; else problems := problems || 'link_health carries the jobs off production'::text; end if;
      if (lh ->> 'ok')::boolean then ok := ok + 1; else problems := problems || ('link_health is not ok here: ' || (lh -> 'problems')::text); end if;
      -- as if this were production (rolled back with everything else)
      execute $p16$create or replace function private.is_production() returns boolean language sql stable security definer set search_path = '' as $q$ select true $q$$p16$;
    end if;
    update private.health_runs set at = now() - interval '1 hour' where id = 1;
    lh := public.link_health();
    if lh -> 'problems' ? 'emails: wire: WIRE_FROM not set' and exists (select 1 from jsonb_array_elements_text(lh -> 'problems') p where p like 'stuck emails: %')
       and not (lh ->> 'ok')::boolean
    then ok := ok + 1; else problems := problems || ('link_health on production: ' || (lh -> 'problems')::text); end if;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;

  -- 16. admin_jobs: an admin (two-factor) reads it; a member and a stranger are refused; nothing in it names anyone
  begin
    insert into private.admins (user_id) values (adm) on conflict do nothing;
    insert into private.account_delete_failures (profile_id, via, step, error) values (bob, 'daily', 'database', 'zz16.bob@example.test ' || bob || ' failed');
    cl_adm := json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
    perform set_config('request.jwt.claims', cl_adm, true);
    set local role authenticated;
    j := public.admin_jobs();
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if jsonb_typeof(j -> 'jobs') = 'array' and jsonb_typeof(j -> 'problems') = 'array' and jsonb_typeof(j -> 'stuck') = 'array' and jsonb_typeof(j -> 'deletions') = 'array'
       and j -> 'jobs' @> '[{"job":"emails","ok":false,"problem":"wire: WIRE_FROM not set"}]' and j -> 'jobs' @> '[{"job":"reminders","ok":true}]'
       and (select bool_and(e ?& array['job', 'called_at', 'answered_at', 'ok', 'problem']) from jsonb_array_elements(j -> 'jobs') e)
       and (select bool_and(e ?& array['job', 'problem', 'first_at', 'last_at', 'times']) from jsonb_array_elements(j -> 'problems') e)
       and (select bool_and(e ?& array['kind', 'tries', 'last_try_at', 'reason']) from jsonb_array_elements(j -> 'stuck') e)
       and j -> 'stuck' @> '[{"kind":"thanks","tries":5}]'
       and j -> 'deletions' @> '[{"step":"database","error":"[address] [id] failed"}]'
    then ok := ok + 1; else problems := problems || 'admin_jobs: the wrong shape or rows'::text; end if;
    if j::text !~ '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-' and position('@' in j::text) = 0 and position('zz16' in lower(j::text)) = 0
       and position('ABCDEFGHIJKLMNOP' in j::text) = 0
    then ok := ok + 1; else problems := problems || 'admin_jobs holds an address, id, name or token'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', bob, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin perform public.admin_jobs(); problems := problems || 'a member read admin_jobs'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    begin perform public.admin_jobs(); problems := problems || 'a stranger read admin_jobs'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('admin_jobs: ' || sqlerrm); end;

  -- 16b. when the alarm sounds (owner, 15 Dec): job_health counts a job whose problem answers in the last 10 minutes
  --      (runs begun in the last 2 hours) add up to 3 or more, any text, whatever its latest answer; or whose latest
  --      problem was first seen between 10 minutes and 2 hours ago; a stuck email for 2 hours after it became stuck;
  --      "job answers could not be read" at once. admin_jobs shows everything. Jobs of the test's own (w16-…),
  --      answered at the times given, so the real jobs' history doesn't matter.
  begin
    execute $f16$create or replace function pg_temp.w16_answer(p_id bigint, p_job text, p_ago interval, p_body text) returns void language plpgsql as $q$
    begin
      insert into private.job_calls (id, job, called_at, timeout_ms) values (p_id, p_job, now() - p_ago, 5000);
      if p_body is not null then
        insert into net._http_response (id, status_code, content, timed_out, created) values (p_id, 200, p_body, false, now() - p_ago);
      end if;
      perform private.job_collect();
    end $q$$f16$;
    execute $f16$create or replace function pg_temp.w16_counted(p_job text) returns boolean language sql as $q$
      select exists (select 1 from jsonb_array_elements_text(public.job_health() -> 'problems') p where p like p_job || ': %')
    $q$$f16$;
    -- a. a per-minute job: one blip, then a fine answer: quiet
    perform pg_temp.w16_answer(-1621, 'w16-a', interval '3 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1622, 'w16-a', interval '2 minutes', '{}');
    if pg_temp.w16_counted('w16-a') then problems := problems || 'alarm a: one blip then fine was counted'::text; else ok := ok + 1; end if;
    -- b. three problem answers in 10 minutes, mixed texts: counted, by the latest; fail, fine, fail, fine, fail: counted;
    --    three mixed then a fine answer: counted, by the newest problem
    perform pg_temp.w16_answer(-1631, 'w16-b', interval '8 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1632, 'w16-b', interval '6 minutes', '{"skipped":"not set"}');
    if pg_temp.w16_counted('w16-b') then problems := problems || 'alarm b: two problems were counted'::text; else ok := ok + 1; end if;
    perform pg_temp.w16_answer(-1633, 'w16-b', interval '4 minutes', '{"errors":["x"]}');
    if (public.job_health() -> 'problems') ? 'w16-b: errors' then ok := ok + 1; else problems := problems || 'alarm b: three mixed problems in 10 minutes were not counted'::text; end if;
    perform pg_temp.w16_answer(-1641, 'w16-f', interval '9 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1642, 'w16-f', interval '8 minutes', '{}');
    perform pg_temp.w16_answer(-1643, 'w16-f', interval '7 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1644, 'w16-f', interval '6 minutes', '{}');
    perform pg_temp.w16_answer(-1645, 'w16-f', interval '5 minutes', '{"error":"boom"}');
    if pg_temp.w16_counted('w16-f') then ok := ok + 1; else problems := problems || 'alarm b: fail, fine, fail, fine, fail was not counted'::text; end if;
    perform pg_temp.w16_answer(-1651, 'w16-g', interval '6 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1652, 'w16-g', interval '5 minutes', '{"skipped":"not set"}');
    perform pg_temp.w16_answer(-1653, 'w16-g', interval '4 minutes', '{"errors":["x"]}');
    perform pg_temp.w16_answer(-1654, 'w16-g', interval '3 minutes', '{}');
    if (public.job_health() -> 'problems') ? 'w16-g: errors' then ok := ok + 1;
    else problems := problems || 'alarm b: three problems then a fine answer were not counted by the newest problem'::text; end if;
    -- c. a single problem still the latest answer: quiet at 5 minutes, counted at 11, quiet at 2 hours and 1 minute
    perform pg_temp.w16_answer(-1661, 'w16-c1', interval '5 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1662, 'w16-c2', interval '11 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1663, 'w16-c3', interval '121 minutes', '{"error":"boom"}');
    if not pg_temp.w16_counted('w16-c1') and pg_temp.w16_counted('w16-c2') and not pg_temp.w16_counted('w16-c3') then ok := ok + 1;
    else problems := problems || 'alarm c: a single standing problem not quiet for 10 minutes, counted until 2 hours, quiet after'::text; end if;
    -- c'. a steady one-text failure inside the 2 hours is counted: 3, 2 and 1 minutes ago (rule X); first seen 100
    --     minutes ago and still failing (X and Y); the same but fine a minute ago (X alone); and an hourly one first
    --     seen 100 minutes ago, last 40 (Y alone). A bound shorter than 2 hours in X or Y fails one of the last two.
    perform pg_temp.w16_answer(-1711, 'w16-s1', interval '3 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1712, 'w16-s1', interval '2 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1713, 'w16-s1', interval '1 minute', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1721, 'w16-s2', interval '100 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1722, 'w16-s2', interval '60 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1723, 'w16-s2', interval '30 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1724, 'w16-s2', interval '1 minute', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1731, 'w16-sx', interval '100 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1732, 'w16-sx', interval '9 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1733, 'w16-sx', interval '2 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1734, 'w16-sx', interval '1 minute', '{}');
    perform pg_temp.w16_answer(-1741, 'w16-sy', interval '100 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1742, 'w16-sy', interval '40 minutes', '{"error":"boom"}');
    if (select first_at from private.job_problems where job = 'w16-s2') = now() - interval '100 minutes'
       and (select last_at from private.job_problems where job = 'w16-s2') = now() - interval '1 minute'
       and pg_temp.w16_counted('w16-s1') and pg_temp.w16_counted('w16-s2') and pg_temp.w16_counted('w16-sx') and pg_temp.w16_counted('w16-sy')
    then ok := ok + 1;
    else problems := problems || ('alarm c'': a steady failure inside 2 hours not counted: s1 ' || pg_temp.w16_counted('w16-s1') || ', s2 ' || pg_temp.w16_counted('w16-s2')
                                  || ', x ' || pg_temp.w16_counted('w16-sx') || ', y ' || pg_temp.w16_counted('w16-sy'))::text; end if;
    -- d. a steady failure with one text for more than 2 hours (the last answer 2 minutes ago): quiet
    perform pg_temp.w16_answer(-1671, 'w16-d1', interval '150 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1672, 'w16-d1', interval '90 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1673, 'w16-d1', interval '30 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1674, 'w16-d1', interval '3 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1675, 'w16-d1', interval '2 minutes', '{"error":"boom"}');
    if not pg_temp.w16_counted('w16-d1') then ok := ok + 1;
    else problems := problems || 'alarm d: a steady failure standing more than 2 hours was still counted'::text; end if;
    -- e. a steady failure for hours, one fine answer, then failing again: a new run, counted again (rule Y)
    perform pg_temp.w16_answer(-1691, 'w16-e', interval '180 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1692, 'w16-e', interval '120 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1693, 'w16-e', interval '60 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1694, 'w16-e', interval '14 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1695, 'w16-e', interval '13 minutes', '{}');
    perform pg_temp.w16_answer(-1696, 'w16-e', interval '12 minutes', '{"error":"boom"}');
    perform pg_temp.w16_answer(-1697, 'w16-e', interval '11 minutes', '{"error":"boom"}');
    if pg_temp.w16_counted('w16-e') then ok := ok + 1;
    else problems := problems || 'alarm e: a job failing again after a fine answer was not counted'::text; end if;
    -- "no answer" follows the same rules: one call with no answer is a blip
    perform pg_temp.w16_answer(-1701, 'w16-n', interval '3 minutes', null);
    if (select problem from private.job_latest where job = 'w16-n') = 'no answer' and not pg_temp.w16_counted('w16-n') then ok := ok + 1;
    else problems := problems || 'alarm: a single "no answer" was counted, or not recorded'::text; end if;
    -- f. a stuck email counts for 2 hours after it became stuck, not after (Thanks A, given up in section 9)
    n0 := (public.job_health() ->> 'stuck_emails')::int;
    update private.email_tries set gave_up_at = now() - interval '119 minutes' where kind = 'thanks' and ref = s1::text;
    n := (public.job_health() ->> 'stuck_emails')::int;
    update private.email_tries set gave_up_at = now() - interval '121 minutes' where kind = 'thanks' and ref = s1::text;
    if n = n0 and (public.job_health() ->> 'stuck_emails')::int = n0 - 1
       and exists (select 1 from private.emails_stuck(interval '30 days') s where s.kind = 'thanks' and s.stuck_at = now() - interval '121 minutes')
    then ok := ok + 1; else problems := problems || 'alarm f: a stuck email not counted for 2 hours, or counted after'::text; end if;
    -- Admin → Jobs still shows everything: a blip, old trouble and the email stuck more than 2 hours
    perform set_config('request.jwt.claims', cl_adm, true);
    set local role authenticated;
    j := public.admin_jobs();
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if j -> 'jobs' @> '[{"job":"w16-c1","ok":false,"problem":"error"}]' and j -> 'jobs' @> '[{"job":"w16-d1","ok":false,"problem":"error"}]'
       and j -> 'problems' @> '[{"job":"w16-c1","problem":"error","times":1}]' and j -> 'stuck' @> '[{"kind":"thanks","tries":5}]'
    then ok := ok + 1; else problems := problems || 'alarm: admin_jobs does not show every blip and old trouble'::text; end if;
    -- g. answers that can't be read count at once (job_collect broken for a moment, then put back as it was)
    x := pg_get_functiondef('private.job_collect()'::regprocedure);
    execute $f16$create or replace function private.job_collect() returns void language plpgsql security definer set search_path = '' as $q$ begin raise exception 'broken in test'; end $q$$f16$;
    j := public.job_health();
    execute x;
    if j -> 'problems' ? 'job answers could not be read' then ok := ok + 1; else problems := problems || 'alarm g: unreadable answers were not counted at once'::text; end if;
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('alarm: ' || sqlerrm); end;

  -- the migration a second time: nothing it made or kept changes, and link_health isn't patched twice
  begin
    select count(*) into n0 from private.email_tries;
    select count(*) into t0 from private.job_problems;
    x := md5(pg_get_functiondef('public.link_health()'::regprocedure));
-- migration again
    if (select count(*) from private.email_tries) = n0 and (select count(*) from private.job_problems) = t0
       and md5(pg_get_functiondef('public.link_health()'::regprocedure)) = x
    then ok := ok + 1; else problems := problems || 'the migration''s second run changed what it kept, or patched link_health again'::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;

  -- 17. the jobs: account-delete waits 60 seconds for its answer; the other jobs' commands are as they were
  begin
    if (select command from cron.job where jobname = 'account-delete-due') = ' select private.call_edge(''account-delete'', 60000) '
       and (select schedule from cron.job where jobname = 'account-delete-due') = '43 15 * * *'
    then ok := ok + 1; else problems := problems || 'account-delete-due has no 60-second timeout'::text; end if;
    if (select count(*) from cron.job where (jobname, schedule, command) in (
          ('invite-emails', '* * * * *', ' select private.call_edge(''emails'') '),
          ('event-reminders', '7 * * * *', ' select private.call_edge(''reminders'') '),
          ('wire-process', '* * * * *', ' select private.call_edge(''wire-process'', 60000) '))) = 3
    then ok := ok + 1; else problems := problems || 'another job''s command changed'::text; end if;
  exception when others then problems := problems || ('jobs: ' || sqlerrm); end;
