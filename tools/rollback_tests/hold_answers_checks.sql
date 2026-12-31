-- Checks for the hold_answers migration (new-look 58 part 4: on hold, as the designer answered). It needs hold_tells.
-- People: Kit is put on hold, and has a photo. Ana is connected to Kit; Leo saved Kit; Mia has no tie; Ned asked Kit; Kit asked Pia;
-- Rob and Kit were introduced by Ana, and Rob and Leo by Kit. Blo blocked Kit, Kid is blocked by Kit. Own is an app owner. Hst runs events.
--   1. Kit, signed in, opens a card, an event, a private event, a guest invite and a business's page, and answers a guest invite
--   2. member_away: which page each person gets, and nobody learns anything of anyone else
--   3. the photo: in no answer that gives a name, and every function that reads one is known here
--   4. requests, introductions, Connect and Save, during the hold and after it
--   5. the door: an RSVP made before the hold is there, and is checked in
--   6. the app owner: an address that doesn't work, how many people reported, the only admin
-- declare: ana uuid; kit uuid; leo uuid; mia uuid; ned uuid; pia uuid; rob uuid; blo uuid; kid uuid; own uuid; hst uuid; ev uuid; hid uuid; mem uuid; gin uuid; gtok uuid; ghid uuid; code_ uuid; bus uuid; brd uuid; pst uuid; rep uuid; c_pia uuid; c_ned uuid; j jsonb; j2 jsonb; b0 jsonb; b1 jsonb; b2 jsonb; k text; n int; r record;

