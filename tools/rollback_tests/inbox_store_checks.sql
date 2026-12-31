-- Checks for the inbox_store migration (new-look 106 part 1): the inbox's store, and the one writer of its messages.
-- People: Wri writes; Ord gets (runs Zz106 Biz, moderates the board); Del's account is being deleted; Hol is on hold; Sto
-- stopped Zz106 Biz; Vac is on holiday from it; Off has every email off; Blo blocks Wri.
-- Before the migration runs: one old message of each kind, waiting things the old ones are about, an item in the
-- business's inbox, and every answer of the one check for every kind, both channels, each of these people and addresses,
-- and four senders.
--   A. the rows: as many after as before, nothing old changed but the new columns, today's three reads answer the same
--   B. what an old message points at
--   C. every answer of the one check for a person is the same; what it answers about a business's inbox
--   D. each kind has its place and type; a new kind is one row
--   E. the writer: who is refused, what raises, what is kept
--   F. folding: unread, read, Done, a line with no place
--   G. the functions a member's action calls, and the jobs, through the writer
--   H. closed to members; the migration a second time changes nothing
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: wri uuid; ord uuid; del uuid; hol uuid; sto uuid; vac uuid; off_ uuid; blo uuid; biz uuid; bd uuid; bd2 uuid; post uuid; ppost uuid; ev uuid; snd uuid; prm uuid; clm uuid; inv uuid; oldinv uuid; req uuid; rpt uuid; cons uuid; nid bigint; nid2 bigint; j jsonb; j2 jsonb; n int; n2 int; x text; k text; rec record; line public.notifications; md5s text; md5s2 text; b boolean; f date; tick_at timestamptz;

