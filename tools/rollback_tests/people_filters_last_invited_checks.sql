-- Checks for 20261208194035_people_filters_last_invited.sql: the People table's role and events-attended filters (roles from the
-- profile, a business link and your own contacts; attendance only as far as you could already see it: anonymous RSVPs
-- hidden unless you run the event, events you weren't at left out, events still to come left out), that they combine
-- with city, list and each other, that a member sees only their own contacts through them, and Last invited on
-- lists: a personal list, a business list seen by its team, and never by someone outside the business.
-- Review round: checked in counts; your own maybe or not going shows nothing; a contact's maybe isn't attended; a
-- business admin and a co-host see who went (can_manage_event); cancelled events never count; business lists you're on
-- the team of show in People (column, filter, facet), never to someone outside the business, and never another
-- member's personal list.
-- 04: still uses writes to the tables groups, group_members (group_id), event_invites, guest_invites (group_id) and board_invites (via_group), and the keys groups and facets.groups from my_contacts_table.
-- declare: a uuid; b uuid; c uuid; d uuid; e uuid; x uuid; biz uuid; biz2 uuid; off_id uuid; lst uuid; l2 uuid; bl uuid; lx uuid; bd uuid; ev1 uuid; ev2 uuid; ev3 uuid; ev4 uuid; ev5 uuid; ev6 uuid; ev7 uuid; ev8 uuid; ev9 uuid; evc uuid; ca text; cx text; j jsonb; ids text[];
  -- a (the one looking); b connected; c saved; d connected; e no link to a; x someone else, outside the business
  a := gen_random_uuid(); b := gen_random_uuid(); c := gen_random_uuid(); d := gen_random_uuid(); e := gen_random_uuid(); x := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.em, now(), '{}', '{}', now(), now()
  from (values (a, 'zz09.a@example.test'), (b, 'zz09.b@example.test'), (c, 'zz09.c@example.test'), (d, 'zz09.d@example.test'),
               (e, 'zz09.e@example.test'), (x, 'zz09.x@example.test')) v(id, em);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  values (a, 'zz09_a_' || substr(replace(a::text, '-', ''), 1, 8), 'Ann', 'Zz09qa', 'Lima', 'Artist', true, 'en'),
         (b, 'zz09_b_' || substr(replace(b::text, '-', ''), 1, 8), 'Bea', 'Zz09qa', 'Lima', 'A&R, Sync', true, 'en'),
         (c, 'zz09_c_' || substr(replace(c::text, '-', ''), 1, 8), 'Cal', 'Zz09qa', 'Bonn', 'Producer', true, 'en'),
         (d, 'zz09_d_' || substr(replace(d::text, '-', ''), 1, 8), 'Dee', 'Zz09qa', 'Lima', 'DJ', true, 'en'),
         (e, 'zz09_e_' || substr(replace(e::text, '-', ''), 1, 8), 'Eve', 'Zz09qa', 'Lima', 'Sync', true, 'en'),
         (x, 'zz09_x_' || substr(replace(x::text, '-', ''), 1, 8), 'Xan', 'Zz09qa', 'Rome', 'Sync', true, 'en');
  insert into public.connections (requester, addressee, status, source, accepted_at) values (a, b, 'accepted', 'app', now()), (d, a, 'accepted', 'app', now());
  insert into public.saved_contacts (owner, member, source) values (a, c, 'member_page');
  -- x is connected to b and e, so x has contacts of their own
  insert into public.connections (requester, addressee, status, source, accepted_at) values (x, b, 'accepted', 'app', now()), (x, e, 'accepted', 'app', now());
  -- the business is Cal's (its admin); a is on its team; x has nothing to do with it
  insert into public.businesses (name, handle, created_by) values ('Zz09 Records', 'zz09' || substr(md5(random()::text), 1, 6), c) returning id into biz;
  insert into public.business_members (business_id, profile_id, role) values (biz, a, 'team') on conflict do nothing;
  -- Cal's role at a business: "sync" (any case) on the business link, Producer on the profile
  insert into public.work_emails (profile_id, email, business_id, title, position) values (c, 'cal@zz09.example.test', biz, 'sync', 0);
  insert into public.offline_contacts (owner, name, roles, email) values (a, 'Olga Zz09qa', 'Sync; Host', 'olga@zz09.example.test') returning id into off_id;
  insert into public.groups (owner, name, created_by) values (a, 'Zz09 crew', a) returning id into lst;
  insert into public.groups (owner, name, created_by) values (a, 'Zz09 never', a) returning id into l2;
  insert into public.groups (owner, business_id, name, created_by) values (null, biz, 'Zz09 label list', c) returning id into bl;
  insert into public.group_members (group_id, profile_id, added_by) values (lst, b, a), (lst, d, a), (bl, b, c);
  -- x's own personal list, with b in it: a must never see it
  insert into public.groups (owner, name, created_by) values (x, 'Zz09 x private', x) returning id into lx;
  insert into public.group_members (group_id, profile_id, added_by) values (lx, b, x);
  -- a second business, Bea's, where a is an admin
  insert into public.businesses (name, handle, created_by) values ('Zz09 Two', 'zz09t' || substr(md5(random()::text), 1, 6), b) returning id into biz2;
  insert into public.business_members (business_id, profile_id, role) values (biz2, a, 'admin') on conflict do nothing;
  -- ev1: past, a went. b public going, d anonymous going, e public going (not a's contact). a met Olga there.
  -- ev1 also: c RSVPed maybe but was checked in.
  -- ev2: past, a hosts it but didn't RSVP. d anonymous going, b public going (x wasn't there: x never sees it).
  -- ev3: still to come. b going.   ev4: past, a wasn't there and doesn't run it. b public going.
  -- ev5: a went, d only maybe.   ev6: a maybe, b going.   ev7: a not going, b going.   evc: cancelled; a and b went.
  -- ev8: biz2's event (a is its admin), d anonymous going.   ev9: Cal's, a co-hosts it, b anonymous going.
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (x, 'Zz09 showcase', now() - interval '10 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev1;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (a, 'Zz09 my night', now() - interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev2;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (x, 'Zz09 coming', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev3;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (x, 'Zz09 elsewhere', now() - interval '3 days', 'Pacific/Auckland', 'Bar', 'Rome') returning id into ev4;
  insert into public.rsvps (event_id, profile_id, status, visibility) values
    (ev1, a, 'going', 'public'), (ev1, b, 'going', 'public'), (ev1, d, 'going', 'anonymous'), (ev1, e, 'going', 'public'),
    (ev2, d, 'going', 'anonymous'), (ev2, b, 'going', 'public'), (ev3, a, 'going', 'public'), (ev3, b, 'going', 'public'), (ev4, b, 'going', 'public');
  insert into public.rsvps (event_id, profile_id, status, visibility, checked_in_at) values (ev1, c, 'maybe', 'public', now() - interval '10 days');
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (c, 'Zz09 five', now() - interval '4 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev5;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (c, 'Zz09 six', now() - interval '4 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev6;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (c, 'Zz09 seven', now() - interval '4 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev7;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (c, 'Zz09 called off', now() - interval '4 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into evc;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (b, biz2, 'Zz09 label night', now() - interval '2 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev8;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (c, 'Zz09 co-hosted', now() - interval '2 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev9;
  insert into public.event_organizers (event_id, profile_id) values (ev9, a);
  insert into public.rsvps (event_id, profile_id, status, visibility) values
    (ev5, a, 'going', 'public'), (ev5, d, 'maybe', 'public'),
    (ev6, a, 'maybe', 'public'), (ev6, b, 'going', 'public'),
    (ev7, a, 'not_going', 'public'), (ev7, b, 'going', 'public'),
    (evc, a, 'going', 'public'), (evc, b, 'going', 'public'),
    (ev8, d, 'going', 'anonymous'), (ev9, b, 'going', 'anonymous');
  -- called off after people answered: an RSVP to an event that is already cancelled is refused (20261212222409_deletion_works.sql)
  update public.events set cancelled = true where id = evc;
  insert into public.met_at (owner, offline_id, event_id, source) values (a, off_id, ev1, 'manual'), (a, off_id, evc, 'manual');
  -- invites: the crew list to an event (3 days ago, by guest invite 6 days ago) and to a board (1 day ago); the label list to an event
  insert into public.boards (slug, name, created_by) values ('zz09-' || substr(md5(random()::text), 1, 8), 'Zz09 board', a) returning id into bd;
  insert into public.event_invites (event_id, profile_id, invited_by, group_id, created_at) values (ev3, b, a, lst, now() - interval '3 days');
  insert into public.guest_invites (event_id, offline_id, invited_by, group_id, created_at) values (ev3, off_id, a, lst, now() - interval '6 days');
  insert into public.board_invites (board_id, profile_id, invited_by, via_group, created_at) values (bd, d, a, lst, now() - interval '1 day');
  insert into public.event_invites (event_id, profile_id, invited_by, business_id, group_id, created_at) values (ev3, d, a, biz, bl, now() - interval '2 days');

  -- 1. grants: members only, the helper closed
  if has_function_privilege('authenticated', 'public.my_contacts_table(text, text, jsonb, text, text, int, int)', 'execute')
     and has_function_privilege('authenticated', 'public.my_lists(uuid)', 'execute')
     and not has_function_privilege('anon', 'public.my_contacts_table(text, text, jsonb, text, text, int, int)', 'execute')
     and not has_function_privilege('anon', 'public.my_lists(uuid)', 'execute')
     and not has_function_privilege('anon', 'private.role_terms(text[])', 'execute')
     and not has_function_privilege('authenticated', 'private.role_terms(text[])', 'execute')
  then ok := ok + 1; else problems := problems || 'function grants'::text; end if;
  if private.role_terms('A&R, Sync', null, ' ; Host ·Radio| ') = array['A&R', 'Host', 'Radio', 'Sync'] then ok := ok + 1;
  else problems := problems || ('role_terms ' || private.role_terms('A&R, Sync', null, ' ; Host ·Radio| ')::text); end if;

  ca := json_build_object('sub', a, 'role', 'authenticated')::text;
  cx := json_build_object('sub', x, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', ca, true);
  set local role authenticated;

  -- 2. no filter: a's four contacts (b, c, d, Olga), never e
  j := public.my_contacts_table('all', 'zz09qa', '{}', 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 4 and not (j -> 'rows') @> jsonb_build_array(jsonb_build_object('id', e)) then ok := ok + 1;
  else problems := problems || ('contacts ' || (j ->> 'total')); end if;
  if j -> 'facets' -> 'roles' = '["A&R","DJ","Host","Producer","Sync"]'::jsonb or j -> 'facets' -> 'roles' = '["A&R","DJ","Host","Producer","sync"]'::jsonb
  then ok := ok + 1; else problems := problems || ('roles facet ' || (j -> 'facets' -> 'roles')::text); end if;
  -- events attended: ev1 (went), ev2 (hosts), ev8 (business admin), ev9 (co-host); never the one to come, one a wasn't
  -- at, one where only a maybe came (ev5), where a was only maybe or not going (ev6, ev7), or a cancelled one (evc)
  select array_agg(v ->> 'id' order by v ->> 'id') into ids from jsonb_array_elements(j -> 'facets' -> 'attended') v;
  if ids = (select array_agg(z::text order by z::text) from unnest(array[ev1, ev2, ev8, ev9]) z) then ok := ok + 1;
  else problems := problems || ('attended facet ' || (j -> 'facets' -> 'attended')::text); end if;

  -- 3. role: profile roles split, a business link's role, your own contact's role; any case
  j := public.my_contacts_table('all', 'zz09qa', '{"role":"SYNC"}', 'name', 'asc', 50, 0);
  select array_agg(r ->> 'name' order by r ->> 'name') into ids from jsonb_array_elements(j -> 'rows') r;
  if ids = array['Bea Zz09qa', 'Cal Zz09qa', 'Olga Zz09qa'] then ok := ok + 1; else problems := problems || ('role sync ' || coalesce(ids::text, 'none')); end if;
  j := public.my_contacts_table('all', 'zz09qa', '{"role":"a&r"}', 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = b::text then ok := ok + 1; else problems := problems || 'role a&r'::text; end if;
  j := public.my_contacts_table('all', 'zz09qa', '{"role":"Syn"}', 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 0 then ok := ok + 1; else problems := problems || 'role matched part of a word'::text; end if;

  -- 4. events attended: what a could already see
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev1), 'name', 'asc', 50, 0);
  select array_agg(r ->> 'name' order by r ->> 'name') into ids from jsonb_array_elements(j -> 'rows') r;
  -- Cal RSVPed maybe but was checked in; d's RSVP is anonymous; e isn't a's contact
  if ids = array['Bea Zz09qa', 'Cal Zz09qa', 'Olga Zz09qa'] then ok := ok + 1;
  else problems := problems || ('attended ev1 ' || coalesce(ids::text, 'none')); end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev2), 'name', 'asc', 50, 0);
  select array_agg(r ->> 'name' order by r ->> 'name') into ids from jsonb_array_elements(j -> 'rows') r;
  if ids = array['Bea Zz09qa', 'Dee Zz09qa'] then ok := ok + 1;   -- a runs it, so sees the anonymous RSVP
  else problems := problems || ('attended at your own event ' || coalesce(ids::text, 'none')); end if;
  if (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev3), 'name', 'asc', 50, 0) ->> 'total')::int = 0
     and (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev4), 'name', 'asc', 50, 0) ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || 'attended counts an event to come or one you weren''t at'::text; end if;
  if (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev5), 'name', 'asc', 50, 0) ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || 'a maybe counted as attended'::text; end if;
  if (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev6), 'name', 'asc', 50, 0) ->> 'total')::int = 0
     and (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev7), 'name', 'asc', 50, 0) ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || 'you were only maybe or not going, yet saw who went'::text; end if;
  if (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', evc), 'name', 'asc', 50, 0) ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || 'a cancelled event counted (RSVP or met there)'::text; end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev8), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = d::text then ok := ok + 1;
  else problems := problems || 'a business admin doesn''t see who went to its event'::text; end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev9), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = b::text then ok := ok + 1;
  else problems := problems || 'a co-host doesn''t see who went'::text; end if;

  -- 5. they combine with each other, city, list, search and the kind chips
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev1, 'role', 'sync'), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 3 then ok := ok + 1; else problems := problems || ('role and attended ' || (j ->> 'total')); end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev1, 'role', 'sync', 'city', 'lima'), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = b::text then ok := ok + 1; else problems := problems || 'with city'::text; end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('role', 'sync', 'list', lst), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = b::text then ok := ok + 1; else problems := problems || 'with list'::text; end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('role', 'producer', 'list', lst), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 0 then ok := ok + 1; else problems := problems || 'role and list should find no one'::text; end if;
  j := public.my_contacts_table('not_on_app', 'zz09qa', jsonb_build_object('role', 'sync'), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and (j -> 'counts' ->> 'all')::int = 3 and j -> 'rows' -> 0 ->> 'id' = off_id::text then ok := ok + 1;
  else problems := problems || 'with the kind chips'::text; end if;
  j := public.my_contacts_table('all', 'bea', jsonb_build_object('role', 'sync'), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 then ok := ok + 1; else problems := problems || 'with search'::text; end if;

  -- 6. Last invited: the crew list's latest invite (the board, a day ago); a list never used has none;
  --    the label list is seen by its team (a)
  j := public.my_lists(null);
  if (select (g ->> 'last_invited')::timestamptz between now() - interval '1 day 1 minute' and now() - interval '23 hours'
      from jsonb_array_elements(j) g where g ->> 'id' = lst::text)
     and (select g -> 'last_invited' = 'null'::jsonb from jsonb_array_elements(j) g where g ->> 'id' = l2::text)
     and not j @> jsonb_build_array(jsonb_build_object('id', bl))
  then ok := ok + 1; else problems := problems || ('last invited, personal ' || j::text); end if;
  j := public.my_lists(biz);
  if jsonb_array_length(j) = 1 and j -> 0 ->> 'id' = bl::text
     and (j -> 0 ->> 'last_invited')::timestamptz between now() - interval '2 days 1 minute' and now() - interval '47 hours'
  then ok := ok + 1; else problems := problems || ('last invited, business ' || j::text); end if;

  -- 7. someone else: their own contacts only, none of a's lists, and nothing of a business they're not in
  perform set_config('request.jwt.claims', cx, true);
  j := public.my_contacts_table('all', 'zz09qa', '{"role":"sync"}', 'name', 'asc', 50, 0);
  select array_agg(r ->> 'id' order by r ->> 'id') into ids from jsonb_array_elements(j -> 'rows') r;
  if ids = (select array_agg(z::text order by z::text) from unnest(array[b, e]) z)
     and not (j -> 'facets' -> 'roles') @> '["Host"]' and not (j -> 'facets' -> 'roles') @> '["Producer"]'
  then ok := ok + 1; else problems := problems || ('x sees ' || coalesce(ids::text, 'none')); end if;
  -- x hosts ev1 and ev3, so sees every RSVP there, but only among x's own contacts
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('attended', ev1), 'name', 'asc', 50, 0);
  select array_agg(r ->> 'id' order by r ->> 'id') into ids from jsonb_array_elements(j -> 'rows') r;
  if ids = (select array_agg(z::text order by z::text) from unnest(array[b, e]) z) then ok := ok + 1;
  else problems := problems || ('x attended ' || coalesce(ids::text, 'none')); end if;
  if public.my_lists(biz) = '[]'::jsonb and not public.my_lists(null) @> jsonb_build_array(jsonb_build_object('id', lst))
  then ok := ok + 1; else problems := problems || 'someone outside the business sees its lists'::text; end if;
  -- x's events attended: ev1 and ev4 (x runs them); never ev2, where b went but x wasn't
  j := public.my_contacts_table('all', 'zz09qa', '{}', 'name', 'asc', 50, 0);
  select array_agg(v ->> 'id' order by v ->> 'id') into ids from jsonb_array_elements(j -> 'facets' -> 'attended') v;
  if ids = (select array_agg(z::text order by z::text) from unnest(array[ev1, ev4]) z) then ok := ok + 1;
  else problems := problems || ('x attended facet ' || (j -> 'facets' -> 'attended')::text); end if;
  -- x shares b with a, but sees only x's own list on b: not the label list (not on its team), not a's crew
  if (select r -> 'groups' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text) = jsonb_build_array(jsonb_build_object('id', lx, 'name', 'Zz09 x private', 'business_id', null))
     and not (j -> 'facets' -> 'groups') @> jsonb_build_array(jsonb_build_object('id', bl))
     and (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('list', bl), 'name', 'asc', 50, 0) ->> 'total')::int = 0
     and (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('list', lst), 'name', 'asc', 50, 0) ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || ('x sees a business or someone else''s list ' || (j -> 'facets' -> 'groups')::text); end if;

  -- 9. business lists in People: a, on the label's team, sees the label list on b (column, filter, facet), with its
  --    business; never x's personal list
  perform set_config('request.jwt.claims', ca, true);
  j := public.my_contacts_table('all', 'zz09qa', '{}', 'name', 'asc', 50, 0);
  if (select r -> 'groups' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text)
       @> jsonb_build_array(jsonb_build_object('id', bl, 'business_id', biz), jsonb_build_object('id', lst, 'business_id', null))
     and not (select r -> 'groups' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text) @> jsonb_build_array(jsonb_build_object('id', lx))
  then ok := ok + 1; else problems := problems || ('lists column ' || coalesce((select r -> 'groups' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = b::text)::text, 'none')); end if;
  if (j -> 'facets' -> 'groups') @> jsonb_build_array(jsonb_build_object('id', bl, 'business_id', biz), jsonb_build_object('id', lst), jsonb_build_object('id', l2))
     and not (j -> 'facets' -> 'groups') @> jsonb_build_array(jsonb_build_object('id', lx))
  then ok := ok + 1; else problems := problems || ('lists facet ' || (j -> 'facets' -> 'groups')::text); end if;
  j := public.my_contacts_table('all', 'zz09qa', jsonb_build_object('list', bl), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = b::text
     and (public.my_contacts_table('all', 'zz09qa', jsonb_build_object('list', lx), 'name', 'asc', 50, 0) ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || 'business list filter'::text; end if;
  reset role;

  -- 8. a stranger can call neither
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform public.my_contacts_table('all', null, '{"role":"sync"}', 'name', 'asc', 50, 0);
    problems := problems || 'a stranger can list contacts'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin
    perform public.my_lists(null);
    problems := problems || 'a stranger can read lists'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
