-- Checks for 20261207071640_groups_all_kinds.sql: lists take connected, saved, waiting and not-on-the-app people (only your own
-- contacts, only in your own lists), the Lists view and Contacts show them, invites reach people not on the app as
-- guest invites (no repeats, never someone else's contact), the emails function hands them out once per address, the
-- stop links (one sender, and everything), Resend events, the guest's RSVP and address, the host's list (name, never the
-- email), who brought them in on a sign-up, and that no member or stranger can read the new tables.
-- 04: still uses writes to the tables groups and group_members (group_id); column grants on group_members; guest_invites.group_id; group_candidates and group_add_filtered (no list names; 04 drops them); the private helpers group_filter_offline and group_members_offline_check; the row key groups from my_contacts_table. The file name stays: build.py pairs it with the migration 20261207071640_groups_all_kinds.sql.
-- declare: a uuid; b uuid; c uuid; d uuid; x uuid; o1 uuid; o2 uuid; o3 uuid; ox uuid; l1 uuid; l2 uuid; lx uuid; ev uuid; ev2 uuid; evx uuid; ca text; cx text; j jsonb; n int; tk uuid; stop_tk uuid; all_tk uuid; gid uuid; sg record;
  a := gen_random_uuid(); b := gen_random_uuid(); c := gen_random_uuid(); d := gen_random_uuid(); x := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.em, now(), '{}', '{}', now(), now()
  from (values (a, 'zz7g.a@example.test'), (b, 'zz7g.b@example.test'), (c, 'zz7g.c@example.test'), (d, 'zz7g.d@example.test'), (x, 'zz7g.x@example.test')) v(id, em);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  values (a, 'zz7g_a_' || substr(replace(a::text, '-', ''), 1, 8), 'Ann', 'Zz7gqa', 'Lima', 'Artist', true, 'en'),
         (b, 'zz7g_b_' || substr(replace(b::text, '-', ''), 1, 8), 'Bea', 'Zz7gqa', 'Oslo', 'Manager', true, 'en'),
         (c, 'zz7g_c_' || substr(replace(c::text, '-', ''), 1, 8), 'Cal', 'Zz7gqa', 'Bonn', 'Agent', true, 'en'),
         (d, 'zz7g_d_' || substr(replace(d::text, '-', ''), 1, 8), 'Dee', 'Zz7gqa', 'Lima', 'Producer', true, 'en'),
         (x, 'zz7g_x_' || substr(replace(x::text, '-', ''), 1, 8), 'Xan', 'Zz7gqa', 'Rome', 'Writer', true, 'en');
  insert into public.connections (requester, addressee, status, source, accepted_at) values (a, b, 'accepted', 'app', now());
  insert into public.connections (requester, addressee, status, source) values (d, a, 'pending', 'app');
  insert into public.saved_contacts (owner, member, source) values (a, c, 'member_page');
  insert into public.offline_contacts (owner, name, roles, email) values (a, 'Olga Zz7gqa', 'Host', 'Zz7g.Olga@Example.test') returning id into o1;
  insert into public.offline_contacts (owner, name, roles) values (a, 'Pia Zz7gqa', 'DJ') returning id into o2;
  insert into public.offline_contacts (owner, name, email) values (a, 'Olga Again Zz7gqa', 'zz7g.olga@example.test') returning id into o3;
  insert into public.offline_contacts (owner, name, email) values (x, 'Quin Zz7gqa', 'zz7g.quin@example.test') returning id into ox;
  insert into public.groups (owner, name, created_by) values (a, 'Zz7g crew', a) returning id into l1;
  insert into public.groups (owner, name, created_by) values (a, 'Zz7g filtered', a) returning id into l2;
  insert into public.groups (owner, name, created_by) values (x, 'Zz7g other', x) returning id into lx;
  insert into public.events (host_id, title, starts_at, timezone, venue, city, address) values (a, 'Zz7g night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima', '1 Zz7g Street') returning id into ev;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (a, 'Zz7g second', now() + interval '6 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev2;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (x, 'Zz7g elsewhere', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Rome') returning id into evx;

  -- grants first
  if has_column_privilege('authenticated', 'public.group_members', 'offline_id', 'select') and has_column_privilege('authenticated', 'public.group_members', 'id', 'select')
     and has_column_privilege('anon', 'public.signups', 'src_invite', 'insert') and not has_column_privilege('anon', 'public.signups', 'guest_invite_id', 'insert')
  then ok := ok + 1; else problems := problems || 'column grants'::text; end if;
  if not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name in ('guest_invites', 'guest_email_links', 'guest_email_stops') and grantee in ('anon', 'authenticated'))
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name in ('guest_invites', 'guest_email_links', 'guest_email_stops') and grantee in ('anon', 'authenticated'))
  then ok := ok + 1; else problems := problems || 'the guest tables can be read or written by members or strangers'::text; end if;
  if not has_function_privilege('authenticated', 'public.guest_invite_emails_due(integer)', 'execute') and not has_function_privilege('anon', 'public.guest_invite_emails_due(integer)', 'execute')
     and not has_function_privilege('authenticated', 'public.guest_invite_email_sent(uuid, text)', 'execute')
     and has_function_privilege('service_role', 'public.guest_invite_emails_due(integer)', 'execute') and has_function_privilege('service_role', 'public.guest_invite_email_sent(uuid, text)', 'execute')
     and has_function_privilege('service_role', 'public.guest_invite_email_retry(uuid)', 'execute') and has_function_privilege('service_role', 'public.email_stop(uuid)', 'execute')
     and has_function_privilege('anon', 'public.guest_invite_view(uuid)', 'execute') and has_function_privilege('anon', 'public.guest_rsvp(uuid, text)', 'execute')
     and has_function_privilege('anon', 'public.email_stop(uuid)', 'execute') and has_function_privilege('anon', 'public.invite_clicked(uuid)', 'execute')
     and not has_function_privilege('anon', 'public.list_add(uuid, uuid[])', 'execute') and not has_function_privilege('anon', 'public.invite_to_event(uuid, uuid, uuid[], text)', 'execute')
  then ok := ok + 1; else problems := problems || 'function grants'::text; end if;
  if not exists (select 1 from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname in ('group_filter_offline', 'guest_email_link', 'can_email_guest', 'group_members_offline_check')
                 and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')))
  then ok := ok + 1; else problems := problems || 'private helpers open'::text; end if;

  -- the database refuses someone else's contact in your list, and a row that's neither or both
  begin
    insert into public.group_members (group_id, offline_id) values (l1, ox);
    problems := problems || 'someone else''s contact went into a list'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin
    insert into public.group_members (group_id, profile_id, offline_id) values (l1, b, o1);
    problems := problems || 'a row with both kinds'::text;
  exception when check_violation then ok := ok + 1; end;

  ca := json_build_object('sub', a, 'role', 'authenticated')::text;
  cx := json_build_object('sub', x, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', ca, true);
  set local role authenticated;

  -- adding: connected, saved, waiting and two of your own contacts; never a stranger or someone else's contact
  n := public.list_add(l1, array[b, c, d, o1, o2, x, ox]);
  if n = 5 then ok := ok + 1; else problems := problems || ('list_add added ' || n); end if;
  if public.list_add(l1, array[b, o1]) = 0 then ok := ok + 1; else problems := problems || 'added twice'::text; end if;
  if (select (r ->> 'count')::int from jsonb_array_elements(public.my_lists(null)) r where r ->> 'id' = l1::text) = 5 then ok := ok + 1; else problems := problems || 'my_lists count'::text; end if;

  j := public.group_candidates(null, null, null, null, null, null, null, l1, null, null, 50);
  if (j ->> 'total')::int = 5
     and (select r ->> 'kind' from jsonb_array_elements(j -> 'items') r where r ->> 'id' = b::text) = 'connected'
     and (select r ->> 'kind' from jsonb_array_elements(j -> 'items') r where r ->> 'id' = c::text) = 'on_app'
     and (select r ->> 'kind' from jsonb_array_elements(j -> 'items') r where r ->> 'id' = d::text) = 'on_app'
     and (select r ->> 'kind' = 'not_on_app' and (r ->> 'has_email')::boolean from jsonb_array_elements(j -> 'items') r where r ->> 'id' = o1::text)
     and (select not (r ->> 'has_email')::boolean from jsonb_array_elements(j -> 'items') r where r ->> 'id' = o2::text)
     and position('olga@' in lower(j::text)) = 0
  then ok := ok + 1; else problems := problems || ('list candidates ' || left(j::text, 300)); end if;
  j := public.group_candidates(null, 'zz7gqa', null, 'Lima', null, null, null, l1, null, null, 50);
  if (j ->> 'total')::int = 1 then ok := ok + 1; else problems := problems || ('a city filter leaves contacts out: ' || (j ->> 'total')); end if;
  j := public.group_candidates(null, 'olga zz7gqa', null, null, null, null, null, null, null, null, 50);
  if (j ->> 'total')::int = 2 then ok := ok + 1; else problems := problems || ('search finds your contacts: ' || (j ->> 'total')); end if;
  n := public.group_add_filtered(l2, 'zz7gqa', 'host');
  if n = 1 and exists (select 1 from public.list_members where list_id = l2 and offline_id = o1) then ok := ok + 1; else problems := problems || ('add everyone filtered: ' || n); end if;
  if public.list_remove(l2, array[o1]) = 1 then ok := ok + 1; else problems := problems || 'remove a contact'::text; end if;

  -- Contacts shows the list on your own contact, and the list filter finds them
  j := public.my_contacts_table('all', 'zz7gqa', jsonb_build_object('list', l1), 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 5 and (select r -> 'groups' -> 0 ->> 'name' from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = o1::text) = 'Zz7g crew'
  then ok := ok + 1; else problems := problems || ('contacts list filter ' || (j ->> 'total')); end if;

  -- inviting the list: Bea (connected) in the app, Olga by email; Pia has no email. Since directory_no_spam an invite
  -- skips someone with no real link (private.invite_check: 'not_linked'), so Cal (only saved) and Dee (her request is
  -- still waiting) aren't invited: 1 member + 1 guest = 2, one event_invites row.
  n := public.invite_to_event(ev, l1, null, 'Come along');
  if n = 2 and (select count(*) from public.event_invites where event_id = ev) = 1 then ok := ok + 1; else problems := problems || ('invite the list: ' || n); end if;
  reset role;
  select * into sg from public.guest_invites where event_id = ev;
  if sg.offline_id = o1 and sg.invited_by = a and sg.group_id = l1 and sg.message = 'Come along' and sg.business_id is null
     and (select count(*) from public.guest_invites where event_id = ev) = 1
  then ok := ok + 1; else problems := problems || 'who brought them in, on the guest invite'::text; end if;
  tk := sg.link_token; gid := sg.id;
  set local role authenticated;
  if public.invite_to_event(ev, l1, null, null) = 0 then ok := ok + 1; else problems := problems || 'invited twice'::text; end if;
  -- the second Olga (same address, another of your contacts): invited, but only one email goes out
  if public.invite_to_event(ev, null, array[o3], null) = 1 then ok := ok + 1; else problems := problems || 'invite one contact'::text; end if;
  -- someone else can't invite your contacts, even to their own event
  perform set_config('request.jwt.claims', cx, true);
  if public.invite_to_event(evx, null, array[o1, ox], null) = 1 then ok := ok + 1; else problems := problems || 'invited someone else''s contact'::text; end if;
  if public.event_invite_people(ev) is null then ok := ok + 1; else problems := problems || 'another member sees your invite list'::text; end if;
  if (public.group_candidates(null, null, null, null, null, null, null, l1, null, null, 50) ->> 'total')::int = 0 then ok := ok + 1; else problems := problems || 'another member sees your list'::text; end if;
  begin
    perform public.list_add(l1, array[o1]);
    problems := problems || 'another member added to your list'::text;
  exception when others then ok := ok + 1; end;
  perform set_config('request.jwt.claims', ca, true);
  -- members and strangers can't read the guest tables
  begin
    perform 1 from public.guest_invites limit 1;
    problems := problems || 'a member read guest_invites'::text;
  exception when insufficient_privilege then ok := ok + 1; end;

  -- the host's list: Olga by name, as a guest, never her email. Bea plus the two Olga guest invites (o1 from the list,
  -- o3 one by one) = 3, 2 of them guests (Cal and Dee weren't invited; see above).
  j := public.event_invite_people(ev);
  if jsonb_array_length(j) = 3 and (select count(*) from jsonb_array_elements(j) r where (r ->> 'guest')::boolean) = 2
     and position('example.test' in lower(j::text)) = 0
  then ok := ok + 1; else problems := problems || ('host list ' || left(j::text, 300)); end if;
  -- invited: 1 member invite + 2 guest invites
  if (public.event_invite_stats(ev) ->> 'invited')::int = 3 then ok := ok + 1; else problems := problems || 'invite numbers'::text; end if;

  -- the emails function: one email to Olga's address for this event, with both stop links
  reset role;
  j := public.guest_invite_emails_due(100);
  select r into j from jsonb_array_elements(j) r where r ->> 'event_id' = ev::text;
  if j ->> 'email' = 'zz7g.olga@example.test' and j ->> 'first_name' = 'Olga' and j ->> 'from_name' = 'Ann Zz7gqa' and j ->> 'locale' = 'en'
     and j ->> 'link_token' = tk::text and j ->> 'title' = 'Zz7g night' and (j ->> 'stop_token') is not null and (j ->> 'stop_all_token') is not null
  then ok := ok + 1; else problems := problems || ('due: ' || coalesce(left(j::text, 300), 'none')); end if;
  stop_tk := (j ->> 'stop_token')::uuid; all_tk := (j ->> 'stop_all_token')::uuid;
  perform public.guest_invite_email_sent((j ->> 'guest_invite_id')::uuid, 're_zz7g_1');
  if not exists (select 1 from jsonb_array_elements(public.guest_invite_emails_due(100)) r where r ->> 'event_id' = ev::text) then ok := ok + 1;
  else problems := problems || 'the same address got two emails for one event'::text; end if;
  perform public.record_email_event('re_zz7g_1', 'email.delivered', 'zz7g.olga@example.test');
  perform public.record_email_event('re_zz7g_1', 'email.opened', 'zz7g.olga@example.test');
  if (select delivered_at is not null and open_count = 1 from public.guest_invites where resend_id = 're_zz7g_1') then ok := ok + 1; else problems := problems || 'delivery and opens'::text; end if;

  -- the guest, signed out: their invite, an RSVP, and the address once they're going
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  if public.invite_clicked(tk) = ev then ok := ok + 1; else problems := problems || 'click on a guest link'::text; end if;
  j := public.guest_invite_view(tk);
  if j ->> 'first_name' = 'Olga' and j ->> 'from_name' = 'Ann Zz7gqa' and (j ->> 'address') is null and (j ->> 'can_rsvp')::boolean and j ->> 'event_id' = ev::text
  then ok := ok + 1; else problems := problems || ('guest view ' || coalesce(j::text, 'null')); end if;
  j := public.guest_rsvp(tk, 'going');
  if (j ->> 'ok')::boolean and j ->> 'rsvp' = 'going' and j ->> 'address' = '1 Zz7g Street' then ok := ok + 1; else problems := problems || ('guest rsvp ' || coalesce(j::text, 'null')); end if;
  if not (public.guest_rsvp(tk, 'yes please') ->> 'ok')::boolean and not (public.guest_rsvp(gen_random_uuid(), 'going') ->> 'ok')::boolean
     and public.guest_invite_view(gen_random_uuid()) is null
  then ok := ok + 1; else problems := problems || 'bad answers or links accepted'::text; end if;
  begin
    perform 1 from public.guest_invites limit 1;
    problems := problems || 'a stranger read guest_invites'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  if (select clicked_at is not null and rsvp = 'going' from public.guest_invites where id = gid)
     and (public.event_invite_people(ev) is null)   -- not signed in as a host here
  then ok := ok + 1; else problems := problems || 'rsvp recorded'::text; end if;

  -- they join from the invite: the sign-up says who brought them in, and still waits
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, handle, city, roles, host_interest, share_interest, consent, consent_text, src_invite, src_event)
  values ('Olga', 'Zz7gqa', 'zz7g.olga@example.test', 'zz7g_olga', 'Lima', 'Host', 'no', 'busy', true, 'Yes', tk, evx);
  reset role;
  if (select came_via = 'event_invite' and brought_by = a and event_id = ev and guest_invite_id = gid and not coalesce(approved, false)
      from public.signups where email = 'zz7g.olga@example.test')
  then ok := ok + 1; else problems := problems || 'sign-up from the invite'::text; end if;

  -- stop links: "Stop invites from Ann", then "Stop all emails"
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.email_stop(stop_tk);
  if (j ->> 'ok')::boolean and (j ->> 'guest')::boolean and not (j ->> 'all')::boolean and j ->> 'sender' = 'Ann Zz7gqa' then ok := ok + 1; else problems := problems || ('stop one: ' || j::text); end if;
  reset role;
  if not private.can_email_guest('zz7g.olga@example.test', 'person', a) and private.can_email_guest('zz7g.olga@example.test', 'person', x)
  then ok := ok + 1; else problems := problems || 'stop one sender'::text; end if;
  perform set_config('request.jwt.claims', ca, true);
  set local role authenticated;
  perform public.invite_to_event(ev2, null, array[o1], null);
  reset role;
  if not exists (select 1 from jsonb_array_elements(public.guest_invite_emails_due(100)) r where r ->> 'event_id' = ev2::text) then ok := ok + 1;
  else problems := problems || 'emailed after they stopped invites'::text; end if;
  set local role anon;
  j := public.email_stop(all_tk);
  reset role;
  if (j ->> 'all')::boolean and (select reason = 'unsubscribed' and cleared_at is null from public.email_blocks where email = 'zz7g.olga@example.test')
     and not private.can_email_guest('zz7g.olga@example.test', 'person', x)
  then ok := ok + 1; else problems := problems || 'stop everything'::text; end if;
  if (public.email_stop(gen_random_uuid()) ->> 'ok')::boolean = false then ok := ok + 1; else problems := problems || 'a made-up stop link worked'::text; end if;

  -- a board takes members only: a list with a contact in it doesn't break the invite
  --  (since directory_no_spam, board_invite hands over to board_invite_people, which reads the list)
  if pg_get_functiondef('public.board_invite(uuid, uuid[], uuid, boolean)'::regprocedure)
     || coalesce((select pg_get_functiondef(p.oid) from pg_proc p where p.oid = to_regprocedure('public.board_invite_people(uuid, uuid[], uuid, boolean)')), '')
     like '%gm.profile_id is not null%' then ok := ok + 1;
  else problems := problems || 'board_invite still reads contacts'::text; end if;
  -- deleting your contact takes them out of your lists and invites
  delete from public.offline_contacts where id = o2;
  if not exists (select 1 from public.list_members where offline_id = o2) then ok := ok + 1; else problems := problems || 'a deleted contact stayed in a list'::text; end if;
