-- Checks for the in_app_notices_ask_check migration (review fixes, ticket 58): every in-app notice asks the one check.
-- People (all through pg_temp.test_member): Wri (writes replies, mentions, claims), Ord (an ordinary member: on the
-- board, follows the post, admin of Zz58 Biz, on holiday from it, a staff admin) and Del (the same, account being
-- deleted).
-- Covered: the ten kinds registered, transactional; driven through the real functions a member's action calls: a board
-- reply (and its fold), a member mention, a business mention, a News wire claim, a holiday ending, the cover tick. Ord
-- gets each notice as before, Del none, nothing raises. The guard: every function whose source writes notifications
-- asks the check or is in a short named list (and a throwaway writer that asks nothing is named); every kind literal
-- passed to private.notify is registered. The second run changes nothing.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: wri uuid; ord uuid; del uuid; biz uuid; bd uuid; post uuid; snd uuid; j jsonb; n int; i int; x text; src text; offenders text[]; kinds text[]; calls int; lits int; cur date; f date; tick_at timestamptz; md5s text[]; md5s2 text[]; new_kinds text[] := array['board_reply', 'board_mention', 'board_approved', 'board_invite', 'board_answer', 'board_report', 'board_request', 'business_mention', 'business_claim', 'holiday_over']; allowed text[] := array['public.board_post', 'public.notifications_seen', 'public.team_invite_answer', 'public.team_invite_withdraw', 'private.team_invites_expire']; changed text[] := array['private.notify(uuid,text,uuid,uuid,uuid)', 'private.board_record_mentions(text,uuid,uuid,uuid)', 'private.wire_claim_to_inbox(uuid)', 'private.holiday_notes_due()'];

  perform set_config('request.jwt.claims', '{}', true);
  wri := pg_temp.test_member('zz58.wri', 'Wri');
  ord := pg_temp.test_member('zz58.ord', 'Ord', p_business => 'Zz58 Biz');
  del := pg_temp.test_member('zz58.del', 'Del');
  biz := (select id from public.businesses where created_by = ord);
  insert into public.business_members (business_id, profile_id, role) values (biz, del, 'admin') on conflict (business_id, profile_id) do update set role = 'admin';
  insert into public.boards (slug, name, created_by) values ('zz58-' || substr(md5(random()::text), 1, 8), 'Zz58 board', wri) returning id into bd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, wri, 'moderator', 'created'), (bd, ord, 'member', 'admin'), (bd, del, 'member', 'admin');
  insert into public.board_posts (board_id, author, kind, title, body) values (bd, wri, 'discussion', 'Zz58 a question', 'Anyone?') returning id into post;

  -- A. the ten kinds, registered as transactional
  begin
    select count(*) into n from private.message_kinds where kind = any (new_kinds) and class = 'transactional' and default_on and not follow_switch;
    if n = cardinality(new_kinds) then ok := ok + 1; else problems := problems || ('kinds registered as transactional: ' || n || ' of ' || cardinality(new_kinds))::text; end if;
  exception when others then problems := problems || ('kinds: ' || sqlerrm); end;

  -- B and C. a board reply: Ord and Del each reply first, as members do (each then follows the post). Their notices
  -- from that are marked seen. Del's account is then being deleted. Wri replies twice: Ord gets one reply notice, its
  -- count bumped by the second (the fold); Del gets none.
  begin
    set local role authenticated;
    perform set_config('request.jwt.claims', json_build_object('sub', ord, 'role', 'authenticated')::text, true);
    perform public.board_reply_create(post, 'Zz58 from Ord');
    perform set_config('request.jwt.claims', json_build_object('sub', del, 'role', 'authenticated')::text, true);
    perform public.board_reply_create(post, 'Zz58 from Del');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    update public.notifications set seen_at = now() where profile_id in (ord, del) and seen_at is null;
    update public.profiles set deleting_at = now() where id = del;
    set local role authenticated;
    perform set_config('request.jwt.claims', json_build_object('sub', wri, 'role', 'authenticated')::text, true);
    perform public.board_reply_create(post, 'Zz58 from Wri, one');
    perform public.board_reply_create(post, 'Zz58 from Wri, two');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if (select count(*) from public.notifications where profile_id = ord and kind = 'board_reply' and post_id = post and seen_at is null) = 1
       and (select count from public.notifications where profile_id = ord and kind = 'board_reply' and post_id = post and seen_at is null) = 2
    then ok := ok + 1; else problems := problems || 'an ordinary member''s reply notice did not fold to one with a count of 2'::text; end if;
    if not exists (select 1 from public.notifications where profile_id = del and kind = 'board_reply' and seen_at is null)
    then ok := ok + 1; else problems := problems || 'a member being deleted got a reply notice'::text; end if;
  exception when others then reset role; problems := problems || ('board reply: ' || sqlerrm); end;

  -- B. a mention of Ord, Del and the business in one reply: Ord gets the member mention and (as its admin) the business
  --    mention; Del neither
  begin
    set local role authenticated;
    perform set_config('request.jwt.claims', json_build_object('sub', wri, 'role', 'authenticated')::text, true);
    perform public.board_reply_create(post, 'Zz58 @[Ord](m:' || ord || ') @[Del](m:' || del || ') @[Biz](b:' || biz || ')');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if exists (select 1 from public.notifications where profile_id = ord and kind = 'board_mention' and post_id = post)
    then ok := ok + 1; else problems := problems || 'an ordinary member got no mention notice'::text; end if;
    if exists (select 1 from public.notifications where profile_id = ord and kind = 'business_mention' and business_id = biz)
    then ok := ok + 1; else problems := problems || 'an ordinary admin got no business mention notice'::text; end if;
    if not exists (select 1 from public.notifications where profile_id = del and kind in ('board_mention', 'business_mention'))
    then ok := ok + 1; else problems := problems || 'a member being deleted got a mention notice'::text; end if;
    if (select count(*) from public.board_mentions where post_id = post) = 3 and exists (select 1 from public.business_inbox where business_id = biz and kind = 'board_mention')
    then ok := ok + 1; else problems := problems || 'the mentions or the business inbox row were not recorded as before'::text; end if;
  exception when others then reset role; problems := problems || ('mentions: ' || sqlerrm); end;

  -- B. a News wire claim by Wri for the business: Ord (admin) gets the claim notice, Del none
  begin
    insert into public.wire_senders (address, domain, status) values ('zz58.sender@example.test', 'example.test', 'remembered') returning id into snd;
    set local role authenticated;
    perform set_config('request.jwt.claims', json_build_object('sub', wri, 'role', 'authenticated')::text, true);
    j := public.wire_claim_start(snd, biz, 'business', true);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if exists (select 1 from public.notifications where profile_id = ord and kind = 'business_claim' and business_id = biz and actor = wri)
    then ok := ok + 1; else problems := problems || 'an ordinary admin got no claim notice'::text; end if;
    if not exists (select 1 from public.notifications where profile_id = del and kind = 'business_claim')
    then ok := ok + 1; else problems := problems || 'a member being deleted got a claim notice'::text; end if;
    if exists (select 1 from public.business_inbox where business_id = biz and kind = 'wire_claim')
    then ok := ok + 1; else problems := problems || 'the claim did not reach the business inbox'::text; end if;
  exception when others then reset role; problems := problems || ('wire claim: ' || sqlerrm); end;

  -- B. a holiday from the business ran out an hour ago, and it held an event meanwhile: Ord gets the note, Del none;
  --    biz_quiet still read
  begin
    perform set_config('request.jwt.claims', '{}', true);
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
    values (ord, biz, 'Zz58 night', now() - interval '2 days', 'America/Lima', 'Bar', 'Lima');
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at) values
      (ord, 'business', biz, 'all', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '4 days'),
      (del, 'business', biz, 'all', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '4 days');
    perform private.holiday_notes_due();
    if exists (select 1 from public.notifications where profile_id = ord and kind = 'holiday_over' and business_id = biz and (detail ->> 'events')::int = 1)
    then ok := ok + 1; else problems := problems || 'an ordinary member got no holiday note'::text; end if;
    if not exists (select 1 from public.notifications where profile_id = del and kind = 'holiday_over')
    then ok := ok + 1; else problems := problems || 'a member being deleted got a holiday note'::text; end if;
    src := regexp_replace((select prosrc from pg_proc where oid = 'private.holiday_notes_due()'::regprocedure), '--[^\n]*', '', 'g');
    if position('private.biz_quiet(' in src) > 0 and position('from public.businesses b' in src) > 0 then ok := ok + 1;
    else problems := problems || 'holiday_notes_due no longer reads biz_quiet or whether the business is gone'::text; end if;
  exception when others then problems := problems || ('holiday: ' || sqlerrm); end;

  -- E. the cover tick as before (ten weeks ahead, weekly issue on, Saturday 10:05): Ord (staff admin) gets it, Del none
  begin
    insert into private.admins (user_id, kind) values (ord, 'staff'), (del, 'staff') on conflict (user_id) do nothing;
    cur := private.wire_cover_week(now()); f := cur + 70;
    update public.wire_settings set weekly_on = true, weekly_from = cur - 7 where id;
    tick_at := private.wire_akl(f - 2) + interval '10 hours 5 minutes';
    perform private.wire_cover_tick(tick_at);
    if exists (select 1 from public.notifications where profile_id = ord and kind = 'wire_cover_due' and created_at = tick_at)
    then ok := ok + 1; else problems := problems || 'an ordinary admin got no cover notice'::text; end if;
    if not exists (select 1 from public.notifications where profile_id = del and kind = 'wire_cover_due')
    then ok := ok + 1; else problems := problems || 'an admin being deleted got the cover notice'::text; end if;
  exception when others then problems := problems || ('cover tick: ' || sqlerrm); end;

  -- D. the guard, built from pg_proc (comments left out): every function whose source inserts, updates or deletes
  --    notifications names private.may_send( or private.send_verdict(, or is in the named list: board_post,
  --    notifications_seen and team_invite_answer only mark notices seen; team_invite_withdraw and team_invites_expire
  --    only remove a team invite's notice. Run once as the database is, then with a throwaway writer that asks nothing,
  --    which it must name.
  begin
    for i in 1 .. 2 loop
      if i = 2 then
        execute $rogue$create function public.zz58_rogue(p uuid) returns void language sql as $f$
          insert into public.notifications (profile_id, kind) values (p, 'board_reply'); $f$$rogue$;
      end if;
      select array_agg(fn order by fn) into offenders from (
        select s.nspname || '.' || p.proname as fn, regexp_replace(p.prosrc, '--[^\n]*', '', 'g') as src
        from pg_proc p join pg_namespace s on s.oid = p.pronamespace
        where s.nspname not in ('pg_catalog', 'information_schema') and s.nspname not like 'pg_temp%' and s.nspname not like 'pg_toast%') q
      where q.src ~* '(insert\s+into|update|delete\s+from)\s+(public\.)?notifications\M'
        and position('private.may_send(' in q.src) = 0 and position('private.send_verdict(' in q.src) = 0
        and not (q.fn = any (allowed));
      if i = 1 then
        if offenders is null then ok := ok + 1; else problems := problems || ('writers of notifications that ask no check: ' || array_to_string(offenders, ', '))::text; end if;
      else
        if offenders is not null and 'public.zz58_rogue' = any (offenders) then ok := ok + 1;
        else problems := problems || 'the guard did not name a writer that asks no check'::text; end if;
      end if;
    end loop;   -- the throwaway writer goes with the rolled-back block
  exception when others then problems := problems || ('guard: ' || sqlerrm); end;

  -- D. every call of private.notify passes its kind as a literal, and every such kind is registered
  begin
    select coalesce(sum((select count(*) from regexp_matches(q.src, 'private\.notify\(', 'g'))), 0),
           coalesce(sum((select count(*) from regexp_matches(q.src, 'private\.notify\(\s*[^,]+,\s*''[a-z_]+''', 'g'))), 0)
    into calls, lits
    from (select regexp_replace(p.prosrc, '--[^\n]*', '', 'g') as src from pg_proc p join pg_namespace s on s.oid = p.pronamespace
          where s.nspname not in ('pg_catalog', 'information_schema')) q;
    select array_agg(distinct m[1]) into kinds
    from pg_proc p join pg_namespace s on s.oid = p.pronamespace,
         lateral regexp_matches(regexp_replace(p.prosrc, '--[^\n]*', '', 'g'), 'private\.notify\(\s*[^,]+,\s*''([a-z_]+)''', 'g') m
    where s.nspname not in ('pg_catalog', 'information_schema');
    if calls > 0 and calls = lits then ok := ok + 1;
    else problems := problems || ('calls of private.notify without a literal kind: ' || (calls - lits) || ' of ' || calls)::text; end if;
    select array_agg(k order by k) into offenders from unnest(kinds) k where not exists (select 1 from private.message_kinds m where m.kind = k);
    if offenders is null and cardinality(kinds) >= 7 then ok := ok + 1;
    else problems := problems || ('kinds passed to notify and not registered: ' || coalesce(array_to_string(offenders, ', '), 'none') || ' (read ' || coalesce(cardinality(kinds), 0) || ')')::text; end if;
  exception when others then problems := problems || ('notify kinds: ' || sqlerrm); end;

  -- F. the migration a second time: no function patched again, one row per kind
  begin
    select array_agg(md5(pg_get_functiondef(to_regprocedure(c))) order by c) into md5s from unnest(changed) c;
-- migration again
    select array_agg(md5(pg_get_functiondef(to_regprocedure(c))) order by c) into md5s2 from unnest(changed) c;
    if md5s = md5s2 and (select count(*) from private.message_kinds where kind = any (new_kinds)) = cardinality(new_kinds)
    then ok := ok + 1; else problems := problems || 'the second run patched a function again, or doubled a kind'::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;

  perform set_config('request.jwt.claims', '{}', true);
