-- Checks for 20261213213819_details_with_connections.sql (ticket 53, review report B 3): details beyond the name stay
-- with connections. People, all made by pg_temp.test_member:
--   Val: the member asking. She runs a business (Zz53 Valco) and two boards.
--   Hid: on "Only people who know my handle or email", not connected to Val. Runs a business, Hidbiz53.
--   Nob: on "Nobody", not connected to Val. Runs a business, Nobbiz53.
--   Ann: on "Anyone on the app".   Con: connected to Val.
-- Each of them has a role, company, city, aka, about and interest that spell their key and 53 (Hidrole53,
-- Hidtown53, ...). Val attaches herself to Hid and Nob by id (saves, asks, follows, notes, met), Hid posts on Val's
-- board, follows Val's business and mentions it, Nob asks to join her other board, Ann introduces Val to Nob. Then
-- nothing Val reads may hold Hid's or Nob's details or handle, while Ann's and Con's show as before; search never
-- turns up Hid or Nob. Every check catches its own error, so run without the migration it lists what fails.
-- 04: still uses group_candidates (no list name; 04 drops it), in calls and in its check labels.
-- declare: val uuid; hid uuid; nob uuid; ann uuid; con uuid; vbiz uuid; bd uuid; bd2 uuid; post uuid; rep uuid; lg uuid; cv uuid; vpost uuid; hh text; hn text; ha text; cl_val text; j jsonb; n int; txt text; leak text;
  val := pg_temp.test_member('zz53.val', 'Valfy', 'Zz53', p_business => 'Zz53 Valco');
  hid := pg_temp.test_member('zz53.hid', 'Hidfy', 'Zz53', p_business => 'Hidbiz53');
  nob := pg_temp.test_member('zz53.nob', 'Nobfy', 'Zz53', p_business => 'Nobbiz53');
  ann := pg_temp.test_member('zz53.ann', 'Annfy', 'Zz53', p_searchable => true);
  con := pg_temp.test_member('zz53.con', 'Confy', 'Zz53');
  perform set_config('request.jwt.claims', '{}', true);
  update public.profiles set roles = 'Hidrole53', company = 'Hidco53', city = 'Hidtown53', aka = 'Hidaka53', about = '{"en":"Hidabout53"}', interests = '{hidtag53}' where id = hid;
  update public.profiles set roles = 'Nobrole53', company = 'Nobco53', city = 'Nobtown53', aka = 'Nobaka53', about = '{"en":"Nobabout53"}', interests = '{nobtag53}', find_level = 'nobody' where id = nob;
  update public.profiles set roles = 'Annrole53', company = 'Annco53', city = 'Anntown53' where id = ann;
  update public.profiles set roles = 'Conrole53', company = 'Conco53', city = 'Contown53' where id = con;
  select handle into hh from public.profiles where id = hid;
  select handle into hn from public.profiles where id = nob;
  select handle into ha from public.profiles where id = ann;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (val, con, 'accepted', 'app', now());
  vbiz := (select id from public.businesses where created_by = val);
  -- where Hid and Nob chose to appear: Val's board, her business, a join request, an introduction
  insert into public.boards (slug, name, created_by) values ('zz53-' || substr(md5(random()::text), 1, 8), 'Zz53 board', val) returning id into bd;
  insert into public.boards (slug, name, created_by) values ('zz53-' || substr(md5(random()::text), 1, 8), 'Zz53 board two', val) returning id into bd2;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, val, 'moderator', 'created'), (bd, hid, 'member', 'admin'),
    (bd, con, 'member', 'admin'), (bd2, val, 'moderator', 'created');
  insert into public.board_posts (board_id, author, kind, title, body) values (bd, hid, 'discussion', 'Zz53 a question', 'Anyone?') returning id into post;
  insert into public.board_posts (board_id, author, kind, title, body) values (bd, val, 'discussion', 'Zz53 Val asks', 'Who knows?') returning id into vpost;
  insert into public.board_replies (post_id, author, body) values (post, hid, 'Me again') returning id into rep;
  insert into public.board_requests (board_id, profile_id, note) values (bd2, nob, 'let me in zz53please');
  insert into public.business_follows (business_id, profile_id) values (vbiz, hid) on conflict do nothing;
  insert into public.business_inbox (business_id, kind, board_id, post_id, from_profile, excerpt) values (vbiz, 'board_mention', bd, post, hid, 'zz53 a mention');
  insert into public.introductions (introducer, person_a, person_b, note) values (ann, val, nob, 'zz53 meet');
  cl_val := json_build_object('sub', val, 'role', 'authenticated')::text;
  execute $l53$create or replace function pg_temp.leak53(j jsonb, k text, h text) returns text language sql as $q53$
    select string_agg(s, ',') from unnest(array[k || 'role53', k || 'co53', k || 'town53', k || 'aka53', k || 'about53', k || 'tag53',
                                               k || 'biz53', 'zz53.' || k || '@example.test', h]) s
    where position(lower(s) in lower(coalesce(j::text, ''))) > 0 $q53$$l53$;

  -- 1. the helper
  begin
    if exists (select 1 from pg_proc where oid = to_regprocedure('private.sees_in_full(uuid,uuid)') and prosecdef and provolatile = 's'
               and array_to_string(proconfig, ',') like 'search_path=%')
       and not has_function_privilege('authenticated', to_regprocedure('private.sees_in_full(uuid,uuid)'), 'execute')
       and not has_function_privilege('anon', to_regprocedure('private.sees_in_full(uuid,uuid)'), 'execute')
    then ok := ok + 1; else problems := problems || 'sees_in_full missing, not security definer, or callable by members'::text; end if;
  exception when others then problems := problems || ('helper checks failed: ' || sqlerrm); end;

  -- 2. Val attaches herself to Hid and Nob by id: each of these works today (the audit's first line); one refused is
  -- listed under skipped, since then that way in is closed already
  perform set_config('request.jwt.claims', cl_val, true);
  set local role authenticated;
  begin perform public.contact_save(hid, 'member_page', null); perform public.contact_save(nob, 'member_page', null); perform public.contact_save(ann, 'member_page', null);
  exception when others then skipped := skipped || ('attach: contact_save refused: ' || sqlerrm); end;
  begin perform public.connect_request(hid, 'zz53 hello', 'app');
  exception when others then skipped := skipped || ('attach: connect_request refused: ' || sqlerrm); end;
  begin insert into public.person_follows (follower, followed) values (val, hid), (val, nob);
  exception when others then skipped := skipped || ('attach: person_follows refused: ' || sqlerrm); end;
  begin insert into public.contact_notes (owner, contact, how_met, note) values (val, hid, 'zz53howmet', 'zz53mynote');
  exception when others then skipped := skipped || ('attach: contact_notes refused: ' || sqlerrm); end;
  begin
    insert into public.my_log_events (name, happened_on) values ('Zz53 dinner', current_date - 3) returning id into lg;   -- owner comes from its default, as the app sends it
    insert into public.met_at (owner, member_id, log_event_id) values (val, nob, lg);
  exception when others then skipped := skipped || ('attach: met_at refused: ' || sqlerrm); end;
  -- a note of Val's linked to Hid, written as the app writes one (review, fault A)
  begin
    insert into public.conversations (owner, body, happened_on) values (val, 'zz53 a chat', current_date) returning id into cv;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, val, 'member', hid);
  exception when others then cv := null; skipped := skipped || ('attach: a note linked to Hid refused: ' || sqlerrm); end;
  reset role;
  -- Hid replies to Val's post and mentions her (review, fault E)
  perform set_config('request.jwt.claims', json_build_object('sub', hid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.board_reply_create(vpost, 'Ask @[Valfy Zz53](m:' || val || ')', null);
  exception when others then skipped := skipped || ('Hid''s reply refused: ' || sqlerrm); end;
  reset role;

  perform set_config('request.jwt.claims', cl_val, true);
  set local role authenticated;
  -- 3. Part A: the lists Val reads about people she attached herself to
  begin
    j := public.my_contacts_table('all');
    leak := concat_ws(' ', pg_temp.leak53(j, 'Hid', hh), pg_temp.leak53(j, 'Nob', hn));
    if j::text like '%' || hid || '%' and j::text like '%' || nob || '%' and j::text like '%Hidfy%' and leak = ''
    then ok := ok + 1; else problems := problems || ('my_contacts_table shows ' || coalesce(nullif(leak, ''), 'no row for Hid or Nob')); end if;
    if j::text like '%Annrole53%' and j::text like '%Conrole53%' then ok := ok + 1; else problems := problems || 'my_contacts_table: Ann or Con lost their details'::text; end if;
    select count(*) into n from jsonb_array_elements(public.my_contacts_table('all', 'Hidrole53') -> 'rows') x where x ->> 'id' = hid::text;
    if n = 0 then ok := ok + 1; else problems := problems || 'my_contacts_table: Hid found by her role'::text; end if;
    select count(*) into n from jsonb_array_elements(public.my_contacts_table('all', 'Hidfy') -> 'rows') x where x ->> 'id' = hid::text;
    if n = 1 then ok := ok + 1; else problems := problems || 'my_contacts_table: Hid not found by her name'::text; end if;
    select count(*) into n from jsonb_array_elements(public.my_contacts_table('all', 'zz53mynote') -> 'rows') x where x ->> 'id' = hid::text;
    if n = 1 then ok := ok + 1; else problems := problems || 'my_contacts_table: Hid not found by Val''s own note'::text; end if;
    select count(*) into n from jsonb_array_elements(public.my_contacts_table('all', null, '{"city":"Hidtown53"}') -> 'rows') x;
    if n = 0 then ok := ok + 1; else problems := problems || 'my_contacts_table: the city filter matched a hidden city'::text; end if;
    select count(*) into n from jsonb_array_elements(public.my_contacts_table('all', null, '{"role":"Nobrole53"}') -> 'rows') x;
    if n = 0 then ok := ok + 1; else problems := problems || 'my_contacts_table: the role filter matched a hidden role'::text; end if;
  exception when others then problems := problems || ('my_contacts_table failed: ' || sqlerrm); end;
  begin
    j := public.my_requests();
    leak := pg_temp.leak53(j, 'Hid', hh);
    if j -> 'sent' @> jsonb_build_array(jsonb_build_object('id', hid, 'first_name', 'Hidfy')) and leak is null
    then ok := ok + 1; else problems := problems || ('my_requests shows ' || coalesce(leak, 'no request to Hid')); end if;
  exception when others then problems := problems || ('my_requests failed: ' || sqlerrm); end;
  begin
    j := public.my_following();
    leak := concat_ws(' ', pg_temp.leak53(j, 'Hid', hh), pg_temp.leak53(j, 'Nob', hn));
    if j::text like '%' || hid || '%' and leak = '' then ok := ok + 1; else problems := problems || ('my_following shows ' || coalesce(nullif(leak, ''), 'no Hid')); end if;
    j := public.my_following_page('people');
    leak := concat_ws(' ', pg_temp.leak53(j, 'Hid', hh), pg_temp.leak53(j, 'Nob', hn));
    if leak = '' then ok := ok + 1; else problems := problems || ('my_following_page shows ' || leak); end if;
    j := public.my_wire_following();
    leak := concat_ws(' ', pg_temp.leak53(j, 'Hid', hh), pg_temp.leak53(j, 'Nob', hn));
    if j::text like '%' || hid || '%' and leak = '' then ok := ok + 1; else problems := problems || ('my_wire_following shows ' || coalesce(nullif(leak, ''), 'no Hid')); end if;
  exception when others then problems := problems || ('following failed: ' || sqlerrm); end;
  begin
    j := public.group_candidates();
    leak := concat_ws(' ', pg_temp.leak53(j, 'Hid', hh), pg_temp.leak53(j, 'Nob', hn));
    if j::text like '%' || hid || '%' and leak = '' then ok := ok + 1; else problems := problems || ('group_candidates shows ' || coalesce(nullif(leak, ''), 'no Hid')); end if;
    if j::text like '%Conrole53%' then ok := ok + 1; else problems := problems || 'group_candidates: Con lost his details'::text; end if;
    j := jsonb_build_array(public.group_candidates(null, 'Hidrole53'), public.group_candidates(null, null, 'Hidrole53'), public.group_candidates(null, null, null, 'Nobtown53'),
         public.group_candidates(null, null, null, null, null, array['hidtag53']));
    if j::text not like '%' || hid || '%' and j::text not like '%' || nob || '%' then ok := ok + 1; else problems := problems || 'group_candidates: words or a filter matched a hidden detail'::text; end if;
    select count(*) into n from jsonb_array_elements(public.group_candidates(null, 'Hidfy') -> 'items') x where x ->> 'id' = hid::text;
    if n = 1 then ok := ok + 1; else problems := problems || 'group_candidates: Hid not found by her name'::text; end if;
  exception when others then problems := problems || ('group_candidates failed: ' || sqlerrm); end;
  -- search: Hid and Nob never, whatever is typed; Ann and Con yes
  begin
    j := jsonb_build_array(public.search_all('Hidfy'), public.search_all('Hidrole53'), public.search_all('zz53mynote'), public.search_all('Nobfy'),
         public.search_all('Zz53 dinner'), public.search_all(hh), public.search_all('Hidfyy'));
    if j::text not like '%' || hid || '%' and j::text not like '%' || nob || '%' then ok := ok + 1; else problems := problems || 'search_all turned up Hid or Nob'::text; end if;
    j := jsonb_build_array(public.search_all('Annfy'), public.search_all('Confy'));
    if j::text like '%' || ann || '%' and j::text like '%' || con || '%' and j::text like '%Conrole53%' then ok := ok + 1; else problems := problems || 'search_all: Ann or Con not found in full'::text; end if;
    j := jsonb_build_array(public.search_v2('Hidfy', 'people'), public.search_v2('Zz53', 'people'), public.search_v2('zz53mynote', 'people'), public.search_v2('', 'people'),
         public.search_v2('', 'people', '{"linked":"following"}'), public.search_v2('', 'people', '{"linked":"met"}'), public.search_v2('Nobfy', 'all'));
    if j::text not like '%' || hid || '%' and j::text not like '%' || nob || '%' then ok := ok + 1; else problems := problems || 'search_v2 turned up Hid or Nob'::text; end if;
    j := public.search_v2('Zz53', 'people');
    if j::text like '%' || ann || '%' and j::text like '%' || con || '%' then ok := ok + 1; else problems := problems || 'search_v2: Ann or Con not found'::text; end if;
  exception when others then problems := problems || ('search failed: ' || sqlerrm); end;

  -- 4. Part B: where Hid and Nob chose to appear
  begin
    j := public.board_posts_page(bd) || jsonb_build_object('post', public.board_post(post)) || jsonb_build_object('members', public.board_members_list(bd));
    leak := pg_temp.leak53(j, 'Hid', hh);
    if j::text like '%Hidfy%' and leak is null then ok := ok + 1; else problems := problems || ('the board shows ' || coalesce(leak, 'no Hid')); end if;
    if public.board_members_list(bd)::text like '%Conrole53%' then ok := ok + 1; else problems := problems || 'board_members_list: Con lost his details'::text; end if;
    j := public.board_mention_search(bd, 'Hidfy');
    if j -> 'people' @> jsonb_build_array(jsonb_build_object('id', hid)) and pg_temp.leak53(j, 'Hid', hh) is null then ok := ok + 1;
    else problems := problems || ('board_mention_search by name: ' || left(j::text, 200)); end if;
    j := jsonb_build_array(public.board_mention_search(bd, 'Hidaka53'), public.board_mention_search(bd, hh));
    if j::text not like '%' || hid || '%' then ok := ok + 1; else problems := problems || 'board_mention_search matched Hid by her aka or handle'::text; end if;
    j := public.board_requests(bd2);
    if j::text like '%Nobfy%' and pg_temp.leak53(j, 'Nob', hn) is null then ok := ok + 1; else problems := problems || ('board_requests shows ' || coalesce(pg_temp.leak53(j, 'Nob', hn), 'no Nob')); end if;
    j := public.board_requests_page(bd2, 'all');
    if j::text like '%Nobfy%' and pg_temp.leak53(j, 'Nob', hn) is null then ok := ok + 1; else problems := problems || ('board_requests_page shows ' || coalesce(pg_temp.leak53(j, 'Nob', hn), 'no Nob')); end if;
    if (public.board_requests_page(bd2, 'all', 'Nobtown53') ->> 'total')::int = 0 and (public.board_requests_page(bd2, 'all', 'Nobfy') ->> 'total')::int = 1
    then ok := ok + 1; else problems := problems || 'board_requests_page search matched a hidden city, or not the name'::text; end if;
  exception when others then problems := problems || ('boards failed: ' || sqlerrm); end;
  begin
    j := public.business_contacts_table(vbiz);
    if j::text like '%' || hid || '%' and pg_temp.leak53(j, 'Hid', hh) is null then ok := ok + 1;
    else problems := problems || ('business_contacts_table shows ' || coalesce(pg_temp.leak53(j, 'Hid', hh), 'no Hid')); end if;
    if (public.business_contacts_table(vbiz, 'Hidrole53') ->> 'total')::int = 0 and (public.business_contacts_table(vbiz, 'Hidfy') ->> 'total')::int = 1
       and (public.business_contacts_table(vbiz, null, '{"city":"Hidtown53"}') ->> 'total')::int = 0
    then ok := ok + 1; else problems := problems || 'business_contacts_table: search or a filter matched a hidden detail, or not the name'::text; end if;
    j := jsonb_build_array(public.business_inbox(vbiz, 'all', 'all'), public.business_inbox_page(vbiz, 'all'));
    if j::text like '%Hidfy%' and pg_temp.leak53(j, 'Hid', hh) is null then ok := ok + 1;
    else problems := problems || ('the business inbox shows ' || coalesce(pg_temp.leak53(j, 'Hid', hh), 'no Hid')); end if;
    if (public.business_inbox_page(vbiz, 'all', null, hh) ->> 'total')::int = 0 and (public.business_inbox_page(vbiz, 'all', null, 'Hidfy') ->> 'total')::int = 1
    then ok := ok + 1; else problems := problems || 'business_inbox_page search matched a hidden handle, or not the name'::text; end if;
  exception when others then problems := problems || ('business failed: ' || sqlerrm); end;
  begin
    j := public.intros_for_me() || jsonb_build_array(public.my_network());
    if j::text like '%' || nob || '%' and pg_temp.leak53(j, 'Nob', hn) is null and j::text like '%' || ha || '%'
    then ok := ok + 1; else problems := problems || ('introductions show ' || coalesce(pg_temp.leak53(j, 'Nob', hn), 'no Nob, or not Ann''s handle')); end if;
  exception when others then problems := problems || ('introductions failed: ' || sqlerrm); end;
  -- Val's note linked to Hid: found, but never by Hid's company, and never with her handle; nor does her profile text
  -- pull Val's notes into search_all
  begin
    if cv is not null then
      j := public.search_v2('', 'notes');
      if j::text like '%' || cv || '%' and position(lower(hh) in lower(j::text)) = 0 then ok := ok + 1;
      else problems := problems || 'search_v2 notes: Hid''s handle on a note, or the note missing'::text; end if;
      j := jsonb_build_array(public.search_v2('Hidco53', 'notes'), public.search_v2('Hidco53', 'all'), public.search_all('Hidco53'));
      if j::text not like '%' || cv || '%' then ok := ok + 1; else problems := problems || 'a note found by a hidden member''s company'::text; end if;
    end if;
  exception when others then problems := problems || ('notes search failed: ' || sqlerrm); end;
  -- notes for you: Hid's reply by name, without her handle
  begin
    j := public.my_notifications();
    if j::text like '%Hidfy%' and position(lower(hh) in lower(j::text)) = 0 then ok := ok + 1;
    else problems := problems || ('my_notifications: ' || case when j::text like '%Hidfy%' then 'shows Hid''s handle' else 'no note of Hid''s reply' end); end if;
  exception when others then problems := problems || ('my_notifications failed: ' || sqlerrm); end;
  reset role;

  -- 5. once Hid is on "Anyone on the app", Val sees her in full again
  begin
    perform set_config('request.jwt.claims', '{}', true);
    update public.profiles set find_level = 'anyone' where id = hid;
    perform set_config('request.jwt.claims', cl_val, true);
    set local role authenticated;
    if public.my_contacts_table('all')::text like '%Hidrole53%' and public.board_members_list(bd)::text like '%' || hh || '%'
       and public.search_all('Hidrole53')::text like '%' || hid || '%'
    then ok := ok + 1; else problems := problems || 'a member on anyone isn''t shown in full'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('anyone checks failed: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
