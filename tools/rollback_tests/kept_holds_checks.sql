-- Checks for the kept_holds migration (new-look 58 part 4: a hold that stays with an email after its account is deleted).
-- People: Kit is on hold and deletes the account. Ana and Bob reported Kit. Zed is a member of long standing. Nop has a
-- sign-in and no profile. Sta is a staff admin, Own the app owner. Whoever joins with Kit's email is the new one.
--   1. switched off: nothing is kept, no email is matched, and every answer is as it was
--   2. switched on: what is kept, and that it is nothing else
--   3. in Reports   4. joining again   5. deleting the new account   6. taking it off   7. ending at its date
--   8. another length   9. Ana deletes her account   10. a fault at each step   11. two holds on one email   12. who is matched, kept, let in
-- Each part is undone before the next. Every check catches its own error, so without the migration it lists what fails.
-- declare: kit uuid; ana uuid; bob uuid; zed uuid; sta uuid; own uuid; nop uuid; nw uuid; nw2 uuid; kp uuid; kp2 uuid; jn uuid; rep uuid; j jsonb; w0 jsonb; k text; st text; n int; r record; c text[]; i0 bigint; t0 timestamptz;

  perform set_config('request.jwt.claims', '{}', true);
  create temp table kh_who (k text primary key, id uuid, extra text);
  create or replace function pg_temp.kh_claims(p_who text, out cl text) language sql as $f$
    select case when p_who = 'anon' then '{"role":"anon"}' else json_build_object('sub', w.id, 'role', 'authenticated', 'email', (select u.email from auth.users u where u.id = w.id),
      'aal', case when w.extra = 'code' then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when w.extra = 'code' then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text end
    from (select 1) one left join kh_who w on w.k = p_who $f$;
  create or replace function pg_temp.kh_fill(p text, out q text) language plpgsql as $f$
  declare w record;
  begin
    q := p;
    for w in select * from kh_who order by length(k) desc loop q := replace(q, '$' || w.k, quote_literal(w.id) || '::uuid'); end loop;
  end $f$;
  -- one call as the app makes it (or as the owner of the database): its answer, or its error and code
  create or replace function pg_temp.kh_call(p_who text, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      if p_who <> 'db' then perform set_config('request.jwt.claims', pg_temp.kh_claims(p_who), true); end if;
      p_sql := pg_temp.kh_fill(p_sql);
      if p_who = 'anon' then set local role anon; elsif p_who <> 'db' then set local role authenticated; end if;
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  -- a list of checks: name, who asks, the call, and what has to be true of its answer, j
  create or replace function pg_temp.kh_list(p_part text, p_list text[], out good int, out bad text[]) language plpgsql as $f$
  declare c text[]; a jsonb; yes boolean;
  begin
    good := 0; bad := '{}';
    foreach c slice 1 in array p_list loop
      a := pg_temp.kh_call(c[2], c[3]);
      begin execute 'select coalesce((select ' || pg_temp.kh_fill(c[4]) || ' from (select $1 as j) x), false)' into yes using a;
      exception when others then yes := false; a := jsonb_build_object('asked', sqlerrm, 'got', a); end;
      if yes then good := good + 1; else bad := bad || format('%s, %s: %s', p_part, c[1], left(a::text, 300)); end if;
    end loop;
  end $f$;
  create or replace function pg_temp.kh_is(p_k text, p_id uuid) returns void language sql as $f$
    insert into kh_who (k, id) values (p_k, p_id) on conflict (k) do update set id = excluded.id $f$;
  -- the join form, then a sign-in made but not confirmed yet
  create or replace function pg_temp.kh_signs_up(p_email text, p_first text, out who uuid) language plpgsql as $f$
  begin
    who := gen_random_uuid();
    insert into public.signups (first_name, last_name, email, city, consent, consent_text, utm, language) values (p_first, 'Zzagain', p_email, 'Lima', true, 'I agree', '{}', 'en');
    insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', who, 'authenticated', 'authenticated', p_email, '{}', '{}', now(), now());
  end $f$;
  create or replace function pg_temp.kh_confirms(p_who uuid) returns void language sql as $f$ update auth.users set email_confirmed_at = now(), last_sign_in_at = now() where id = p_who $f$;
  -- the 30 days go by, and the account is deleted
  create or replace function pg_temp.kh_goes(p_who uuid) returns void language plpgsql as $f$
  begin
    update public.profiles set deleting_at = now() - interval '31 days' where id = p_who;
    if not found then insert into private.account_deletes_asked (member, asked_at) values (p_who, now() - interval '31 days') on conflict (member) do update set asked_at = excluded.asked_at; end if;
    if not exists (select 1 from public.accounts_due_for_delete() d where d = p_who) then raise exception 'not due'; end if;
    delete from auth.users where id = p_who;
  end $f$;
  -- everything kept, as text
  create or replace function pg_temp.kh_kept(out o text) language plpgsql as $f$
  begin
    execute 'select coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object(''reports'', (select jsonb_agg(to_jsonb(y) order by y.sent_at, y.id) from private.kept_hold_reports y where y.kept = x.id)) order by x.ends_at, x.id), ''[]'')::text
      from private.kept_holds x where x.email like ''zz58k%''' into o;
  end $f$;
  -- the emails asked for about someone's holds, and what the emails job would take now for an address
  create or replace function pg_temp.kh_mail(p_who uuid) returns text language sql as $f$
    select coalesce(string_agg(e.kind, ',' order by e.made_at), '-') from private.account_emails e where e.member = p_who $f$;
  create or replace function pg_temp.kh_due(p_email text) returns text language sql as $f$
    select coalesce(string_agg(e ->> 'kind', ','), '-') from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = p_email $f$;
  -- their row in Reports once they have asked for the account to be deleted; undone again
  create or replace function pg_temp.kh_asks(p_who uuid, p_open uuid, out o jsonb) language plpgsql as $f$
  begin
    begin
      update public.profiles set deleting_at = now() where id = p_who;
      if not found then insert into private.account_deletes_asked (member, asked_at) values (p_who, now()); end if;
      raise exception using errcode = 'P0098', message = pg_temp.kh_call('own', format('public.admin_report_open(%L)', p_open))::text;
    exception when sqlstate 'P0098' then o := sqlerrm::jsonb; end;
  end $f$;
  -- a table put out of reach, or a function that breaks: the whole step has to fail, or not to mind
  create or replace function pg_temp.kh_breaks(p_what text) returns void language plpgsql as $f$
  begin
    if p_what like '%.%' then execute format('alter table %s rename to zz58k_away', p_what); end if;
  end $f$;

  kit := pg_temp.test_member('zz58k.kit', 'Zz58kkit', 'Zz58klast', p_work_email => true);
  ana := pg_temp.test_member('zz58k.ana', 'Zz58kana');
  bob := pg_temp.test_member('zz58k.bob', 'Zz58kbob');
  zed := pg_temp.test_member('zz58k.zed', 'Zz58kzed');
  sta := pg_temp.test_member('zz58k.sta', 'Zz58ksta');
  own := pg_temp.test_member('zz58k.own', 'Zz58kown');
  insert into private.admins (user_id, kind) values (sta, 'staff'), (own, 'super');
  nop := pg_temp.kh_signs_up('zz58k.nop@example.test', 'Zz58knop'); perform pg_temp.kh_confirms(nop);
  insert into kh_who values ('sta', sta, 'code'), ('own', own, 'code');
  insert into private.email_reporting (fn, since) values ('emails', now()) on conflict do nothing;
  insert into private.person_reports (send_id, reporter, about, reason, note, sent_at) values (gen_random_uuid(), ana, kit, 'unsafe', 'Zz58kwords two rude replies', now() - interval '2 days') returning id into rep;
  insert into private.person_reports (send_id, reporter, about, reason, sent_at) values (gen_random_uuid(), bob, kit, 'other', now() - interval '1 day');
  insert into private.person_reports (send_id, reporter, about, reason, note) values (gen_random_uuid(), kit, bob, 'other', 'Zz58kfrom Kit');
  insert into kh_who (k, id) values ('kit', kit), ('ana', ana), ('bob', bob), ('zed', zed), ('nop', nop), ('rep', rep), ('made', '00000000-0000-4000-8000-000000000058');
  w0 := pg_temp.kh_call('own', 'public.admin_reports_page(''all'')') -> 'counts';
  select coalesce(max(id), 0) into i0 from private.admin_audit;
  j := pg_temp.kh_call('own', 'public.admin_hold_put($kit, $rep, ''Zz58kwhy write back'')');
  j := pg_temp.kh_call('own', 'public.admin_hold_put($nop, null, null)');

  -- 1. switched off --------------------------------------------------------------------------------------------------------
  begin update private.kept_hold_settings set is_on = false, months = 12 where id; exception when others then null; end;   -- whatever this database has it at
  for r in select * from pg_temp.kh_list('1 off', array[
    ['made off, and 12 months', 'db', '(select jsonb_object_agg(c.column_name, c.column_default) from information_schema.columns c where c.table_schema = ''private'' and c.table_name = ''kept_hold_settings'')', 'j = ''{"id": "true", "is_on": "false", "months": "12"}'''],
    ['one row', 'db', '(select count(*) from private.kept_hold_settings)', 'j = ''1'''],
    ['my_hold', 'kit', 'public.my_hold()', 'j = ''{"on_hold": true, "deleting_at": null, "until": null, "kept_months": null}'''],
    ['my_hold, not on hold', 'ana', 'public.my_hold()', 'j = ''{"on_hold": false, "deleting_at": null, "until": null, "kept_months": null}'''],
    ['a report''s row', 'own', 'public.admin_reports_page(''hold'')', '(select x ->> ''kind'' = ''report'' and x ->> ''about'' = ''Zz58kkit Zz58klast'' and x ->> ''status'' = ''open'' from jsonb_array_elements(j -> ''rows'') x where x ->> ''id'' = $rep::text)'],
    ['a report opened', 'own', 'public.admin_report_open($rep)', 'j ->> ''kind'' = ''report'' and j -> ''hold_until'' = ''null'' and j ->> ''hold_since'' is not null and j ->> ''from'' = ''Zz58kana Zzmember'' and not j ? ''why''
      and j -> ''kept_months'' = ''null'' and j -> ''deleting_at'' = ''null'' and j ->> ''hold_email'' = ''waiting'' and j -> ''replies'' = ''[]'' and j ? ''can_reply'''],
    ['the same, once they are deleting: no months', 'db', 'pg_temp.kh_asks($kit, $rep)', 'j -> ''deleting_at'' <> ''null'' and j -> ''kept_months'' = ''null''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  begin
    perform pg_temp.kh_goes(kit); perform pg_temp.kh_goes(nop);
    nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_confirms(nw); perform pg_temp.kh_is('new', nw);
    j := jsonb_build_array(pg_temp.kh_kept(), pg_temp.kh_call('new', 'public.my_hold() -> ''on_hold'''), (select count(*) from private.account_holds where member in (kit, nop, nw)),
      pg_temp.kh_call('own', 'public.admin_reports_page(''all'')') -> 'counts' ->> 'hold', pg_temp.kh_call('own', 'public.admin_reports_page(''hold'') -> ''rows''')::text ~ 'zz58k');
    raise exception using errcode = 'P0099', message = j::text;
  exception when sqlstate 'P0099' then
    if sqlerrm::jsonb = jsonb_build_array('[]', false, 0, (w0 ->> 'hold'), false) then ok := ok + 1; else problems := problems || ('1 off, deleted and joined again: ' || sqlerrm); end if;
  when others then problems := problems || ('1 off, deleted and joined again: ' || sqlerrm); end;

  -- off, and closed by the app owner; one deleted, one closed with no profile. Compared with the database as it is: no row
  -- in any store of this file, no job record, and nothing in Reports
  begin
    j := pg_temp.kh_call('own', 'public.admin_account_close($kit, ''Zz58kkit Zz58klast'')'); st := j ->> 'state';
    j := pg_temp.kh_call('own', 'public.admin_account_close($nop, ''Zz58knop Zzagain'')'); st := concat_ws(' ', st, j ->> 'state');
    delete from private.job_latest where job = 'kept-holds-end';
    n := private.kept_holds_end();
    nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_confirms(nw); perform pg_temp.kh_is('new', nw);
    j := pg_temp.kh_call('own', 'public.admin_reports_page(''all'', p_limit => 200)');
    raise exception using errcode = 'P0099', message = jsonb_build_array(st, (select count(*) from private.kept_holds), (select count(*) from private.kept_hold_reports), (select count(*) from private.account_holds where member in (kit, nop, nw)),
      (select count(*) from private.job_latest where job = 'kept-holds-end'), (select count(*) from private.person_reports where about = kit), private.on_hold(nw), j::text ~ 'zz58k|"kept"|"joined"')::text;
  exception when sqlstate 'P0099' then if sqlerrm::jsonb = '["closed closed", 0, 0, 0, 0, 0, false, false]' then ok := ok + 1; else problems := problems || ('1 off, closed: ' || sqlerrm); end if;
  when others then problems := problems || ('1 off, closed: ' || sqlerrm); end;
  -- what the holds before this one put in the same functions is still there
  begin
    j := pg_temp.kh_call('own', 'public.admin_report_open($rep)');
    if (j ->> 'reporters')::int = 2 and j -> 'only_admin' = '[]' then ok := ok + 1; else problems := problems || ('1 the report lost a key: ' || left(j::text, 300)); end if;
    update private.account_holds set told_on = 'not_sent' where member = kit;
    raise exception using errcode = 'P0099', message = concat_ws(' ', pg_temp.kh_call('kit', 'public.my_hold()') ->> 'email_failed', pg_temp.kh_call('own', 'public.admin_hold_put($kit, null, null)') ->> 'email');
  exception when sqlstate 'P0099' then if sqlerrm = 'true not_sent' then ok := ok + 1; else problems := problems || ('1 an email that couldn''t be sent: ' || sqlerrm); end if;
  when others then problems := problems || ('1 an email that couldn''t be sent: ' || sqlerrm); end;

  -- on, and the migration run again changes neither the switch nor the length --------------------------------------------------
  begin update private.kept_hold_settings set is_on = true, months = 7 where id; exception when others then problems := problems || ('switched on: ' || sqlerrm); end;
