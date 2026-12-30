-- Checks for the person_blocks_notices migration (new-look 58 part 2): what one member does as themselves makes no notice
-- for someone who has blocked them, nothing a business does is touched, and the one blocked can't tell.
-- People: Lee blocks Ben; Kit does the same things beside Ben and is not blocked. All three are on Kit's board. Ben runs a
-- business; so does Lee.
-- The heart of it is parts 3 and 4: Ben presses everything there is, after a block and after a disconnect. What he is
-- answered and can read must be the same; what reaches Lee must differ by Ben's notices alone.
-- Each part undoes itself by raising 'pn_undo'. Every check catches its own error, so run without the migration it lists
-- what fails instead of stopping.
-- declare: lee uuid; ben uuid; kit uuid; new1 uuid; brd uuid; brd2 uuid; brd3 uuid; post uuid; bpost uuid; lrep uuid; lrep2 uuid; bbiz uuid; lbiz uuid; ev uuid; lcard uuid; lcode uuid; j jsonb; b jsonb; x jsonb; miss text; k text; st text; n int; r record;

  perform set_config('request.jwt.claims', '{}', true);
  update private.join_form_settings set per_minute = 10000 where id;
  create or replace function pg_temp.pn_as(p uuid) returns void language plpgsql as $f$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated; end $f$;
  create or replace function pg_temp.pn_out() returns void language plpgsql as $f$ begin
    reset role; perform set_config('request.jwt.claims', '{}', true); end $f$;
  -- one call as one member: its answer, or its error
  create or replace function pg_temp.pn_call(p_me uuid, p_sql text, out o jsonb) language plpgsql as $f$
  declare msg text; code text; det text;
  begin
    begin
      perform pg_temp.pn_as(p_me);
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then
      get stacked diagnostics msg = message_text, code = returned_sqlstate, det = pg_exception_detail;
      o := jsonb_build_object('error', msg, 'code', code, 'detail', det);
    end;
    perform pg_temp.pn_out();
  end $f$;
  -- ids made during a run differ from the next run's: each becomes a #
  create or replace function pg_temp.pn_plain(p jsonb) returns text language sql as $f$
    select regexp_replace(regexp_replace(p::text, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', '#', 'g'), '"id": [0-9]+', '"id": #', 'g') $f$;
  -- the one check's answer to every kind, for these senders, by every route in
  create or replace function pg_temp.pn_verdicts(p_to uuid, p_kind text, p_from uuid, out o jsonb) language plpgsql as $f$
  begin
    select jsonb_object_agg(m.kind || ' ' || c, private.send_verdict(p_to, null, p_kind, p_from, m.kind, c)) into o
    from private.message_kinds m, unnest(array['app', 'email']) c;
  end $f$;

  lee := pg_temp.test_member('zz58n.lee', 'Lee', p_business => 'Zz58n Lee Works');
  ben := pg_temp.test_member('zz58n.ben', 'Ben', p_business => 'Zz58n Records');
  kit := pg_temp.test_member('zz58n.kit', 'Kit');
  select id into lbiz from public.businesses where created_by = lee;
  select id into bbiz from public.businesses where created_by = ben;
  select id, code into lcard, lcode from public.cards where profile_id = lee and kind = 'personal';
  insert into public.connections (requester, addressee, status, source, accepted_at) values
    (ben, lee, 'accepted', 'app', now()), (kit, lee, 'accepted', 'app', now()), (kit, ben, 'accepted', 'app', now());
  insert into public.business_follows (business_id, profile_id) values (bbiz, lee) on conflict do nothing;
  -- Kit's board, all three on it; Lee's own, where Lee moderates; Ben's own, where Ben moderates
  insert into public.boards (slug, name, created_by) values ('zz58n-' || substr(md5(random()::text), 1, 8), 'Zz58n Shared', kit) returning id into brd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (brd, kit, 'member', 'admin'), (brd, lee, 'moderator', 'admin'), (brd, ben, 'member', 'admin')
    on conflict (board_id, profile_id) do update set role = excluded.role;
  insert into public.boards (slug, name, created_by) values ('zz58n-' || substr(md5(random()::text), 1, 8), 'Zz58n of Lee', lee) returning id into brd2;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (brd2, lee, 'moderator', 'created') on conflict (board_id, profile_id) do update set role = 'moderator';
  insert into public.boards (slug, name, created_by) values ('zz58n-' || substr(md5(random()::text), 1, 8), 'Zz58n of Ben', ben) returning id into brd3;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (brd3, ben, 'moderator', 'created') on conflict (board_id, profile_id) do update set role = 'moderator';
  post := (pg_temp.pn_call(lee, format('public.board_post_create(%L, ''discussion'', ''Zz58n from Lee'', ''Anyone?'', null)', brd)) #>> '{}')::uuid;
  bpost := (pg_temp.pn_call(ben, format('public.board_post_create(%L, ''discussion'', ''Zz58n from Ben'', ''Anyone?'', null)', brd)) #>> '{}')::uuid;
  lrep := (pg_temp.pn_call(lee, format('public.board_reply_create(%L, ''Zz58n Lee answers'')', bpost)) #>> '{}')::uuid;
  update public.board_posts set created_at = now() - case when id = post then interval '2 hours' else interval '1 hour' end where id in (post, bpost);   -- one order
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ben, bbiz, 'Zz58n night', now() + interval '5 days', 'America/Lima', 'Bar', 'Lima') returning id into ev;
  update public.notifications set seen_at = now() where profile_id in (lee, ben, kit) and seen_at is null;

  -- p_who presses everything a member can press as themselves, after p_act: what they are answered, what they read after
  -- it, what reached Lee ({kind: how many}), and what stands on the board
  create or replace function pg_temp.pn_run(p_act text, p_who uuid, p_lee uuid, p_brd uuid, p_brd2 uuid, p_brd3 uuid, p_post uuid, p_bpost uuid, p_lrep uuid, p_lbiz uuid, out o jsonb) language plpgsql as $f$
  declare q text; a jsonb; got jsonb := '{}'; before_ bigint; mine uuid; ownp uuid;
  begin
    begin
      if p_act <> '' then
        a := pg_temp.pn_call(p_lee, p_act);
        if a ? 'error' then raise exception 'the act: %', a; end if;
      end if;
      select coalesce(max(id), 0) into before_ from public.notifications;
      foreach q in array array[
        'public.board_reply_create(%2$L, ''Zz58n a reply'')',
        'public.board_reply_create(%2$L, ''Zz58n @[Lee](m:%1$s) in a reply'')',
        'public.board_post_create(%4$L, ''discussion'', ''Zz58n a post'', ''Zz58n @[Lee](m:%1$s) in a post'', null)',
        'public.board_reply_create(%2$L, ''Zz58n @[Lee Works](b:%7$s) in a reply'')',
        'public.board_mark_answer(%3$L, %6$L)',
        'public.board_request_join(%5$L, ''Zz58n let me in'')',
        'public.board_invite_people(%8$L, array[%1$L]::uuid[])',
        'public.board_invite(%8$L, array[%1$L]::uuid[])',
        'public.board_report(%2$L, null, ''Zz58n a report'')',
        'public.board_post(%2$L)', 'public.board_posts_page(%4$L)', 'public.board_members_list(%4$L)', 'public.board_mention_search(%4$L, ''Lee'')',
        'public.board_view(%4$L)', 'public.board_view(%5$L)', 'public.board_view(%8$L)', 'public.my_boards()', 'public.my_notifications(100, true)', 'public.my_notification_count(true)',
        'public.my_invites()'] loop
        a := pg_temp.pn_call(p_who, format(q, p_lee, p_post, p_bpost, p_brd, p_brd2, p_lrep, p_lbiz, p_brd3));
        got := got || jsonb_build_object(q, a);
      end loop;
      o := jsonb_build_object('answers', got,
        'reached', (select coalesce(jsonb_object_agg(kind, c), '{}') from (select kind, sum(count) as c from public.notifications where profile_id = p_lee and id > before_ group by kind) t),
        'by', (select coalesce(jsonb_agg(distinct actor), '[]') from public.notifications where profile_id = p_lee and id > before_),
        'inbox', (select count(*) from public.business_inbox where business_id = p_lbiz and kind = 'board_mention'),
        'mentions', (select count(*) from public.board_mentions where profile_id = p_lee and by = p_who),
        'request', (select count(*) from public.board_requests where board_id = p_brd2 and profile_id = p_who and decided_at is null),
        'invites', (select count(*) from public.board_invites where board_id = p_brd3 and profile_id = p_lee),
        'lee reads', position('Zz58n a reply' in pg_temp.pn_call(p_lee, format('public.board_post(%L)', p_post))::text) > 0);
      raise exception 'pn_undo';
    exception when others then if sqlerrm <> 'pn_undo' then o := jsonb_build_object('broke', sqlerrm); end if; end;
    perform pg_temp.pn_out();
  end $f$;

  -- 1. the one check, kind by kind: the person Lee blocks is stopped for every kind but a sign-in and a role offer; every
  --    other sender, and Ben's own mail from Lee, is answered as before the block
  begin
    miss := null;
    j := jsonb_build_object('ben', pg_temp.pn_verdicts(lee, 'person', ben), 'kit', pg_temp.pn_verdicts(lee, 'person', kit), 'nobody', pg_temp.pn_verdicts(lee, null, null),
      'the business of Ben', pg_temp.pn_verdicts(lee, 'business', bbiz), 'the other way', pg_temp.pn_verdicts(ben, 'person', lee), 'Lee', pg_temp.pn_verdicts(lee, 'person', lee));
    x := pg_temp.pn_call(lee, format('public.member_block(%L)', ben));
    if x ->> 'state' is distinct from 'blocked' then miss := 'no block: ' || x::text; end if;
    b := jsonb_build_object('ben', pg_temp.pn_verdicts(lee, 'person', ben), 'kit', pg_temp.pn_verdicts(lee, 'person', kit), 'nobody', pg_temp.pn_verdicts(lee, null, null),
      'the business of Ben', pg_temp.pn_verdicts(lee, 'business', bbiz), 'the other way', pg_temp.pn_verdicts(ben, 'person', lee), 'Lee', pg_temp.pn_verdicts(lee, 'person', lee));
    for k in select jsonb_object_keys(j) loop
      if k <> 'ben' and j -> k is distinct from b -> k then miss := concat_ws(', ', miss, 'changed for ' || k); end if;
    end loop;
    select string_agg(e.key || ' ' || e.value, ', ') into k from jsonb_each_text(b -> 'ben') e join private.message_kinds m on m.kind = split_part(e.key, ' ', 1)
      where e.value is distinct from case when m.class in ('sign_in', 'account') or m.kind = 'team_invite' then j -> 'ben' ->> e.key else 'stopped' end;
    if k is not null then miss := concat_ws(', ', miss, k); end if;
    -- found by address too; and an account being deleted is still 'gone' first
    if private.send_verdict(null, 'zz58n.lee@example.test', 'person', ben, 'invites', 'email') <> 'stopped' then miss := concat_ws(', ', miss, 'by address'); end if;
    update public.profiles set deleting_at = now() where id = lee;
    if private.send_verdict(lee, null, 'person', ben, 'board_reply', 'app') <> 'gone' then miss := concat_ws(', ', miss, 'not gone first'); end if;
    update public.profiles set deleting_at = null where id = lee;
    -- unblocked: as at the start
    x := pg_temp.pn_call(lee, format('public.member_unblock(%L)', ben));
    if pg_temp.pn_verdicts(lee, 'person', ben) is distinct from j -> 'ben' then miss := concat_ws(', ', miss, 'not as before after an unblock'); end if;
    if miss is not null then raise exception '%', miss; end if;
    ok := ok + 1;
    raise exception 'pn_undo';
  exception when others then perform pg_temp.pn_out(); if sqlerrm <> 'pn_undo' then problems := problems || ('the one check: ' || sqlerrm); end if; end;

  -- 2. no mute and no holiday applies to a board notice: every kind notify passes is transactional, and someone Lee mutes
  --    (then is on holiday from) reaches Lee just as before
  begin
    miss := null;
    select string_agg(distinct m[1], ', ') into k from pg_proc p join pg_namespace z on z.oid = p.pronamespace,
      regexp_matches(p.prosrc, 'private\.notify\([^,]+,\s*''([a-z_]+)''', 'g') m
      where z.nspname in ('public', 'private') and not exists (select 1 from private.message_kinds c where c.kind = m[1] and c.class = 'transactional');
    if k is not null then miss := 'not transactional: ' || k; end if;
    j := pg_temp.pn_run('', kit, lee, brd, brd2, brd3, post, bpost, lrep, lbiz);
    if j ? 'broke' then miss := concat_ws(', ', miss, j ->> 'broke'); end if;
    foreach k in array array['muted', 'snoozed'] loop
      begin
        insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at)
        values (lee, 'person', kit, 'all', k, case when k = 'snoozed' then now() + interval '3 days' end, 'settings', now());
        x := pg_temp.pn_run('', kit, lee, brd, brd2, brd3, post, bpost, lrep, lbiz);
        raise exception 'pn_undo';
      exception when others then if sqlerrm <> 'pn_undo' then x := to_jsonb(sqlerrm); end if; end;
      if x -> 'reached' is distinct from j -> 'reached' then miss := concat_ws(', ', miss, k || ': ' || x::text); end if;
    end loop;
    if coalesce((j -> 'reached' ->> 'board_reply')::int, 0) = 0 or coalesce((j -> 'reached' ->> 'board_mention')::int, 0) = 0 then miss := concat_ws(', ', miss, 'nothing reached Lee: ' || (j ->> 'reached')); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('mutes and holidays: ' || miss); end if;
  exception when others then perform pg_temp.pn_out(); problems := problems || ('mutes and holidays: ' || sqlerrm); end;

  -- 3. Ben presses everything after a disconnect, then after a block. What he is answered and reads is the same
  j := pg_temp.pn_run(format('public.connection_remove((select id from public.connections where requester = %L and addressee = %L))', ben, lee), ben, lee, brd, brd2, brd3, post, bpost, lrep, lbiz);
  b := pg_temp.pn_run(format('public.member_block(%L)', ben), ben, lee, brd, brd2, brd3, post, bpost, lrep, lbiz);
  begin
    miss := null;
    if j ? 'broke' or b ? 'broke' then miss := concat_ws(' / ', j ->> 'broke', b ->> 'broke'); end if;
    for r in select e.key, e.value from jsonb_each(j -> 'answers') e loop
      if pg_temp.pn_plain(r.value) is distinct from pg_temp.pn_plain(b -> 'answers' -> r.key) then
        miss := concat_ws(', ', miss, r.key || ': ' || left(pg_temp.pn_plain(r.value), 150) || ' / ' || left(pg_temp.pn_plain(b -> 'answers' -> r.key), 150)); end if;
      if r.value ? 'error' then miss := concat_ws(', ', miss, r.key || ' is refused: ' || r.value::text); end if;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('Ben can tell: ' || miss); end if;
  exception when others then problems := problems || ('Ben can tell: ' || sqlerrm); end;

  -- 4. what reaches Lee: after a disconnect Ben's replies, mentions and answer; after a block none of them.
  --    The ask to join, the report and the mention of Lee's business reach Lee both times; the posts, the mentions, the ask to join and the
  --    business's inbox are kept both times; a board invite is made neither time
  begin
    miss := null;
    if not (j -> 'reached') ?& array['board_reply', 'board_mention', 'board_answer', 'board_request', 'board_report', 'business_mention'] then miss := 'after a disconnect: ' || (j ->> 'reached'); end if;
    if (select string_agg(q, ',' order by q) from jsonb_object_keys(b -> 'reached') q) is distinct from 'board_report,board_request,business_mention'
       or b -> 'reached' -> 'board_request' is distinct from j -> 'reached' -> 'board_request'
       or b -> 'reached' -> 'board_report' is distinct from j -> 'reached' -> 'board_report' or b -> 'reached' -> 'business_mention' is distinct from j -> 'reached' -> 'business_mention'
    then miss := concat_ws(', ', miss, 'after a block: ' || (b ->> 'reached')); end if;
    foreach k in array array['inbox', 'mentions', 'request', 'invites', 'lee reads'] loop
      if j -> k is distinct from b -> k then miss := concat_ws(', ', miss, k || ': ' || (j ->> k) || ' / ' || (b ->> k)); end if;
    end loop;
    if (b ->> 'inbox')::int <> 1 or (b ->> 'mentions')::int <> 2 or (b ->> 'request')::int <> 1 or (b ->> 'invites')::int <> 0 or not (b ->> 'lee reads')::boolean
    then miss := concat_ws(', ', miss, 'kept: ' || (b - 'answers')::text); end if;
    if b -> 'answers' -> 'public.board_invite_people(%8$L, array[%1$L]::uuid[])' is distinct from '{"invited": 0, "already": 0, "skipped": {"stopped": 0, "not_linked": 1, "unavailable": 0}}'::jsonb
    then miss := concat_ws(', ', miss, 'the board invite: ' || (b -> 'answers' ->> 'public.board_invite_people(%8$L, array[%1$L]::uuid[])')); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('what reaches Lee: ' || miss); end if;
  exception when others then problems := problems || ('what reaches Lee: ' || sqlerrm); end;

  -- 5. Kit, not blocked, reaches Lee as ever while Ben is blocked; a reply of Ben's doesn't add to Kit's waiting notice
  begin
    miss := null;
    x := pg_temp.pn_run(format('public.member_block(%L)', ben), kit, lee, brd, brd2, brd3, post, bpost, lrep, lbiz);
    j := pg_temp.pn_run('', kit, lee, brd, brd2, brd3, post, bpost, lrep, lbiz);
    if x ? 'broke' or x -> 'reached' is distinct from j -> 'reached' or not (x -> 'reached') ? 'board_reply' then miss := 'Kit: ' || (x - 'answers')::text; end if;
    perform pg_temp.pn_call(lee, format('public.member_block(%L)', ben));
    perform pg_temp.pn_call(kit, format('public.board_reply_create(%L, ''Zz58n one'')', post));
    perform pg_temp.pn_call(ben, format('public.board_reply_create(%L, ''Zz58n two'')', post));
    select count(*) into n from public.notifications where profile_id = lee and kind = 'board_reply' and post_id = post and seen_at is null and count = 1 and actor = kit and others = '{}';
    if n <> 1 then miss := concat_ws(', ', miss, 'the waiting notice changed'); end if;
    -- and Lee's replies reach Ben: a block is one way
    perform pg_temp.pn_call(lee, format('public.board_reply_create(%L, ''Zz58n three'')', bpost));
    if not exists (select 1 from public.notifications where profile_id = ben and kind = 'board_reply' and post_id = bpost and actor = lee and seen_at is null) then miss := concat_ws(', ', miss, 'Ben no longer hears of a reply'); end if;
    if miss is not null then raise exception '%', miss; end if;
    ok := ok + 1;
    raise exception 'pn_undo';
  exception when others then perform pg_temp.pn_out(); if sqlerrm <> 'pn_undo' then problems := problems || ('everyone else: ' || sqlerrm); end if; end;

  -- 6. what isn't one member to another still reaches Lee from Ben: a moderator's yes, an event invite (with who sent it;
  --    the note is part 8's), a role offer
  begin
    miss := null;
    perform pg_temp.pn_call(lee, format('public.member_block(%L)', ben));
    perform pg_temp.pn_call(lee, format('public.board_request_join(%L, ''Zz58n please'')', brd3));
    x := pg_temp.pn_call(ben, format('public.board_decide((select (q ->> ''id'')::uuid from jsonb_array_elements(public.board_requests(%L)) q limit 1), true)', brd3));
    if not exists (select 1 from public.notifications where profile_id = lee and kind = 'board_approved' and board_id = brd3 and actor = ben) then miss := 'the yes to join: ' || x::text; end if;
    x := pg_temp.pn_call(ben, format('public.invite_people_to_event(%L, null, array[%L]::uuid[], ''Zz58n come along'')', ev, lee));
    if not exists (select 1 from public.event_invites where event_id = ev and profile_id = lee and invited_by = ben) then miss := concat_ws(', ', miss, 'the event invite: ' || x::text); end if;
    x := pg_temp.pn_call(lee, 'public.my_invites()');
    if position('Zz58n come along' in x::text) > 0 or position('Ben' in x::text) = 0 then miss := concat_ws(', ', miss, 'who the event invite is from: ' || x::text); end if;
    x := pg_temp.pn_call(ben, format('public.team_invite(%L, %L, ''Door'')', bbiz, lee));
    if x ->> 'status' is distinct from 'invited' or not exists (select 1 from public.notifications where profile_id = lee and kind = 'team_invite' and actor = ben) then miss := concat_ws(', ', miss, 'the role offer: ' || x::text); end if;
    if miss is not null then raise exception '%', miss; end if;
    ok := ok + 1;
    raise exception 'pn_undo';
  exception when others then perform pg_temp.pn_out(); if sqlerrm <> 'pn_undo' then problems := problems || ('a business and a moderator: ' || sqlerrm); end if; end;

  -- 7. someone joins through Lee's card, passed on by Ben: the same after a block as after a disconnect, as read by Ben, by
  --    the one who joined and by Lee: connected to Lee, introduced by Ben
  miss := null; j := null; new1 := gen_random_uuid();
  foreach k in array array['public.connection_remove((select c.id from public.connections c where %1$L in (c.requester, c.addressee)))', 'public.member_block(%1$L)'] loop
    begin
      x := pg_temp.pn_call(lee, format(k, ben));
      if x ->> 'state' is distinct from (case when k like '%member_block%' then 'blocked' else 'removed' end) then miss := concat_ws(', ', miss, 'the act: ' || x::text); end if;
      insert into public.card_shares (tag, card_id, sharer_id, method) values ('zz58npass', lcard, ben, 'pass_copy');
      perform set_config('request.jwt.claims', '{"role":"anon"}', true);
      set local role anon;
      insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_card_code, src_tag, first_landing, utm, language, src_doors)
      values ('Zz58n', 'Joiner', 'zz58n.new@example.test', 'Lima', true, 'Yes', lcode, 'zz58npass', '/join.html', '{}', 'en', jsonb_build_array(jsonb_build_object('k', lcode, 't', 'zz58npass')));
      perform pg_temp.pn_out();
      update public.signups set approved = true, welcome_sent_at = now() where email = 'zz58n.new@example.test';
      insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
      values ('00000000-0000-0000-0000-000000000000', new1, 'authenticated', 'authenticated', 'zz58n.new@example.test', now(), now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());
      perform set_config('request.jwt.claims', json_build_object('sub', new1, 'role', 'authenticated', 'email', 'zz58n.new@example.test')::text, true);
      set local role authenticated;
      insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable, card_photo, auto_accept)
      values (new1, 'zz58n_joiner', 'Zz58n', 'New', 'Lima', 'Producer', 'en', false, false, false);
      perform pg_temp.pn_out();
      if not private.are_connected(new1, lee) or (select via_share is null from public.connections where requester = new1 and addressee = lee) then miss := concat_ws(', ', miss, 'not connected through the share'); end if;
      if (select count(*) from public.introductions where person_a = lee and person_b = new1 and introducer = ben) <> 1 then miss := concat_ws(', ', miss, 'not recorded once'); end if;
      b := '{}';
      for r in select * from (values ('Ben', ben), ('the one who joined', new1), ('Lee', lee)) v(who, id) loop
        b := b || jsonb_build_object(
          r.who || ', introductions', pg_temp.pn_call(r.id, '(select jsonb_agg(to_jsonb(t) - ''id'' order by to_jsonb(t) - ''id'') from public.introductions t)'),
          r.who || ', my_network', pg_temp.pn_call(r.id, '(select jsonb_agg(jsonb_build_array(e.key, v.value - ''id'', case when e.key <> ''intros'' then v.value end) order by e.key, v.value - ''id'', v.value)
            from public.my_network() t, jsonb_each(to_jsonb(t)) e, jsonb_array_elements(case when jsonb_typeof(e.value) = ''array'' and e.key <> ''contacts'' then e.value else ''[]'' end) v)'));
      end loop;
      raise exception 'pn_undo';
    exception when others then perform pg_temp.pn_out(); if sqlerrm <> 'pn_undo' then miss := concat_ws(', ', miss, sqlerrm); b := null; end if; end;
    if j is null then j := b;
    elsif j is distinct from b then
      select concat_ws(', ', miss, string_agg('differs: ' || e.key || ' ' || left(e.value::text, 300) || ' / ' || left((b -> e.key)::text, 300), '; ')) into miss from jsonb_each(j) e where e.value is distinct from b -> e.key;
    end if;
  end loop;
  if j::text like '%"error"%' or jsonb_typeof(j -> 'Ben, my_network') is distinct from 'array' then miss := concat_ws(', ', miss, 'nothing read: ' || left(j::text, 300)); end if;
  if miss is null then ok := ok + 1; else problems := problems || ('joining through a card Ben passed on: ' || left(miss, 1200)); end if;

  -- 8. the note on an event invite. Ben, for a business, invites Lee and Kit with a note. For Lee it is as if none was
  --    written, in the app, in the email and on a guest's page, while Lee blocks Ben, and for good on an invite sent while the
  --    block held; everything else of the invite is as it was, and Kit's is untouched
  miss := null;
  foreach k in array array['no block', 'blocked since', 'unblocked since', 'sent during a block that ended', 'sent after a block ended', 'Ben blocks Lee'] loop
    begin
      if k = 'Ben blocks Lee' then perform pg_temp.pn_call(ben, format('public.member_block(%L)', lee));
      elsif k <> 'no block' then perform pg_temp.pn_call(lee, format('public.member_block(%L)', ben)); end if;
      if k like 'un%' or k like 'sent%' then perform pg_temp.pn_call(lee, format('public.member_unblock(%L)', ben)); end if;
      execute 'update private.person_blocks set blocked_at = now() + $1, ended_at = case when ended_at is not null then now() + $2 end where blocker in ($3, $4)'
        using case when k = 'sent after a block ended' then interval '-2 hours' when k = 'sent during a block that ended' then interval '-1 hour' else interval '1 minute' end,
          case when k = 'sent after a block ended' then interval '-1 hour' else interval '1 hour' end, lee, ben;
      x := pg_temp.pn_call(ben, format('public.invite_people_to_event(%L, null, array[%L, %L]::uuid[], ''Zz58n come along'')', ev, lee, kit));
      insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, message) values
        (ev, 'Lee', 'zz58n.lee@example.test', ben, bbiz, 'Zz58n come along'), (ev, 'Someone', 'zz58n.someone@example.test', ben, bbiz, 'Zz58n come along');
      j := jsonb_build_object('app', (select v from jsonb_array_elements(pg_temp.pn_call(lee, 'public.my_invites()')) v where v ->> 'event_id' = ev::text),
        'app, Kit', (select v from jsonb_array_elements(pg_temp.pn_call(kit, 'public.my_invites()')) v where v ->> 'event_id' = ev::text));
      for r in select gi.link_token, gi.guest_name as who from public.guest_invites gi where gi.event_id = ev loop
        perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
        x := public.guest_invite_view(r.link_token); perform pg_temp.pn_out();
        j := j || jsonb_build_object('page, ' || r.who, x);
        if r.who = 'Lee' then j := j || jsonb_build_object('page, Lee signed in', pg_temp.pn_call(lee, format('public.guest_invite_view(%L)', r.link_token)), 'page, opened by Kit', pg_temp.pn_call(kit, format('public.guest_invite_view(%L)', r.link_token)),
          'page, opened by Ben', pg_temp.pn_call(ben, format('public.guest_invite_view(%L)', r.link_token))); end if;
      end loop;
      x := public.invite_emails_due(100);
      j := j || jsonb_build_object('email', (select v from jsonb_array_elements(x) v where v ->> 'event_id' = ev::text and v ->> 'profile_id' = lee::text),
        'email, Kit', (select v from jsonb_array_elements(x) v where v ->> 'event_id' = ev::text and v ->> 'profile_id' = kit::text));
      x := public.guest_invite_emails_due(100);
      j := j || jsonb_build_object('guest email', (select v from jsonb_array_elements(x) v where v ->> 'email' = 'zz58n.lee@example.test'), 'guest email, Someone', (select v from jsonb_array_elements(x) v where v ->> 'email' = 'zz58n.someone@example.test'));
      for r in select e.key, e.value from jsonb_each(j) e loop
        if r.value ->> 'from_name' is distinct from (case when r.key like 'app%' then 'Ben Zzmember' else r.value ->> 'from_name' end) or r.value ->> 'from_name' not like 'Ben%' or not r.value ? 'message' then miss := concat_ws(', ', miss, k || ', ' || r.key || ': ' || left(coalesce(r.value::text, 'nothing'), 200)); end if;
        if r.value ->> 'message' is distinct from (case when k in ('blocked since', 'sent during a block that ended') and r.key in ('app', 'email', 'guest email', 'page, Lee', 'page, Lee signed in') then null else 'Zz58n come along' end)
        then miss := concat_ws(', ', miss, k || ', ' || r.key || ': the note is ' || coalesce(r.value ->> 'message', 'left out')); end if;
      end loop;
      raise exception 'pn_undo';
    exception when others then if sqlerrm <> 'pn_undo' then miss := concat_ws(', ', miss, k || ': ' || sqlerrm); end if; end;
    perform pg_temp.pn_out();
  end loop;
  -- an email that was waiting when the block came goes without it; one tried before and tried again too
  begin
    perform pg_temp.pn_call(ben, format('public.invite_people_to_event(%L, null, array[%L]::uuid[], ''Zz58n come along'')', ev, lee));
    perform pg_temp.pn_call(lee, format('public.member_block(%L)', ben));
    select v into x from jsonb_array_elements(public.invite_emails_due(100)) v where v ->> 'event_id' = ev::text and v ->> 'profile_id' = lee::text;
    if x is null or x ->> 'message' is not null then miss := concat_ws(', ', miss, 'a waiting email: ' || coalesce(x ->> 'message', 'none')); end if;
    raise exception 'pn_undo';
  exception when others then if sqlerrm <> 'pn_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
  perform pg_temp.pn_out();
  foreach k in array array['anon', 'authenticated'] loop
    if has_column_privilege(k, 'public.event_invites', 'message', 'SELECT') then miss := concat_ws(', ', miss, k || ' reads the column'); end if;
    if to_regprocedure('private.note_held_back(uuid,uuid,timestamptz)') is null or has_function_privilege(k, to_regprocedure('private.note_held_back(uuid,uuid,timestamptz)'), 'EXECUTE') then miss := concat_ws(', ', miss, k || ' may ask'); end if;
  end loop;
  if miss is null then ok := ok + 1; else problems := problems || ('the note: ' || left(miss, 1800)); end if;

  -- 9. Ben invites Lee after a disconnect and after a block: the answer, who is invited, the numbers and the invite's row are
  --    the same to him
  miss := null; j := null;
  foreach k in array array['public.connection_remove((select c.id from public.connections c where %1$L in (c.requester, c.addressee)))', 'public.member_block(%1$L)'] loop
    begin
      x := pg_temp.pn_call(lee, format(k, ben));
      if x ->> 'state' is distinct from (case when k like '%member_block%' then 'blocked' else 'removed' end) then miss := concat_ws(', ', miss, 'the act: ' || x::text); end if;
      b := jsonb_build_object('answer', pg_temp.pn_call(ben, format('public.invite_people_to_event(%L, null, array[%L, %L]::uuid[], ''Zz58n come along'')', ev, lee, kit)),
        'again', pg_temp.pn_call(ben, format('public.invite_people_to_event(%L, null, array[%L, %L]::uuid[], ''Zz58n come along'')', ev, lee, kit)));
      n := jsonb_array_length(public.invite_emails_due(100));
      b := b || jsonb_build_object('emails', n, 'people', pg_temp.pn_call(ben, format('public.event_invite_people(%L)', ev)), 'numbers', pg_temp.pn_call(ben, format('public.event_invite_stats(%L)', ev)),
        'rows', pg_temp.pn_call(ben, format('(select jsonb_agg(jsonb_build_array(i.profile_id, i.invited_by, i.business_id, i.created_at, i.seen_at) order by i.profile_id) from public.event_invites i where i.event_id = %L)', ev)));
      raise exception 'pn_undo';
    exception when others then if sqlerrm <> 'pn_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
    perform pg_temp.pn_out();
    if j is null then j := b; elsif j is distinct from b then miss := concat_ws(', ', miss, left(j::text, 700) || ' / ' || left(b::text, 700)); end if;
  end loop;
  if j::text like '%"error"%' or (j -> 'answer' ->> 'invited')::int is distinct from 2 or jsonb_array_length(j -> 'people') is distinct from 2 or jsonb_array_length(j -> 'rows') is distinct from 2 then miss := concat_ws(', ', miss, 'nothing sent: ' || left(j::text, 500)); end if;
  if miss is null then ok := ok + 1; else problems := problems || ('Ben can tell from an invite: ' || miss); end if;

  -- 10. an account is deleted. What a block kept from Lee stays away from her when Ben's goes, and from her address when
  --     hers does: the notes of the invites it was held back from. Ben, saved by her, is hers and is listed again. Nobody else's note goes, and with
  --     no block, or only Ben's own, everything stays
  miss := null;
  insert into public.business_members (business_id, profile_id, role) values (bbiz, kit, 'admin') on conflict (business_id, profile_id) do update set role = 'admin';
  insert into public.work_emails (profile_id, email, title) values (lee, 'zz58n.lee.work@example.test', 'Door'), (lee, 'zz58n.lee.three@example.test', 'Door');
  foreach k in array array['no block, Ben goes', 'blocked, Ben goes', 'ended, Ben goes', 'Ben blocks, Ben goes', 'no block, Lee goes', 'blocked, Lee goes', 'blocked, Kit goes'] loop
    begin
      if k like 'Ben blocks%' then perform pg_temp.pn_call(ben, format('public.member_block(%L)', lee));
      elsif k not like 'no block%' then perform pg_temp.pn_call(lee, format('public.member_block(%L)', ben)); end if;
      perform pg_temp.pn_call(lee, format('public.contact_save(%L)', ben));
      if k like 'ended%' then   -- sent while it held, and it has ended since
        perform pg_temp.pn_call(lee, format('public.member_unblock(%L)', ben));
        execute 'update private.person_blocks set blocked_at = now() - interval ''1 hour'', ended_at = now() + interval ''1 hour'' where blocker = $1' using lee;
      end if;
      perform pg_temp.pn_call(ben, format('public.invite_people_to_event(%L, null, array[%L, %L]::uuid[], ''Zz58n come along'')', ev, lee, kit));
      insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, message) values
        (ev, 'Lee', 'zz58n.lee@example.test', ben, bbiz, 'Zz58n come along'), (ev, 'Lee', 'zz58n.lee.work@example.test', ben, bbiz, 'Zz58n come along'),
        (ev, 'Someone', 'zz58n.someone@example.test', ben, bbiz, 'Zz58n come along'), (ev, 'Lee', 'zz58n.lee.three@example.test', kit, bbiz, 'Zz58n from Kit');
      delete from auth.users where id = case when k like '%Ben goes' then ben when k like '%Lee goes' then lee else kit end;
      j := '{}';
      if k not like '%Lee goes' then
        j := j || jsonb_build_object('app', (select v ->> 'message' from jsonb_array_elements(pg_temp.pn_call(lee, 'public.my_invites()')) v where v ->> 'event_id' = ev::text),
          'email', (select v ->> 'message' from jsonb_array_elements(public.invite_emails_due(100)) v where v ->> 'event_id' = ev::text and v ->> 'profile_id' = lee::text),
          'contacts', (select v ->> 'id' from jsonb_array_elements(pg_temp.pn_call(lee, 'public.my_contacts_table(p_limit => 500)') -> 'rows') v where v ->> 'id' = ben::text));
      end if;
      for r in select gi.link_token, gi.guest_email, gi.invited_by from public.guest_invites gi where gi.event_id = ev and gi.business_id = bbiz loop
        perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
        x := public.guest_invite_view(r.link_token); perform pg_temp.pn_out();
        if x is null then miss := concat_ws(', ', miss, k || ': no page for ' || r.guest_email); end if;
        j := j || jsonb_build_object('page ' || r.guest_email, x ->> 'message');
      end loop;
      for r in select v ->> 'email' as email, v ->> 'message' as message, v ->> 'from_name' as who from jsonb_array_elements(public.guest_invite_emails_due(100)) v where v ->> 'event_id' = ev::text loop
        j := j || jsonb_build_object('guest email ' || r.email, r.message);
      end loop;
      -- a note held back is null; every other is there
      for r in select e.key, e.value from jsonb_each_text(j) e where e.key <> 'contacts' loop
        if (r.value is null) is distinct from ((k like 'blocked%' or k like 'ended%') and r.key in ('app', 'email', 'page zz58n.lee@example.test', 'page zz58n.lee.work@example.test', 'guest email zz58n.lee@example.test', 'guest email zz58n.lee.work@example.test'))
        then miss := concat_ws(', ', miss, k || ', ' || r.key || ': the note is ' || coalesce(r.value, 'gone')); end if;
      end loop;
      if j ? 'contacts' and (j ->> 'contacts' is null) is distinct from (k = 'blocked, Kit goes') then miss := concat_ws(', ', miss, k || ': Ben in her contacts, ' || coalesce(j ->> 'contacts', 'no')); end if;
      if not j ? 'page zz58n.someone@example.test' or not j ? 'guest email zz58n.someone@example.test' or not j ? 'guest email zz58n.lee.work@example.test' then miss := concat_ws(', ', miss, k || ': nothing to compare ' || left(j::text, 300)); end if;
      raise exception 'pn_undo';
    exception when others then if sqlerrm <> 'pn_undo' then miss := concat_ws(', ', miss, k || ': ' || sqlerrm); end if; end;
    perform pg_temp.pn_out();
  end loop;
  foreach k in array array['anon', 'authenticated'] loop
    foreach st in array array['private.note_held_back_at(text,uuid,timestamptz)', 'private.block_before_account_goes(uuid)'] loop
      if to_regprocedure(st) is null or has_function_privilege(k, to_regprocedure(st), 'EXECUTE') then miss := concat_ws(', ', miss, k || ' and ' || st); end if;
    end loop;
  end loop;
  if miss is null then ok := ok + 1; else problems := problems || ('after an account goes: ' || left(miss, 1800)); end if;
