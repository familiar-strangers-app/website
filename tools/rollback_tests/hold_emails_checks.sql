-- Checks for the hold_emails migration (new-look 58 part 4: the emails about a hold, a closed account and a reply to a report).
-- People: Ana reported Kit; Own is an app owner, Sta a staff admin; Leo is a member who has nothing to do with it.
--   1. the kinds, and the one check: everything that stops another email, one at a time, stops none of these; a dead address does
--   2. the reply: who may, what is refused, once however often it is sent
--   3. the queue: handed out once, a failed try comes back, the last one doesn't, a bounce shows
--   4. what was typed is nowhere but its own column
--   5. a closed account's email, after the account has gone
--   6. an account or a report that goes before the email does
--   6b. what became of it stays on the reply when the queue's row goes; and who else can tell there was one
--   7. holds, where private.account_holds is there: once each, and what is no longer true isn't sent
--   8. send_verdict built in production's order: this migration first, then the line for someone on hold
-- declare: ana uuid; kit uuid; leo uuid; own uuid; sta uuid; rep uuid; rep2 uuid; s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); cl_own text; j jsonb; j2 jsonb; k text; st text; miss text; n int; i0 bigint; q uuid; h uuid; h2 uuid; r record; d text; five text[] := array['account_on_hold', 'account_off_hold', 'account_hold_ended', 'account_closed', 'report_reply'];

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.he_claims(who uuid, code boolean, out cl text) language sql as $f$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', case when code then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text $f$;
  create or replace function pg_temp.he_call(cl text, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl like '%"anon"%' then set local role anon; else set local role authenticated; end if;
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  create or replace function pg_temp.he_reply(cl text, p_id uuid, p_report uuid, p_words text) returns jsonb language sql as $f$
    select pg_temp.he_call(cl, format('public.admin_report_reply(%L, %L, %L)', p_id, p_report, p_words)) $f$;
  -- the queue's rows for one person, or for a closed account's address
  create or replace function pg_temp.he_due(p_email text) returns jsonb language plpgsql as $f$
  begin return (select coalesce(jsonb_agg(e), '[]'::jsonb) from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = p_email); end $f$;
  -- what became of a queue row's email, as the reply has it
  create or replace function pg_temp.he_told(p_row uuid) returns text language plpgsql as $f$
  begin return (select a.email from private.account_emails e join private.person_report_replies a on a.id = e.reply where e.id = p_row); end $f$;
  -- what the five kinds are answered, in one word when it is the same
  create or replace function pg_temp.he_five(p_to uuid, p_email text, p_from uuid, p_channel text) returns text language sql as $f$
    select string_agg(distinct private.send_verdict(p_to, p_email, 'person', p_from, x, p_channel), ',')
    from unnest(array['account_on_hold', 'account_off_hold', 'account_hold_ended', 'account_closed', 'report_reply']) x $f$;

  ana := pg_temp.test_member('zz58e.ana', 'Zz58eana'); kit := pg_temp.test_member('zz58e.kit', 'Zz58ekit'); leo := pg_temp.test_member('zz58e.leo', 'Zz58eleo');
  own := pg_temp.test_member('zz58e.own', 'Zz58eown'); sta := pg_temp.test_member('zz58e.sta', 'Zz58esta');
  perform set_config('request.jwt.claims', '{}', true);
  insert into private.admins (user_id, kind) values (sta, 'staff'), (own, 'super');
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), ana, kit, 'unsafe') returning id into rep;
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), leo, kit, 'other') returning id into rep2;
  insert into private.email_reporting (fn, since) values ('emails', now()) on conflict do nothing;
  cl_own := pg_temp.he_claims(own, true);

  -- 1. the kinds and the check ------------------------------------------------------------------------------------
  begin
    if (select count(*) from private.message_kinds where kind = any (five) and class = 'account' and consent_scope is null) = 5 then ok := ok + 1; else problems := problems || 'the five kinds aren''t registered'::text; end if;
    if pg_temp.he_five(ana, null, null, 'email') = 'ok' and pg_temp.he_five(null, 'ZZ58e.Ana@example.test ', null, 'email') = 'ok' and pg_temp.he_five(ana, null, null, 'app') = 'ok' then ok := ok + 1;
    else problems := problems || 'an ordinary member isn''t sent them'::text; end if;
  exception when others then problems := problems || ('the kinds: ' || sqlerrm); end;
  for r in select * from (values
      ('all emails off', 'off', 'insert into public.email_consents (profile_id, email, scope, granted, wording, source) values ($1, ''zz58e.ana@example.test'', ''all'', false, ''x'', ''settings'')'),
      ('invites off', 'off', 'insert into public.email_consents (profile_id, email, scope, granted, wording, source) values ($1, ''zz58e.ana@example.test'', ''invites'', false, ''x'', ''settings'')'),
      ('snoozed', 'snoozed', 'insert into public.profile_private (id, emails_snoozed_until) values ($1, now() + interval ''9 days'') on conflict (id) do update set emails_snoozed_until = excluded.emails_snoozed_until'),
      ('muted', 'stopped', 'insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values ($1, ''person'', $2, ''all'', ''muted'', ''settings'')'),
      ('on holiday from them', 'holiday', 'insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source) values ($1, ''person'', $2, ''all'', ''snoozed'', now() + interval ''9 days'', ''settings'')'),
      ('blocked them', 'stopped', 'insert into private.person_blocks (blocker, blocked) values ($1, $2)'),
      ('stop all, by its link', 'blocked', 'insert into public.email_blocks (email, reason) values (''zz58e.ana@example.test'', ''unsubscribed'')'),
      ('deleting the account', 'gone', 'update public.profiles set deleting_at = now() where id = $1 and $2 is not null'),
      ('on hold', 'on_hold', 'insert into private.account_holds (member, started_by) values ($1, $2)')) v(what, says, q) loop
    if r.what = 'on hold' and to_regclass('private.account_holds') is null then skipped := skipped || '1 on hold (no holds here)'::text; continue; end if;
    begin
      insert into public.email_consents (profile_id, email, scope, granted, wording, source, created_at) values (ana, 'zz58e.ana@example.test', 'invites', true, 'x', 'settings', now() - interval '1 day');
      execute r.q using ana, own;
      st := private.send_verdict(ana, null, 'person', own, 'invites', 'email');
      k := pg_temp.he_five(ana, null, own, 'email') || ' ' || pg_temp.he_five(null, 'zz58e.ana@example.test', own, 'email') || ' ' || pg_temp.he_five(ana, null, own, 'app');
      raise exception 'he_undo %|%', st, k;
    exception when others then
      if sqlerrm = format('he_undo %s|ok ok ok', r.says) then ok := ok + 1; else problems := problems || format('%s: %s', r.what, sqlerrm); end if;
    end;
  end loop;
  foreach k in array array['bounced', 'complained'] loop
    begin
      insert into public.email_blocks (email, reason) values ('zz58e.ana@example.test', k);
      st := pg_temp.he_five(ana, null, null, 'email') || ' ' || pg_temp.he_five(null, 'zz58e.ana@example.test', null, 'email') || ' ' || pg_temp.he_five(ana, null, null, 'app');
      update public.profiles set deleting_at = now() where id = ana;   -- still the address, not the deleting
      st := st || ' ' || pg_temp.he_five(ana, null, null, 'email');
      update public.email_blocks set cleared_at = now() where email = 'zz58e.ana@example.test';
      st := st || ' ' || pg_temp.he_five(ana, null, null, 'email');
      raise exception 'he_undo %', st;
    exception when others then if sqlerrm = 'he_undo blocked blocked ok blocked ok' then ok := ok + 1; else problems := problems || format('an address that %s: %s', k, sqlerrm); end if; end;
  end loop;
  begin
    if pg_temp.he_five(null, null, null, 'email') = 'no_address' and pg_temp.he_five(null, 'not an address', null, 'email') = 'no_address' and pg_temp.he_five(gen_random_uuid(), null, null, 'email') = 'no_address'
       and pg_temp.he_five(gen_random_uuid(), null, null, 'app') = 'gone' and pg_temp.he_five(null, null, null, 'app') = 'no_address' then ok := ok + 1; else problems := problems || 'nobody, or no address'::text; end if;
  exception when others then problems := problems || ('no address: ' || sqlerrm); end;

  -- 2. the reply ---------------------------------------------------------------------------------------------------
  for r in select * from (values ('a stranger', '{"role":"anon"}'), ('the one who sent it', pg_temp.he_claims(ana, true)), ('the one reported', pg_temp.he_claims(kit, true)),
      ('a staff admin', pg_temp.he_claims(sta, true)), ('an app owner without the code', pg_temp.he_claims(own, false))) v(name, cl) loop
    j := pg_temp.he_reply(r.cl, gen_random_uuid(), rep, 'x');
    if r.name = 'a stranger' and j ->> 'code' = '42501' and j ->> 'error' like 'permission denied%' or j = '{"error": "admins only", "code": "P0001"}' then ok := ok + 1; else problems := problems || format('%s replies: %s', r.name, j); end if;
    miss := null;
    foreach k in array array['(select count(*) from private.person_report_replies)', '(select count(*) from private.account_emails)', 'public.account_emails_due(1)', format('private.tell_report_reply(%L)', s1),
        format('private.tell_on_hold(%L)', s1), format('private.account_first_name(%L)', kit), format('private.tell_off_hold(%L)', s1), format('private.tell_hold_ended(%L)', s1), format('private.tell_account_closed(%L)', kit)] loop
      j := pg_temp.he_call(r.cl, k);
      if j ->> 'code' is distinct from '42501' then miss := concat_ws(', ', miss, k); end if;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || format('%s can: %s', r.name, miss); end if;
  end loop;
  for r in select * from (values ('no id', null::uuid, rep, 'x', 'no id', '22023'), ('no report', gen_random_uuid(), null::uuid, 'x', 'no such report', 'P0002'), ('a made-up report', gen_random_uuid(), gen_random_uuid(), 'x', 'no such report', 'P0002'),
      ('no words', gen_random_uuid(), rep, null, 'no message', '22023'), ('only spaces', gen_random_uuid(), rep, E' \n ', 'no message', '22023'), ('2,001 characters', gen_random_uuid(), rep, repeat('é', 2001), 'message too long', '22023')) v(what, id, report, words, err, code) loop
    j := pg_temp.he_reply(cl_own, r.id, r.report, r.words);
    if j = jsonb_build_object('error', r.err, 'code', r.code) then ok := ok + 1; else problems := problems || format('%s: %s', r.what, j); end if;
  end loop;
  begin
    j := pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep));
    if j -> 'can_reply' = 'true' and j -> 'replies' = '[]' then ok := ok + 1; else problems := problems || format('before a reply: %s', j); end if;
    select coalesce(max(id), 0) into i0 from private.admin_audit;
    j := pg_temp.he_reply(cl_own, s1, rep, E'  Zz58ewords thank you Zz58eana \n'); j2 := pg_temp.he_reply(cl_own, s1, rep, 'Zz58ewords thank you Zz58eana');
    if j = '{"state": "sent"}' and j2 = j and (select count(*) from private.person_report_replies where report = rep) = 1
       and (select count(*) from private.account_emails where member = ana) = 1 then ok := ok + 1; else problems := problems || format('the same send twice: %s, %s', j, j2); end if;
    if (select jsonb_agg(to_jsonb(a) - 'id' - 'at' order by a.id) from private.admin_audit a where a.id > i0) = jsonb_build_array(
        jsonb_build_object('actor', own, 'action', 'admin_report_reply', 'args', '{"already": false}'::jsonb, 'did', 'changed', 'page', 'reports', 'thing', 'report', 'thing_id', rep),
        jsonb_build_object('actor', own, 'action', 'admin_report_reply', 'args', '{"already": true}'::jsonb, 'did', 'changed', 'page', 'reports', 'thing', 'report', 'thing_id', rep)) then ok := ok + 1;
    else problems := problems || 'one plain line in the log for each press'::text; end if;
    j := pg_temp.he_reply(cl_own, s1, rep, 'Zz58ewords others'); j2 := pg_temp.he_reply(cl_own, s1, rep2, 'Zz58ewords thank you Zz58eana');
    if j = '{"error": "already used", "code": "22023"}' and j2 = j and (select count(*) from private.account_emails where member in (ana, leo)) = 1 then ok := ok + 1; else problems := problems || format('the same id for something else: %s, %s', j, j2); end if;
    perform private.tell_report_reply(id) from private.person_report_replies where send_id = s1;
    if (select count(*) from private.account_emails where member = ana) = 1 then ok := ok + 1; else problems := problems || 'asked for twice, queued twice'::text; end if;
    j := pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep));
    if j #> '{replies,0}' ? 'sent_at' and (j #> '{replies,0}') - 'sent_at' = '{"message": "Zz58ewords thank you Zz58eana", "email": "waiting"}' and jsonb_array_length(j -> 'replies') = 1 then ok := ok + 1; else problems := problems || format('the reply on the report: %s', j -> 'replies'); end if;
  exception when others then problems := problems || ('the reply: ' || sqlerrm); end;
  begin
    insert into public.email_blocks (email, reason) values ('zz58e.leo@example.test', 'bounced');
    j := pg_temp.he_reply(cl_own, gen_random_uuid(), rep2, 'x'); j2 := pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep2));
    st := j::text || (j2 -> 'can_reply')::text;
    delete from public.email_blocks where email = 'zz58e.leo@example.test';
    if st = '{"code": "22023", "error": "no address"}false' and pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep2)) -> 'can_reply' = 'true' then ok := ok + 1; else problems := problems || format('an address that doesn''t work: %s', st); end if;
  exception when others then problems := problems || ('no address: ' || sqlerrm); end;

  -- 3. the queue ---------------------------------------------------------------------------------------------------
  begin
    update public.profiles set locale = 'ja' where id = ana;
    select id into q from private.account_emails where member = ana;
    j := pg_temp.he_due('zz58e.ana@example.test'); j2 := pg_temp.he_due('zz58e.ana@example.test');
    if j = jsonb_build_array(jsonb_build_object('id', q, 'kind', 'report_reply', 'email', 'zz58e.ana@example.test', 'locale', 'ja', 'first_name', 'Zz58eana', 'message', 'Zz58ewords thank you Zz58eana')) and j2 = '[]' then ok := ok + 1;
    else problems := problems || format('handed out: %s, then %s', j, j2); end if;
    perform public.email_failed('account', jsonb_build_object('p_id', q), '500 x');
    j := pg_temp.he_due('zz58e.ana@example.test');   -- not before its time
    update private.email_tries set next_try_at = now() - interval '1 second' where kind = 'account' and ref = q::text;
    j2 := pg_temp.he_due('zz58e.ana@example.test');
    if j = '[]' and jsonb_array_length(j2) = 1 then ok := ok + 1; else problems := problems || format('after a failed try: %s, then %s', j, j2); end if;
    -- a try whose answer never came, after its ten minutes
    update private.email_tries set next_try_at = now() - interval '1 second' where kind = 'account' and ref = q::text;
    if jsonb_array_length(pg_temp.he_due('zz58e.ana@example.test')) = 1 then ok := ok + 1; else problems := problems || 'a run that died loses it'::text; end if;
    begin
      update private.email_tries set tries = 5 where kind = 'account' and ref = q::text;
      perform public.email_failed('account', jsonb_build_object('p_id', q), '500 x');
      st := pg_temp.he_told(q);
      raise exception 'he_undo % %', st, pg_temp.he_due('zz58e.ana@example.test');
    exception when others then if sqlerrm = 'he_undo not_sent []' then ok := ok + 1; else problems := problems || ('after the last try: ' || sqlerrm); end if; end;
    begin
      perform public.email_sent('account', jsonb_build_object('p_id', q), 'skipped:not-production:zz58e');
      st := pg_temp.he_told(q);
      raise exception 'he_undo %', st;
    exception when others then if sqlerrm = 'he_undo not_sent' then ok := ok + 1; else problems := problems || ('off production: ' || sqlerrm); end if; end;
    perform public.email_sent('account', jsonb_build_object('p_id', q), 'zz58e-re-1'); perform public.email_sent('account', jsonb_build_object('p_id', q), 'zz58e-re-1');
    j := pg_temp.he_reply(cl_own, s1, rep, 'Zz58ewords thank you Zz58eana');
    if j = '{"state": "sent"}' and pg_temp.he_due('zz58e.ana@example.test') = '[]' and pg_temp.he_told(q) = 'sent' then ok := ok + 1;
    else problems := problems || 'pressed again after it went'::text; end if;
    perform public.record_email_event('zz58e-re-1', 'email.bounced', 'zz58e.ana@example.test', '{}');
    j := pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep));
    if j #>> '{replies,0,email}' = 'not_sent' and j -> 'can_reply' = 'false' and pg_temp.he_reply(cl_own, s1, rep, 'Zz58ewords thank you Zz58eana') = '{"state": "sent"}' then ok := ok + 1; else problems := problems || format('a bounce: %s', j); end if;
    update public.email_blocks set cleared_at = now() where email = 'zz58e.ana@example.test';
    -- pressed again before it goes, while it's being sent and after: one reply, and one email handed out in all
    begin
      n := 0;
      for i in 1..4 loop
        j := pg_temp.he_reply(cl_own, s2, rep2, 'once');
        if j <> '{"state": "sent"}' then raise exception 'pressed %: %', i, j; end if;
        if i > 1 then j2 := pg_temp.he_due('zz58e.leo@example.test'); n := n + jsonb_array_length(j2); end if;
        if i = 3 then perform public.email_sent('account', jsonb_build_object('p_id', (select e.id from private.account_emails e where e.member = leo)), 'zz58e-re-3'); end if;
      end loop;
      raise exception 'he_undo % % %', n, (select count(*) from private.account_emails where member = leo), (select count(*) from private.person_report_replies where report = rep2);
    exception when others then if sqlerrm = 'he_undo 1 1 1' then ok := ok + 1; else problems := problems || ('one send, pressed four times: ' || sqlerrm); end if; end;
    -- the address stops working between the press and the send
    begin
      j := pg_temp.he_reply(cl_own, gen_random_uuid(), rep2, 'x');
      insert into public.email_blocks (email, reason) values ('zz58e.leo@example.test', 'complained');
      j2 := pg_temp.he_due('zz58e.leo@example.test');
      raise exception 'he_undo % % %', j ->> 'state', j2, (select pg_temp.he_told(id) from private.account_emails where member = leo);
    exception when others then if sqlerrm = 'he_undo sent [] not_sent' then ok := ok + 1; else problems := problems || ('an address that stops working: ' || sqlerrm); end if; end;
  exception when others then problems := problems || ('the queue: ' || sqlerrm); end;

  -- 4. the words ---------------------------------------------------------------------------------------------------
  begin
    miss := null;
    for r in select c.oid::regclass as t from pg_class c join pg_namespace z on z.oid = c.relnamespace where z.nspname in ('public', 'private') and c.relkind in ('r', 'p') loop
      execute format('select count(*) from %s x where x::text like ''%%Zz58ewords%%''', r.t) into n;
      if n > 0 then miss := concat_ws(', ', miss, r.t::text); end if;
    end loop;
    if miss = 'private.person_report_replies' then ok := ok + 1; else problems := problems || ('what was typed is in: ' || coalesce(miss, 'nothing')); end if;
    if (select count(*) from pg_attribute a where a.attrelid = 'private.account_emails'::regclass and a.attnum > 0 and a.attname ~ 'message|words|body|text') = 0 then ok := ok + 1; else problems := problems || 'the queue has a column for words'::text; end if;
  exception when others then problems := problems || ('the words: ' || sqlerrm); end;

  -- 5. closed ------------------------------------------------------------------------------------------------------
  begin
    update public.profiles set locale = 'es-419' where id = leo;
    perform private.tell_account_closed(leo); perform private.tell_account_closed(leo); perform private.tell_account_closed(gen_random_uuid());
    delete from auth.users where id = leo;
    j := pg_temp.he_due('zz58e.leo@example.test');
    if jsonb_array_length(j) = 1 and (j -> 0) - 'id' = '{"kind": "account_closed", "email": "zz58e.leo@example.test", "locale": "es-419", "first_name": "Zz58eleo", "message": null}' then ok := ok + 1; else problems := problems || format('a closed account: %s', j); end if;
    if (select to_jsonb(e)::text from private.account_emails e where e.id = (j #>> '{0,id}')::uuid) not like '%' || leo || '%' then ok := ok + 1; else problems := problems || 'the closed account''s row holds its id'::text; end if;
    begin
      update private.account_emails set made_at = now() - interval '4 days' where address = 'zz58e.leo@example.test';
      j2 := pg_temp.he_due('zz58e.leo@example.test');
      raise exception 'he_undo % %', j2, (select count(*) from private.account_emails where address is not null or first_name is not null);
    exception when others then if sqlerrm = 'he_undo [] 0' then ok := ok + 1; else problems := problems || ('an address after three days: ' || sqlerrm); end if; end;
    -- the name goes the moment the address does, whichever way that is, and never stays without it
    foreach k in array array['refused for good', 'an address that stops working', 'the address alone'] loop
      begin
        q := (j #>> '{0,id}')::uuid;
        if k = 'refused for good' then
          update private.email_tries set tries = 5 where kind = 'account' and ref = q::text; perform public.email_failed('account', jsonb_build_object('p_id', q), '500 x');
        elsif k = 'an address that stops working' then
          insert into public.email_blocks (email, reason) values ('zz58e.leo@example.test', 'bounced');
          update private.account_emails set claimed_at = null where id = q; update private.email_tries set next_try_at = now() - interval '1 second' where kind = 'account' and ref = q::text;
          perform pg_temp.he_due('-');
        else
          begin update private.account_emails set address = null where id = q; exception when check_violation then raise exception 'he_undo refused'; end;
        end if;
        raise exception 'he_undo %', (select coalesce(e.stopped, '-') || ' ' || coalesce(e.address, '-') || ' ' || coalesce(e.first_name, '-') from private.account_emails e where e.id = q);
      exception when others then if sqlerrm = 'he_undo ' || (case k when 'refused for good' then 'refused - -' when 'the address alone' then 'refused' else 'blocked - -' end) then ok := ok + 1; else problems := problems || format('the name, %s: %s', k, sqlerrm); end if; end;
    end loop;
    perform public.email_sent('account', jsonb_build_object('p_id', j #>> '{0,id}'), 'zz58e-re-2');
    if not exists (select 1 from private.account_emails where address = 'zz58e.leo@example.test' or first_name is not null) and exists (select 1 from private.account_emails where resend_id = 'zz58e-re-2' and sent_at is not null) then ok := ok + 1;
    else problems := problems || 'the address or the name stays after the email went'::text; end if;
    if not exists (select 1 from private.email_tries x where x::text ilike '%zz58eleo%') and not exists (select 1 from private.admin_audit x where x::text ilike '%zz58eleo%') and not exists (select 1 from private.account_emails x where x::text ilike '%zz58eleo%') then ok := ok + 1;
    else problems := problems || 'the name is in the queue, the ledger or the log'::text; end if;
    j := pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep2));
    if j -> 'can_reply' = 'false' and pg_temp.he_reply(cl_own, gen_random_uuid(), rep2, 'x') ->> 'error' = 'no address' then ok := ok + 1; else problems := problems || format('a reply to someone who has left: %s', j -> 'can_reply'); end if;
  exception when others then problems := problems || ('closed: ' || sqlerrm); end;

  -- 6. gone before it went -----------------------------------------------------------------------------------------
  for r in select * from (values ('the person', 'delete from auth.users where id = $1 and $2 is not null'), ('the report', 'delete from private.person_reports where id = $2 and $1 is not null')) v(what, q) loop
    begin
      j := pg_temp.he_reply(cl_own, gen_random_uuid(), rep, 'x');
      execute r.q using ana, rep;
      raise exception 'he_undo % % %', j ->> 'state', pg_temp.he_due('zz58e.ana@example.test'), (select count(*) from private.account_emails where member = ana);
    exception when others then if sqlerrm = 'he_undo sent [] 0' then ok := ok + 1; else problems := problems || format('%s goes first: %s', r.what, sqlerrm); end if; end;
  end loop;

  -- 6b. what became of it; then Ana deletes her account: the reply goes, her report stays, and so does the reply to someone else (Tim, 31 Dec) --
  for r in select * from (values
      ('never tried', '', 'waiting'),
      ('refused for good', 'update private.email_tries set tries = 5 where kind = ''account'' and ref = $1::text; select public.email_failed(''account'', jsonb_build_object(''p_id'', $1), ''500'')', 'not_sent'),
      ('sent', 'select public.email_sent(''account'', jsonb_build_object(''p_id'', $1), ''zz58e-re-9'')', 'sent'),
      ('sent, then bounced', 'select public.email_sent(''account'', jsonb_build_object(''p_id'', $1), ''zz58e-re-9''); select public.record_email_event(''zz58e-re-9'', ''email.bounced'', ''zz58e.ana@example.test'', ''{}'')', 'not_sent'),
      ('sent after a last try that failed', 'update private.email_tries set tries = 5 where kind = ''account'' and ref = $1::text; select public.email_failed(''account'', jsonb_build_object(''p_id'', $1), ''500''); select public.email_sent(''account'', jsonb_build_object(''p_id'', $1), ''zz58e-re-9'')', 'sent')) v(what, does, told) loop
    begin
      j := pg_temp.he_reply(cl_own, s2, rep, 'x');
      insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), sta, kit, 'other') returning id into h2;
      perform pg_temp.he_reply(cl_own, gen_random_uuid(), h2, 'for Sta');
      select e.id, e.reply into q, h from private.account_emails e join private.person_report_replies a on a.id = e.reply where a.send_id = s2;
      st := pg_temp.he_told(q);
      if r.does <> '' then
        perform pg_temp.he_due('zz58e.ana@example.test');
        st := st || ' ' || pg_temp.he_told(q);
        foreach k in array string_to_array(r.does, '; ') loop execute replace(k, '$1', quote_literal(q) || '::uuid'); end loop;
        st := st || ' ' || pg_temp.he_told(q);
      end if;
      delete from auth.users where id = ana;
      j := pg_temp.he_call(cl_own, format('public.admin_report_open(%L)', rep));
      raise exception 'he_undo % % % % % % %', st, (select count(*) from private.account_emails where id = q), (select count(*) from private.person_report_replies where send_id = s2 or member = ana),
        j -> 'replies', j -> 'can_reply', (select count(*) from private.person_reports where id = rep and reporter = ana), (select count(*) from private.person_report_replies where report = h2 and message = 'for Sta') || ' ' || (pg_temp.he_reply(cl_own, s2, rep, 'x') ->> 'error');
    exception when others then if sqlerrm = 'he_undo ' || (case when r.does = '' then 'waiting' else 'waiting waiting ' || r.told end) || ' 0 0 [] false 1 1 no address' then ok := ok + 1; else problems := problems || format('%s, then Ana leaves: %s', r.what, sqlerrm); end if; end;
  end loop;
  begin   -- tried, never answered for, and three days old
    j := pg_temp.he_reply(cl_own, s2, rep, 'x'); perform pg_temp.he_due('zz58e.ana@example.test');
    update private.account_emails set made_at = now() - interval '4 days' where reply = (select id from private.person_report_replies where send_id = s2);
    perform pg_temp.he_due('-');
    raise exception 'he_undo %', (select email from private.person_report_replies where send_id = s2);
  exception when others then if sqlerrm = 'he_undo not_sent' then ok := ok + 1; else problems := problems || ('tried and never answered for: ' || sqlerrm); end if; end;
  -- one that gave up: the app owner sees it on Jobs and emails; a staff admin and the live check's count don't
  begin
    delete from private.email_tries;
    j := pg_temp.he_reply(cl_own, s2, rep, 'x'); perform pg_temp.he_due('zz58e.ana@example.test');
    select e.id into q from private.account_emails e join private.person_report_replies a on a.id = e.reply where a.send_id = s2;
    update private.email_tries set tries = 5 where kind = 'account' and ref = q::text; perform public.email_failed('account', jsonb_build_object('p_id', q), '500 x');
    insert into private.email_tries (kind, ref, tries, last_try_at, gave_up_at, last_error) values ('thanks', 'zz58e', 5, now(), now(), '500 y');
    select string_agg((x ->> 'kind') || '=' || (x ->> 'reason'), ',' order by x ->> 'kind') into st from jsonb_array_elements(pg_temp.he_call(cl_own, 'public.admin_jobs()') -> 'stuck') x;
    j := pg_temp.he_call(pg_temp.he_claims(sta, true), 'public.admin_jobs()');
    raise exception 'he_undo % | % %', st, (select string_agg(x ->> 'kind', ',') from jsonb_array_elements(j -> 'stuck') x), public.job_health() ->> 'stuck_emails';
  exception when others then if sqlerrm = 'he_undo account=500 x,thanks=500 y | thanks 1' then ok := ok + 1; else problems := problems || ('who can tell there was one: ' || sqlerrm); end if; end;
  if private.job_problem_of('emails', 200, false, '{"invites": 0, "errors": [], "wire": {"claims": 0}}') is null then ok := ok + 1; else problems := problems || 'a run with nothing else in it reads as a problem'::text; end if;

  -- 7. holds -------------------------------------------------------------------------------------------------------
  if to_regclass('private.account_holds') is null then skipped := skipped || '7 holds (no holds here)'::text;
  else
    begin
      insert into private.account_holds (member, started_by) values (kit, own) returning id into h;
      perform private.tell_on_hold(h);
      if not exists (select 1 from private.account_emails where hold = h) then ok := ok + 1; else problems := problems || 'a hold with no message queues an email'::text; end if;
      update private.account_holds set message = 'Zz58ehold why' where id = h;
      perform private.tell_on_hold(h); perform private.tell_on_hold(h); perform private.tell_off_hold(h);   -- it hasn't ended
      update public.profiles set deleting_at = now() where id = kit;
      j := pg_temp.he_due('zz58e.kit@example.test');
      if jsonb_array_length(j) = 1 and j #>> '{0,kind}' = 'account_on_hold' and j #>> '{0,message}' = 'Zz58ehold why' and pg_temp.he_due('zz58e.kit@example.test') = '[]' then ok := ok + 1; else problems := problems || format('on hold, and deleting: %s', j); end if;
      if (select told_on || coalesce(told_off, '-') from private.account_holds where id = h) = 'waiting-' then ok := ok + 1; else problems := problems || 'the state of a hold''s email'::text; end if;
      miss := null;
      for r in select c.oid::regclass as t from pg_class c join pg_namespace z on z.oid = c.relnamespace where z.nspname in ('public', 'private') and c.relkind in ('r', 'p') loop
        execute format('select count(*) from %s x where x::text like ''%%Zz58ehold%%''', r.t) into n;
        if n > 0 then miss := concat_ws(', ', miss, r.t::text); end if;
      end loop;
      if miss = 'private.account_holds' then ok := ok + 1; else problems := problems || ('the hold''s message is in: ' || miss); end if;
      update public.profiles set deleting_at = null where id = kit;
      -- it ends while that email is still being tried: that one isn't sent, the next is, once
      update private.email_tries set next_try_at = now() - interval '1 second' where kind = 'account' and ref = j #>> '{0,id}';
      update private.account_holds set ended_at = clock_timestamp(), ended_by = own where id = h;
      perform private.tell_off_hold(h); perform private.tell_off_hold(h); perform private.tell_hold_ended(h);
      j := pg_temp.he_due('zz58e.kit@example.test');
      if jsonb_array_length(j) = 1 and j #>> '{0,kind}' = 'account_off_hold' and j #> '{0,message}' = 'null' and (select told_on || told_off from private.account_holds where id = h) = 'not_sentwaiting' then ok := ok + 1; else problems := problems || format('off hold: %s', j); end if;
      -- ended before its email was tried: that one is dropped, and there is none for the end, however often it's asked
      insert into private.account_holds (member, message, ended_at) values (kit, 'x', now()) returning id into h2;
      perform private.tell_on_hold(h2); perform private.tell_off_hold(h2); perform private.tell_off_hold(h2);
      if (select string_agg(e.kind || '=' || coalesce(e.stopped, '-'), ',') from private.account_emails e where e.hold = h2) = 'account_on_hold=not_needed' and (select told_on || coalesce(told_off, '-') from private.account_holds where id = h2) = 'not_sent-'
        and pg_temp.he_due('zz58e.kit@example.test') = '[]' then ok := ok + 1; else problems := problems || format('off before the email was tried: %s', (select string_agg(e.kind || '=' || coalesce(e.stopped, '-'), ',') from private.account_emails e where e.hold = h2)); end if;
      -- tried, however that went, and a hold with no message: the end is told
      for r in select * from (values ('no answer yet', 'x', ''), ('the try failed', 'x', 'select public.email_failed(''account'', jsonb_build_object(''p_id'', $1), ''500'')'),
          ('sent', 'x', 'select public.email_sent(''account'', jsonb_build_object(''p_id'', $1), ''zz58e-re-7'')'), ('refused', 'x', 'update private.account_emails set stopped = ''refused'' where id = $1'),
          ('the address was dead', 'x', 'update private.account_emails set stopped = ''blocked'', claimed_at = null where id = $1; delete from private.email_tries where ref = $1::text'), ('no message', null, '')) v(what, words, does) loop
        begin
          insert into private.account_holds (member, message) values (kit, r.words) returning id into h2;
          perform private.tell_on_hold(h2); perform pg_temp.he_due('zz58e.kit@example.test');
          select e.id into q from private.account_emails e where e.hold = h2;
          if r.does <> '' then foreach k in array string_to_array(r.does, '; ') loop execute replace(k, '$1', quote_literal(q) || '::uuid'); end loop; end if;
          update private.account_holds set ended_at = clock_timestamp() where id = h2;
          perform private.tell_off_hold(h2);
          raise exception 'he_undo %', (select count(*) from private.account_emails e where e.hold = h2 and e.kind = 'account_off_hold' and e.stopped is null);
        exception when others then if sqlerrm = 'he_undo 1' then ok := ok + 1; else problems := problems || format('off hold, %s: %s', r.what, sqlerrm); end if; end;
      end loop;
      -- ended by itself, and on hold again before that email went
      insert into private.account_holds (member, message, ended_at) values (kit, 'x', now()) returning id into h;
      perform private.tell_hold_ended(h);
      begin
        j := pg_temp.he_due('zz58e.kit@example.test');
        raise exception 'he_undo % %', jsonb_array_length(j), j #>> '{0,kind}';
      exception when others then if sqlerrm = 'he_undo 1 account_hold_ended' then ok := ok + 1; else problems := problems || ('ended by itself: ' || sqlerrm); end if; end;
      insert into private.account_holds (member) values (kit) returning id into h2;
      j := pg_temp.he_due('zz58e.kit@example.test');
      if j = '[]' and (select told_off from private.account_holds where id = h) = 'not_sent' then ok := ok + 1; else problems := problems || 'on hold again: told it has ended'::text; end if;
      -- someone with no profile: the sign-in's own address
      insert into auth.users (id, email) values (gen_random_uuid(), 'zz58e.nop@example.test') returning id into q;
      insert into private.account_holds (member, message) values (q, 'x') returning id into h2;
      perform private.tell_on_hold(h2);
      j := pg_temp.he_due('zz58e.nop@example.test');
      if jsonb_array_length(j) = 1 and j #>> '{0,locale}' = 'en' and j -> 0 ? 'first_name' and j #> '{0,first_name}' = 'null' then ok := ok + 1; else problems := problems || format('no profile: %s', j); end if;
      -- and with the name they joined the list with
      insert into public.signups (first_name, last_name, email, city, roles, consent, consent_text, invited_by) values ('Zz58enop', 'X', 'ZZ58e.Nop@example.test', 'Auckland', 'DJ', true, 'x', 'x');
      if private.account_first_name(q) = 'Zz58enop' and private.account_first_name(kit) = 'Zz58ekit' and private.account_first_name(gen_random_uuid()) is null then ok := ok + 1; else problems := problems || 'the name they joined with'::text; end if;
    exception when others then problems := problems || ('holds: ' || sqlerrm); end;
  end if;

  -- 8. production's order ------------------------------------------------------------------------------------------
  begin
    d := pg_get_functiondef('private.send_verdict(uuid,text,text,uuid,text,text)'::regprocedure);
    d := regexp_replace(d, '\n  if k\.class = ''account''.*?\n  end if;', '');                 -- without this migration's part
    d := regexp_replace(d, '\n  -- someone on hold: nothing\..*?return ''on_hold''; end if;', '');   -- nor the hold's
    if d ~ 'on_hold|''account''' then raise exception 'something is left: %', d; end if;
    execute d;
  exception when others then problems := problems || ('production''s text: ' || sqlerrm); end;
-- migration again
  begin
    d := pg_get_functiondef('private.send_verdict(uuid,text,text,uuid,text,text)'::regprocedure);
    k := 'where p.id = pid and p.deleting_at is null) then return ''gone''; end if;';
    -- run without the migration (the suite does), nothing put that part back, so there is nothing to look at
    if d !~ 'k\.class = ''account''' then skipped := skipped || '8 production''s order (this migration isn''t run again here)'::text;
    elsif (length(d) - length(replace(d, k, ''))) / length(k) = 1 then ok := ok + 1; else problems := problems || 'what the hold''s migration looks for isn''t there once'::text; end if;
    if d !~ 'k\.class = ''account''' then null;
    elsif to_regclass('private.account_holds') is not null then
      execute replace(d, k, k || E'\n  if private.on_hold(coalesce(pid, (select u.id from auth.users u where lower(u.email) = em limit 1))) then return ''on_hold''; end if;');
      if pg_temp.he_five(kit, null, null, 'email') = 'ok' and pg_temp.he_five(kit, null, null, 'app') = 'ok' and private.send_verdict(kit, null, null, null, 'signup_thanks', 'email') = 'on_hold' and private.send_verdict(kit, null, null, null, 'board_reply', 'app') = 'on_hold'
      then ok := ok + 1; else problems := problems || 'both parts together'::text; end if;
    else skipped := skipped || '8 both parts together (no holds here)'::text; end if;
  exception when others then problems := problems || ('production''s order: ' || sqlerrm); end;