-- migration again
  begin
    if (select is_on and months = 7 from private.kept_hold_settings) then ok := ok + 1; else problems := problems || 'the migration run again moved the switch or the length'::text; end if;
    update private.kept_hold_settings set months = 12 where id;
  exception when others then problems := problems || ('the settings: ' || sqlerrm); end;
  for r in select * from pg_temp.kh_list('on', array[
    ['my_hold says the months', 'kit', 'public.my_hold()', 'j = ''{"on_hold": true, "deleting_at": null, "until": null, "kept_months": 12}'''],
    ['and the report, once they are deleting', 'db', 'pg_temp.kh_asks($kit, $rep)', 'j -> ''deleting_at'' <> ''null'' and j -> ''kept_months'' = ''12'''],
    ['not before that', 'own', 'public.admin_report_open($rep)', 'j -> ''kept_months'' = ''null'''],
    ['to nobody off hold', 'ana', 'public.my_hold()', 'j = ''{"on_hold": false, "deleting_at": null, "until": null, "kept_months": null}''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  begin   -- closed by the app owner: kept as when it's deleted
    j := pg_temp.kh_call('own', 'public.admin_account_close($kit, ''Zz58kkit Zz58klast'')'); k := pg_temp.kh_kept();
    raise exception using errcode = 'P0099', message = concat_ws(' ', j ->> 'state', k::jsonb #>> '{0,email}', k::jsonb #>> '{0,why}', jsonb_array_length(k::jsonb #> '{0,reports}'), (k::jsonb #>> '{0,ends_at}')::timestamptz = now() + interval '12 months');
  exception when sqlstate 'P0099' then if sqlerrm = 'closed zz58k.kit@example.test Zz58kwhy write back 2 t' then ok := ok + 1; else problems := problems || ('closed, and kept: ' || sqlerrm); end if;
  when others then problems := problems || ('closed, and kept: ' || sqlerrm); end;

  -- 2 to 9, each from the same start: Kit is deleted and the hold is kept --------------------------------------------------------
  begin
    t0 := (select started_at from private.account_holds where member = kit);
    perform pg_temp.kh_goes(kit);
    k := pg_temp.kh_kept(); j := k::jsonb -> 0; kp := (j ->> 'id')::uuid; perform pg_temp.kh_is('kept', kp);
    -- 2. what is kept
    if jsonb_array_length(k::jsonb) = 1 and j - 'reports' = jsonb_build_object('id', kp, 'email', 'zz58k.kit@example.test', 'started_at', t0, 'why', 'Zz58kwhy write back', 'deleted_at', now(), 'ends_at', now() + interval '12 months')
    then ok := ok + 1; else problems := problems || ('2 kept: ' || k); end if;
    if jsonb_array_length(j -> 'reports') = 2 and (j #> '{reports,0}') - 'id' = jsonb_build_object('kept', kp, 'reporter', ana, 'reason', 'unsafe', 'note', 'Zz58kwords two rude replies', 'sent_at', now() - interval '2 days')
      and (j #> '{reports,1}') - 'id' = jsonb_build_object('kept', kp, 'reporter', bob, 'reason', 'other', 'note', null, 'sent_at', now() - interval '1 day') then ok := ok + 1; else problems := problems || ('2 the reports: ' || k); end if;
    if position(kit::text in k) = 0 and k !~ 'Zz58k(kit|last|ana|bob|from)' and position(rep::text in k) = 0 then ok := ok + 1; else problems := problems || ('2 something else is kept: ' || k); end if;
    if not exists (select 1 from private.account_holds where member = kit) and not exists (select 1 from private.person_reports where about = kit) and exists (select 1 from public.profiles where id = kit and deleted_at is not null)
    then ok := ok + 1; else problems := problems || '2 the account isn''t a former member, or its holds or reports are still there'::text; end if;
    begin   -- closing the new account: nothing new is kept, and no date moves
      nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_confirms(nw); perform pg_temp.kh_is('new', nw);
      j := pg_temp.kh_call('own', 'public.admin_account_close($new, ''Zz58knew Zzagain'')');
      raise exception using errcode = 'P0099', message = concat_ws(' ', j ->> 'state', pg_temp.kh_kept() = k, exists (select 1 from auth.users where id = nw));
    exception when sqlstate 'P0099' then if sqlerrm = 'closed t f' then ok := ok + 1; else problems := problems || ('2 closing the new account: ' || sqlerrm); end if;
    when others then problems := problems || ('2 closing the new account: ' || sqlerrm); end;
    -- 3. in Reports
    for r in select * from pg_temp.kh_list('3 reports', array[
      ['on hold', 'own', 'public.admin_reports_page(''hold'')', '(select x = jsonb_build_object(''kind'', ''kept'', ''id'', $kept, ''about'', ''zz58k.kit@example.test'', ''reason'', null, ''from'', '''', ''sent_at'', now(), ''status'', null, ''new'', false, ''on_hold'', true, ''hold_message'', null) from jsonb_array_elements(j -> ''rows'') x where x ->> ''id'' = $kept::text)
        and j -> ''total'' = j #> ''{counts,hold}'''],
      ['all', 'own', 'public.admin_reports_page(''all'', p_limit => 200)', 'position($kept::text in j::text) > 0 and j -> ''total'' = j #> ''{counts,all}'' and jsonb_array_length(j -> ''rows'') = least(200, (j ->> ''total'')::int)'],
      ['neither open nor done', 'own', 'public.admin_reports_page(''open'')::text || public.admin_reports_page(''done'')::text', 'position($kept::text in j::text) = 0'],
      ['the count in the menu', 'own', 'public.admin_reports_page(''all'') #> ''{counts,open}'' = to_jsonb(public.admin_reports_open_count())', 'j = ''true'''],
      ['every sort', 'own', '(select jsonb_agg(position($kept::text in public.admin_reports_page(''all'', s, d, 200)::text) > 0) from unnest(array[''about'', ''reason'', ''from'', ''sent_at'', ''status'']) s, unnest(array[''asc'', ''desc'']) d)', 'j::text !~ ''false'' and jsonb_array_length(j) = 10'],
      ['opened', 'own', 'public.admin_report_open($kept)', 'j = jsonb_build_object(''kind'', ''kept'', ''id'', $kept, ''about'', ''zz58k.kit@example.test'', ''email'', ''zz58k.kit@example.test'', ''about_first'', null, ''about_id'', null, ''avatar_path'', null, ''reason'', null, ''from'', '''', ''sent_at'', now(),
        ''status'', null, ''new'', false, ''hold_since'', j -> ''hold_since'', ''hold_until'', now() + interval ''12 months'', ''kept_months'', null, ''deleting_at'', null, ''deleted_at'', now(), ''why'', ''Zz58kwhy write back'', ''reports'', jsonb_build_array(
        jsonb_build_object(''reason'', ''other'', ''note'', null, ''from'', ''Zz58kbob Zzmember'', ''from_id'', $bob, ''sent_at'', now() - interval ''1 day''), jsonb_build_object(''reason'', ''unsafe'', ''note'', ''Zz58kwords two rude replies'', ''from'', ''Zz58kana Zzmember'', ''from_id'', $ana, ''sent_at'', now() - interval ''2 days'')), ''joined'', ''[]''::jsonb)'],
      ['a kept hold can''t be marked done', 'own', 'public.admin_report_done($kept)', 'j ->> ''error'' = ''no such report'''],
      ['a staff admin, the list', 'sta', 'public.admin_reports_page(''hold'')', 'j ->> ''error'' = ''admins only'''],
      ['a staff admin opens it', 'sta', 'public.admin_report_open($kept)', 'j ->> ''error'' = ''admins only'''],
      ['a staff admin takes it off', 'sta', 'public.admin_kept_hold_end($kept)', 'j ->> ''error'' = ''admins only'''],
      ['a member opens it', 'ana', 'public.admin_report_open($kept)', 'j ->> ''error'' = ''admins only'''],
      ['a member takes it off', 'ana', 'public.admin_kept_hold_end($kept)', 'j ->> ''error'' = ''admins only'''],
      ['a stranger takes it off', 'anon', 'public.admin_kept_hold_end($kept)', 'j ->> ''code'' = ''42501'''],
      ['a member reads the store', 'ana', '(select count(*) from private.kept_holds)', 'j ->> ''code'' = ''42501'''],
      ['it is still there', 'db', '(select count(*) from private.kept_holds where id = $kept)', 'j = ''1''']]) loop
      ok := ok + r.good; problems := problems || r.bad;
    end loop;

    -- 4. joining again
    begin
      n := (select count(*) from private.admin_audit);
      nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_is('new', nw);
      if not private.on_hold(nw) then ok := ok + 1; else problems := problems || '4 on hold before the email is confirmed'::text; end if;
      perform pg_temp.kh_confirms(nw);
      select h.id into jn from private.account_holds h where h.member = nw; perform pg_temp.kh_is('join', jn);
      select to_jsonb(h) into j from private.account_holds h where h.member = nw;
      if j - 'id' - 'started_at' = jsonb_build_object('member', nw, 'started_by', null, 'message', null, 'report', null, 'email', 'zz58k.kit@example.test', 'ended_at', null, 'ended_by', null, 'kept', kp, 'until', now() + interval '12 months', 'first_opened_at', null, 'done_at', null, 'told_on', null, 'told_off', null, 'closing', null)
        and n = (select count(*) from private.admin_audit) and (select email_confirmed_at is not null from auth.users where id = nw) then ok := ok + 1; else problems := problems || format('4 the new hold: %s', j); end if;
      for r in select * from pg_temp.kh_list('4 joined', array[
        ['my_hold', 'new', 'public.my_hold()', 'j = jsonb_build_object(''on_hold'', true, ''deleting_at'', null, ''until'', now() + interval ''12 months'', ''kept_months'', null)'],
        ['the kept row''s place is taken', 'own', 'public.admin_reports_page(''hold'')', 'position($kept::text in j::text) = 0 and position(''example.test'' in j::text) = 0 and (select x = jsonb_build_object(''kind'', ''joined'', ''id'', $join, ''about'', ''Zz58knew Zzagain'', ''reason'', null, ''from'', '''', ''sent_at'', x -> ''sent_at'', ''status'', ''open'', ''new'', true, ''on_hold'', true, ''hold_message'', null) from jsonb_array_elements(j -> ''rows'') x where x ->> ''id'' = $join::text)'],
        ['open too', 'own', 'public.admin_reports_page(''open'')', 'position($join::text in j::text) > 0 and j -> ''total'' = j #> ''{counts,open}'''],
        ['the count in the menu', 'own', 'public.admin_reports_page(''all'') #> ''{counts,open}'' = to_jsonb(public.admin_reports_open_count())', 'j = ''true'''],
        ['opened', 'own', 'public.admin_report_open($join)', 'j ->> ''kind'' = ''joined'' and j ->> ''email'' = ''zz58k.kit@example.test'' and j ->> ''about'' = ''Zz58knew Zzagain'' and j ->> ''about_first'' = ''Zz58knew'' and (j ->> ''about_id'')::uuid = $new and j ->> ''status'' = ''open''
          and (j ->> ''hold_until'')::timestamptz = now() + interval ''12 months'' and j ->> ''why'' = ''Zz58kwhy write back'' and jsonb_array_length(j -> ''reports'') = 2 and j #>> ''{reports,1,from}'' = ''Zz58kana Zzmember'''],
        ['no longer new', 'own', 'public.admin_reports_page(''hold'')', '(select not (x ->> ''new'')::boolean from jsonb_array_elements(j -> ''rows'') x where x ->> ''id'' = $join::text)'],
        ['the kept one opened', 'own', 'public.admin_report_open($kept)', 'j ->> ''kind'' = ''kept'' and j -> ''joined'' = ''["Zz58knew Zzagain"]'''],
        ['marked done', 'own', 'public.admin_report_done($join)', 'j = ''{"state": "done"}'''],
        ['again', 'own', 'public.admin_report_done($join)', 'j = ''{"state": "done"}'''],
        ['under done, still on hold', 'own', 'public.admin_reports_page(''done'')', '(select x ->> ''status'' = ''done'' and (x ->> ''on_hold'')::boolean from jsonb_array_elements(j -> ''rows'') x where x ->> ''id'' = $join::text)'],
        ['on hold after Done', 'new', 'public.my_hold() -> ''on_hold''', 'j = ''true'''],
        ['the count in the menu, after Done', 'own', 'public.admin_reports_page(''all'') #> ''{counts,open}'' = to_jsonb(public.admin_reports_open_count())', 'j = ''true'''],
        ['put on hold again: nothing changes, and it says so', 'own', 'public.admin_hold_put($new, null, ''Zz58kother'')', 'j = ''{"state": "on_hold", "already": true}'''],
        ['no email when it starts, nor then', 'db', 'pg_temp.kh_mail($new)', 'j = ''"-"'''],
        ['deleting it: the day in the report, and no months, since nothing new would be kept', 'db', '(select pg_temp.kh_asks($new, $join))', 'j -> ''deleting_at'' <> ''null'' and j -> ''kept_months'' = ''null'' and j ->> ''kind'' = ''joined'''],
        ['still the kept one', 'db', '(select jsonb_agg(h.kept) from private.account_holds h where h.member = $new and h.message is null)', 'j = jsonb_build_array($kept)'],
        ['not let in, and told nothing by Join requests', 'sta', 'public.admin_signups_page(''all'')', 'j::text !~* ''hold''']]) loop
        ok := ok + r.good; problems := problems || r.bad;
      end loop;
      -- let in, with a profile: its own name
      begin
        insert into public.profiles (id, handle, first_name, last_name, city, locale) values (nw, 'zz58knew', 'Zz58kprof', 'Zzname', 'Lima', 'en');
        j := pg_temp.kh_call('own', 'public.admin_report_open($join)');
        raise exception using errcode = 'P0099', message = concat_ws('|', j ->> 'about', j ->> 'about_first', private.on_hold(nw), private.send_verdict(null, 'zz58k.kit@example.test', 'person', ana, 'invites', 'email'));
      exception when sqlstate 'P0099' then
        if sqlerrm = 'Zz58kprof Zzname|Zz58kprof|t|on_hold' then ok := ok + 1; else problems := problems || ('4 with a profile: ' || sqlerrm); end if;
      when others then problems := problems || ('4 with a profile: ' || sqlerrm); end;
      -- 5. deleting the new account: the 30-day way, nothing new, no date moved, and the kept one is there for the next
      begin
        begin delete from auth.users where id = nw; problems := problems || '5 deleted at once, on hold'::text;
        exception when sqlstate 'FS001' then ok := ok + 1; end;
        perform pg_temp.kh_goes(nw);
        if pg_temp.kh_kept() = k and not exists (select 1 from public.signups where email = 'zz58k.kit@example.test') then ok := ok + 1; else problems := problems || ('5 not as it was: ' || pg_temp.kh_kept()); end if;
        j := pg_temp.kh_call('own', 'public.admin_reports_page(''hold'')');
        if position(kp::text in j::text) > 0 and position(jn::text in j::text) = 0 then ok := ok + 1; else problems := problems || '5 the kept row isn''t back in Reports'::text; end if;
        nw2 := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58kthird'); perform pg_temp.kh_confirms(nw2); perform pg_temp.kh_is('third', nw2);
        if (pg_temp.kh_call('third', 'public.my_hold()') ->> 'until')::timestamptz = now() + interval '12 months' then ok := ok + 1; else problems := problems || '5 joined a third time: not on hold to the same date'::text; end if;
        raise exception using errcode = 'P0099';
      exception when sqlstate 'P0099' then null; when others then problems := problems || ('5 deleting the new account: ' || sqlerrm); end;
      begin   -- the same with a profile
        insert into public.profiles (id, handle, first_name, last_name, city, locale) values (nw, 'zz58knew', 'Zz58kprof', 'Zzname', 'Lima', 'en');
        insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), ana, nw, 'other');
        perform pg_temp.kh_goes(nw);
        raise exception using errcode = 'P0099', message = (pg_temp.kh_kept() = k)::text;
      exception when sqlstate 'P0099' then if sqlerrm = 'true' then ok := ok + 1; else problems := problems || '5 with a profile: something new is kept'::text; end if;
      when others then problems := problems || ('5 with a profile: ' || sqlerrm); end;
      -- 6. taken off the new account
      begin
        for r in select * from pg_temp.kh_list('6 off', array[
          ['taken off', 'own', 'public.admin_hold_end($new)', 'j = ''{"state": "off_hold"}'''],
          ['told once', 'db', 'pg_temp.kh_mail($new)', 'j = ''"account_off_hold"'''],
          ['the email that is due', 'db', 'pg_temp.kh_due(''zz58k.kit@example.test'')', 'j = ''"account_off_hold"'''],
          ['nothing is kept', 'db', '(select jsonb_build_array((select count(*) from private.kept_holds where id = $kept), (select count(*) from private.kept_hold_reports where kept = $kept)))', 'j = ''[0, 0]'''],
          ['my_hold', 'new', 'public.my_hold()', 'j = ''{"on_hold": false, "deleting_at": null, "until": null, "kept_months": null}'''],
          ['again', 'own', 'public.admin_hold_end($new)', 'j = ''{"state": "off_hold"}'''],
          ['again, told once', 'db', 'pg_temp.kh_mail($new)', 'j = ''"account_off_hold"'''],
          ['gone from Reports', 'own', 'public.admin_reports_page(''all'', p_limit => 200)', 'position($join::text in j::text) = 0 and position($kept::text in j::text) = 0'],
          ['neither opens', 'own', 'public.admin_report_open($join)', 'j ->> ''error'' = ''no such report'''],
          ['put on again, for its own reason', 'own', 'public.admin_hold_put($new, null, ''Zz58kown'')', 'j = ''{"state": "on_hold"}'''],
          ['which has no end', 'new', 'public.my_hold()', 'j = ''{"on_hold": true, "deleting_at": null, "until": null, "kept_months": 12}''']]) loop
          ok := ok + r.good; problems := problems || r.bad;
        end loop;
        raise exception using errcode = 'P0099';
      exception when sqlstate 'P0099' then null; when others then problems := problems || ('6 taken off: ' || sqlerrm); end;
      -- 7. at its date, with no job: off hold, out of Reports, free to be put on again, and nobody new is matched
      foreach c slice 1 in array array[['1 millisecond', 'true'], ['0', 'false'], ['-1 day', 'false']] loop
        begin
          update private.kept_holds set ends_at = now() + c[1]::interval; update private.account_holds set until = now() + c[1]::interval where member = nw;
          j := jsonb_build_array(private.on_hold(nw), nw = any (private.held_ids()), pg_temp.kh_call('new', 'public.my_hold()') -> 'on_hold', position(jn::text in pg_temp.kh_call('own', 'public.admin_reports_page(''hold'')')::text) > 0,
            not (pg_temp.kh_call('own', 'public.admin_report_open($join)') ? 'error'), not (pg_temp.kh_call('own', 'public.admin_report_done($join)') ? 'error'));
          raise exception using errcode = 'P0099', message = j::text;
        exception when sqlstate 'P0099' then
          if sqlerrm = replace('[X, X, X, X, X, X]', 'X', c[2]) then ok := ok + 1; else problems := problems || format('7 its date %s away: %s', c[1], sqlerrm); end if;
        when others then problems := problems || format('7 its date %s away: %s', c[1], sqlerrm); end;
      end loop;
      begin
        update private.kept_holds set ends_at = now() - interval '1 day' where id = kp; update private.account_holds set until = now() - interval '1 day' where member = nw;
        j := pg_temp.kh_call('own', 'public.admin_reports_page(''all'')');
        if (j #>> '{counts,hold}')::int = (w0 ->> 'hold')::int then ok := ok + 1; else problems := problems || ('7 past its date: ' || (j -> 'counts')::text); end if;
        j := pg_temp.kh_call('own', 'public.admin_hold_put($new, null, ''Zz58kown'')');
        if private.on_hold(nw) and pg_temp.kh_call('new', 'public.my_hold()') -> 'until' = 'null' then ok := ok + 1; else problems := problems || '7 past its date, put on again: not on hold'::text; end if;
        n := private.kept_holds_end();
        if n >= 1 and pg_temp.kh_kept() = '[]' and not exists (select 1 from private.kept_hold_reports where kept = kp) and private.on_hold(nw)
          and exists (select 1 from private.account_holds where member = nw and ended_at = now() - interval '1 day' and ended_by is null) then ok := ok + 1; else problems := problems || format('7 the job: %s, %s', n, pg_temp.kh_kept()); end if;
        if pg_temp.kh_mail(nw) = 'account_on_hold' then ok := ok + 1; else problems := problems || ('7 on hold again since: told ' || pg_temp.kh_mail(nw)); end if;
        if exists (select 1 from private.job_latest where job = 'kept-holds-end') then ok := ok + 1; else problems := problems || '7 the job left no record'::text; end if;
        raise exception using errcode = 'P0099';
      exception when sqlstate 'P0099' then null; when others then problems := problems || ('7 past its date: ' || sqlerrm); end;
      begin   -- ended by itself: the job tells them, once
        update private.kept_holds set ends_at = now() where id = kp; update private.account_holds set until = now() where member = nw;
        n := private.kept_holds_end(); n := private.kept_holds_end();
        raise exception using errcode = 'P0099', message = concat_ws(' ', pg_temp.kh_mail(nw), pg_temp.kh_due('zz58k.kit@example.test'), private.on_hold(nw), pg_temp.kh_kept());
      exception when sqlstate 'P0099' then if sqlerrm = 'account_hold_ended account_hold_ended f []' then ok := ok + 1; else problems := problems || ('7 told that it ended: ' || sqlerrm); end if;
      when others then problems := problems || ('7 told that it ended: ' || sqlerrm); end;
      begin   -- the job before the date, and a job that breaks: off hold on the day all the same, and no address in its record
        n := private.kept_holds_end();
        if pg_temp.kh_kept() = k and private.on_hold(nw) then ok := ok + 1; else problems := problems || '7 the job took one before its date'::text; end if;
        update private.kept_holds set ends_at = now() - interval '1 day' where id = kp; update private.account_holds set until = now() - interval '1 day' where member = nw;
        perform pg_temp.kh_breaks('private.kept_holds');
        n := private.kept_holds_end();
        if n = 0 and not private.on_hold(nw) and (select to_jsonb(l)::text !~ '@' from private.job_latest l where l.job = 'kept-holds-end') then ok := ok + 1; else problems := problems || '7 a job that breaks'::text; end if;
        raise exception using errcode = 'P0099';
      exception when sqlstate 'P0099' then null; when others then problems := problems || ('7 the job: ' || sqlerrm); end;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('4 to 7: ' || sqlerrm); end;

    -- 6b. taken off before anybody joins
    begin
      for r in select * from pg_temp.kh_list('6b off', array[
        ['no id', 'own', 'public.admin_kept_hold_end(null)', 'j ->> ''error'' = ''no such hold'''],
        ['taken off', 'own', 'public.admin_kept_hold_end($kept)', 'j = ''{"state": "off_hold"}'''],
        ['again', 'own', 'public.admin_kept_hold_end($kept)', 'j = ''{"state": "off_hold"}'''],
        ['nothing is kept', 'db', '(select jsonb_build_array((select count(*) from private.kept_holds where id = $kept), (select count(*) from private.kept_hold_reports where kept = $kept)))', 'j = ''[0, 0]'''],
        ['doesn''t open', 'own', 'public.admin_report_open($kept)', 'j ->> ''error'' = ''no such report''']]) loop
        ok := ok + r.good; problems := problems || r.bad;
      end loop;
      nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_confirms(nw);
      if not private.on_hold(nw) then ok := ok + 1; else problems := problems || '6b on hold after it was taken off'::text; end if;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('6b taken off: ' || sqlerrm); end;

    -- 8. another length: only for the next one
    begin
      update private.kept_hold_settings set months = 6 where id;
      if pg_temp.kh_call('nop', 'public.my_hold() -> ''kept_months''') = '6' then ok := ok + 1; else problems := problems || '8 my_hold doesn''t say 6'::text; end if;
      perform pg_temp.kh_goes(nop);   -- on hold with no profile, no message and no report
      select jsonb_agg(jsonb_build_array(x.email, x.ends_at = now() + interval '12 months', x.ends_at = now() + interval '6 months', x.why is null) order by x.email) into j from private.kept_holds x where x.email like 'zz58k%';
      if j = '[["zz58k.kit@example.test", true, false, false], ["zz58k.nop@example.test", false, true, true]]' then ok := ok + 1; else problems := problems || ('8 another length: ' || j::text); end if;
      perform pg_temp.kh_is('kept2', (select x.id from private.kept_holds x where x.email = 'zz58k.nop@example.test'));
      j := pg_temp.kh_call('own', 'public.admin_report_open($kept2)');
      if j -> 'reports' = '[]' and j -> 'why' = 'null' then ok := ok + 1; else problems := problems || ('8 nobody reported them: ' || j::text); end if;
      if not exists (select 1 from public.signups where email = 'zz58k.nop@example.test') then ok := ok + 1; else problems := problems || '8 no profile: the sign-up is still there'::text; end if;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('8 another length: ' || sqlerrm); end;
    begin   -- switched off later: nobody is matched, and what is kept still ends, or is taken off
      update private.kept_hold_settings set is_on = false where id;
      nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_confirms(nw);
      if not private.on_hold(nw) and pg_temp.kh_kept() = k and pg_temp.kh_call('nop', 'public.my_hold() -> ''kept_months''') = 'null' then ok := ok + 1; else problems := problems || '8 switched off later'::text; end if;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('8 switched off later: ' || sqlerrm); end;

    -- 9. Ana deletes her account: her words stay, her name goes
    begin
      update public.profiles set deleting_at = now() - interval '31 days' where id = ana; delete from auth.users where id = ana;
      j := pg_temp.kh_call('own', 'public.admin_report_open($kept)');
      if j #>> '{reports,1,from}' = '' and j #>> '{reports,1,note}' = 'Zz58kwords two rude replies' and j::text !~ 'Zz58kana' and pg_temp.kh_kept() = k then ok := ok + 1; else problems := problems || ('9 Ana deletes hers: ' || j::text); end if;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('9 Ana deletes hers: ' || sqlerrm); end;

    -- 10. a fault at each step of joining: the email is confirmed all the same, and someone else's too
    foreach st in array array['private.kept_hold_settings', 'private.kept_holds', 'private.account_holds', 'public.profiles', 'the hold refused'] loop
      begin
        nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); nw2 := pg_temp.kh_signs_up('zz58k.other@example.test', 'Zz58kother');
        if st = 'the hold refused' then alter table private.account_holds add constraint zz58k_no check (kept is null); else perform pg_temp.kh_breaks(st); end if;
        perform pg_temp.kh_confirms(nw); perform pg_temp.kh_confirms(nw2);
        raise exception using errcode = 'P0099', message = (select count(*) from auth.users where id in (nw, nw2) and email_confirmed_at is not null)::text;
      exception when sqlstate 'P0099' then if sqlerrm = '2' then ok := ok + 1; else problems := problems || format('10 joining, without %s: %s', st, sqlerrm); end if;
      when others then problems := problems || format('10 joining, without %s: %s', st, sqlerrm); end;
    end loop;
    if (select array_to_string(p.proconfig, ' ') ~ 'lock_timeout=2s' from pg_proc p where p.oid = to_regprocedure('private.kept_hold_joins()')) then ok := ok + 1; else problems := problems || '10 joining can wait on a lock'::text; end if;

    -- 11. two holds on one email: Zed takes Kit's old address, is put on hold, and deletes
    begin
      update auth.users set email = 'zz58k.kit@example.test' where id = zed;
      if not private.on_hold(zed) then ok := ok + 1; else problems := problems || '11 a member who changed to the address is on hold'::text; end if;
      j := pg_temp.kh_call('own', 'public.admin_hold_put($zed, null, ''Zz58kzedwhy'')');
      update private.kept_holds set ends_at = now() + interval '3 months' where id = kp;   -- Kit's was nine months ago
      perform pg_temp.kh_goes(zed);
      select id into kp2 from private.kept_holds where why = 'Zz58kzedwhy'; perform pg_temp.kh_is('kept2', kp2);
      if (select jsonb_agg(x.ends_at order by x.ends_at) from private.kept_holds x where x.email = 'zz58k.kit@example.test') = jsonb_build_array(now() + interval '3 months', now() + interval '12 months') then ok := ok + 1; else problems := problems || ('11 two rows, two dates: ' || pg_temp.kh_kept()); end if;
      nw := pg_temp.kh_signs_up('zz58k.kit@example.test', 'Zz58knew'); perform pg_temp.kh_confirms(nw); perform pg_temp.kh_is('new', nw);
      if (select jsonb_agg(jsonb_build_array(h.kept, h.until)) from private.account_holds h where h.member = nw) = jsonb_build_array(jsonb_build_array(kp2, now() + interval '12 months')) then ok := ok + 1; else problems := problems || '11 not on hold until the later date'::text; end if;
      if (select jsonb_agg(pg_temp.kh_call('own', format('public.admin_report_open(%L)', x)) -> 'joined') from unnest(array[kp, kp2]) x) = '[["Zz58knew Zzagain"], ["Zz58knew Zzagain"]]' then ok := ok + 1; else problems := problems || '11 the question doesn''t know who joined'::text; end if;
      begin   -- Kit's date comes: Kit's goes, the new account stays on hold
        update private.kept_holds set ends_at = now() where id = kp; n := private.kept_holds_end();
        raise exception using errcode = 'P0099', message = concat_ws(' ', private.on_hold(nw), exists (select 1 from private.kept_holds where id = kp), exists (select 1 from private.kept_holds where id = kp2));
      exception when sqlstate 'P0099' then if sqlerrm = 't f t' then ok := ok + 1; else problems := problems || ('11 the first one''s date: ' || sqlerrm); end if; end;
      foreach st in array array['public.admin_hold_end($new)', 'public.admin_kept_hold_end($kept)', 'public.admin_kept_hold_end($kept2)'] loop
        begin
          j := pg_temp.kh_call('own', st);
          raise exception using errcode = 'P0099', message = concat_ws(' ', j ->> 'state', private.on_hold(nw), pg_temp.kh_kept(), pg_temp.kh_mail(nw));
        exception when sqlstate 'P0099' then if sqlerrm = 'off_hold f [] account_off_hold' then ok := ok + 1; else problems := problems || format('11 %s: %s', st, sqlerrm); end if; end;
      end loop;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('11 two on one email: ' || sqlerrm); end;

    -- 12. who else is matched
    begin   -- a sign-in made already confirmed; the address in capitals; an address like it
      nw := gen_random_uuid(); nw2 := pg_temp.kh_signs_up('zz58k.kit+a@example.test', 'Zz58kplus'); perform pg_temp.kh_confirms(nw2);
      insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
      values ('00000000-0000-0000-0000-000000000000', nw, 'authenticated', 'authenticated', 'Zz58k.KIT@example.test', now(), '{}', '{}', now(), now());
      if private.on_hold(nw) and not private.on_hold(nw2) then ok := ok + 1; else problems := problems || '12 made confirmed, or an address like it'::text; end if;
      -- once only: off hold, then signing in again and changing the address change nothing
      update private.account_holds set ended_at = now() where member = nw;
      update auth.users set last_sign_in_at = now(), email_confirmed_at = now() + interval '1 second' where id = nw; update auth.users set email = 'zz58k.x@example.test' where id = nw; update auth.users set email = 'zz58k.kit@example.test' where id = nw;
      if not private.on_hold(nw) then ok := ok + 1; else problems := problems || '12 matched twice'::text; end if;
      raise exception using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; when others then problems := problems || ('12 who is matched: ' || sqlerrm); end;
    -- no address, and no words, in any line of the log
    if (select count(*) from private.admin_audit a where a.id > i0 and a.page = 'reports' and a.thing_id = kp::text) >= 1 and not exists (select 1 from private.admin_audit a where a.id > i0 and to_jsonb(a)::text ~ '@|Zz58k')
    then ok := ok + 1; else problems := problems || 'the log: no line, or an address or words in one'::text; end if;
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null; when others then problems := problems || ('2 to 12: ' || sqlerrm); end;

  -- 10b. a fault at each step of keeping it: the account isn't deleted, nothing is kept, no address is said; and it goes the next night
  foreach st in array array['private.kept_hold_settings', 'private.kept_holds', 'private.kept_hold_reports', 'later'] loop
    foreach k in array array['kit', 'nop'] loop
      begin
        begin
          if st = 'later' then create or replace function private.former_member_signup(p_uid uuid) returns void language plpgsql security definer set search_path = '' as $f$ begin raise exception 'zz58k later'; end $f$;
          else perform pg_temp.kh_breaks(st); end if;
          perform pg_temp.kh_goes(case k when 'kit' then kit else nop end);
          raise exception 'it was deleted';
        exception when others then
          j := jsonb_build_array(sqlstate, sqlerrm ~ '@|Zz58k');
          if (st = 'later' and sqlerrm = 'zz58k later' or j = '["FS003", false]') and pg_temp.kh_kept() = '[]' and exists (select 1 from auth.users where id = case k when 'kit' then kit else nop end)
          then ok := ok + 1; else problems := problems || format('10b keeping %s, without %s: %s %s', k, st, sqlstate, sqlerrm); end if;
        end;
        perform pg_temp.kh_goes(case k when 'kit' then kit else nop end);
        raise exception using errcode = 'P0099', message = jsonb_array_length(pg_temp.kh_kept()::jsonb)::text;
      exception when sqlstate 'P0099' then if sqlerrm = '1' then ok := ok + 1; else problems := problems || format('10b %s the next night: %s kept', k, sqlerrm); end if;
      when others then problems := problems || format('10b %s, %s: %s', k, st, sqlerrm); end;
    end loop;
  end loop;
  -- 12b. only someone on hold at that moment
  begin
    perform pg_temp.kh_breaks('private.kept_hold_settings');   -- nobody else's deletion even looks
    perform pg_temp.kh_goes(zed);
    j := pg_temp.kh_call('own', 'public.admin_hold_end($kit)'); perform pg_temp.kh_goes(kit);
    j := pg_temp.kh_call('own', 'public.admin_hold_end($nop)'); perform pg_temp.kh_goes(nop);
    raise exception using errcode = 'P0099', message = pg_temp.kh_kept();
  exception when sqlstate 'P0099' then if sqlerrm = '[]' then ok := ok + 1; else problems := problems || ('12b kept for someone not on hold: ' || sqlerrm); end if;
  when others then problems := problems || ('12b not on hold: ' || sqlerrm); end;
  -- 13. closed to everyone, and the job is there
  begin
    select string_agg(t || ' ' || w, ', ') into k from unnest(array['private.kept_hold_settings', 'private.kept_holds', 'private.kept_hold_reports', 'private.account_holds']) t, unnest(array['anon', 'authenticated']) w
    where has_table_privilege(w, t, 'select, insert, update, delete, truncate, references, trigger') or has_any_column_privilege(w, t, 'select, insert, update, references');
    select concat_ws(', ', k, string_agg(p.proname, ', ')) into k from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname in ('hold_keep', 'kept_hold_joins', 'kept_hold_off', 'kept_holds_end', 'joined_name', 'kept_reports', 'hold_kept_months', 'kept_joined')
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'));
    if coalesce(k, '') = '' then ok := ok + 1; else problems := problems || ('13 open to members: ' || k); end if;
    if exists (select 1 from cron.job where jobname = 'kept-holds-end' and command = 'select private.kept_holds_end()') then ok := ok + 1; else problems := problems || '13 no nightly job'::text; end if;
  exception when others then problems := problems || ('13 grants: ' || sqlerrm); end;