-- before:
  perform set_config('request.jwt.claims', '{}', true);
  update private.join_form_settings set per_minute = 10000 where id;
  create or replace function pg_temp.ib_as(p uuid) returns void language plpgsql as $f$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated; end $f$;
  create or replace function pg_temp.ib_out() returns void language plpgsql as $f$ begin
    reset role; perform set_config('request.jwt.claims', '{}', true); end $f$;
  wri := pg_temp.test_member('zz106.wri', 'Wri');
  ord := pg_temp.test_member('zz106.ord', 'Ord', p_business => 'Zz106 Biz');
  del := pg_temp.test_member('zz106.del', 'Del');
  hol := pg_temp.test_member('zz106.hol', 'Hol');
  sto := pg_temp.test_member('zz106.sto', 'Sto');
  vac := pg_temp.test_member('zz106.vac', 'Vac');
  off_ := pg_temp.test_member('zz106.off', 'Off');
  blo := pg_temp.test_member('zz106.blo', 'Blo');
  select id into biz from public.businesses where created_by = ord;
  update public.profiles set deleting_at = now() where id = del;
  insert into private.account_holds (member) values (hol);
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at) values
    (sto, 'business', biz, 'all', 'muted', null, 'settings', now()),
    (vac, 'business', biz, 'all', 'snoozed', now() + interval '3 days', 'settings', now());
  perform pg_temp.ib_as(off_); perform public.set_email_kind('all', false); perform pg_temp.ib_out();
  insert into private.person_blocks (blocker, blocked) values (blo, wri);
  insert into public.email_blocks (email, reason) values ('zz106.bounced@example.test', 'bounced');
  insert into public.boards (slug, name, created_by) values ('zz106-' || substr(md5(random()::text), 1, 8), 'Zz106 board', ord) returning id into bd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, ord, 'moderator', 'created'), (bd, wri, 'member', 'admin')
    on conflict (board_id, profile_id) do update set role = excluded.role;
  insert into public.board_posts (board_id, author, kind, title, body) values (bd, ord, 'discussion', 'Zz106 a question', 'Anyone?') returning id into post;
  insert into public.board_bells (profile_id, post_id, scope, source) values (ord, post, 'all', 'auto') on conflict do nothing;
  -- old rows, as they were written before there was a place: one of each kind, half of them seen
  insert into public.team_invites (business_id, profile_id, invited_by, title) values (biz, wri, ord, 'Old') returning id into oldinv;
  insert into public.board_requests (board_id, profile_id) values (bd, vac) returning id into req;
  insert into public.board_reports (post_id, reporter) values (post, sto) returning id into rpt;
  insert into public.notifications (profile_id, kind, board_id, post_id, actor, business_id, detail, seen_at, created_at)
  select v.p, v.k, v.bd, v.po, v.a, v.bz, v.d, case when v.seen then now() end, now() - (v.o || ' minutes')::interval
  from (values
    (ord, 'board_reply', bd, post, wri, null::uuid, null::jsonb, true, 1), (ord, 'board_mention', bd, post, wri, null, null, false, 2),
    (ord, 'board_answer', bd, post, wri, null, null, true, 3), (ord, 'board_request', bd, null, vac, null, null, false, 0),
    (ord, 'board_approved', bd, null, wri, null, null, true, 5), (ord, 'board_invite', bd, null, wri, null, null, false, 6),
    (ord, 'board_report', bd, post, sto, null, null, true, 0), (ord, 'business_mention', bd, post, wri, biz, null, false, 8),
    (ord, 'business_claim', null, null, wri, biz, null, true, 9), (ord, 'wire_cover_due', null, null, null, null, null, false, 10),
    (ord, 'holiday_over', null, null, null, biz, '{"events": 1}', false, 11),
    (wri, 'team_invite', null, null, ord, biz, jsonb_build_object('invite', oldinv, 'title', 'Old'), false, 12)) v(p, k, bd, po, a, bz, d, seen, o);
  insert into public.business_inbox (business_id, kind, board_id, post_id, from_profile, excerpt) values (biz, 'board_mention', bd, post, wri, 'Zz106 old');
  -- what stands now: the rows, the three reads, the one check
  create temp table ib_rows as
    select 'notifications' as t, to_jsonb(q) - array['done_at', 'place', 'event_id', 'points_kind', 'points_id', 'gone_at'] as v from public.notifications q
    union all select 'business_inbox', to_jsonb(q) from public.business_inbox q;
  create or replace function pg_temp.ib_reads(p uuid, out o jsonb) language plpgsql as $f$ begin
    perform pg_temp.ib_as(p);
    o := jsonb_build_object('list', public.my_notifications(), 'all', public.my_notifications(100, true), 'n', public.my_notification_count(), 'n all', public.my_notification_count(true));
    perform pg_temp.ib_out();
  end $f$;
  j := jsonb_build_object('ord', pg_temp.ib_reads(ord), 'wri', pg_temp.ib_reads(wri));
  create temp table ib_who as
    select * from (values ('wri', wri, null::text), ('ord', ord, null), ('del', del, null), ('hol', hol, null), ('sto', sto, null), ('vac', vac, null), ('off', off_, null),
      ('blo', blo, null), ('nobody', null, null), ('made up', gen_random_uuid(), null), ('sto by address', null, 'zz106.sto@example.test'), ('a guest', null, 'zz106.guest@example.test'),
      ('a bounced guest', null, 'zz106.bounced@example.test'), ('no address', null, 'not one')) v(who, id, em);
  create or replace function pg_temp.ib_verdicts(p_wri uuid, p_biz uuid) returns table (key text, answer text) language sql as $f$
    select concat_ws(' ', w.who, m.kind, c, s.n), private.send_verdict(w.id, w.em, s.k, s.id, m.kind, c)
    from ib_who w, private.message_kinds m, unnest(array['app', 'email']) c,
      (values ('from nobody', null::text, null::uuid), ('from Wri', 'person', p_wri), ('from a person with no id', 'person', null), ('from the business', 'business', p_biz)) s(n, k, id) $f$;
  create temp table ib_verdicts_before as select * from pg_temp.ib_verdicts(wri, biz);
