-- Checks for the account_closing migration (new-look 58 part 4: the app owner closes an account that is on hold).
-- It needs hold_emails, account_holds and hold_tells.
-- People: Kit is on hold, runs two businesses alone, posted and hosts an event. Ana reported Kit and was written back to; Kit
-- reported Leo. Bea becomes the other admin. Nop has a sign-in, a sign-up and no profile; Noq the same, and deleted it without
-- being on hold. Gho deleted their own account. Sta is a staff admin, Own an app owner.
--   1. who can close one, and what is refused
--   2. nothing else gets past the 30 days, and a closing that fails leaves everything as it was
--   3. closing: the email, the line in the log, and the account gone as a deletion leaves it
--   4. again: closed, and nothing more
--   5. the gate: closed, deleted, and everybody else; a fault
--   6. with no profile
--   7. every table: where Kit's name or address still is
-- declare: ana uuid; kit uuid; leo uuid; bea uuid; sta uuid; own uuid; gho uuid; nop uuid := gen_random_uuid(); noq uuid := gen_random_uuid(); biz1 uuid; biz2 uuid; brd uuid; pst uuid; ev uuid; rep uuid; rep2 uuid; j jsonb; k text; n int; m int; r record; i0 bigint; q0 int; c text[];

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  create temp table ac_who (k text primary key, id uuid, code boolean default false);
  create or replace function pg_temp.ac_claims(p_who text, out cl text) language sql as $f$
    select case when p_who = 'anon' then '{"role":"anon"}' else json_build_object('sub', w.id, 'role', 'authenticated', 'aal', case when w.code then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when w.code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text end
    from (select 1) one left join ac_who w on w.k = p_who $f$;
  create or replace function pg_temp.ac_close(p_who text, p_member uuid, p_name text, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', pg_temp.ac_claims(p_who), true);
      if p_who = 'anon' then set local role anon; else set local role authenticated; end if;
      o := public.admin_account_close(p_member, p_name);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  -- the gate, for these claims: null, or its error with its detail
  create or replace function pg_temp.ac_gate(p_claims text, out o jsonb) language plpgsql as $f$
  declare d text;
  begin
    begin
      perform set_config('request.jwt.claims', p_claims, true); perform set_config('request.path', '/profiles', true);
      if p_claims like '%"authenticated"%' then set local role authenticated; else set local role anon; end if;
      perform public.api_request_gate();
      o := 'null'::jsonb;
    exception when others then
      get stacked diagnostics d = pg_exception_detail;
      o := jsonb_build_array(sqlerrm, sqlstate, d);
    end;
    reset role; perform set_config('request.jwt.claims', '{}', true); perform set_config('request.path', '', true);
  end $f$;
  -- how someone's account stands: there, on hold, marked as closing, deleted; emails about a closed account; lines that say closed
  create or replace function pg_temp.ac_stands(p uuid, p_from bigint) returns text language sql as $f$
    select format('%s %s %s %s mail %s lines %s', case when exists (select 1 from auth.users where id = p) then 'there' else 'gone' end,
      case when private.on_hold(p) then 'held' else 'free' end,
      case when exists (select 1 from private.account_holds h where h.member = p and to_jsonb(h) ->> 'closing' is not null) then 'marked' else 'unmarked' end,
      case when exists (select 1 from public.profiles where id = p and deleted_at is not null) then 'former' else 'whole' end,
      (select count(*) from private.account_emails e where e.kind = 'account_closed' and e.address like 'zz58c.%'),
      (select count(*) from private.admin_audit a where a.id > p_from and a.action = 'admin_account_close' and a.did = 'changed' and a.thing_id = p::text)) $f$;

  ana := pg_temp.test_member('zz58c.ana', 'Zz58cana'); kit := pg_temp.test_member('zz58c.kit', 'Zz58ckit', p_business => 'Zz58c Box'); leo := pg_temp.test_member('zz58c.leo', 'Zz58cleo');
  bea := pg_temp.test_member('zz58c.bea', 'Zz58cbea'); sta := pg_temp.test_member('zz58c.sta', 'Zz58csta'); own := pg_temp.test_member('zz58c.own', 'Zz58cown'); gho := pg_temp.test_member('zz58c.gho', 'Zz58cgho');
  perform set_config('request.jwt.claims', '{}', true);
  if not exists (select 1 from public.profiles where backoffice) then   -- a database with no office account
    ev := pg_temp.test_member('zz58c.off', 'Zz58coff'); perform set_config('request.jwt.claims', '{}', true);
    update public.profiles set backoffice = true where id = ev;
  end if;
  insert into private.admins (user_id, kind) values (sta, 'staff'), (own, 'super');
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, utm, language)
  select v.f, 'Zzmember', v.e, 'Lima', true, 'I agree', '{}', 'en' from (values ('Zz58cnop', 'zz58c.nop@example.test'), ('Zz58cnoq', 'zz58c.noq@example.test')) v(f, e);
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.i, 'authenticated', 'authenticated', v.e, now(), '{}', '{}', now(), now() from (values (nop, 'zz58c.nop@example.test'), (noq, 'zz58c.noq@example.test')) v(i, e);
  select id into biz1 from public.businesses where created_by = kit;
  perform set_config('request.jwt.claims', json_build_object('sub', kit, 'role', 'authenticated')::text, true);
  insert into public.businesses (name, handle, created_by) values ('zz58c Apple', 'zz58c_apple', kit) returning id into biz2;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.boards (slug, name, created_by) values ('zz58c-board', 'Zz58c board', bea) returning id into brd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (brd, kit, 'member', 'created') on conflict do nothing;
  insert into public.board_posts (board_id, author, kind, title, body) values (brd, kit, 'discussion', 'Zz58c post', 'Words that stay') returning id into pst;
  insert into public.events (host_id, title, starts_at, timezone, visibility) values (kit, 'Zz58c gig', now() + interval '5 days', 'Pacific/Auckland', 'public') returning id into ev;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ana, kit, 'accepted', 'app', now());
  insert into private.person_reports (send_id, reporter, about, reason, note) values (gen_random_uuid(), ana, kit, 'unsafe', 'Zz58cwords') returning id into rep;
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), kit, leo, 'other') returning id into rep2;
  insert into private.person_report_replies (send_id, report, member, message, sent_by) values (gen_random_uuid(), rep, ana, 'Zz58c reply to Ana', own), (gen_random_uuid(), rep2, kit, 'Zz58c reply to Kit', own);
  delete from auth.users where id in (gho, noq);
  insert into ac_who values ('own', own, true), ('sta', sta, true), ('non', own, false), ('mia', leo, false), ('kit', kit, false), ('nop', nop, false), ('noq', noq, false), ('gho', gho, false);
  select coalesce(max(a.id), 0) into i0 from private.admin_audit a;

  -- 1. who can, and what is refused ----------------------------------------------------------------------------------
  if pg_temp.ac_close('own', kit, 'Zz58ckit Zzmember') = '{"error": "not on hold", "code": "22023"}' then ok := ok + 1; else problems := problems || ('1 not on hold: ' || pg_temp.ac_close('own', kit, 'Zz58ckit Zzmember')::text); end if;
  insert into private.account_holds (member, started_by, message, email) values (kit, own, 'Zz58c why', 'zz58c.kit@example.test'), (nop, own, null, 'zz58c.nop@example.test');
  perform private.tell_on_hold(h.id) from private.account_holds h where h.member = kit;
  for r in select * from (values
      ('a stranger', 'anon', kit, '42501', null), ('a member', 'mia', kit, 'P0001', 'admins only'), ('Kit', 'kit', kit, 'P0001', 'admins only'),
      ('a staff admin', 'sta', kit, 'P0001', 'admins only'), ('the app owner without the code', 'non', kit, 'P0001', 'admins only'),
      ('the app owner''s own account', 'own', own, '22023', 'not this account'), ('the office account', 'own', (select id from public.profiles where backoffice order by id limit 1), '22023', 'not this account'),
      ('somebody made up', 'own', gen_random_uuid(), 'P0002', 'no such member'), ('nobody', 'own', null, 'P0002', 'no such member'),
      ('someone who deleted their account', 'own', gho, 'P0002', 'no such member'), ('someone not on hold', 'own', leo, '22023', 'not on hold')) v(what, who, about, code, says) loop
    j := pg_temp.ac_close(r.who, r.about, 'Zz58ckit Zzmember');
    if j ->> 'code' = r.code and (r.says is null or j ->> 'error' = r.says) then ok := ok + 1; else problems := problems || format('1 %s: %s', r.what, j); end if;
  end loop;
  j := pg_temp.ac_close('own', kit, 'Zz58ckit Zzmember');
  if j = '{"state": "only_admin", "count": 2, "businesses": ["zz58c Apple", "Zz58c Box"]}' then ok := ok + 1; else problems := problems || ('1 the only admin of two: ' || j::text); end if;
  insert into public.business_members (business_id, profile_id, role) values (biz2, bea, 'admin'), (biz1, bea, 'team');
  j := pg_temp.ac_close('own', kit, null);
  if j = '{"state": "only_admin", "count": 1, "businesses": ["Zz58c Box"]}' then ok := ok + 1; else problems := problems || ('1 the only admin of one, before any name: ' || j::text); end if;
  update public.business_members set role = 'admin' where business_id = biz1 and profile_id = bea;
  begin   -- any capitals (hold_last_answers)
    j := pg_temp.ac_close('own', kit, 'ZZ58CKIT zzmember');
    raise exception 'ac_undo %', j ->> 'state';
  exception when others then if sqlerrm = 'ac_undo closed' then ok := ok + 1; else problems := problems || ('1 other capitals: ' || sqlerrm); end if; end;
  begin   -- a phone's curly apostrophe
    update public.profiles set last_name = 'O''Zz' where id = kit;
    j := pg_temp.ac_close('own', kit, 'Zz58ckit O’Zz');
    raise exception 'ac_undo %', j ->> 'state';
  exception when others then if sqlerrm = 'ac_undo closed' then ok := ok + 1; else problems := problems || ('1 a curly apostrophe: ' || sqlerrm); end if; end;
  begin   -- the other admin is on hold too: nobody could run them
    insert into private.account_holds (member, started_by, email) values (bea, own, 'zz58c.bea@example.test');
    j := pg_temp.ac_close('own', kit, 'Zz58ckit Zzmember');
    raise exception 'ac_undo % % %', j ->> 'state', j -> 'count', j -> 'businesses' = private.only_admin_names(kit);   -- what the report shows beforehand
  exception when others then if sqlerrm = 'ac_undo only_admin 2 t' then ok := ok + 1; else problems := problems || ('1 the other admin is on hold too: ' || sqlerrm); end if; end;
  foreach k in array array['', ' ', 'Zz58ckit', 'Zz58cana Zzmember', 'Zz58ckitZzmember', 'zz58c.kit@example.test'] loop
    j := pg_temp.ac_close('own', kit, k);
    if j = '{"error": "wrong name", "code": "22023"}' then ok := ok + 1; else problems := problems || format('1 typed %s: %s', quote_literal(k), j); end if;
  end loop;
  j := pg_temp.ac_close('own', kit, null);
  if j ->> 'error' = 'wrong name' then ok := ok + 1; else problems := problems || ('1 typed nothing: ' || j::text); end if;
  k := pg_temp.ac_stands(kit, i0);
  if k = 'there held unmarked whole mail 0 lines 0' then ok := ok + 1; else problems := problems || ('1 after every refusal: ' || k); end if;
  select count(*), count(*) filter (where a.did = 'opened' and a.args = jsonb_build_object('only_admin', case when a.args ->> 'only_admin' = '2' then 2 else 1 end)) into n, m
  from private.admin_audit a where a.id > i0 and a.action = 'admin_account_close';
  if n = 2 and m = 2 then ok := ok + 1; else problems := problems || format('1 the log after the refusals: %s lines, %s with how many', n, m); end if;

  -- 2. no other way past the 30 days ---------------------------------------------------------------------------------
  foreach k in array array['nothing', 'the setting a deletion makes', 'another transaction''s mark', 'a mark on a hold that ended'] loop
    begin
      if k = 'the setting a deletion makes' then perform set_config('fs.former_member', kit::text, true);
      elsif k = 'another transaction''s mark' then update private.account_holds set closing = '7'::xid8 where member = kit;
      elsif k = 'a mark on a hold that ended' then
        insert into private.account_holds (member, started_at, ended_at, closing) values (kit, now() - interval '3 days', now() - interval '2 days', pg_current_xact_id()); end if;
      delete from auth.users where id = kit;
      raise exception 'deleted';
    exception when others then
      if sqlstate = 'FS001' then ok := ok + 1; else problems := problems || format('2 with %s, deleting while on hold: %s', k, sqlerrm); end if; end;
  end loop;
  if not has_function_privilege('authenticated', to_regprocedure('private.account_was_closed(uuid)'), 'execute') and not has_function_privilege('anon', to_regprocedure('public.admin_account_close(uuid,text)'), 'execute')
     and not has_table_privilege('authenticated', 'private.account_holds', 'update') then ok := ok + 1; else problems := problems || '2 somebody else may run or write part of it'::text; end if;
  begin   -- a closing that fails at its end
    create function pg_temp.ac_break() returns trigger language plpgsql as $f$ begin raise exception 'zz58c broke'; end $f$;
    create trigger zz58c_break before update of handle on public.profiles for each row when (new.first_name = '') execute function pg_temp.ac_break();
    j := pg_temp.ac_close('own', kit, 'Zz58ckit Zzmember'); k := pg_temp.ac_stands(kit, i0);
    raise exception '%', case when j ->> 'error' = 'zz58c broke' and k = 'there held unmarked whole mail 0 lines 0' then 'as it was' else j::text || ' ' || k end;
  exception when others then
    if sqlerrm = 'as it was' then ok := ok + 1; else problems := problems || ('2 a closing that fails: ' || sqlerrm); end if; end;
  begin delete from auth.users where id = kit; raise exception 'deleted';
  exception when others then if sqlstate = 'FS001' then ok := ok + 1; else problems := problems || ('2 deleting after a closing that failed: ' || sqlerrm); end if; end;

  -- 3. closing -------------------------------------------------------------------------------------------------------
  q0 := (select count(*) from private.job_calls);
  j := pg_temp.ac_close('own', kit, E'  Zz58ckit   Zzmember\n');
  if j = '{"state": "closed"}' then ok := ok + 1; else problems := problems || ('3 closing: ' || j::text); end if;
  k := pg_temp.ac_stands(kit, i0);
  if k = 'gone free unmarked former mail 1 lines 1' then ok := ok + 1; else problems := problems || ('3 closed: ' || k); end if;
  select string_agg(e.address || ' ' || num_nonnulls(e.member, e.hold, e.reply, e.sent_at), ',') into k from private.account_emails e where e.address like 'zz58c.%';
  if k = 'zz58c.kit@example.test 0' and not exists (select 1 from private.account_emails where member = kit) then ok := ok + 1; else problems := problems || ('3 the email: ' || coalesce(k, 'none') || ', or an older one is left'); end if;
  select string_agg(to_jsonb(a)::text, ' ') into k from private.admin_audit a where a.id > i0 and a.action = 'admin_account_close' and a.did = 'changed';
  if k::jsonb @> jsonb_build_object('page', 'reports', 'thing', 'member', 'thing_id', kit, 'args', '{}'::jsonb, 'actor', own) and k !~* 'zz58c|zzmember' then ok := ok + 1; else problems := problems || ('3 the line: ' || coalesce(k, 'none')); end if;
  if not exists (select 1 from private.account_holds where member = kit) and not exists (select 1 from private.person_reports where about = kit)
     and not exists (select 1 from private.person_report_replies where report = rep or member = kit) and exists (select 1 from private.person_reports where id = rep2 and reporter = kit)
  then ok := ok + 1; else problems := problems || '3 the holds, the reports about Kit or their replies are left, or the one Kit sent went'::text; end if;
  if (select author = kit and body = 'Words that stay' from public.board_posts where id = pst) and (select cancelled from public.events where id = ev)
     and not exists (select 1 from public.business_members where profile_id = kit) and (select count(*) from public.business_members where business_id in (biz1, biz2) and profile_id = bea and role = 'admin') = 2
     and (select first_name = '' and last_name = '' and handle like 'gone\_%' from public.profiles where id = kit)
  then ok := ok + 1; else problems := problems || '3 not left as a deletion leaves it'::text; end if;
  if exists (select 1 from public.accounts_pictures_to_sweep() s where s = kit) then ok := ok + 1; else problems := problems || '3 the pictures are not in the next run'::text; end if;
  if private.project_url() is null or not exists (select 1 from vault.decrypted_secrets where name = 'cron_secret') then skipped := skipped || '3 the run asked for: no address or secret here'::text;
  elsif (select count(*) from private.job_calls where job = 'account-delete' and called_at = now()) >= 1 then ok := ok + 1; else problems := problems || '3 the run that takes the pictures was not asked for'::text; end if;

  -- 4. again ---------------------------------------------------------------------------------------------------------
  foreach k in array array['Zz58ckit Zzmember', 'anything', null] loop
    j := pg_temp.ac_close('own', kit, k);
    if j = '{"state": "closed", "already": true}' then ok := ok + 1; else problems := problems || ('4 again: ' || j::text); end if;
  end loop;
  k := pg_temp.ac_stands(kit, i0); select count(*) into n from private.admin_audit a where a.id > i0 and a.action = 'admin_account_close';
  if k = 'gone free unmarked former mail 1 lines 1' and n = 3 then ok := ok + 1; else problems := problems || format('4 after pressing again: %s, %s lines', k, n); end if;
  j := pg_temp.ac_close('sta', kit, 'Zz58ckit Zzmember');
  if j ->> 'error' = 'admins only' then ok := ok + 1; else problems := problems || ('4 a staff admin learns it was closed: ' || j::text); end if;

  -- 5 and 6. the gate, and someone with no profile --------------------------------------------------------------------
  if pg_temp.ac_gate(pg_temp.ac_claims('nop')) = '["account on hold", "FS001", ""]' then ok := ok + 1; else problems := problems || ('5 no profile, on hold: ' || pg_temp.ac_gate(pg_temp.ac_claims('nop'))::text); end if;
  j := pg_temp.ac_close('own', nop, 'nop');
  if j ->> 'error' = 'wrong name' then ok := ok + 1; else problems := problems || ('6 no profile, a wrong name: ' || j::text); end if;
  insert into storage.objects (bucket_id, name) values ('media', 'u/' || nop::text || '/avatar.webp');
  j := pg_temp.ac_close('own', nop, 'Zz58cnop Zzmember');
  if j = '{"state": "closed"}' and pg_temp.ac_stands(nop, i0) = 'gone free unmarked whole mail 2 lines 1' and not exists (select 1 from public.signups where email = 'zz58c.nop@example.test' or first_name = 'Zz58cnop')
  then ok := ok + 1; else problems := problems || ('6 no profile, closed by the sign-up''s name: ' || j::text || ' ' || pg_temp.ac_stands(nop, i0)); end if;
  if exists (select 1 from public.accounts_pictures_to_sweep() s where s = nop) then ok := ok + 1; else problems := problems || '6 no profile: the pictures are not in the next run'::text; end if;
  for r in select * from (values
      ('closed', pg_temp.ac_claims('kit'), '["this account was deleted", "42501", "closed"]'), ('closed, no profile', pg_temp.ac_claims('nop'), '["this account was deleted", "42501", "closed"]'),
      ('deleted by its owner', pg_temp.ac_claims('gho'), '["this account was deleted", "42501", ""]'), ('no profile, deleted by its owner', pg_temp.ac_claims('noq'), 'null'),
      ('a member', pg_temp.ac_claims('mia'), 'null'), ('a stranger', '{"role":"anon"}', 'null'), ('no claims', '', 'null'),
      ('a sign-in that isn''t an id', '{"role":"authenticated","sub":"zz"}', 'null'), ('nobody''s id', json_build_object('role', 'authenticated', 'sub', gen_random_uuid())::text, 'null')) v(what, cl, want) loop
    j := pg_temp.ac_gate(r.cl);
    if j = r.want::jsonb then ok := ok + 1; else problems := problems || format('5 the gate, %s: %s', r.what, j); end if;
  end loop;
  begin   -- the log can't be read: deleted accounts are still refused, and nobody else is
    alter table private.admin_audit rename to zz58c_away;
    raise exception '%', concat_ws(' ', pg_temp.ac_gate(pg_temp.ac_claims('kit')), pg_temp.ac_gate(pg_temp.ac_claims('gho')), pg_temp.ac_gate(pg_temp.ac_claims('mia')), pg_temp.ac_gate('{"role":"anon"}'));
  exception when others then
    if sqlerrm = '["this account was deleted", "42501", ""] ["this account was deleted", "42501", ""] null null' then ok := ok + 1; else problems := problems || ('5 a fault: ' || sqlerrm); end if; end;

  -- 7. every table, every column --------------------------------------------------------------------------------------
  -- the address: the email still to be sent, and what was agreed to at it. The name: in Ana's own contacts, as after any deletion
  k := null;
  for r in select cl.oid::regclass::text as tbl from pg_class cl join pg_namespace ns on ns.oid = cl.relnamespace
           where cl.relkind in ('r', 'p') and not cl.relispartition and ns.nspname in ('public', 'private', 'auth', 'storage', 'net', 'cron') order by 1 loop
    begin
      execute format('select count(*) from %s t where t::text ~* %L', r.tbl, 'zz58ckit|zz58c[._]kit') into n;
      if n > 0 then k := concat_ws(', ', k, r.tbl); end if;
    exception when insufficient_privilege then skipped := skipped || ('7 ' || r.tbl || ' can''t be read here'); end;
  end loop;
  if replace(k, 'public.', '') = 'email_consents, former_contacts, private.account_emails' or k = 'private.account_emails, public.email_consents, public.former_contacts' then ok := ok + 1; else problems := problems || ('7 Kit''s name or address is in: ' || coalesce(k, 'nothing')); end if;
