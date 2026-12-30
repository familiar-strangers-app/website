-- Checks for 20261215082822_tries_forget_cover_in_app.sql (review fixes, tickets 55 and 56): the email ledger forgets
-- a deleted member and is pruned; the cover reminder is in the app only, after the one check.
-- People (all through pg_temp.test_member): Dee (deleted), Oto (stays; rows that look like Dee's but aren't), and three
-- admins made for the test: Ada (ordinary), Del (account being deleted), Blo (her sign-in address is blocked for email).
-- Covered: deleting Dee leaves no invite, reminder or cover reminder row ending in her id, including a reminder whose
-- event no longer exists, and touches nobody else's; the prune takes old sent and let-go rows and keeps stuck rows and
-- rows inside their retry window; the daily job; the kind registered; the tick asks the check (an unregistered kind
-- stops it), Ada and Blo get the notice in the app and Del gets none, and no row is due for email; the cover queue hands
-- out nothing and lets a waiting row go, never stuck; the `emails` function's three calls with run.ts's argument names;
-- every email queue asks the check; the second run changes nothing.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: dee uuid; oto uuid; ada uuid; del uuid; blo uuid; ev uuid; gone uuid := gen_random_uuid(); cur date; f date; wk date := '2099-01-05'; j jsonb; n int; x text; r record; refs text[]; ref_kinds text[]; helpers text[] := array['private.can_email', 'private.reminders_claim']; src text; fn text; pass boolean; d0 text; tick_at timestamptz;

  perform set_config('request.jwt.claims', '{}', true);
  dee := pg_temp.test_member('zz55.dee', 'Dee');
  oto := pg_temp.test_member('zz55.oto', 'Oto');
  ada := pg_temp.test_member('zz55.ada', 'Ada');
  del := pg_temp.test_member('zz55.del', 'Del');
  blo := pg_temp.test_member('zz55.blo', 'Blo');
  insert into private.admins (user_id, kind) values (ada, 'staff'), (del, 'staff'), (blo, 'staff') on conflict (user_id) do nothing;
  insert into public.events (host_id, title, starts_at, timezone, venue, city)
  values (oto, 'Zz55 night', now() + interval '3 days', 'America/Lima', 'Bar', 'Lima') returning id into ev;

  -- ---------- ticket 55: the ledger forgets a deleted member ----------
  -- 1. Dee's rows: an invite tried, a reminder sent for a night that no longer exists (a series edit removed it), a cover
  --    reminder let go. Oto's: the same three, and an invite whose ref *starts* with Dee's id (an anchored end only).
  begin
    perform private.email_try('invite', ev::text || ':' || dee::text);
    perform private.email_result('reminder', gone::text || ':' || dee::text, true, null);
    perform private.email_try('cover_reminder', to_char(wk, 'YYYY-MM-DD') || ':saturday:' || dee::text);
    perform private.email_let_go('cover_reminder', to_char(wk, 'YYYY-MM-DD') || ':saturday:' || dee::text);
    perform private.email_try('invite', ev::text || ':' || oto::text);
    perform private.email_result('reminder', gone::text || ':' || oto::text, true, null);
    perform private.email_try('cover_reminder', to_char(wk, 'YYYY-MM-DD') || ':saturday:' || oto::text);
    perform private.email_try('invite', dee::text || ':' || oto::text);
    refs := array[ev::text || ':' || oto::text, gone::text || ':' || oto::text, to_char(wk, 'YYYY-MM-DD') || ':saturday:' || oto::text, dee::text || ':' || oto::text];
    if (select count(*) from private.email_tries where right(ref, 36) = dee::text) = 3 then ok := ok + 1;
    else problems := problems || 'setup: Dee''s three ledger rows not there'::text; end if;
    -- deleted the way account-delete does it: the sign-in goes, the trigger makes the former member
    delete from auth.users where id = dee;
    if exists (select 1 from public.profiles where id = dee and deleted_at is not null) then ok := ok + 1;
    else problems := problems || 'Dee is not a former member after the delete'::text; end if;
    if not exists (select 1 from private.email_tries where kind in ('invite', 'reminder', 'cover_reminder') and ref like '%:' || dee::text)
    then ok := ok + 1; else problems := problems || 'a ledger row ending in the deleted member''s id is left'::text; end if;
    if (select count(*) from private.email_tries where ref = any (refs)) = 4 then ok := ok + 1;
    else problems := problems || 'another member''s ledger rows were touched'::text; end if;
  exception when others then problems := problems || ('forget: ' || sqlerrm); end;

  -- 2. make_former_member asks for it once, before the rules loop; the helper is closed to members
  begin
    d0 := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
    if (length(d0) - length(replace(d0, 'private.email_tries_forget', ''))) / length('private.email_tries_forget') = 1
       and position('private.email_tries_forget' in d0) < position('for r in select tbl, col from private.former_member_rules' in d0)
    then ok := ok + 1; else problems := problems || 'make_former_member does not call email_tries_forget once, before the rules loop'::text; end if;
  exception when others then problems := problems || ('make_former_member: ' || sqlerrm); end;

  -- 3. the prune: sent or let go over 30 days ago goes; 29 days stays; stuck rows stay (given up, or 5 tries with no
  --    answer, long ago); a row in its retry window stays, even one last tried long ago
  begin
    insert into private.email_tries (kind, ref, tries, last_try_at, next_try_at, gave_up_at, sent_at, let_go_at) values
      ('wire_approval', 'zz55-sent-old', 1, now() - interval '31 days', null, null, now() - interval '31 days', null),
      ('wire_approval', 'zz55-sent-new', 1, now() - interval '29 days', null, null, now() - interval '29 days', null),
      ('invite', 'zz55-letgo-old', 1, now() - interval '31 days', now() - interval '31 days', null, null, now() - interval '31 days'),
      ('invite', 'zz55-letgo-new', 1, now() - interval '29 days', now() - interval '29 days', null, null, now() - interval '29 days'),
      ('wire_approval', 'zz55-gaveup', 5, now() - interval '60 days', null, now() - interval '60 days', null, null),
      ('wire_claim', 'zz55-noanswer', 5, now() - interval '60 days', now() - interval '60 days', null, null, null),
      ('thanks', 'zz55-window', 2, now() - interval '1 hour', now() + interval '1 hour', null, null, null),
      ('confirm', 'zz55-window-old', 4, now() - interval '60 days', now() - interval '60 days', null, null, null);
    n := private.email_tries_prune();
    select array_agg(ref order by ref) into refs from private.email_tries where ref like 'zz55-%';
    if refs = array['zz55-gaveup', 'zz55-letgo-new', 'zz55-noanswer', 'zz55-sent-new', 'zz55-window', 'zz55-window-old'] and n >= 2
    then ok := ok + 1; else problems := problems || ('prune kept the wrong rows: ' || coalesce(array_to_string(refs, ','), 'none'))::text; end if;
    -- a second prune finds nothing more of these
    perform private.email_tries_prune();
    if (select count(*) from private.email_tries where ref like 'zz55-%') = 6 then ok := ok + 1; else problems := problems || 'a second prune took more'::text; end if;
  exception when others then problems := problems || ('prune: ' || sqlerrm); end;

  -- 4. the daily job: plain SQL, no address; the helpers closed to members and strangers
  begin
    if exists (select 1 from cron.job where jobname = 'email-tries-prune' and schedule = '53 16 * * *'
               and command like '%private.email_tries_prune()%' and command not like '%http%' and command not like '%call_edge%')
    then ok := ok + 1; else problems := problems || 'no daily email-tries-prune job running the prune in SQL'::text; end if;
    if not exists (select 1 from (values ('anon'), ('authenticated')) rl(r), (values ('private.email_tries_prune()'), ('private.email_tries_forget(uuid)')) f(fn)
                   where has_function_privilege(rl.r, f.fn, 'execute'))
    then ok := ok + 1; else problems := problems || 'the prune or the forget helper is open to members or strangers'::text; end if;
  exception when others then problems := problems || ('job and grants: ' || sqlerrm); end;

  -- ---------- ticket 56: the cover reminder, in the app only ----------
  -- 5. the kind, as wire_approval is
  begin
    if exists (select 1 from private.message_kinds where kind = 'wire_cover_due' and class = 'transactional' and consent_scope is null
               and default_on and not follow_switch and about like '%app only%')
    then ok := ok + 1; else problems := problems || 'wire_cover_due not registered as a transactional kind'::text; end if;
    if private.send_verdict(ada, null, null, null, 'wire_cover_due', 'app') = 'ok' then ok := ok + 1;
    else problems := problems || 'the check refuses an ordinary admin'::text; end if;
  exception when others then problems := problems || ('kind: ' || sqlerrm); end;

  -- 6. the tick, ten weeks ahead with the weekly issue on (rolled back): an unregistered kind stops it (so it asks); then
  --    Saturday 10:05: Ada gets the notice and a row never due for email; Blo too (an email block is about email);
  --    Del (being deleted) gets neither
  begin
    cur := private.wire_cover_week(now()); f := cur + 70;
    update public.wire_settings set weekly_on = true, weekly_from = cur - 7 where id;
    update public.profiles set deleting_at = now() where id = del;
    insert into public.email_blocks (email, reason) values ('zz55.blo@example.test', 'bounced') on conflict (email) do nothing;
    tick_at := private.wire_akl(f - 2) + interval '10 hours 5 minutes';
    begin
      update private.message_kinds set kind = 'zz55_unregistered' where kind = 'wire_cover_due';
      perform private.wire_cover_tick(tick_at);
      problems := problems || 'the tick wrote reminders without asking the check'::text;
      update private.message_kinds set kind = 'wire_cover_due' where kind = 'zz55_unregistered';   -- only reached if it didn't stop
    exception when others then
      if sqlerrm like '%no kind of message%' then ok := ok + 1; else problems := problems || ('tick, kind unregistered: ' || sqlerrm); end if;
    end;
    j := private.wire_cover_tick(tick_at);
    if exists (select 1 from public.notifications where profile_id = ada and kind = 'wire_cover_due' and created_at = tick_at)
       and exists (select 1 from public.wire_cover_reminders where week = f and kind = 'saturday' and profile_id = ada and email_due_at is null)
    then ok := ok + 1; else problems := problems || ('an ordinary admin got no notice, or a row due for email: ' || j::text); end if;
    if exists (select 1 from public.notifications where profile_id = blo and kind = 'wire_cover_due' and created_at = tick_at)
    then ok := ok + 1; else problems := problems || 'an admin with a blocked address got no notice in the app'::text; end if;
    if not exists (select 1 from public.notifications where profile_id = del and kind = 'wire_cover_due')
       and not exists (select 1 from public.wire_cover_reminders where profile_id = del)
    then ok := ok + 1; else problems := problems || 'an admin being deleted got the notice'::text; end if;
    if not exists (select 1 from public.wire_cover_reminders where week = f and email_due_at is not null)
    then ok := ok + 1; else problems := problems || 'the tick made a reminder due for email'::text; end if;
    -- and the tick's source names the check with this kind and the app channel
    src := regexp_replace((select prosrc from pg_proc where oid = 'private.wire_cover_tick(timestamptz)'::regprocedure), '--[^\n]*', '', 'g');
    if position('private.may_send(' in src) > 0 and position('''wire_cover_due'', ''app'')' in src) > 0 then ok := ok + 1;
    else problems := problems || 'wire_cover_tick does not ask may_send for wire_cover_due in the app'::text; end if;
  exception when others then problems := problems || ('tick: ' || sqlerrm); end;

  -- 7. the queue hands out nothing: a reminder waiting from before (handed out once, no answer for 13 hours) is let go,
  --    and isn't stuck; with run.ts's argument name. Since ticket 60 (20261216103318_cover_queue_functions_dropped.sql)
  --    the queue's three functions are gone: 7 and the old calls in 8 are skipped there, and called with execute.
  begin
   if to_regprocedure('public.wire_cover_reminders_due(integer)') is null then
    skipped := skipped || '7 the retired cover queue (dropped, ticket 60)'::text;
   else
    insert into public.wire_cover_reminders (week, kind, profile_id, created_at, email_due_at) values (wk, 'sunday', ada, now(), now() - interval '1 minute');
    perform private.email_try('cover_reminder', to_char(wk, 'YYYY-MM-DD') || ':sunday:' || ada::text);
    update private.email_tries set last_try_at = now() - interval '13 hours', next_try_at = now() - interval '13 hours' + interval '10 minutes'
    where kind = 'cover_reminder' and ref = to_char(wk, 'YYYY-MM-DD') || ':sunday:' || ada::text;
    execute 'select public.wire_cover_reminders_due(lim => 20)' into j;
    execute 'select public.wire_cover_reminders_due()' into x;
    if j = '[]'::jsonb and jsonb_array_length(x::jsonb) = 0 then ok := ok + 1;
    else problems := problems || ('the cover queue handed something out: ' || left(j::text, 200))::text; end if;
    if exists (select 1 from public.wire_cover_reminders where week = wk and kind = 'sunday' and profile_id = ada and email_sent_at is not null and email_id = 'not-needed')
       and exists (select 1 from private.email_tries where kind = 'cover_reminder' and ref = to_char(wk, 'YYYY-MM-DD') || ':sunday:' || ada::text
                   and let_go_at is not null and sent_at is null)
       and not exists (select 1 from private.emails_stuck(interval '1 day') s where s.kind = 'cover_reminder' and s.last_try_at = now() - interval '13 hours')
       and not exists (select 1 from public.wire_cover_reminders where email_sent_at is null)
    then ok := ok + 1; else problems := problems || 'a waiting cover reminder was not let go, or looks stuck'::text; end if;
   end if;
  exception when others then problems := problems || ('queue retired: ' || sqlerrm); end;

  -- 8. the `emails` function's other calls still work, with the argument names run.ts sends (an email handed out just
  --    before this migration reports back afterwards); shapes and grants as they were
  begin
    insert into public.wire_cover_reminders (week, kind, profile_id, created_at, email_due_at) values (wk + 7, 'saturday', ada, now(), now());
    if to_regprocedure('public.wire_cover_reminder_retry(date,text,uuid)') is not null then
      execute 'select public.wire_cover_reminder_retry(p_week => $1, p_kind => $2, p_profile => $3)' using wk + 7, 'saturday', ada;
    end if;
    perform public.email_failed(p_kind => 'cover_reminder', p_key => jsonb_build_object('p_week', wk + 7, 'p_kind', 'saturday', 'p_profile', ada), p_error => 'zz55 test');
    if to_regprocedure('public.wire_cover_reminder_sent(date,text,uuid,text)') is not null then
      execute 'select public.wire_cover_reminder_sent(p_week => $1, p_kind => $2, p_profile => $3, p_resend_id => $4)' using wk + 7, 'saturday', ada, 're_zz55';
    end if;
    perform public.email_sent(p_kind => 'cover_reminder', p_key => jsonb_build_object('p_week', wk + 7, 'p_kind', 'saturday', 'p_profile', ada), p_resend_id => 're_zz55');
    if exists (select 1 from public.wire_cover_reminders where week = wk + 7 and profile_id = ada and email_sent_at is not null and email_id = 're_zz55')
       and exists (select 1 from private.email_tries where kind = 'cover_reminder' and ref = to_char(wk + 7, 'YYYY-MM-DD') || ':saturday:' || ada::text and sent_at is not null)
    then ok := ok + 1; else problems := problems || 'a cover reminder''s result was not recorded'::text; end if;
    select count(*) into n from (values
      ('public.wire_cover_reminders_due(integer)', 'lim integer DEFAULT 20', 'jsonb'),
      ('public.wire_cover_reminder_sent(date,text,uuid,text)', 'p_week date, p_kind text, p_profile uuid, p_resend_id text', 'void'),
      ('public.wire_cover_reminder_retry(date,text,uuid)', 'p_week date, p_kind text, p_profile uuid', 'void')) v(fn, args, res)
    join pg_proc p on p.oid = to_regprocedure(v.fn)
    where pg_get_function_arguments(p.oid) = v.args and pg_get_function_result(p.oid) = v.res and p.prosecdef
      and has_function_privilege('service_role', p.oid, 'execute')
      and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute');
    if n = 0 and to_regprocedure('public.wire_cover_reminders_due(integer)') is null and to_regprocedure('public.wire_cover_reminder_sent(date,text,uuid,text)') is null
       and to_regprocedure('public.wire_cover_reminder_retry(date,text,uuid)') is null
    then skipped := skipped || '8 the three cover calls'' shapes (dropped, ticket 60)'::text;
    elsif n = 3 then ok := ok + 1; else problems := problems || ('the three cover calls changed shape or grants: ' || (3 - n) || ' of 3')::text; end if;
    if not has_function_privilege('authenticated', 'private.wire_cover_tick(timestamptz)', 'execute')
       and not has_function_privilege('anon', 'private.wire_cover_tick(timestamptz)', 'execute')
    then ok := ok + 1; else problems := problems || 'wire_cover_tick is open to members or strangers'::text; end if;
  exception when others then problems := problems || ('emails function calls: ' || sqlerrm); end;

  -- 9. every email queue asks the one check. For each kind private.email_ref knows, the functions that hand it out
  --    name private.send_verdict( or private.may_send( (comments left out), directly or through a helper below that
  --    names it. The cover queue is listed as retired: it hands out nothing and tries nothing. A kind email_ref gains
  --    that this list doesn't have fails here. A function listed after the first that no longer exists is passed over.
  begin
    for fn in select unnest(helpers) loop
      src := regexp_replace((select string_agg(prosrc, ' ') from pg_proc p join pg_namespace s on s.oid = p.pronamespace
                             where s.nspname || '.' || p.proname = fn), '--[^\n]*', '', 'g');
      if src is null or (position('private.send_verdict(' in src) = 0 and position('private.may_send(' in src) = 0) then
        problems := problems || ('the helper ' || fn || ' does not ask the check')::text;
      end if;
    end loop;
    select array_agg(distinct m[1]) into ref_kinds
    from regexp_matches(pg_get_functiondef('private.email_ref(text,jsonb)'::regprocedure), 'when ''([a-z_]+)'' then', 'g') m;
    if coalesce(cardinality(ref_kinds), 0) < 9 then problems := problems || ('email_ref: read ' || coalesce(cardinality(ref_kinds), 0) || ' kinds, expected at least 9')::text; end if;
    for r in
      select k.kind, l.fns, l.retired from unnest(ref_kinds) k(kind)
      left join (values
        ('invite', array['public.invite_emails_due(integer)'], false),
        ('guest_invite', array['public.guest_invite_emails_due(integer)'], false),
        ('confirm', array['public.confirm_emails_due(integer)'], false),
        ('work_confirm', array['public.work_email_confirms_due(integer)'], false),
        ('thanks', array['public.signup_thanks_due(integer)'], false),
        ('cover_reminder', array['public.wire_cover_reminders_due(integer)'], true),
        ('wire_approval', array['public.wire_approval_emails_due(integer)'], false),
        ('wire_claim', array['public.wire_claim_emails_due(integer)'], false),
        ('account', array['public.account_emails_due(integer)'], false),
        ('reminder', array['public.reminder_emails_due(integer)', 'public.reminders_due()'], false)) l(kind, fns, retired) on l.kind = k.kind
      order by k.kind
    loop
      if r.fns is null then problems := problems || ('email_ref knows the kind ' || r.kind || ', which the every-queue list doesn''t have')::text; continue; end if;
      pass := true;
      for n in 1 .. cardinality(r.fns) loop
        if to_regprocedure(r.fns[n]) is null then
          -- the retired cover queue was dropped by ticket 60: nothing hands that kind out, so nothing to read
          if n = 1 and r.retired then pass := false; skipped := skipped || ('9 the retired queue ' || r.fns[n] || ' (dropped, ticket 60)')::text;
          elsif n = 1 then pass := false; problems := problems || ('the queue ' || r.fns[n] || ' does not exist')::text; end if;
          continue;
        end if;
        src := regexp_replace((select prosrc from pg_proc where oid = to_regprocedure(r.fns[n])), '--[^\n]*', '', 'g');
        if r.retired then
          if position('private.email_try' in src) > 0 or position('auth.users' in src) > 0 then
            pass := false; problems := problems || ('the retired queue ' || r.fns[n] || ' still hands emails out')::text;
          end if;
        elsif position('private.send_verdict(' in src) = 0 and position('private.may_send(' in src) = 0
              and not exists (select 1 from unnest(helpers) h where position(h || '(' in src) > 0) then
          pass := false; problems := problems || ('the queue ' || r.fns[n] || ' (' || r.kind || ') asks no check')::text;
        end if;
      end loop;
      if pass then ok := ok + 1; end if;
    end loop;
  exception when others then problems := problems || ('every queue: ' || sqlerrm); end;

  -- 10. the migration a second time: make_former_member isn't patched twice, one kind row, one job
  begin
    d0 := md5(pg_get_functiondef('private.make_former_member(uuid)'::regprocedure));
-- migration again
    if md5(pg_get_functiondef('private.make_former_member(uuid)'::regprocedure)) = d0
       and (select count(*) from private.message_kinds where kind = 'wire_cover_due') = 1
       and (select count(*) from cron.job where jobname = 'email-tries-prune') = 1
    then ok := ok + 1; else problems := problems || 'the second run patched make_former_member again, or doubled the kind or the job'::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;

  perform set_config('request.jwt.claims', '{}', true);