-- end before

  -- A. the rows and the reads
  begin
    select count(*) into n from ib_rows;
    select (select count(*) from public.notifications) + (select count(*) from public.business_inbox) into n2;
    if n = n2 and n >= 13 then ok := ok + 1; else problems := problems || ('rows before and after: ' || n || ', ' || n2); end if;
    select count(*) into n2 from ib_rows o where not exists (
      select 1 from public.notifications q where o.t = 'notifications' and to_jsonb(q) - array['done_at', 'place', 'event_id', 'points_kind', 'points_id', 'gone_at'] = o.v
      union all select 1 from public.business_inbox q where o.t = 'business_inbox' and to_jsonb(q) = o.v);
    if n2 = 0 then ok := ok + 1; else problems := problems || ('old rows changed: ' || n2); end if;
    j2 := jsonb_build_object('ord', pg_temp.ib_reads(ord), 'wri', pg_temp.ib_reads(wri));
    if j = j2 and jsonb_array_length(j -> 'ord' -> 'all') = 11 and jsonb_array_length(j -> 'ord' -> 'list') = 10 and (j -> 'ord' ->> 'n all')::int = 6 and (j -> 'ord' ->> 'n')::int = 5
    then ok := ok + 1; else problems := problems || ('today''s reads changed: ' || left(j2::text, 300)); end if;
    if not exists (select 1 from public.notifications where profile_id in (ord, wri) and (place is not null or done_at is not null or gone_at is not null))
    then ok := ok + 1; else problems := problems || 'an old message was given a place, Done or gone'::text; end if;
  exception when others then perform pg_temp.ib_out(); problems := problems || ('rows: ' || sqlerrm); end;

  -- B. what an old message points at
  begin
    select string_agg(q.kind || ' ' || q.points_kind || ' ' || (q.points_id in (oldinv, req, rpt)), ', ' order by q.kind) into x from public.notifications q where q.profile_id in (ord, wri) and q.points_id is not null;
    if x = 'board_report board_report true, board_request board_request true, team_invite team_invite true' then ok := ok + 1;
    else problems := problems || ('what old messages point at: ' || coalesce(x, 'nothing')); end if;
  exception when others then problems := problems || ('old messages point at: ' || sqlerrm); end;

  -- C. the one check
  begin
    select count(*), count(*) filter (where a.answer is distinct from o.answer), string_agg(o.key || ': ' || o.answer || ' / ' || coalesce(a.answer, 'none'), ', ') filter (where a.answer is distinct from o.answer)
      into n, n2, x from ib_verdicts_before o left join pg_temp.ib_verdicts(wri, biz) a using (key);
    select string_agg(distinct answer, ',' order by answer) into k from ib_verdicts_before;
    if n >= 2500 and n2 = 0 and k = 'blocked,gone,holiday,no_address,off,ok,on_hold,stopped' then ok := ok + 1;
    else problems := problems || ('answers for a person changed: ' || n2 || ' of ' || n || ' (' || k || ') ' || coalesce(left(x, 300), '')); end if;
    -- a business's inbox: a business that is there, whoever sends it; not one that isn't, nor a person, nor nobody
    select string_agg(m.kind, ', ') into x from private.message_kinds m, (values ('person', wri), (null, null), ('business', biz)) s(k, id)
      where private.send_verdict(biz, null, s.k, s.id, m.kind, 'business_inbox') is distinct from 'ok'
         or private.send_verdict(gen_random_uuid(), null, s.k, s.id, m.kind, 'business_inbox') is distinct from 'gone'
         or private.send_verdict(ord, 'zz106.ord@example.test', s.k, s.id, m.kind, 'business_inbox') is distinct from 'gone'
         or private.send_verdict(null, null, s.k, s.id, m.kind, 'business_inbox') is distinct from 'gone'
         or private.may_send(biz, null, s.k, s.id, m.kind, 'business_inbox') is distinct from true;
    if x is null then ok := ok + 1; else problems := problems || ('about a business''s inbox: ' || x); end if;
    for k, x in select * from (values ('zz106_no_such', 'business_inbox'), ('zz106_no_such', 'app'), ('board_reply', 'zz106_channel'), ('board_reply', null)) v loop
      begin
        perform private.send_verdict(biz, null, null, null, k, x);
        problems := problems || ('the check answered for ' || k || ' on ' || coalesce(x, 'no channel'));
      exception when raise_exception then ok := ok + 1; end;
    end loop;
  exception when others then problems := problems || ('the one check: ' || sqlerrm); end;

  -- D. places and types
  begin
    select string_agg(m.kind || ' ' || m.place || ' ' || m.filter_type, ', ' order by m.kind) into x from private.message_kinds m where m.kind = any (array['team_invite', 'board_request', 'board_report',
      'board_reply', 'board_approved', 'wire_cover_due', 'business_claim', 'inbox_welcome', 'board_mention', 'business_mention', 'board_invite', 'board_answer', 'wire_note', 'holiday_over']);
    if x = 'board_answer everything boards, board_approved priority boards, board_invite everything boards, board_mention everything mentions, board_reply priority boards, board_report priority boards, '
        || 'board_request priority boards, business_claim priority wires, business_mention everything mentions, holiday_over everything other, inbox_welcome priority other, team_invite priority other, '
        || 'wire_cover_due priority wires, wire_note everything wires' then ok := ok + 1; else problems := problems || ('places: ' || coalesce(x, 'none')); end if;
    if (select class from private.message_kinds where kind = 'inbox_welcome') = 'transactional' and (select class from private.message_kinds where kind = 'welcome') = 'sign_in'
       and not exists (select 1 from public.notifications q join private.message_kinds m using (kind) where m.place is null)
    then ok := ok + 1; else problems := problems || 'the welcome''s kind, or a message whose kind has no place'::text; end if;
    begin
      execute $q$insert into private.message_kinds (kind, class, about, place) values ('zz106_half', 'transactional', 'A place and no type.', 'priority')$q$;
      problems := problems || 'a kind with a place and no type was taken'::text;
    exception when check_violation then ok := ok + 1; end;
    -- a new kind: one row and one call
    execute $q$insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about, place, filter_type) values
      ('zz106_new', 'transactional', null, true, false, 'A test.', 'everything', 'events'), ('zz106_chosen', 'chosen', 'news', true, true, 'A test.', 'everything', 'events'),
      ('zz106_email', 'transactional', null, true, false, 'A test.', null, null)$q$;
    b := private.message_make('zz106_new', p_to => ord);
    if b and exists (select 1 from public.notifications where profile_id = ord and kind = 'zz106_new' and place = 'everything') then ok := ok + 1;
    else problems := problems || 'a new kind needs more than its row'::text; end if;
  exception when others then problems := problems || ('kinds: ' || sqlerrm); end;

  -- E. the writer
  -- who gets none: {kind, who, from the business?} -> made or not
  for rec in select * from (values
      ('an account being deleted', 'zz106_new', del, false, false), ('someone on hold', 'zz106_new', hol, false, false), ('somebody made up', 'zz106_new', gen_random_uuid(), false, false),
      ('stopped the business, a chosen kind', 'zz106_chosen', sto, true, false), ('stopped the business, a transactional kind', 'zz106_new', sto, true, true),
      ('stopped the business, a chosen kind from nobody', 'zz106_chosen', sto, false, true),
      ('on holiday from the business, a chosen kind', 'zz106_chosen', vac, true, false), ('on holiday, a place on its team', 'team_invite', vac, true, true),
      ('stopped the business, a place on its team', 'team_invite', sto, true, false),
      ('every email off', 'zz106_chosen', off_, true, true), ('an ordinary member', 'zz106_chosen', wri, true, true)) v(what, kind, who, from_biz, made) loop
    begin
      select count(*) into n from public.notifications;
      b := private.message_make(rec.kind, p_to => rec.who, p_sender_kind => case when rec.from_biz then 'business' end, p_sender => case when rec.from_biz then biz end, p_business => biz);
      select count(*) - n into n2 from public.notifications;
      if b = rec.made and n2 = rec.made::int then ok := ok + 1; else problems := problems || (rec.what || ': answered ' || coalesce(b::text, 'null') || ', made ' || n2); end if;
    exception when others then problems := problems || (rec.what || ': ' || sqlerrm); end;
  end loop;
  begin
    if not private.message_make('zz106_new', p_to => blo, p_sender_kind => 'person', p_sender => wri, p_actor => wri) and private.message_make('zz106_new', p_to => blo, p_actor => wri)
    then ok := ok + 1; else problems := problems || 'someone the receiver blocks as the sender, or only as who it is about'::text; end if;
  exception when others then problems := problems || ('blocked sender: ' || sqlerrm); end;
  -- what raises, and makes nothing
  select (select count(*) from public.notifications) + (select count(*) from public.business_inbox) into n;
  for k, x in select * from (values
      ('an unregistered kind', format('''zz106_no_such'', p_to => %L', ord)), ('an unregistered kind, a business', format('''zz106_no_such'', p_to_business => %L', biz)), ('no kind', format('null, p_to => %L', ord)),
      ('an email kind', format('''zz106_email'', p_to => %L', ord)), ('for nobody', '''zz106_new'''), ('for both', format('''zz106_new'', p_to => %L, p_to_business => %L', ord, biz)),
      ('an event in a business''s inbox', format('''wire_note'', p_to_business => %L, p_event => gen_random_uuid()', biz)), ('a place in a business''s inbox', format('''wire_note'', p_to_business => %L, p_place => ''priority''', biz)),
      ('an excerpt for a member', format('''zz106_new'', p_to => %L, p_excerpt => ''a''', ord)), ('a place that isn''t one', format('''zz106_new'', p_to => %L, p_place => ''top''', ord)),
      ('half of what it points at', format('''zz106_new'', p_to => %L, p_points_kind => ''a''', ord))) v loop
    begin
      execute 'select private.message_make(' || x || ')';
      problems := problems || (k || ' was taken');
    exception when raise_exception or check_violation then ok := ok + 1; when others then problems := problems || (k || ': ' || sqlerrm); end;
  end loop;
  begin
    begin
      insert into public.notifications (profile_id, kind) values (ord, 'zz106_no_such');
      problems := problems || 'a row of an unregistered kind was taken'::text;
    exception when foreign_key_violation then ok := ok + 1; end;
    select (select count(*) from public.notifications) + (select count(*) from public.business_inbox) into n2;
    if n = n2 then ok := ok + 1; else problems := problems || 'a call that raised left a row'::text; end if;
    -- for the caller too: the welcome is a message to yourself. private.notify still tells nobody of what they did
    perform set_config('request.jwt.claims', json_build_object('sub', ord, 'role', 'authenticated')::text, true);
    b := private.message_make('inbox_welcome', p_to => ord);
    select count(*) into n from public.notifications where profile_id = ord and kind = 'board_mention';
    perform private.notify(ord, 'board_mention', bd, post, null);
    perform private.notify(null, 'board_mention', bd, post, null);
    select count(*) into n2 from public.notifications where profile_id = ord and kind = 'board_mention';
    perform set_config('request.jwt.claims', '{}', true);
    if b and n = n2 and exists (select 1 from public.notifications where profile_id = ord and kind = 'inbox_welcome' and place = 'priority' and seen_at is null and actor is null) then ok := ok + 1;
    else problems := problems || 'a message to the caller'::text; end if;
    -- everything it is given is kept
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (ord, biz, 'Zz106 night', now() + interval '5 days', 'America/Lima', 'Bar', 'Lima') returning id into ev;
    inv := gen_random_uuid();
    b := private.message_make('zz106_new', p_to => ord, p_actor => wri, p_business => biz, p_event => ev, p_board => bd, p_post => post, p_points_kind => 'zz106_ask', p_points_id => inv,
      p_detail => '{"a": 1}', p_place => 'priority', p_at => now() - interval '1 hour');
    select * into line from public.notifications where points_kind = 'zz106_ask';
    if b and line.points_id = inv and line.event_id = ev and line.business_id = biz and line.board_id = bd and line.post_id = post and line.actor = wri and line.detail = '{"a": 1}'
       and line.place = 'priority' and line.created_at = now() - interval '1 hour' and line.count = 1 and line.done_at is null and line.gone_at is null and line.seen_at is null
    then ok := ok + 1; else problems := problems || ('what it was given: ' || coalesce(to_jsonb(line)::text, 'no row')); end if;
    -- a business that is there, and one that isn't
    b := private.message_make('business_mention', p_to_business => biz, p_sender_kind => 'person', p_sender => wri, p_actor => wri, p_board => bd, p_post => post, p_excerpt => 'Zz106 item');
    if b
       and not private.message_make('business_mention', p_to_business => gen_random_uuid(), p_actor => wri)
       and (select count(*) from public.business_inbox where excerpt = 'Zz106 item' and kind = 'board_mention' and business_id = biz and from_profile = wri and board_id = bd and post_id = post and handled_at is null) = 1
    then ok := ok + 1; else problems := problems || 'an item for a business'::text; end if;
  exception when others then perform pg_temp.ib_out(); problems := problems || ('the writer: ' || sqlerrm); end;

  -- F. folding. Ord's old line about the post was seen before there was a place: the first new reply folds into it
  begin
    select id into nid from public.notifications where profile_id = ord and kind = 'board_reply' and post_id = post;
    perform pg_temp.ib_as(wri); perform public.board_reply_create(post, 'Zz106 one'); perform pg_temp.ib_out();
    select count(*) into n from public.notifications where profile_id = ord and kind = 'board_reply' and post_id = post;
    select * into line from public.notifications where id = nid;
    if n = 1 and line.seen_at is null and line.count = 1 and line.place = 'priority' and line.others = '{}' and line.actor = wri and line.created_at = now() then ok := ok + 1;
    else problems := problems || ('a reply after a read line: ' || n || ' lines, ' || to_jsonb(line)::text); end if;
    -- unread: it counts up, and keeps who else
    insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, vac, 'member', 'admin') on conflict do nothing;
    perform pg_temp.ib_as(vac); perform public.board_reply_create(post, 'Zz106 two'); perform pg_temp.ib_out();
    perform pg_temp.ib_as(wri); perform public.board_reply_create(post, 'Zz106 three'); perform pg_temp.ib_out();
    select * into line from public.notifications where id = nid;
    if line.count = 3 and line.actor = wri and line.others @> array[wri, vac] and cardinality(line.others) = 2 and line.reply_id = (select id from public.board_replies where post_id = post and body = 'Zz106 three')
    then ok := ok + 1; else problems := problems || ('replies while unread: ' || to_jsonb(line)::text); end if;
    -- Done, read or not: back, unread, from one
    foreach b in array array[true, false] loop
      update public.notifications set done_at = now(), seen_at = case when b then now() end, gone_at = now(), place = null where id = nid;
      perform pg_temp.ib_as(vac); perform public.board_reply_create(post, 'Zz106 after Done'); perform pg_temp.ib_out();
      select * into line from public.notifications where id = nid;
      select count(*) into n from public.notifications where profile_id = ord and kind = 'board_reply' and post_id = post;
      if n = 1 and line.done_at is null and line.seen_at is null and line.gone_at is null and line.count = 1 and line.others = '{}' and line.actor = vac and line.place = 'priority' then ok := ok + 1;
      else problems := problems || ('a reply after Done: ' || n || ' lines, ' || to_jsonb(line)::text); end if;
    end loop;
    -- another post, another member and another kind have lines of their own
    insert into public.board_posts (board_id, author, kind, title, body) values (bd, ord, 'discussion', 'Zz106 another', 'Anyone?') returning id into ppost;
    insert into public.board_bells (profile_id, post_id, scope, source) values (ord, ppost, 'all', 'auto') on conflict do nothing;
    perform pg_temp.ib_as(wri); perform public.board_reply_create(ppost, 'Zz106 elsewhere'); perform pg_temp.ib_out();
    if (select count(*) from public.notifications where profile_id = ord and kind = 'board_reply') = 2 and (select count from public.notifications where id = nid) = 1
       and (select count(*) from public.notifications where profile_id = vac and kind = 'board_reply' and post_id = post) = 1
       and (select count(*) from public.notifications where profile_id = ord and kind = 'board_mention') = 1
    then ok := ok + 1; else problems := problems || 'a reply folded into a line that isn''t its own'::text; end if;
    -- a fold on an event, and a refused one leaves the line alone
    perform private.message_make('zz106_new', p_to => sto, p_event => ev, p_fold => true);
    perform private.message_make('zz106_new', p_to => sto, p_event => ev, p_fold => true, p_place => 'priority');
    perform private.message_make('zz106_chosen', p_to => sto, p_event => ev, p_fold => true);
    b := private.message_make('zz106_chosen', p_to => sto, p_event => ev, p_fold => true, p_sender_kind => 'business', p_sender => biz);
    if (select string_agg(kind || ' ' || count || ' ' || place, ', ' order by kind) from public.notifications where profile_id = sto and event_id = ev) = 'zz106_chosen 1 everything, zz106_new 2 priority' and not b
    then ok := ok + 1; else problems := problems || 'folding on an event'::text; end if;
  exception when others then perform pg_temp.ib_out(); problems := problems || ('folding: ' || sqlerrm); end;

  -- G. what makes a message today
  begin
    -- a board: a mention of a member and of the business, a request to join, a report, the yes
    perform pg_temp.ib_as(wri); perform public.board_reply_create(post, 'Zz106 @[Ord](m:' || ord || ') @[Biz](b:' || biz || ')'); perform pg_temp.ib_out();
    if (select count(*) from public.notifications where profile_id = ord and kind = 'board_mention' and place = 'everything' and actor = wri) = 1
       and (select count(*) from public.notifications where profile_id = ord and kind = 'business_mention' and place = 'everything' and business_id = biz and actor = wri) = 1
       and (select count(*) from public.business_inbox where business_id = biz and kind = 'board_mention' and mention_id is not null and excerpt like 'Zz106 @Ord%' and from_profile = wri) = 1
    then ok := ok + 1; else problems := problems || 'mentions'::text; end if;
    insert into public.boards (slug, name, created_by, visibility) values ('zz106-' || substr(md5(random()::text), 1, 8), 'Zz106 open', ord, 'public') returning id into bd2;
    insert into public.board_members (board_id, profile_id, role, joined_via) values (bd2, ord, 'moderator', 'created') on conflict (board_id, profile_id) do update set role = 'moderator';
    perform pg_temp.ib_as(blo); perform public.board_request_join(bd2, 'Zz106 please'); perform pg_temp.ib_out();
    select id into req from public.board_requests where board_id = bd2 and profile_id = blo;
    perform pg_temp.ib_as(wri); perform public.board_report(post, null, 'Zz106 a report'); perform pg_temp.ib_out();
    select id into rpt from public.board_reports where post_id = post and reporter = wri;
    if exists (select 1 from public.notifications where profile_id = ord and kind = 'board_request' and board_id = bd2 and points_kind = 'board_request' and points_id = req and place = 'priority' and actor = blo)
       and exists (select 1 from public.notifications where profile_id = ord and kind = 'board_report' and points_kind = 'board_report' and points_id = rpt and place = 'priority' and actor = wri)
    then ok := ok + 1; else problems := problems || 'a request to join or a report doesn''t point at itself'::text; end if;
    perform pg_temp.ib_as(ord); perform public.board_decide(req, true); perform pg_temp.ib_out();
    if exists (select 1 from public.notifications where profile_id = blo and kind = 'board_approved' and board_id = bd2 and place = 'priority' and points_id is null) then ok := ok + 1; else problems := problems || 'let into a board'::text; end if;
  exception when others then perform pg_temp.ib_out(); problems := problems || ('boards: ' || sqlerrm); end;
  begin
    -- a place on a team: to someone on holiday from the business, not to someone who stopped it
    perform pg_temp.ib_as(ord); j := public.team_invite(biz, vac, 'Door'); j2 := public.team_invite(biz, sto, 'Door'); perform pg_temp.ib_out();
    select * into line from public.notifications where profile_id = vac and kind = 'team_invite' and points_id = (j ->> 'id')::uuid;
    if j ->> 'status' = 'invited' and j2 ->> 'status' = 'unavailable' and line.points_kind = 'team_invite' and line.detail = jsonb_build_object('invite', j ->> 'id', 'title', 'Door') and line.place = 'priority'
       and line.actor = ord and line.business_id = biz and not exists (select 1 from public.notifications where profile_id = sto and kind = 'team_invite')
    then ok := ok + 1; else problems := problems || ('a place on a team: ' || concat_ws(' ', j, j2, to_jsonb(line))); end if;
    perform pg_temp.ib_as(ord); perform public.team_invite_withdraw((j ->> 'id')::uuid); perform pg_temp.ib_out();
    if not exists (select 1 from public.notifications where id = line.id) then ok := ok + 1; else problems := problems || 'a place taken back kept its message'::text; end if;
  exception when others then perform pg_temp.ib_out(); problems := problems || ('team: ' || sqlerrm); end;
  begin
    -- the wire: a note and a claim, each once
    insert into public.wire_promos (business_id, state, title, audience, published_at) values (biz, 'published', 'Zz106 wire', 'open', now() - interval '1 day') returning id into prm;
    insert into public.wire_notes (promo_id, profile_id, body, at) values (prm, wri, 'Zz106 lovely', now() - interval '2 hours') returning id into cons;
    perform private.wire_note_to_inbox(cons);
    if (select count(*) from public.business_inbox where business_id = biz and kind = 'wire_note' and note_id = cons and promo_id = prm and from_profile = wri and excerpt = 'Zz106 lovely' and created_at = now() - interval '2 hours') = 1
    then ok := ok + 1; else problems := problems || 'a note on a wire'::text; end if;
    insert into public.wire_senders (address, domain, status) values ('zz106.sender@example.test', 'example.test', 'remembered') returning id into snd;
    select count(*) into n from public.notifications where profile_id = ord and kind = 'business_claim';
    perform pg_temp.ib_as(wri); perform public.wire_claim_start(snd, biz, 'business', true); perform pg_temp.ib_out();
    select id into clm from public.wire_claims where sender_id = snd;
    perform private.wire_claim_to_inbox(clm);   -- asked again: nothing more
    if (select count(*) from public.business_inbox where business_id = biz and kind = 'wire_claim' and claim_id = clm and from_profile = wri and excerpt = 'zz106.sender@example.test') = 1
       and (select count(*) from public.notifications where profile_id = ord and kind = 'business_claim') = n + 1
       and exists (select 1 from public.notifications where profile_id = ord and kind = 'business_claim' and points_kind = 'wire_claim' and points_id = clm and business_id = biz and actor = wri and place = 'priority')
    then ok := ok + 1; else problems := problems || 'a claim'::text; end if;
  exception when others then perform pg_temp.ib_out(); problems := problems || ('the wire: ' || sqlerrm); end;
  begin
    -- a holiday that ran out, and the cover: each with its number of messages
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (ord, biz, 'Zz106 last night', now() - interval '2 days', 'America/Lima', 'Bar', 'Lima');
    delete from public.hear_from where profile_id = vac;
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at) values (vac, 'business', biz, 'all', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '4 days');
    select count(*) into n from public.notifications where kind = 'holiday_over';
    n2 := private.holiday_notes_due();
    if n2 >= 1 and (select count(*) from public.notifications where kind = 'holiday_over') = n + n2
       and (select count(*) from public.notifications where profile_id = vac and kind = 'holiday_over' and business_id = biz and place = 'everything' and (detail ->> 'events')::int = 1 and detail ? 'until') = 1
    then ok := ok + 1; else problems := problems || ('a holiday that ended: ' || n2); end if;
    insert into private.admins (user_id, kind) values (off_, 'staff'), (del, 'staff') on conflict (user_id) do nothing;
    f := private.wire_cover_week(now()) + 70;
    update public.wire_settings set weekly_on = true, weekly_from = f - 77 where id;
    tick_at := private.wire_akl(f - 2) + interval '10 hours 5 minutes';
    select count(*) into n from public.notifications where kind = 'wire_cover_due';
    j := private.wire_cover_tick(tick_at);
    select count(*) - n into n2 from public.notifications where kind = 'wire_cover_due';
    if n2 >= 1 and (j ->> 'reminded')::int = n2 and exists (select 1 from public.notifications where profile_id = off_ and kind = 'wire_cover_due' and created_at = tick_at and place = 'priority')
       and not exists (select 1 from public.notifications where profile_id = del and kind = 'wire_cover_due') and (private.wire_cover_tick(tick_at) ->> 'reminded')::int = 0
    then ok := ok + 1; else problems := problems || ('the cover: ' || j::text || ', made ' || n2); end if;
  exception when others then problems := problems || ('the jobs: ' || sqlerrm); end;

  -- H. closed, and the same after a second run
  begin
    if not exists (select 1 from pg_proc p, unnest(array['anon', 'authenticated']) r(who) where p.pronamespace = 'private'::regnamespace
         and p.proname in ('message_make', 'notify', 'send_verdict', 'board_record_mentions', 'wire_claim_to_inbox', 'wire_note_to_inbox', 'wire_cover_tick', 'holiday_notes_due') and has_function_privilege(r.who, p.oid, 'execute'))
       and not exists (select 1 from (values ('public.notifications'), ('public.business_inbox'), ('private.message_kinds')) t(tb), unnest(array['anon', 'authenticated']) r(who)
         where has_any_column_privilege(r.who, t.tb, 'select, insert, update') or has_table_privilege(r.who, t.tb, 'delete, truncate'))
       and has_function_privilege('authenticated', 'public.team_invite(uuid,uuid,text)', 'execute') and not has_function_privilege('anon', 'public.team_invite(uuid,uuid,text)', 'execute')
    then ok := ok + 1; else problems := problems || 'something is open that shouldn''t be'::text; end if;
    select md5(string_agg(pg_get_functiondef(p.oid), '' order by p.oid)) || (select md5(string_agg(m::text, '' order by m.kind)) from private.message_kinds m)
        || (select md5(string_agg(q::text, '' order by q.id)) from public.notifications q) into md5s
      from pg_proc p where p.pronamespace in ('private'::regnamespace, 'public'::regnamespace) and p.prokind = 'f';
-- migration again
    select md5(string_agg(pg_get_functiondef(p.oid), '' order by p.oid)) || (select md5(string_agg(m::text, '' order by m.kind)) from private.message_kinds m)
        || (select md5(string_agg(q::text, '' order by q.id)) from public.notifications q) into md5s2
      from pg_proc p where p.pronamespace in ('private'::regnamespace, 'public'::regnamespace) and p.prokind = 'f';
    if md5s = md5s2 then ok := ok + 1; else problems := problems || 'a second run changed something'::text; end if;
    if not exists (select 1 from pg_constraint where conrelid = 'public.notifications'::regclass and conname = 'notifications_kind_check') then ok := ok + 1; else problems := problems || 'the fixed list of kinds is still there'::text; end if;
  exception when others then problems := problems || ('closed, twice: ' || sqlerrm); end;
