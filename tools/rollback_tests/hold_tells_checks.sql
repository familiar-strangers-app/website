-- Checks for the hold_tells migration (new-look 58 part 4: a hold and its emails, joined). It needs hold_emails and account_holds.
-- People: Kit is put on hold, with a message; Max too, with none. Ana reported Kit. Own is an app owner, Sta a staff admin.
--   1. a call that is refused puts nobody on hold and queues nothing
--   2. on hold: one email, however often it is pressed; the report says what became of it; another message isn't kept or sent
--   3. off hold: one email, however often; and on hold again is a new hold with its own; 3b. off before the first email was tried: neither goes
--   4. a hold with no message: no email when it starts
--   5. the log has no words anyone typed
-- declare: ana uuid; kit uuid; mx uuid; own uuid; sta uuid; rep uuid; repm uuid; cl_own text; cl_sta text; cl_ana text; j jsonb; j2 jsonb; k text; st text; i0 bigint; h uuid; q uuid;

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.ht_claims(who uuid, out cl text) language sql as $f$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal2', 'amr',
      json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text $f$;
  create or replace function pg_temp.ht_call(cl text, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', cl, true);
      set local role authenticated;
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  -- the queue's rows about one person's holds, oldest first; and their holds, as what became of each email
  create or replace function pg_temp.ht_queue(who uuid) returns text language sql as $f$
    select coalesce(string_agg(e.kind, ',' order by e.made_at), '-') from private.account_emails e where e.member = who $f$;
  create or replace function pg_temp.ht_told(who uuid) returns text language sql as $f$
    select string_agg(coalesce(to_jsonb(x) ->> 'told_on', '-') || '/' || coalesce(to_jsonb(x) ->> 'told_off', '-'), ' ' order by x.started_at) from private.account_holds x where x.member = who $f$;

  ana := pg_temp.test_member('zz58t.ana', 'Zz58tana'); kit := pg_temp.test_member('zz58t.kit', 'Zz58tkit'); mx := pg_temp.test_member('zz58t.max', 'Zz58tmax');
  own := pg_temp.test_member('zz58t.own', 'Zz58town'); sta := pg_temp.test_member('zz58t.sta', 'Zz58tsta');
  perform set_config('request.jwt.claims', '{}', true);
  insert into private.admins (user_id, kind) values (sta, 'staff'), (own, 'super');
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), ana, kit, 'unsafe') returning id into rep;
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), ana, mx, 'other') returning id into repm;
  insert into private.email_reporting (fn, since) values ('emails', now()) on conflict do nothing;
  cl_own := pg_temp.ht_claims(own); cl_sta := pg_temp.ht_claims(sta); cl_ana := pg_temp.ht_claims(ana);
  select coalesce(max(a.id), 0) into i0 from private.admin_audit a;

  -- 1. refused -----------------------------------------------------------------------------------------------------
  begin
    j := jsonb_build_array(pg_temp.ht_call(cl_sta, format('public.admin_hold_put(%L, null, ''x'')', kit)) -> 'error', pg_temp.ht_call(cl_ana, format('public.admin_hold_put(%L, null, ''x'')', kit)) -> 'error',
      pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, %L, ''x'')', kit, repm)) -> 'error', pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, null, ''x'')', own)) -> 'error',
      pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, null, repeat(''x'', 2001))', kit)) -> 'error');
    if j = '["admins only", "admins only", "no such report", "not this account", "message too long"]' and pg_temp.ht_queue(kit) = '-' and pg_temp.ht_queue(own) = '-'
      and not exists (select 1 from private.account_holds x where x.member in (kit, own)) then ok := ok + 1; else problems := problems || format('refused: %s', j); end if;
  exception when others then problems := problems || ('refused: ' || sqlerrm); end;

  -- 2. on hold -----------------------------------------------------------------------------------------------------
  begin
    j := pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', rep));
    if j ? 'hold_email' and j -> 'hold_email' = 'null' then ok := ok + 1; else problems := problems || format('a report about someone not on hold: %s', j -> 'hold_email'); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, %L, E''  Zz58twhy \n'')', kit, rep));
    if j = '{"state": "on_hold"}' and pg_temp.ht_queue(kit) = 'account_on_hold' and pg_temp.ht_told(kit) = 'waiting/-' then ok := ok + 1; else problems := problems || format('put on: %s, queue %s, told %s', j, pg_temp.ht_queue(kit), pg_temp.ht_told(kit)); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, %L, ''Zz58twhy'')', kit, rep));
    if j = '{"state": "on_hold"}' and pg_temp.ht_queue(kit) = 'account_on_hold' then ok := ok + 1; else problems := problems || format('the same press again: %s, queue %s', j, pg_temp.ht_queue(kit)); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, null, ''Zz58tother'')', kit));
    if j = '{"state": "on_hold", "already": true}' and pg_temp.ht_queue(kit) = 'account_on_hold' and (select string_agg(x.message, '|') from private.account_holds x where x.member = kit) = 'Zz58twhy' then ok := ok + 1;
    else problems := problems || format('put on elsewhere, with other words: %s, queue %s', j, pg_temp.ht_queue(kit)); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, null, null)', kit));
    if j = '{"state": "on_hold"}' then ok := ok + 1; else problems := problems || format('put on again with nothing written: %s', j); end if;
    if pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', rep)) ->> 'hold_email' = 'waiting' then ok := ok + 1; else problems := problems || 'the report, before the email went'::text; end if;
    select jsonb_object_agg(e ->> 'id', e -> 'hold_message') into j from jsonb_array_elements(pg_temp.ht_call(cl_own, 'public.admin_reports_page(''all'', p_limit => 200)') -> 'rows') e where e ->> 'id' in (rep::text, repm::text);
    if j = jsonb_build_object(rep, 'Zz58twhy', repm, null) then ok := ok + 1; else problems := problems || format('the list, what the hold''s message is: %s', j); end if;
    select e into j from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = 'zz58t.kit@example.test';
    if j - 'id' = '{"kind": "account_on_hold", "email": "zz58t.kit@example.test", "locale": "en", "first_name": "Zz58tkit", "message": "Zz58twhy"}' then ok := ok + 1; else problems := problems || format('the email: %s', j); end if;
    perform public.email_sent('account', jsonb_build_object('p_id', j ->> 'id'), 'zz58t-re-1');
    if pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', rep)) ->> 'hold_email' = 'sent' then ok := ok + 1; else problems := problems || 'the report, once the email went'::text; end if;
    perform public.record_email_event('zz58t-re-1', 'email.bounced', 'zz58t.kit@example.test', '{}');
    if pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', rep)) ->> 'hold_email' = 'not_sent' then ok := ok + 1; else problems := problems || 'the report, once the email bounced'::text; end if;
    if pg_temp.ht_call(cl_sta, format('public.admin_report_open(%L)', rep)) ->> 'error' = 'admins only' then ok := ok + 1; else problems := problems || 'a staff admin reads what became of it'::text; end if;
  exception when others then problems := problems || ('on hold: ' || sqlerrm); end;

  -- 3. off hold ----------------------------------------------------------------------------------------------------
  begin
    delete from public.email_blocks b where b.email = 'zz58t.kit@example.test';
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_end(%L)', kit)); j2 := pg_temp.ht_call(cl_own, format('public.admin_hold_end(%L)', kit));
    if j = '{"state": "off_hold"}' and j2 = j and pg_temp.ht_queue(kit) = 'account_on_hold,account_off_hold' and pg_temp.ht_told(kit) = 'not_sent/waiting' then ok := ok + 1;
    else problems := problems || format('taken off, twice: %s %s, queue %s, told %s', j, j2, pg_temp.ht_queue(kit), pg_temp.ht_told(kit)); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', rep));
    if j ? 'hold_email' and j -> 'hold_email' = 'null' and j -> 'hold_since' = 'null' then ok := ok + 1; else problems := problems || format('the report, off hold: %s', j -> 'hold_email'); end if;
    select string_agg(e ->> 'kind', ',') into st from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = 'zz58t.kit@example.test';
    if st = 'account_off_hold' then ok := ok + 1; else problems := problems || format('off hold, what is due: %s', st); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, %L, ''Zz58twhy'')', kit, rep));
    if j = '{"state": "on_hold"}' and pg_temp.ht_queue(kit) = 'account_on_hold,account_off_hold,account_on_hold' and pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', rep)) ->> 'hold_email' = 'waiting' then ok := ok + 1;
    else problems := problems || format('on hold a second time: %s, queue %s', j, pg_temp.ht_queue(kit)); end if;
    -- 3b. that second hold ends before its email was tried
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_end(%L)', kit)); j2 := pg_temp.ht_call(cl_own, format('public.admin_hold_end(%L)', kit));
    select string_agg(e ->> 'kind', ',') into st from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = 'zz58t.kit@example.test';
    if j = '{"state": "off_hold"}' and j2 = j and pg_temp.ht_queue(kit) = 'account_on_hold,account_off_hold,account_on_hold' and pg_temp.ht_told(kit) = 'not_sent/waiting not_sent/-' and st is null then ok := ok + 1;
    else problems := problems || format('off before the email was tried: queue %s, told %s, due %s', pg_temp.ht_queue(kit), pg_temp.ht_told(kit), st); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_end(%L)', ana));
    if j = '{"state": "off_hold"}' and pg_temp.ht_queue(ana) = '-' then ok := ok + 1; else problems := problems || format('taken off, never on: %s, queue %s', j, pg_temp.ht_queue(ana)); end if;
  exception when others then problems := problems || ('off hold: ' || sqlerrm); end;

  -- 4. no message --------------------------------------------------------------------------------------------------
  begin
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, %L, E'' \n '')', mx, repm));
    j2 := pg_temp.ht_call(cl_own, format('public.admin_report_open(%L)', repm));
    if j = '{"state": "on_hold"}' and pg_temp.ht_queue(mx) = '-' and pg_temp.ht_told(mx) = '-/-' and j2 ->> 'hold_since' is not null and j2 ? 'hold_email' and j2 -> 'hold_email' = 'null' then ok := ok + 1;
    else problems := problems || format('no message: %s, queue %s, the report %s', j, pg_temp.ht_queue(mx), j2 -> 'hold_email'); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_put(%L, %L, ''Zz58tlate'')', mx, repm));
    if j -> 'already' = 'true' and pg_temp.ht_queue(mx) = '-' then ok := ok + 1; else problems := problems || format('no message, then one: %s, queue %s', j, pg_temp.ht_queue(mx)); end if;
    j := pg_temp.ht_call(cl_own, format('public.admin_hold_end(%L)', mx));
    if pg_temp.ht_queue(mx) = 'account_off_hold' then ok := ok + 1; else problems := problems || format('no message, taken off: queue %s', pg_temp.ht_queue(mx)); end if;
  exception when others then problems := problems || ('no message: ' || sqlerrm); end;

  -- 5. the log -----------------------------------------------------------------------------------------------------
  begin
    if not exists (select 1 from private.admin_audit a where a.id > i0 and a::text like '%Zz58t%') and (select count(*) from private.admin_audit a where a.id > i0 and a.action in ('admin_hold_put', 'admin_hold_end')) = 13 then ok := ok + 1;
    else problems := problems || format('the log: %s lines', (select count(*) from private.admin_audit a where a.id > i0 and a.action like 'admin_hold%')); end if;
  exception when others then problems := problems || ('the log: ' || sqlerrm); end;
