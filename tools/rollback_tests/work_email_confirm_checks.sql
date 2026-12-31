-- Checks for the work_email_confirm migration (ticket 51): a work email is confirmed from its inbox.
-- People (all through pg_temp.test_member): Ada (adds a work email at Bob's business; all emails off), Bob (runs
-- Zz51 Bobco, searchable), Cy and Dee (want addresses others hold or want), Eve (fills her day's limit), Fay (adds an
-- address Eve has used up), Gil (account being deleted).
-- Covered: adding (through the app's direct insert, the old door, and work_email_add) records who and when and makes
-- one message; a waiting address gives no card face, no business link, no search hit and no say over the address; a
-- member can't write the records; the link confirms only for the member who added it, once, within 7 days; a stop
-- pressed on the address becomes the member's own when they confirm, and from then on their own settings cover it;
-- one address, one member (a second member sees the same answers, gets no message, and stays waiting); the first of
-- two to click wins; limits per member and per address; the email job asks the one check and hands out a stop link;
-- changing a face's address keeps the face; removing a work email frees the address.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; dee uuid; eve uuid; fay uuid; gil uuid; bz uuid; cl_ada text; cl_bob text; cl_cy text; cl_dee text; cl_eve text; cl_fay text; cl_gil text; j jsonb; tk uuid; tk2 uuid; tk_cy uuid; rq uuid; wid uuid; wid2 uuid; card0 uuid; n int; st text; emails text[];

  perform set_config('request.jwt.claims', '{}', true);
  ada := pg_temp.test_member('zz51.ada', 'Ada');
  update public.profiles set find_by_email = true where id = ada;   -- looked up by email below
  bob := pg_temp.test_member('zz51.bob', 'Bob', p_business => 'Zz51 Bobco', p_searchable => true);
  cy := pg_temp.test_member('zz51.cy', 'Cy');
  dee := pg_temp.test_member('zz51.dee', 'Dee');
  eve := pg_temp.test_member('zz51.eve', 'Eve');
  fay := pg_temp.test_member('zz51.fay', 'Fay');
  gil := pg_temp.test_member('zz51.gil', 'Gil');
  bz := (select id from public.businesses where created_by = bob limit 1);
  update public.profiles set searchable = true where id = ada;
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_cy := json_build_object('sub', cy, 'role', 'authenticated')::text;
  cl_dee := json_build_object('sub', dee, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  cl_gil := json_build_object('sub', gil, 'role', 'authenticated')::text;
  -- Ada turns all emails off; someone had pressed a stop for Bobco on her work address before she added it
  perform set_config('request.jwt.claims', cl_ada, true);
  set local role authenticated; perform public.set_email_kind('all', false); reset role;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.guest_email_stops (email, sender_kind, sender_id) values ('zz51.ada@bobco.example.test', 'business', bz);

  -- 1. the records and the kind: closed to members and strangers, the kind registered as transactional
  begin
    if (select class from private.message_kinds where kind = 'work_email_confirm') = 'transactional'
       and (select per_address from private.work_email_limits()) = 3 and (select per_member from private.work_email_limits()) = 10
       and not has_table_privilege('authenticated', 'public.work_email_messages', 'SELECT')
       and not has_table_privilege('anon', 'public.work_email_requests', 'SELECT')
       and not exists (select 1 from (values ('authenticated'), ('anon')) r(rl), (values ('INSERT'), ('UPDATE'), ('DELETE')) o(op)
                       where has_table_privilege(r.rl, 'public.work_email_requests', o.op) or has_table_privilege(r.rl, 'public.work_email_messages', o.op))
       and not has_column_privilege('authenticated', 'public.work_emails', 'confirmed_at', 'UPDATE')
       and not has_column_privilege('authenticated', 'public.work_emails', 'confirmed_how', 'INSERT')
       and not has_function_privilege('authenticated', 'public.work_email_confirms_due(integer)', 'execute')
       and not has_function_privilege('anon', 'public.work_email_confirm(uuid)', 'execute')
       and not has_function_privilege('authenticated', 'private.work_email_send_one(uuid)', 'execute')
       and has_function_privilege('authenticated', 'public.work_email_add(text, uuid, text, integer, uuid)', 'execute')
       and not exists (select 1 from public.work_emails where confirmed_at is null or confirmed_how is null)
    then ok := ok + 1; else problems := problems || 'the records, the kind or the limits are wrong, or open to members'::text; end if;
  exception when others then problems := problems || ('records: ' || sqlerrm); end;

  -- 2. Ada adds a work email the way the app always did (a direct insert): nothing lands in work_emails; a request
  --    records her and when; one message is made for that address
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    insert into public.work_emails (profile_id, email, business_id, title, position) values (ada, 'Zz51.Ada@Bobco.example.test', bz, 'Booker', 0);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    select id into rq from public.work_email_requests where profile_id = ada and email = 'zz51.ada@bobco.example.test' and confirmed_at is null;
    if not exists (select 1 from public.work_emails where profile_id = ada)
       and rq is not null and (select created_at > now() - interval '1 minute' and business_id = bz and title = 'Booker' from public.work_email_requests where id = rq)
       and (select count(*) from public.work_email_messages where request_id = rq and not held) = 1
    then ok := ok + 1; else problems := problems || 'adding a work email: a row landed in work_emails, or no request and message'::text; end if;
    select token into tk from public.work_email_messages where request_id = rq;
  exception when others then problems := problems || ('adding: ' || sqlerrm); end;
  reset role;

  -- 3. waiting, it does nothing: no card face, no business link, no search hit, and Ada's settings don't reach it
  begin
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    j := coalesce((select jsonb_agg(m) from public.member_work(ada) m), '[]');
    n := (select count(*) from public.find_member('zz51.ada@bobco.example.test') f where f.id = ada)
       + (select count(*) from public.find_member('Zz51 Bobco') f where f.id = ada);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if jsonb_array_length(j) = 0 then ok := ok + 1; else problems := problems || 'a waiting work email shows as a business link'::text; end if;
    if n = 0 then ok := ok + 1; else problems := problems || 'a waiting work email makes her findable'::text; end if;
    if not exists (select 1 from public.cards where profile_id = ada and kind = 'work') then ok := ok + 1;
    else problems := problems || 'a waiting work email made a card face'::text; end if;
    if private.address_member('zz51.ada@bobco.example.test') is null
       and private.send_verdict(null, 'zz51.ada@bobco.example.test', 'person', bob, 'invites', 'email') = 'ok'
       and private.send_verdict(null, 'zz51.ada@bobco.example.test', 'business', bz, 'invites', 'email') = 'stopped'
       and not exists (select 1 from public.hear_from where profile_id = ada and sender_id = bz)
    then ok := ok + 1; else problems := problems || 'a waiting work email has a say over the address'::text; end if;
  exception when others then problems := problems || ('waiting does nothing: ' || sqlerrm); end;
  reset role;

  -- 4. members can't write the records or read the messages
  n := 0;
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    update public.work_email_requests set confirmed_at = now() where id = rq;
  exception when others then n := n + 1; end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    perform count(*) from public.work_email_messages;
  exception when others then n := n + 1; end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    insert into public.work_email_requests (profile_id, email) values (ada, 'zz51.sneak@example.test');
  exception when others then n := n + 1; end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    if (select count(*) from public.work_email_requests) = 1 then n := n + 1; end if;   -- she reads her own, and only hers
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if n = 4 then ok := ok + 1; else problems := problems || ('a member can write the records or read the messages (' || n || '/4)'); end if;

  -- 5. the link: Bob opening Ada's is dead and leaves it for her; a stranger can't call it; a token that never was is dead
  begin
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    j := public.work_email_confirm(tk);
    st := public.work_email_confirm(gen_random_uuid()) ->> 'status';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if j = '{"status": "dead"}'::jsonb and st = 'dead'
       and (select used_at is null from public.work_email_messages where token = tk)
       and not exists (select 1 from public.work_emails where lower(email) = 'zz51.ada@bobco.example.test')
    then ok := ok + 1; else problems := problems || ('another member''s click: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('another member''s click: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    perform public.work_email_confirm(tk);
    problems := problems || 'a stranger could open the confirm step'::text;
  exception when others then ok := ok + 1; end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 6. Ada clicks: confirmed, recorded, on her card and her page, findable, and from now on her settings and the stop
  --    pressed on the address cover it. A second click is dead.
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.work_email_confirm(tk);
    st := public.work_email_confirm(tk) ->> 'status';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    wid := (j ->> 'id')::uuid;
    if j ->> 'status' = 'confirmed' and st = 'dead'
       and (select confirmed_how = 'link' and business_id = bz and title = 'Booker' and email = 'zz51.ada@bobco.example.test' from public.work_emails where id = wid)
       and (select confirmed_at is not null and work_email_id = wid from public.work_email_requests where id = rq)
       and exists (select 1 from public.cards where profile_id = ada and kind = 'work' and work_email_id = wid and removed_at is null)
    then ok := ok + 1; else problems := problems || ('confirming: ' || coalesce(j::text, 'null') || ' then ' || coalesce(st, 'null')); end if;
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    n := (select count(*) from public.find_member('zz51.ada@bobco.example.test') f where f.id = ada);
    j := coalesce((select jsonb_agg(m) from public.member_work(ada) m), '[]');
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if n = 1 and jsonb_array_length(j) = 1 then ok := ok + 1; else problems := problems || 'a confirmed work email isn''t on her page or findable'::text; end if;
    if private.address_member('ZZ51.ada@bobco.example.test') = ada
       and private.send_verdict(null, 'zz51.ada@bobco.example.test', 'person', bob, 'invites', 'email') = 'off'
       and private.send_verdict(null, 'zz51.ada@bobco.example.test', 'business', bz, 'invites', 'app') = 'stopped'
       and exists (select 1 from public.hear_from where profile_id = ada and sender_kind = 'business' and sender_id = bz and state = 'muted')
    then ok := ok + 1; else problems := problems || 'a confirmed work email isn''t covered by her own settings and stops'::text; end if;
  exception when others then problems := problems || ('confirming: ' || sqlerrm); end;
  reset role;

  -- 7. one address, one member: Cy adds Ada's confirmed address and gets the same answer as for any address, but no
  --    message goes and it never confirms
  begin
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    j := public.work_email_add('zz51.ada@bobco.example.test');
    st := public.work_email_send((j ->> 'id')::uuid) ->> 'status';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    select token into tk_cy from public.work_email_messages where request_id = (j ->> 'id')::uuid order by created_at limit 1;
    select coalesce(array_agg(r ->> 'email'), '{}') into emails from jsonb_array_elements(public.work_email_confirms_due(50)) r where r ->> 'email' like 'zz51.%';
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    tk2 := tk_cy; st := st || ' ' || (public.work_email_confirm(tk2) ->> 'status');
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if j ->> 'status' = 'sent' and st = 'sent dead' and not ('zz51.ada@bobco.example.test' = any(emails))
       and (select count(*) from public.work_email_messages where request_id = (j ->> 'id')::uuid and held) = 2
       and (select profile_id from public.work_emails where lower(email) = 'zz51.ada@bobco.example.test') = ada
       and (select confirmed_at is null and withdrawn_at is null from public.work_email_requests where id = (j ->> 'id')::uuid)
    then ok := ok + 1; else problems := problems || ('a second member and a held address: ' || coalesce(j::text, 'null') || ' ' || coalesce(st, 'null') || ' ' || array_to_string(emails, ',')); end if;
  exception when others then problems := problems || ('one address, one member: ' || sqlerrm); end;
  reset role;

  -- 8. two waiting on one fresh address: the first to click wins, the other's link is dead and they stay waiting
  begin
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    j := public.work_email_add('zz51.shared@example.test'); reset role;
    select token into tk from public.work_email_messages where request_id = (j ->> 'id')::uuid;
    perform set_config('request.jwt.claims', cl_dee, true); set local role authenticated;
    rq := (public.work_email_add('zz51.shared@example.test') ->> 'id')::uuid; reset role;
    select token into tk2 from public.work_email_messages where request_id = rq;
    perform set_config('request.jwt.claims', cl_dee, true); set local role authenticated;
    st := public.work_email_confirm(tk2) ->> 'status'; reset role;
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    st := st || ' ' || (public.work_email_confirm(tk) ->> 'status'); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if st = 'confirmed dead' and private.address_member('zz51.shared@example.test') = dee
       and (select confirmed_at is null from public.work_email_requests where id = (j ->> 'id')::uuid)
    then ok := ok + 1; else problems := problems || ('two waiting on one address: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('two waiting: ' || sqlerrm); end;
  reset role;

  -- 9. an expired link and a withdrawn address are dead
  begin
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    j := public.work_email_add('zz51.cy@old.example.test'); reset role;
    update public.work_email_messages set expires_at = now() - interval '1 second' where request_id = (j ->> 'id')::uuid;
    select token into tk from public.work_email_messages where request_id = (j ->> 'id')::uuid;
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    st := public.work_email_confirm(tk) ->> 'status';
    j := public.work_email_add('zz51.cy@gone.example.test');
    perform public.work_email_withdraw((j ->> 'id')::uuid); reset role;
    select token into tk from public.work_email_messages where request_id = (j ->> 'id')::uuid;
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    st := st || ' ' || (public.work_email_confirm(tk) ->> 'status'); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if st = 'dead dead' then ok := ok + 1; else problems := problems || ('expired or withdrawn: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('expired or withdrawn: ' || sqlerrm); end;
  reset role;

  -- 10. limits: 3 a day to one address from a member, 10 a day from a member; another member's sends use up the
  --     address quietly (Fay's screen says sent, nothing goes)
  begin
    perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
    rq := (public.work_email_add('zz51.eve@a.example.test') ->> 'id')::uuid;
    emails := array[public.work_email_send(rq) ->> 'status', public.work_email_send(rq) ->> 'status', public.work_email_send(rq) ->> 'status'];
    for n in 1..7 loop perform public.work_email_add('zz51.eve' || n || '@b.example.test'); end loop;
    emails := emails || (public.work_email_add('zz51.eve8@b.example.test') ->> 'status');
    reset role;
    perform set_config('request.jwt.claims', cl_fay, true); set local role authenticated;
    j := public.work_email_add('zz51.eve@a.example.test'); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if emails = array['sent', 'sent', 'limit', 'limit'] and j ->> 'status' = 'sent'
       and (select count(*) from public.work_email_messages m join public.work_email_requests r on r.id = m.request_id where r.profile_id = eve) = 10
       and (select bool_and(held) from public.work_email_messages where request_id = (j ->> 'id')::uuid)
    then ok := ok + 1; else problems := problems || ('limits: ' || array_to_string(emails, ',') || ' ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('limits: ' || sqlerrm); end;
  reset role;

  -- 11. the email job: asks the one check (nothing to a complained address or for an account being deleted), hands
  --     out the address's stop link; sent and retry report back
  begin
    insert into public.email_blocks (email, reason) values ('zz51.blocked@example.test', 'complained');
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    perform public.work_email_add('zz51.blocked@example.test');
    perform public.work_email_add('zz51.bob@bobco.example.test'); reset role;
    perform set_config('request.jwt.claims', cl_gil, true); set local role authenticated;
    perform public.work_email_add('zz51.gil@work.example.test');
    perform public.set_account_deleting(true); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    j := '[]'::jsonb;
    select coalesce(jsonb_agg(r), '[]') into j from jsonb_array_elements(public.work_email_confirms_due(50)) r where r ->> 'email' like 'zz51.%';
    select coalesce(array_agg(r ->> 'email' order by r ->> 'email'), '{}') into emails from jsonb_array_elements(j) r;
    if 'zz51.bob@bobco.example.test' = any(emails) and not ('zz51.blocked@example.test' = any(emails))
       and not ('zz51.gil@work.example.test' = any(emails))
       and not exists (select 1 from jsonb_array_elements(j) r where r ->> 'token' is null or r ->> 'stop_all_token' is null or r ->> 'locale' is null)
       and exists (select 1 from public.guest_email_links g join jsonb_array_elements(j) r on (r ->> 'stop_all_token')::uuid = g.token
                   where g.sender_kind = 'all' and g.email = 'zz51.bob@bobco.example.test')
    then ok := ok + 1; else problems := problems || ('the email job: ' || array_to_string(emails, ', ')); end if;
    tk := (select (r ->> 'token')::uuid from jsonb_array_elements(j) r where r ->> 'email' = 'zz51.bob@bobco.example.test' limit 1);
    perform public.work_email_confirm_retry(tk);
    -- since emails_retried_jobs_kept a failed send waits (1 minute after the first): that wait is over here
    if to_regclass('private.email_tries') is not null then
      execute 'update private.email_tries set next_try_at = now() where kind = $1 and ref = private.email_ref($1, $2)'
        using 'work_confirm', jsonb_build_object('p_token', tk);
    end if;
    n := (select count(*) from jsonb_array_elements(public.work_email_confirms_due(50)) r where (r ->> 'token')::uuid = tk);
    perform public.work_email_confirm_sent(tk, 're_zz51');
    if n = 1 and (select resend_id = 're_zz51' and sent_at is not null from public.work_email_messages where token = tk)
    then ok := ok + 1; else problems := problems || 'the email job''s retry or sent mark'::text; end if;
  exception when others then problems := problems || ('the email job: ' || sqlerrm); end;
  reset role;

  -- 12. changing a face's address (the app's direct update): the face keeps its old address until the new one is
  --     confirmed, then the same face (and card) carries the new one; the old address is free again
  begin
    select id into card0 from public.cards where work_email_id = wid;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    update public.work_emails set email = 'zz51.ada@newco.example.test', title = 'Owner' where id = wid;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    select r.id into rq from public.work_email_requests r where r.profile_id = ada and r.email = 'zz51.ada@newco.example.test';
    st := (select email || ' ' || title from public.work_emails where id = wid);
    select token into tk from public.work_email_messages where request_id = rq;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.work_email_confirm(tk); reset role; perform set_config('request.jwt.claims', '{}', true);
    if st = 'zz51.ada@bobco.example.test Owner' and (select replaces from public.work_email_requests where id = rq) = wid
       and (j ->> 'id')::uuid = wid and (select email from public.work_emails where id = wid) = 'zz51.ada@newco.example.test'
       and (select id from public.cards where work_email_id = wid) = card0
       and private.address_member('zz51.ada@bobco.example.test') is null
    then ok := ok + 1; else problems := problems || ('changing a face''s address: ' || coalesce(st, 'null') || ' ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('changing an address: ' || sqlerrm); end;
  reset role;

  -- 13. removing a confirmed work email frees the address: Dee removes the shared one, and Cy's next message goes
  begin
    perform set_config('request.jwt.claims', cl_dee, true); set local role authenticated;
    delete from public.work_emails where profile_id = dee; reset role;
    rq := (select id from public.work_email_requests where profile_id = cy and email = 'zz51.shared@example.test');
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    st := public.work_email_send(rq) ->> 'status'; reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if st = 'sent' and exists (select 1 from public.work_email_messages where request_id = rq and not held and used_at is null)
       and private.address_member('zz51.shared@example.test') is null
    then ok := ok + 1; else problems := problems || ('removing frees the address: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('removing: ' || sqlerrm); end;
  reset role;

-- migration again

  -- 14. run twice: nothing kept changed, nothing re-recorded as the migration's
  begin
    if (select confirmed_how from public.work_emails where id = wid) = 'link'
       and (select count(*) from private.message_kinds where kind = 'work_email_confirm') = 1
       and exists (select 1 from pg_trigger where tgname = 'work_email_door' and tgrelid = 'public.work_emails'::regclass)
    then ok := ok + 1; else problems := problems || 'running the migration again changed a confirmed work email'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;