-- again here
  perform set_config('request.jwt.claims', '{}', true);
  create temp table an_who (k text primary key, id uuid);
  create or replace function pg_temp.an_call(p_who text, p_sql text, out o jsonb) language plpgsql as $f$
  declare w record;
  begin
    for w in select * from an_who order by length(k) desc loop p_sql := replace(p_sql, '$' || w.k, quote_literal(w.id) || '::uuid'); end loop;
    begin
      if p_who = 'anon' then perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
      elsif p_who <> 'db' then
        perform set_config('request.jwt.claims', (select json_build_object('sub', x.id, 'role', 'authenticated', 'email', (select u.email from auth.users u where u.id = x.id), 'aal', case when x.k = 'own' then 'aal2' else 'aal1' end,
          'amr', json_build_array(json_build_object('method', case when x.k = 'own' then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text from an_who x where x.k = p_who), true);
        set local role authenticated;
      end if;
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  -- each check: its name, who asks, the call, and what has to be true of the answer, j
  create or replace function pg_temp.an_list(p_part text, p_list text[], out good int, out bad text[]) language plpgsql as $f$
  declare c text[]; a jsonb; yes boolean; w record; want text;
  begin
    good := 0; bad := '{}';
    foreach c slice 1 in array p_list loop
      a := pg_temp.an_call(c[2], c[3]); want := c[4];
      for w in select * from an_who order by length(k) desc loop want := replace(want, '$' || w.k, quote_literal(w.id) || '::uuid'); end loop;
      begin execute 'select coalesce((select ' || want || ' from (select $1 as j) x), false)' into yes using a;
      exception when others then yes := false; a := jsonb_build_object('asked', sqlerrm, 'got', a); end;
      if yes then good := good + 1; else bad := bad || format('%s, %s: %s', p_part, c[1], left(a::text, 260)); end if;
    end loop;
  end $f$;
  -- everything that gives Kit's name to somebody else: the photo's path is in it before the hold, and after
  create or replace function pg_temp.an_photos(out o jsonb) language plpgsql as $f$
  declare c text[];
  begin
    o := '{}';
    foreach c slice 1 in array array[
      ['the name', 'mia', '(select jsonb_agg(to_jsonb(d)) from public.member_names(array[$kit]) d)'],
      ['contacts', 'ana', 'public.my_contacts_table(p_limit => 500)'], ['contacts, saved', 'leo', 'public.my_contacts_table(p_limit => 500)'],
      ['contacts, old', 'ana', 'public.my_contacts_page()'], ['dates', 'ana', '(select jsonb_agg(to_jsonb(d)) from public.my_contact_dates() d)'],
      ['network', 'ana', 'public.my_network()'], ['blocked', 'blo', 'public.my_blocks()'], ['requests sent', 'ned', 'public.my_requests()'],
      ['a board''s people', 'ana', 'public.board_members_list($brd)'], ['a post', 'ana', 'public.board_post($pst)'], ['a board''s posts', 'ana', '(select private.post_card(p) from public.board_posts p where p.id = $pst)'],
      ['asked to join a board', 'hst', 'public.board_requests($brd2)'], ['asked to join a board, paged', 'hst', 'public.board_requests_page($brd2)'],
      ['invited to an event', 'hst', 'public.event_invite_people($ev)'], ['a business''s contacts', 'hst', 'public.business_contacts_table($bus)'], ['a business''s network', 'hst', 'public.business_network($bus)'], ['a business''s messages', 'hst', 'public.business_inbox($bus)'],
      ['invited to a team', 'hst', 'public.team_invites_waiting($bus)'], ['followed', 'mia', 'public.my_following()'],
      ['followed, the wire', 'mia', 'public.my_wire_following()'], ['a card', 'anon', 'public.public_card(''x'', $kcode)']] loop
      if c[1] = 'a board''s posts' then
        perform set_config('request.jwt.claims', (select json_build_object('sub', x.id, 'role', 'authenticated')::text from an_who x where x.k = 'ana'), true);
        o := o || jsonb_build_object(c[1], (select private.post_card(p) from public.board_posts p where p.id = (select id from an_who where k = 'pst')));
        perform set_config('request.jwt.claims', '{}', true);
      else o := o || jsonb_build_object(c[1], pg_temp.an_call(c[2], c[3])); end if;
    end loop;
  end $f$;

  kit := pg_temp.test_member('zz58a.kit', 'Zz58akit', p_business => 'Zz58a Kitworks'); ana := pg_temp.test_member('zz58a.ana', 'Zz58aana');
  leo := pg_temp.test_member('zz58a.leo', 'Zz58aleo'); mia := pg_temp.test_member('zz58a.mia', 'Zz58amia'); ned := pg_temp.test_member('zz58a.ned', 'Zz58aned');
  pia := pg_temp.test_member('zz58a.pia', 'Zz58apia'); rob := pg_temp.test_member('zz58a.rob', 'Zz58arob'); blo := pg_temp.test_member('zz58a.blo', 'Zz58ablo');
  kid := pg_temp.test_member('zz58a.kid', 'Zz58akid'); own := pg_temp.test_member('zz58a.own', 'Zz58aown'); hst := pg_temp.test_member('zz58a.hst', 'Zz58ahst', p_business => 'Zz58a Records');
  perform set_config('request.jwt.claims', '{}', true);
  insert into private.admins (user_id, kind) values (own, 'super');
  insert into private.email_reporting (fn, since) values ('emails', now()) on conflict do nothing;
  update public.profiles set handle = 'zz58akit', avatar_path = 'u/' || kit || '/zz58aphoto.jpg', card_photo = true, find_level = 'exact', find_by_handle = true where id = kit;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ana, kit, 'accepted', 'app', now()), (rob, ana, 'accepted', 'app', now());
  insert into public.connections (requester, addressee, status, source) values (kit, pia, 'pending', 'app') returning id into c_pia;
  insert into public.connections (requester, addressee, status, source) values (ned, kit, 'pending', 'app') returning id into c_ned;
  insert into public.saved_contacts (owner, member, source) values (leo, kit, 'card');
  insert into public.introductions (introducer, person_a, person_b) values (ana, kit, rob), (kit, rob, leo);
  insert into private.person_blocks (blocker, blocked) values (blo, kit), (kit, kid);
  insert into public.saved_contacts (owner, member, source) values (kid, kit, 'card');
  select id into bus from public.businesses where created_by = hst;
  insert into public.boards (slug, name, created_by) values ('zz58a-board', 'Zz58a board', hst) returning id into brd;
  insert into public.board_members (board_id, profile_id, role, joined_via) select brd, x, 'member', 'created' from unnest(array[ana, kit]) x on conflict do nothing;
  insert into public.board_posts (board_id, author, kind, title, body) values (brd, kit, 'discussion', 'Zz58a post', 'Zz58a words') returning id into pst;
  insert into public.business_inbox (business_id, kind, from_profile, board_id, post_id, excerpt) values (bus, 'board_mention', kit, brd, pst, 'Zz58a words');
  insert into public.person_follows (follower, followed) values (mia, kit);
  insert into public.team_invites (business_id, profile_id, invited_by, title) values (bus, kit, hst, 'Zz58a job');
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, address, description) values (hst, bus, 'Zz58a gig', now() + interval '5 days', 'Pacific/Auckland', 'public', 'Zz58a street', 'Zz58a about') returning id into ev;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, address, description) values (hst, bus, 'Zz58a members', now() + interval '5 days', 'Pacific/Auckland', 'members', 'Zz58a street', 'Zz58a about') returning id into mem;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, address) values (hst, bus, 'Zz58a private', now() + interval '5 days', 'Pacific/Auckland', 'hidden', 'Zz58a street') returning id into hid;
  insert into public.event_invites (event_id, profile_id, invited_by) values (ev, kit, hst), (hid, kit, hst);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, kit, 'going', 'public'), (hid, kit, 'going', 'public');
  insert into public.guest_invites (event_id, invited_by, guest_name, guest_email) values (mem, hst, 'Zz58akit', 'zz58a.kit@example.test') returning id, link_token into gin, gtok;
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), mia, kit, 'unsafe') returning id into rep;
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), mia, kit, 'other'), (gen_random_uuid(), leo, kit, 'other');
  insert into an_who values ('kit', kit), ('ana', ana), ('leo', leo), ('mia', mia), ('ned', ned), ('pia', pia), ('rob', rob), ('blo', blo), ('kid', kid), ('own', own), ('hst', hst),
    ('ev', ev), ('mem', mem), ('hid', hid), ('gtok', gtok), ('bus', bus), ('brd', brd), ('pst', pst), ('rep', rep), ('cpia', c_pia), ('cned', c_ned), ('made', '00000000-0000-4000-8000-000000000058'),
    ('acode', (select code from public.cards where profile_id = ana and kind = 'personal')), ('kcode', (select code from public.cards where profile_id = kit and kind = 'personal'));
  insert into public.boards (slug, name, created_by) values ('zz58a-board2', 'Zz58a board 2', hst) returning id into brd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (brd, hst, 'moderator', 'created') on conflict do nothing;
  insert into public.board_requests (board_id, profile_id) values (brd, kit);
  insert into an_who values ('brd2', brd);

  -- before the hold
  b0 := pg_temp.an_photos();
  select string_agg(x.key || ' ' || left(x.value::text, 120), ', ') into k from jsonb_each(b0) x where position('zz58aphoto' in x.value::text) = 0;
  if k is null then ok := ok + 1; else problems := problems || ('before the hold, no photo in: ' || k); end if;
  for r in select * from pg_temp.an_list('before', array[
    ['a card says nothing of a hold', 'kit', 'public.open_card(''x'', $acode)', 'not (j ? ''on_hold'') and j -> ''member'' = ''true'''],
    ['an event', 'kit', 'public.public_event($ev)', 'not (j ? ''on_hold'') and j ->> ''address'' = ''Zz58a street'' and j -> ''member'' = ''true'''],
    ['a private event', 'kit', 'public.public_event($hid)', 'j ->> ''title'' = ''Zz58a private'''],
    ['a business', 'kit', 'public.public_business((select handle from public.businesses where id = $bus))', 'not (j ? ''on_hold'') and j ->> ''name'' = ''Zz58a Records'''],
    ['member_away', 'ana', 'public.member_away($kit, null)', 'j = ''null'''],
    ['member_away, a stranger', 'anon', 'public.member_away($kit, null)', 'j ->> ''code'' = ''42501'''],
    ['my_hold', 'kit', 'public.my_hold()', 'not (j ? ''email_failed'')'],
    ['the request', 'pia', 'public.my_requests()', 'jsonb_array_length(j -> ''received'') = 1'],
    ['the request, in Contacts', 'pia', 'public.my_contacts_table()', 'position(''Zz58akit'' in j::text) > 0'],
    ['the introduction', 'rob', 'public.intros_for_me()', 'jsonb_array_length(j) = 2']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  j := pg_temp.an_call('own', 'public.admin_hold_put($kit, $rep, ''Zz58awhy'')');
  if j = '{"state": "on_hold"}' then ok := ok + 1; else problems := problems || ('put on: ' || j::text); end if;

  -- 1. Kit's own links ----------------------------------------------------------------------------------------------
  for r in select * from pg_temp.an_list('1 Kit opens', array[
    ['a card', 'kit', 'public.open_card(''x'', $acode)', 'j -> ''on_hold'' = ''true'' and j ->> ''first_name'' = ''Zz58aana'''],
    ['the same card, Mia', 'mia', 'public.open_card(''x'', $acode)', 'not (j ? ''on_hold'')'],
    ['the same card, a stranger', 'anon', 'public.open_card(''x'', $acode)', 'not (j ? ''on_hold'')'],
    ['Kit''s own card, a stranger: never why', 'anon', 'public.open_card(''x'', $kcode)', 'j = ''{"error": "card not available", "code": "FS002"}'''],
    ['Kit''s own card, Mia: never why', 'mia', 'public.open_card(''x'', $kcode)', 'j = ''{"error": "card not available", "code": "FS002"}'''],
    ['an event Kit is going to', 'kit', 'public.public_event($ev)', 'j -> ''on_hold'' = ''true'' and j ->> ''my_rsvp'' = ''going'' and j ->> ''address'' = ''Zz58a street'' and j -> ''member'' = ''false'' and j ->> ''description'' = ''Zz58a about'''],
    ['a members'' event', 'kit', 'public.public_event($mem)', 'j -> ''on_hold'' = ''true'' and j ->> ''my_rsvp'' is null and j ->> ''description'' is null and j ->> ''title'' = ''Zz58a members'''],
    ['a private event Kit is going to (hold_last_answers)', 'kit', 'public.public_event($hid)', 'j -> ''private_going'' = ''true'' and j -> ''on_hold'' = ''true'' and j ->> ''my_rsvp'' = ''going'' and j ->> ''title'' = ''Zz58a private'' and j ->> ''address'' = ''Zz58a street'''],
    ['the event, Mia', 'mia', 'public.public_event($ev)', 'not (j ? ''on_hold'') and j -> ''member'' = ''true'''],
    ['the private event, Mia', 'mia', 'public.public_event($hid)', 'j -> ''private'' = ''true'' and not (j ? ''on_hold'') and not (j ? ''my_rsvp'')'],
    ['the event, a stranger', 'anon', 'public.public_event($ev)', 'not (j ? ''on_hold'')'],
    ['a guest invite', 'kit', 'public.guest_invite_view($gtok)', 'j ->> ''first_name'' = ''Zz58akit'' and not (j ? ''connect_to'')'],
    ['an answer to it', 'kit', 'public.guest_rsvp($gtok, ''going'')', 'j = ''{"error": "account on hold", "code": "FS001"}'''],
    ['nothing was written', 'db', '(select to_jsonb(g.rsvp) from public.guest_invites g where g.link_token = $gtok)', 'j = ''null'''],
    ['a stranger answers it', 'anon', 'public.guest_rsvp($gtok, ''maybe'')', 'j -> ''ok'' = ''true'''],
    ['my_hold', 'kit', 'public.my_hold()', 'j -> ''on_hold'' = ''true'' and not (j ? ''email_failed'')']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  select b.handle into k from public.businesses b where b.id = bus;
  j := pg_temp.an_call('kit', format('public.public_business(%L)', k)); j2 := pg_temp.an_call('mia', format('public.public_business(%L)', k));
  if j - 'on_hold' = j2 and j -> 'on_hold' = 'true' and j2 = pg_temp.an_call('anon', format('public.public_business(%L)', k)) then ok := ok + 1; else problems := problems || format('a business''s page: %s, %s', j, j2); end if;

  -- 2. member_away --------------------------------------------------------------------------------------------------
  for r in select * from pg_temp.an_list('2 member_away', array[
    ['connected', 'ana', 'public.member_away($kit, null)', 'j ->> ''state'' = ''details'' and (j ->> ''id'')::uuid = $kit and j ->> ''first_name'' = ''Zz58akit'' and (select count(*) from jsonb_object_keys(j)) = 4'],
    ['connected, by handle', 'ana', 'public.member_away(null, ''zz58aKIT'')', 'j ->> ''state'' = ''details'' and (j ->> ''id'')::uuid = $kit'],
    ['saved', 'leo', 'public.member_away($kit, null)', 'j ->> ''state'' = ''details'''],
    ['no tie', 'mia', 'public.member_away($kit, null)', 'j = ''{"state": "card"}'''],
    ['no tie, by handle', 'mia', 'public.member_away(null, ''@zz58akit'')', 'j = ''{"state": "card"}'''],
    ['Kit asked them', 'pia', 'public.member_away($kit, null)', 'j ->> ''state'' = ''request'''],
    ['they asked Kit', 'ned', 'public.member_away($kit, null)', 'j ->> ''state'' = ''asked'''],
    ['they blocked Kit', 'blo', 'public.member_away($kit, null)', 'j = ''null'''],
    ['Kit blocked them, who saved Kit', 'kid', 'public.member_away($kit, null)', 'j = ''null'''],
    ['someone not on hold', 'mia', 'public.member_away($ana, null)', 'j = ''null'''],
    ['nobody', 'mia', 'jsonb_build_array(public.member_away($made, null), public.member_away(null, ''zz58anobody''), public.member_away(null, null), public.member_away($kit, ''zz58akit''))', 'j = ''[null, null, null, null]'''],
    ['Kit', 'kit', 'public.member_away($kit, null)', 'j = ''null'''],
    ['a stranger', 'anon', 'public.member_away($kit, null)', 'j ->> ''code'' = ''42501''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- 3. the photo ----------------------------------------------------------------------------------------------------
  -- every function that reads a photo's path: one that asks nothing about a hold is on this list, with why
  select string_agg(q.f, ', ' order by q.f) into k from (
    select n.nspname || '.' || p.proname as f, regexp_replace(p.prosrc, '--[^\n]*', '', 'g') as src from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prokind = 'f') q
  where q.src ~ 'avatar_path' and q.src !~ 'photo_of\(|held_ids\(|on_hold\(' and q.f <> all (array[
    'private.admin_feedback_inner', 'private.admin_member_roles_inner', 'private.admin_taste_makers_inner', 'public.admin_feedback_page', 'public.admin_clear_photo', 'public.admin_report_open',   -- App admin's
    'private.make_former_member', 'private.own_avatar',   -- they write it, or check it's the member's own
    'private.card_json',   -- only for a card private.resolve_card gave, and it gives none of someone on hold
    'private.sv_people', 'public.search_all']);   -- only people the caller sees in full, and nobody on hold is
  if k is null then ok := ok + 1; else problems := problems || ('3 reads a photo and asks nothing of a hold: ' || k); end if;
  b1 := pg_temp.an_photos();
  for r in select * from jsonb_each(b1) loop
    if position('zz58aphoto' in r.value::text) = 0 and not (r.value ? 'error') and (r.key = 'a card' or position('Zz58akit' in r.value::text) > 0) then ok := ok + 1;
    else problems := problems || format('3 the photo, %s: %s', r.key, left(r.value::text, 300)); end if;
  end loop;

  -- 4. requests, introductions, Connect and Save ----------------------------------------------------------------------
  for r in select * from pg_temp.an_list('4 during', array[
    ['Pia''s requests', 'pia', 'public.my_requests()', 'j -> ''received'' = ''[]'''],
    ['Pia''s Contacts', 'pia', 'public.my_contacts_table()', 'j ? ''rows'' and position(''Zz58akit'' in j::text) = 0'],
    ['Ned''s Contacts', 'ned', 'public.my_contacts_table()', 'position(''Zz58akit'' in j::text) > 0'],
    ['that request', 'pia', 'public.asks_for_me($cpia)', 'j = ''[]'''],
    ['all of Pia''s', 'pia', 'public.asks_for_me()', 'j = ''[]'''],
    ['accepted from a page left open', 'pia', 'public.connection_accept($cpia)', 'j = ''{"error": "not available", "code": "P0002"}'''],
    ['Connect instead', 'pia', 'public.connect_request($kit)', 'j = ''{"state": "unavailable"}'''],
    ['it still waits', 'db', '(select to_jsonb(c.status) from public.connections c where c.id = $cpia)', 'j = ''"pending"'''],
    ['Ned''s stays Sent', 'ned', 'public.my_requests()', 'jsonb_array_length(j -> ''sent'') = 1 and j #>> ''{sent,0,first_name}'' = ''Zz58akit'''],
    ['Ned asks again', 'ned', 'public.connect_request($kit)', 'j ->> ''state'' = ''request_sent'''],
    ['Mia presses Connect', 'mia', 'public.connect_request($kit)', 'j = ''{"state": "unavailable"}'''],
    ['nothing was made', 'db', '(select count(*) from public.connections c where c.requester = $mia)', 'j = ''0'''],
    ['Ana, connected', 'ana', 'public.connect_request($kit)', 'j ->> ''state'' = ''connected'''],
    ['Blo, who blocked Kit', 'blo', 'public.connect_request($kit)', 'j = ''{"state": "blocked"}'''],
    ['Mia presses Save', 'mia', 'public.contact_save($kit)', 'j = ''false'''],
    ['nothing was saved', 'db', '(select count(*) from public.saved_contacts s where s.owner = $mia and s.member = $kit)', 'j = ''0'''],
    ['Rob''s introductions', 'rob', 'public.intros_for_me()', 'jsonb_array_length(j) = 1 and j #>> ''{0,other,first_name}'' = ''Zz58aleo'' and j #>> ''{0,by,first_name}'' = ''Zz58akit''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- 5. the door -----------------------------------------------------------------------------------------------------
  for r in select * from pg_temp.an_list('5 the door', array[
    ['Kit is on the list', 'hst', '(select jsonb_agg(x.status) from public.rsvps x where x.event_id = $ev and x.profile_id = $kit)', 'j = ''["going"]'''],
    ['checked in', 'hst', '(select public.check_in($ev, $kit)::text)', 'not (j ? ''error'')'],
    ['and it says so', 'db', '(select x.checked_in_at is not null from public.rsvps x where x.event_id = $ev and x.profile_id = $kit)', 'j = ''true''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- 6. the app owner ------------------------------------------------------------------------------------------------
  j := pg_temp.an_call('own', 'public.admin_report_open($rep)');
  if j -> 'reported' = '3' and j -> 'reporters' = '2' and j -> 'only_admin' = '["Zz58a Kitworks"]' and j ->> 'avatar_path' like '%zz58aphoto.jpg' then ok := ok + 1; else problems := problems || ('6 the report: ' || j::text); end if;
  insert into public.business_members (business_id, profile_id, role) select b.id, mia, 'admin' from public.businesses b where b.created_by = kit;
  j := pg_temp.an_call('own', 'public.admin_report_open($rep)');
  if j -> 'only_admin' = '[]' then ok := ok + 1; else problems := problems || ('6 with another admin: ' || (j -> 'only_admin')::text); end if;

  -- off hold, everything is back
  j := pg_temp.an_call('own', 'public.admin_hold_end($kit)');
  b2 := pg_temp.an_photos();
  select string_agg(x.key, ', ') into k from jsonb_each(b2) x where position('zz58aphoto' in x.value::text) = 0;
  if k is null then ok := ok + 1; else problems := problems || ('after the hold, no photo in: ' || k); end if;
  for r in select * from pg_temp.an_list('4 after', array[
    ['the request is back', 'pia', 'public.my_requests()', 'jsonb_array_length(j -> ''received'') = 1'],
    ['the introduction too', 'rob', 'public.intros_for_me()', 'jsonb_array_length(j) = 2'],
    ['the event', 'kit', 'public.public_event($ev)', 'not (j ? ''on_hold'') and j ->> ''address'' = ''Zz58a street'''],
    ['Accept connects them', 'pia', 'public.connection_accept($cpia)', 'j ->> ''state'' = ''connected''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- six weeks run out during a hold
  update public.connections set status = 'pending', accepted_at = null, created_at = now() - interval '7 weeks' where id = c_pia;
  j := pg_temp.an_call('own', 'public.admin_hold_put($kit, null, ''Zz58aagain'')');
  if pg_temp.an_call('pia', 'public.member_away($kit, null)') = '{"state": "card"}' then ok := ok + 1; else problems := problems || '4 a request that ran out still counts'::text; end if;
  j := pg_temp.an_call('own', 'public.admin_hold_end($kit)');
  if pg_temp.an_call('pia', 'public.my_requests()') -> 'received' = '[]' then ok := ok + 1; else problems := problems || '4 a request that ran out during the hold is back'::text; end if;

  -- an address that doesn't work: the hold is on, and the press, the report and Kit's own page know at once
  insert into public.email_blocks (email, reason) values ('zz58a.kit@example.test', 'bounced');
  j := pg_temp.an_call('own', 'public.admin_hold_put($kit, null, ''Zz58athird'')'); j2 := pg_temp.an_call('own', 'public.admin_hold_put($kit, null, ''Zz58athird'')');
  if j = '{"state": "on_hold", "email": "not_sent"}' and j2 = j then ok := ok + 1; else problems := problems || format('6 an address that doesn''t work: %s %s', j, j2); end if;
  j := pg_temp.an_call('own', 'public.admin_hold_put($kit, null, ''Zz58aother'')');
  if j = '{"state": "on_hold", "already": true}' then ok := ok + 1; else problems := problems || ('6 on hold already, with other words: ' || j::text); end if;
  if pg_temp.an_call('own', 'public.admin_report_open($rep)') ->> 'hold_email' = 'not_sent' and pg_temp.an_call('kit', 'public.my_hold()') -> 'email_failed' = 'true' then ok := ok + 1; else problems := problems || '6 the report or my_hold doesn''t say it failed'::text; end if;
  select count(*) into n from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = 'zz58a.kit@example.test';
  if n = 0 then ok := ok + 1; else problems := problems || '6 an email is due to an address that doesn''t work'::text; end if;
