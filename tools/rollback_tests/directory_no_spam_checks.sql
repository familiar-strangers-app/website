-- Checks for 20261209153442_directory_no_spam.sql (batch 3, tickets 15-21). Who can see and do what: a stranger (signed out), a
-- saved-only member (Sid), a connected member (Cora), a follower (Fay), past guests (Gil; Gwen with the switch off), a
-- team member (Tom), the business admin (Ada) and an app admin (Pam, with the authenticator code). Covered: the
-- directory (findable only, never self, deleted or unlisted; states; filters; no email, phone, notes or hidden photo),
-- requests (message, source 'directory' kept after accepting, already asked, they asked you, withdrawn and declined
-- recorded, scans never counted, the 21st in 24 hours refused with FS429 through both doors), invites skipping people
-- with no real link and people who stopped (or are on holiday from) the business, saying why, with the old functions
-- still returning a number; promo reach; import (dry run saves nothing, verdicts, a member refused looks exactly like a
-- stopped stranger, admins only); Business contacts' "stopped" and the import on the added link; Settings' list of
-- businesses (no list names) and Remove me; the holiday-over note (once, even run twice; none while stopped);
-- my_notifications' optional argument; my_boards' business; the admin flags (counts only, never a message); the new
-- tables closed; account deletion still works. Review round: wire_route unchanged for a stopped member; the badge count
-- and mark-seen with and without p_all; a card scan at the limit connects and isn't counted; the office account and a
-- banned member never in the directory; import's single "skipped" (a switch-off member, a member who left, a member
-- with no link and a stranger who stopped all look the same); a team member and a non-staff board moderator inviting;
-- a holiday ended early (no note); the import daily cap; "invitable" on Business contacts.
-- declare: a uuid; t uuid; c uuid; s uuid; f uuid; g uuid; g2 uuid; x uuid; hh uuid; h2 uuid; h3 uuid; n uuid; q uuid; d uuid; r uuid; i uuid; pam uuid; w uuid; l uuid; mo uuid; bn uuid; bo uuid; h4 uuid; promo uuid; tok uuid; nh text; cl_mo text; bz uuid; ev_past uuid; ev_next uuid; ev_c uuid; o1 uuid; o2 uuid; lb uuid; la uuid; bd uuid; cid uuid; j jsonb; j2 jsonb; rw jsonb; rows_ jsonb; ids text[]; cnt int; txt text; cl_a text; cl_t text; cl_c text; cl_s text; cl_f text; cl_g text; cl_x text; cl_h text; cl_h2 text; cl_n text; cl_r text; cl_pam text; cl_pam1 text; m_real uuid; m_realb uuid; scan text := '';
  a := gen_random_uuid(); t := gen_random_uuid(); c := gen_random_uuid(); s := gen_random_uuid(); f := gen_random_uuid();
  g := gen_random_uuid(); g2 := gen_random_uuid(); x := gen_random_uuid(); hh := gen_random_uuid(); h2 := gen_random_uuid();
  h3 := gen_random_uuid(); n := gen_random_uuid(); q := gen_random_uuid(); d := gen_random_uuid(); r := gen_random_uuid();
  i := gen_random_uuid(); pam := gen_random_uuid(); w := gen_random_uuid(); l := gen_random_uuid(); mo := gen_random_uuid();
  bn := gen_random_uuid(); bo := gen_random_uuid(); h4 := gen_random_uuid();
  perform set_config('request.jwt.claims', '{}', true);   -- setup rows are written by nobody signed in: never requests
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', 'zzds.' || v.k || '@example.test', now(), '{}', '{}', now(), now()
  from (values (a, 'a'), (t, 't'), (c, 'c'), (s, 's'), (f, 'f'), (g, 'g'), (g2, 'g2'), (x, 'x'), (hh, 'h'), (h2, 'h2'), (h3, 'h3'),
               (n, 'n'), (q, 'q'), (d, 'd'), (r, 'r'), (i, 'i'), (pam, 'pam'), (w, 'w'), (l, 'l'), (mo, 'mo'),
               (bn, 'bn'), (bo, 'bo'), (h4, 'h4')) v(id, k);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale, avatar_path, card_photo)
  select v.id, 'zzds_' || substr(replace(v.id::text, '-', ''), 1, 10), v.fn, 'Zzdsqa', v.city, v.roles, v.findable, 'en', case when v.av is not null then 'u/' || v.id || '/' || v.av end, v.cp   -- a photo must sit in the member's own folder
  from (values (a, 'Ada', 'Lima', 'Label boss', true, 'a.jpg', true), (t, 'Tom', 'Lima', 'Booker', false, null, false),
               (c, 'Cora', 'Lima', 'Producer', true, null, false), (s, 'Sid', 'Oslo', 'DJ', true, null, false),
               (f, 'Fay', 'Oslo', 'Singer', true, null, false), (g, 'Gil', 'Bonn', 'Writer', false, null, false),
               (g2, 'Gwen', 'Bonn', 'Writer', false, null, false), (x, 'Xan', 'Rome', 'Writer', false, null, false),
               (hh, 'Hal', 'Rome', 'Writer', false, null, false), (h2, 'Hope', 'Rome', 'Writer', false, null, false),
               (h3, 'Hugo', 'Rome', 'Writer', false, null, false), (n, 'Nia', 'Oslo', 'Producer', true, 'n.jpg', false),
               (q, 'Quin', 'Oslo', 'Producer', false, null, false), (d, 'Dov', 'Oslo', 'Producer', true, null, false),
               (r, 'Rex', 'Oslo', 'Manager', true, null, false), (i, 'Ida', 'Oslo', 'Manager', false, null, false),
               (pam, 'Pam', 'Lima', 'Staff', false, null, false), (w, 'Wes', 'Lima', 'Writer', false, null, false),
               (l, 'Lea', 'Lima', 'Writer', false, null, false), (mo, 'Mo', 'Lima', 'Writer', false, null, false),
               (bn, 'Ben', 'Oslo', 'Producer', true, null, false), (h4, 'Hana', 'Rome', 'Writer', false, null, false)) v(id, fn, city, roles, findable, av, cp);
  -- the office account (findable asked for; its profile trigger turns that off) and a member blocked in Auth
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale, backoffice)
  values (bo, 'zzds_bo' || substr(md5(random()::text), 1, 6), 'Bo', 'Zzdsqa', 'Oslo', 'Producer', true, 'en', true);
  update auth.users set banned_until = now() + interval '1 day' where id = bn;
  update public.profiles set deleting_at = now() where id = d;
  insert into private.admins (user_id) values (pam);
  insert into public.profile_private (id, channels, card_shows, business_lists) values
    (n, '{"whatsapp":"+64 21 555 0144"}', '{"email":true}', true), (g2, '{}', '{"email":false}', false),
    (c, '{"signal":"+64 21 555 0155"}', '{"email":false}', true), (w, '{}', '{"email":false}', false)
  on conflict (id) do update set channels = excluded.channels, card_shows = excluded.card_shows, business_lists = excluded.business_lists;
  insert into public.businesses (name, handle, created_by) values ('Zzds Records', 'zzds' || substr(md5(random()::text), 1, 8), a) returning id into bz;
  insert into public.business_members (business_id, profile_id, role) values (bz, a, 'admin'), (bz, t, 'team') on conflict do nothing;
  insert into public.business_follows (business_id, profile_id) values (bz, f), (bz, x), (bz, hh);
  update public.business_follows set event_invites = false where business_id = bz and profile_id = x;   -- Xan stopped by email link
  insert into public.connections (requester, addressee, status, source, accepted_at) values (a, c, 'accepted', 'app', now()),
    (a, w, 'accepted', 'app', now()), (l, a, 'accepted', 'app', now()), (mo, n, 'accepted', 'app', now());
  insert into public.list_optouts (profile_id, business_id) values (l, bz);   -- Lea took herself out of the business
  insert into public.connections (requester, addressee, status, source) values (r, c, 'pending', 'app');
  insert into public.saved_contacts (owner, member, source) values (c, s, 'search'), (a, s, 'search');
  insert into public.contact_notes (owner, contact, how_met) values (c, a, 'ZZPLANTED how we met');
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (a, bz, 'Zzds night one', now() - interval '2 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev_past;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (a, bz, 'Zzds night two', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev_next;
  insert into public.events (host_id, title, starts_at, timezone, venue, city) values (c, 'Zzds Cora party', now() + interval '6 days', 'Pacific/Auckland', 'Home', 'Lima') returning id into ev_c;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_past, g, 'going', 'public'), (ev_past, g2, 'going', 'public');
  -- Hal on holiday from the business; Hope's holiday ended an hour ago; Hugo's ended too but he has since stopped it
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at) values
    (hh, 'business', bz, 'invites', 'snoozed', now() + interval '3 days', 'settings', now()),
    (h2, 'business', bz, 'all', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '4 days'),
    (h3, 'business', bz, 'invites', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '4 days'),
    (h3, 'business', bz, 'all', 'muted', null, 'settings', now()),
    (h4, 'business', bz, 'all', 'snoozed', now() - interval '1 hour', 'settings', now() - interval '1 hour');   -- Hana ended hers early
  insert into public.offline_contacts (owner, name, email) values (a, 'Oli Zzdsqa', 'oli.zzds@example.test') returning id into o1;
  insert into public.offline_contacts (owner, name, email) values (a, 'Opal Zzdsqa', 'opal.zzds@example.test') returning id into o2;
  insert into public.guest_email_stops (email, sender_kind, sender_id) values ('opal.zzds@example.test', 'business', bz);
  insert into public.email_blocks (email, reason) values ('blk.zzds@example.test', 'bounced') on conflict (email) do nothing;
  insert into public.lists (owner, business_id, name, created_by) values (null, bz, 'ZZLISTNAME label list', a) returning id into lb;
  insert into public.lists (owner, name, created_by) values (a, 'Zzds Ada personal', a) returning id into la;
  insert into public.list_members (list_id, profile_id, added_by) values (lb, f, a), (lb, x, a), (lb, hh, a), (la, s, a), (la, n, a);
  insert into public.boards (slug, name, created_by, business_id) values ('zzds-' || substr(md5(random()::text), 1, 8), 'Zzds board', a, bz) returning id into bd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, a, 'moderator', 'created'),
    (bd, t, 'moderator', 'admin'), (bd, mo, 'moderator', 'admin');   -- Tom is on the team; Mo moderates but isn't staff
  -- a promo sent to the business list (Xan, who stopped the business, is in it)
  begin
    insert into public.wire_promos (business_id, state, title, audience, published_at)
    values (bz, 'published', 'Zzds promo', 'limited', now() - interval '1 day') returning id into promo;
    insert into public.wire_promo_lists (promo_id, list_id) values (promo, lb);
  exception when others then problems := problems || ('premise: couldn''t make a test promo: ' || sqlerrm); end;
  -- request history: Rex sent 20 in the last hour and 20 three days ago; Ida's 8 from 10 days ago were never answered;
  -- Cora's 8 from 10 days ago were all accepted
  insert into public.connection_requests (requester, addressee, source, message, created_at)
  select r, a, 'directory', 'ZZPLANTED spam message', now() - k * interval '1 minute' from generate_series(1, 20) k;
  insert into public.connection_requests (requester, addressee, source, message, created_at)
  select r, a, 'directory', 'ZZPLANTED spam message', now() - interval '3 days' - k * interval '1 minute' from generate_series(1, 20) k;
  insert into public.connection_requests (requester, addressee, created_at) select i, a, now() - interval '10 days' - k * interval '1 minute' from generate_series(1, 8) k;
  insert into public.connection_requests (requester, addressee, created_at, outcome, outcome_at)
  select c, a, now() - interval '10 days' - k * interval '1 minute', 'accepted', now() - interval '9 days' from generate_series(1, 8) k;
  cl_a := json_build_object('sub', a, 'role', 'authenticated')::text; cl_t := json_build_object('sub', t, 'role', 'authenticated')::text;
  cl_c := json_build_object('sub', c, 'role', 'authenticated')::text; cl_s := json_build_object('sub', s, 'role', 'authenticated')::text;
  cl_f := json_build_object('sub', f, 'role', 'authenticated')::text; cl_g := json_build_object('sub', g, 'role', 'authenticated')::text;
  cl_x := json_build_object('sub', x, 'role', 'authenticated')::text; cl_h := json_build_object('sub', hh, 'role', 'authenticated')::text;
  cl_h2 := json_build_object('sub', h2, 'role', 'authenticated')::text; cl_n := json_build_object('sub', n, 'role', 'authenticated')::text;
  cl_r := json_build_object('sub', r, 'role', 'authenticated')::text; cl_mo := json_build_object('sub', mo, 'role', 'authenticated')::text;
  cl_pam := json_build_object('sub', pam, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  cl_pam1 := json_build_object('sub', pam, 'role', 'authenticated', 'aal', 'aal1', 'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text;
  if (select source from public.connections where requester = r and addressee = c) = 'app'
     and not exists (select 1 from public.connection_requests where requester in (a, r) and connection_id is not null)
  then ok := ok + 1; else problems := problems || 'setup rows written by nobody signed in were taken as requests'::text; end if;

  -- 1. the tables: no grants for strangers, members or public; RLS on, no policies; every foreign key indexed
  if not exists (select 1 from pg_class tb, aclexplode(tb.relacl) ac
                 where tb.oid in ('public.connection_requests'::regclass, 'public.business_imports'::regclass, 'public.business_contacts'::regclass)
                   and ac.grantee in (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid))
  then ok := ok + 1; else problems := problems || 'table grants for strangers or members on the new tables'::text; end if;
  if not exists (select 1 from information_schema.column_privileges
                 where table_schema = 'public' and grantee in ('anon', 'authenticated', 'PUBLIC')
                   and ((table_name = 'hear_from' and column_name = 'missed_note_for') or (table_name = 'notifications' and column_name = 'detail')
                        or table_name in ('connection_requests', 'business_imports')))
  then ok := ok + 1; else problems := problems || 'a new column is granted to members or strangers'::text; end if;
  if (select bool_and(relrowsecurity) from pg_class where oid in ('public.connection_requests'::regclass, 'public.business_imports'::regclass))
     and not exists (select 1 from pg_policy where polrelid in ('public.connection_requests'::regclass, 'public.business_imports'::regclass))
  then ok := ok + 1; else problems := problems || 'RLS off, or a policy exists, on connection_requests or business_imports'::text; end if;
  select count(*) into cnt from pg_constraint k
  where k.contype = 'f' and k.conrelid in ('public.connection_requests'::regclass, 'public.business_imports'::regclass, 'public.business_contacts'::regclass)
    and not exists (select 1 from pg_index ix where ix.indrelid = k.conrelid and ix.indkey[0] = k.conkey[1]);
  if cnt = 0 then ok := ok + 1; else problems := problems || format('%s foreign keys without an index', cnt); end if;
  if not exists (select 1 from pg_class tb, aclexplode(tb.relacl) ac
                 where tb.oid in ('public.connection_requests'::regclass, 'public.business_imports'::regclass)
                   and ac.privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN') and ac.grantee in (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid))   -- service_role gets them by default; fine
  then ok := ok + 1; else problems := problems || 'TRUNCATE, REFERENCES, TRIGGER or MAINTAIN granted on a new table'::text; end if;
  if (select bool_and(has_function_privilege('authenticated', fn::regprocedure, 'execute') and not has_function_privilege('anon', fn::regprocedure, 'execute'))
      from unnest(array['public.connect_request(uuid, text, text)', 'public.my_requests()', 'public.directory_table(text, jsonb, text, text, int, int)',
                        'public.invite_people_to_event(uuid, uuid, uuid[], text)', 'public.board_invite_people(uuid, uuid[], uuid, boolean)',
                        'public.business_list_reach(uuid)', 'public.business_contacts_import(uuid, jsonb, text, boolean)',
                        'public.business_contact_add(uuid, text, text)', 'public.business_imports_list(uuid)', 'public.my_business_links()',
                        'public.my_notifications(integer, boolean)', 'public.admin_request_flags()', 'public.invite_to_event(uuid, uuid, uuid[], text)',
                        'public.board_invite(uuid, uuid[], uuid, boolean)', 'public.contact_save(uuid, text, uuid)', 'public.my_boards()',
                        'public.business_contacts_table(uuid, text, jsonb, text, text, int, int)', 'public.business_contact_remove(uuid, uuid)']) fn)
  then ok := ok + 1; else problems := problems || 'function grants (members should call, strangers not)'::text; end if;
  if not exists (select 1 from pg_proc p where p.pronamespace = 'private'::regnamespace
                 and p.proname in ('request_quota', 'connection_request_limit', 'connection_request_log', 'biz_stopped', 'biz_holiday', 'biz_quiet',
                                   'guest_stopped', 'invite_check', 'import_member_verdict', 'holiday_notes_due', 'wire_route', 'business_contact_links')
                 and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')))
  then ok := ok + 1; else problems := problems || 'private helpers callable by members or strangers'::text; end if;
  if (select count(*) from pg_proc where proname = 'my_notifications' and pronamespace = 'public'::regnamespace) = 1
  then ok := ok + 1; else problems := problems || 'my_notifications has more than one version (a call with lim only would be ambiguous)'::text; end if;
  if exists (select 1 from cron.job where jobname = 'holiday-notes' and command like '%private.holiday_notes_due()%' and command not like '%http%')
  then ok := ok + 1; else problems := problems || 'the holiday-notes job is missing or names an address'::text; end if;

  -- 2. a stranger: nothing at all
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.directory_table(); problems := problems || 'a stranger can read the directory'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.connect_request(a); problems := problems || 'a stranger can ask to connect'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.my_requests(); problems := problems || 'a stranger can read requests'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.my_business_links(); problems := problems || 'a stranger can read business links'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_contacts_import(bz, '[]'::jsonb); problems := problems || 'a stranger can import'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.admin_request_flags(); problems := problems || 'a stranger can read the admin flags'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform 1 from public.connection_requests limit 1; problems := problems || 'a stranger can read connection_requests'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform 1 from public.business_imports limit 1; problems := problems || 'a stranger can read business_imports'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;

  -- 3. members can't touch the new tables directly
  perform set_config('request.jwt.claims', cl_c, true);
  set local role authenticated;
  begin perform 1 from public.connection_requests limit 1; problems := problems || 'a member can read connection_requests'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin insert into public.connection_requests (requester, addressee) values (c, a); problems := problems || 'a member can write connection_requests'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform 1 from public.business_imports limit 1; problems := problems || 'a member can read business_imports'::text;
  exception when insufficient_privilege then ok := ok + 1; end;

  -- 4. the directory, as Cora (connected to Ada, saved Sid, Rex asked her). Only findable members; never herself,
  --    Quin (not findable) or Dov (being deleted). No email, phone, notes, message or hidden photo anywhere.
  j := public.directory_table('zzdsqa');
  scan := scan || j::text;
  select coalesce(array_agg(v ->> 'first_name' order by v ->> 'first_name'), '{}') into ids from jsonb_array_elements(j -> 'rows') v;
  if ids = array['Ada', 'Fay', 'Nia', 'Rex', 'Sid'] and (j ->> 'total')::int = 5 then ok := ok + 1;
  else problems := problems || ('directory rows ' || ids::text); end if;
  if not exists (select 1 from jsonb_array_elements(j -> 'rows') v where v ->> 'id' in (bo::text, bn::text, d::text, q::text, c::text))
  then ok := ok + 1; else problems := problems || 'directory shows the office account, a blocked, deleted or unlisted member, or yourself'::text; end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = a::text;
  if rw ->> 'state' = 'connected' and rw -> 'request' = 'null'::jsonb and rw ->> 'avatar_path' = 'u/' || a || '/a.jpg'
     and rw -> 'email' = 'null'::jsonb and (rw ->> 'email_hidden')::boolean and rw -> 'phone' = 'null'::jsonb and rw -> 'how_met' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('directory: connected row ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = n::text;
  if rw ->> 'state' = 'none' and rw -> 'avatar_path' = 'null'::jsonb and rw -> 'email' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('directory: Nia shows a photo she keeps off her card, or an email ' || coalesce(rw::text, 'missing')); end if;
  if (select v ->> 'state' from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = s::text) = 'saved'
     and (select (v ->> 'saved')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = s::text)
     and (select v ->> 'state' from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = r::text) = 'request_received'
     and (select v ->> 'request' from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = r::text) = 'received'
  then ok := ok + 1; else problems := problems || 'directory: saved or request_received state wrong'::text; end if;
  if (j -> 'counts' ->> 'all')::int = 5 and (j -> 'counts' ->> 'saved')::int = 1 and (j -> 'counts' ->> 'connected')::int = 1
     and (j -> 'counts' ->> 'request_received')::int = 1 and (j -> 'counts' ->> 'none')::int = 2
     and j -> 'facets' -> 'cities' = '["Lima", "Oslo"]'::jsonb and (j -> 'requests' ->> 'limit')::int = 20
  then ok := ok + 1; else problems := problems || ('directory counts or facets ' || (j -> 'counts')::text || (j -> 'facets')::text); end if;
  j := public.directory_table('zzdsqa', '{"state":"saved"}');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = s::text and (j -> 'counts' ->> 'all')::int = 5 then ok := ok + 1;
  else problems := problems || 'directory: state filter'::text; end if;
  j := public.directory_table('zzdsqa', '{"city":"oslo","role":"producer"}');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = n::text then ok := ok + 1;
  else problems := problems || ('directory: city and role filter ' || (j ->> 'total')); end if;
  j := public.directory_table('zzdsqa', '{}', 'city', 'desc', 2, 0);
  if jsonb_array_length(j -> 'rows') = 2 and j -> 'rows' -> 0 ->> 'city' = 'Oslo' and (j ->> 'total')::int = 5 then ok := ok + 1;
  else problems := problems || 'directory: sort and page'::text; end if;
  j := public.directory_table('zzdsqa nia');
  if (j ->> 'total')::int = 1 then ok := ok + 1; else problems := problems || 'directory: every word must match'::text; end if;
  -- Quin (not findable) still uses it, and isn't in it for anyone
  perform set_config('request.jwt.claims', json_build_object('sub', q, 'role', 'authenticated')::text, true);
  j := public.directory_table('zzdsqa');
  if (j ->> 'total')::int = 6 and not exists (select 1 from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = q::text) then ok := ok + 1;
  else problems := problems || 'directory: a member who isn''t findable can''t use it, or sees themselves'::text; end if;

  -- 5. requests, as Cora
  perform set_config('request.jwt.claims', cl_c, true);
  begin perform public.connect_request(c); problems := problems || 'asked to connect with yourself'::text;
  exception when no_data_found then ok := ok + 1; end;
  begin perform public.connect_request(d); problems := problems || 'asked to connect with an account being deleted'::text;
  exception when no_data_found then ok := ok + 1; end;
  begin perform public.connect_request(gen_random_uuid()); problems := problems || 'asked to connect with nobody'::text;
  exception when no_data_found then ok := ok + 1; end;
  begin perform public.connect_request(n, repeat('x', 201)); problems := problems || 'a 201-character message went through'::text;
  exception when invalid_parameter_value then ok := ok + 1; end;
  j := public.connect_request(n, '  Hi there  ', 'directory');
  cid := (j ->> 'connection_id')::uuid;
  if j ->> 'state' = 'request_sent' and (j ->> 'new')::boolean and (j -> 'requests' ->> 'used')::int = 1 and (j -> 'requests' ->> 'left')::int = 19
  then ok := ok + 1; else problems := problems || ('connect_request ' || j::text); end if;
  reset role;
  if (select source from public.connections where id = cid) = 'directory'
     and (select message from public.connection_requests where connection_id = cid) = 'Hi there'
  then ok := ok + 1; else problems := problems || 'the request lost its source or message'::text; end if;
  set local role authenticated;
  j := public.connect_request(n, 'again');
  if not (j ->> 'new')::boolean and j ->> 'state' = 'request_sent' and (j -> 'requests' ->> 'used')::int = 1 then ok := ok + 1;
  else problems := problems || 'asking twice made a second request'::text; end if;
  j := public.connect_request(q, null, 'directory');   -- Quin isn't findable: recorded as 'app'
  reset role;
  if (select source from public.connections where id = (j ->> 'connection_id')::uuid) = 'app' then ok := ok + 1;
  else problems := problems || 'a request to someone not findable was recorded as from the directory'::text; end if;
  set local role authenticated;
  j := public.connect_request(r);   -- Rex asked Cora: this accepts it
  reset role;
  if j ->> 'state' = 'connected' and (select status from public.connections where requester = r and addressee = c) = 'accepted' then ok := ok + 1;
  else problems := problems || ('asking someone who asked you didn''t accept ' || j::text); end if;
  -- Nia sees the request with its message; Cora sees what she sent
  perform set_config('request.jwt.claims', cl_n, true);
  set local role authenticated;
  j := public.my_requests();
  select v into rw from jsonb_array_elements(j -> 'received') v where v ->> 'id' = c::text;
  if rw ->> 'message' = 'Hi there' and rw ->> 'source' = 'directory' and rw ->> 'connection_id' = cid::text and rw -> 'email' is null
  then ok := ok + 1; else problems := problems || ('my_requests received ' || coalesce(rw::text, 'missing')); end if;
  perform set_config('request.jwt.claims', cl_c, true);
  j := public.my_requests();
  if (select count(*) from jsonb_array_elements(j -> 'sent') v where v ->> 'id' in (n::text, q::text)) = 2
     and not exists (select 1 from jsonb_array_elements(j -> 'received') v where v ->> 'id' = r::text)
  then ok := ok + 1; else problems := problems || 'my_requests sent'::text; end if;
  reset role;
  -- Nia accepts (today's screen: a direct update): the source stays 'directory', the outcome is recorded
  perform set_config('request.jwt.claims', cl_n, true);
  update public.connections set status = 'accepted', accepted_at = now() where id = cid;
  if (select source from public.connections where id = cid) = 'directory'
     and (select outcome from public.connection_requests where connection_id = cid) = 'accepted'
  then ok := ok + 1; else problems := problems || 'accepting lost the directory source or the outcome'::text; end if;
  perform set_config('request.jwt.claims', cl_c, true);
  set local role authenticated;
  if (select v ->> 'state' from jsonb_array_elements(public.directory_table('zzdsqa') -> 'rows') v where v ->> 'id' = n::text) = 'connected'
  then ok := ok + 1; else problems := problems || 'directory state after accepting'::text; end if;
  reset role;
  -- Cora withdraws her request to Quin; Sid asks Cora and Cora declines; a scan that connects at once is never a
  -- request; a waiting one is recorded, as a scan (scan_asks)
  delete from public.connections where requester = c and addressee = q;
  if (select outcome from public.connection_requests where requester = c and addressee = q) = 'withdrawn' then ok := ok + 1;
  else problems := problems || 'withdrawing wasn''t recorded'::text; end if;
  perform set_config('request.jwt.claims', cl_s, true);
  set local role authenticated;
  perform public.connect_request(c);
  reset role;
  perform set_config('request.jwt.claims', cl_c, true);
  delete from public.connections where requester = s and addressee = c;
  if (select outcome from public.connection_requests where requester = s and addressee = c) = 'declined' then ok := ok + 1;
  else problems := problems || 'declining wasn''t recorded'::text; end if;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (c, f, 'accepted', 'scan', now());
  if not exists (select 1 from public.connection_requests where requester = c and addressee = f) then ok := ok + 1;
  else problems := problems || 'a card scan was counted as a request'::text; end if;
  insert into public.connections (requester, addressee, status, source) values (c, g, 'pending', 'scan');
  if (select source from public.connections where requester = c and addressee = g) = 'scan'
     and exists (select 1 from public.connection_requests where requester = c and addressee = g and source = 'scan')
  then ok := ok + 1; else problems := problems || 'a waiting scan lost its source, or wasn''t recorded'::text; end if;

  -- 6. the daily limit: Rex has sent 20 in the last hour
  perform set_config('request.jwt.claims', cl_r, true);
  set local role authenticated;
  begin perform public.connect_request(n); problems := problems || 'the 21st request in 24 hours went through'::text;
  exception when sqlstate 'FS429' then ok := ok + 1; end;
  j := public.my_requests();
  if (j -> 'requests' ->> 'left')::int = 0 and j -> 'requests' ->> 'resets_at' is not null
     and (j -> 'requests' ->> 'resets_at')::timestamptz > now() and (j -> 'requests' ->> 'resets_at')::timestamptz < now() + interval '24 hours'
  then ok := ok + 1; else problems := problems || ('quota at the limit ' || (j -> 'requests')::text); end if;
  -- the columns the old Connect button sent (ticket 43 narrowed members' insert to them; connections_no_direct_writes
  -- took it away, and then a refusal is the right answer)
  begin insert into public.connections (requester, addressee, source) values (r, f, 'app');
    problems := problems || 'today''s Connect button got past the limit'::text;
  exception when sqlstate 'FS429' then ok := ok + 1;
    when insufficient_privilege then
      if to_regprocedure('private.connections_member_door()') is null then ok := ok + 1;
      else problems := problems || 'premise: members can''t insert connections directly'::text; end if;
  end;
  reset role;
  select handle into nh from public.profiles where id = n;
  select code into tok from public.cards where profile_id = n and kind = 'personal' and removed_at is null;
  if tok is null then insert into public.cards (profile_id, kind) values (n, 'personal') returning code into tok; end if;
  -- a card's link opened at the limit, through the old call: no error and no ask. The code on its owner's screen: an ask,
  -- and not one of the 20
  cnt := (private.request_quota(r) ->> 'used')::int;
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.record_share((select id from public.cards where code = tok), 'show', 'zzspamshow1');
  perform set_config('request.jwt.claims', cl_r, true);
  begin
    if public.connect_by_card(nh, tok) is null then ok := ok + 1; else problems := problems || 'a card''s link at the limit asked'::text; end if;
    perform public.connect_by_card(nh, tok, null, 'zzspamshow1'); ok := ok + 1;
  exception when sqlstate 'FS429' then problems := problems || 'scanning a card was refused by the request limit'::text;
            when others then problems := problems || ('scanning a card at the limit: ' || sqlerrm); end;
  reset role;
  if exists (select 1 from public.connections where requester = r and addressee = n and status = 'pending' and source = 'scan')
     and (private.request_quota(r) ->> 'used')::int = cnt
  then ok := ok + 1; else problems := problems || 'a scan in person at the limit didn''t ask, or was counted'::text; end if;

  -- 7. invites to a business event, as Ada: a real link needed; stopped and on holiday skipped
  perform set_config('request.jwt.claims', cl_a, true);
  set local role authenticated;
  j := public.invite_people_to_event(ev_next, null, array[c, s, f, g, g2, x, hh, n, a, gen_random_uuid()]);
  if (j ->> 'invited')::int = 3 and (j ->> 'guests')::int = 0 and (j ->> 'total')::int = 3 and (j ->> 'already')::int = 0
     and (j -> 'skipped' ->> 'not_linked')::int = 2 and (j -> 'skipped' ->> 'stopped')::int = 1 and (j -> 'skipped' ->> 'unavailable')::int = 2
  then ok := ok + 1; else problems := problems || ('invite_people_to_event ' || j::text); end if;
  reset role;
  if (select array_agg(profile_id order by profile_id) from public.event_invites where event_id = ev_next)
     = (select array_agg(z order by z) from unnest(array[c, f, g]) z)
  then ok := ok + 1; else problems := problems || 'the wrong people were invited'::text; end if;
  set local role authenticated;
  j := public.invite_people_to_event(ev_next, null, array[c, f, g]);
  if (j ->> 'invited')::int = 0 and (j ->> 'already')::int = 3 then ok := ok + 1; else problems := problems || ('inviting again ' || j::text); end if;
  j := public.invite_people_to_event(ev_next, null, array[t]);
  if (j ->> 'invited')::int = 1 then ok := ok + 1; else problems := problems || ('the business''s own team member not invitable ' || j::text); end if;
  if public.invite_to_event(ev_next, null, array[s, n]) = 0 then ok := ok + 1;
  else problems := problems || 'invite_to_event still invites someone only saved'::text; end if;
  if public.invite_to_event(ev_next, lb) = 0 then ok := ok + 1;   -- Fay already invited, Xan stopped, Hal on holiday
  else problems := problems || 'a business list invite reached someone stopped or on holiday'::text; end if;
  j := public.invite_people_to_event(ev_next, null, array[o1, o2]);
  -- since may_send_check (ticket 34, Tim 12 Dec): the host is told nothing about any address, so the one who stopped the
  -- business is invited like the other; the email job's check holds their email back (may_send_check_checks.sql)
  if (j ->> 'guests')::int = 2 and (j -> 'skipped' ->> 'stopped')::int = 0 and (j ->> 'total')::int = 2 then ok := ok + 1;
  else problems := problems || ('people not on the app who stopped the business ' || j::text); end if;
  -- Sid (saved by Cora) can't run Ada's event
  perform set_config('request.jwt.claims', cl_s, true);
  begin perform public.invite_people_to_event(ev_next, null, array[c]); problems := problems || 'someone who can''t manage the event invited people'::text;
  exception when raise_exception then ok := ok + 1; end;
  -- Cora's own party: Ada (connected) yes, Sid (only saved) no
  perform set_config('request.jwt.claims', cl_c, true);
  j := public.invite_people_to_event(ev_c, null, array[a, s]);
  if (j ->> 'invited')::int = 1 and (j -> 'skipped' ->> 'not_linked')::int = 1 then ok := ok + 1;
  else problems := problems || ('personal event invite ' || j::text); end if;

  -- 8. boards: the board belongs to the business, so its rules apply
  perform set_config('request.jwt.claims', cl_a, true);
  j := public.board_invite_people(bd, array[c, s, x, hh]);
  if (j ->> 'invited')::int = 1 and (j -> 'skipped' ->> 'not_linked')::int = 1 and (j -> 'skipped' ->> 'stopped')::int = 1
     and (j -> 'skipped' ->> 'unavailable')::int = 1
  then ok := ok + 1; else problems := problems || ('board_invite_people ' || j::text); end if;
  if public.board_invite(bd, null, la) = 0 then ok := ok + 1;   -- Ada's personal list: Sid only saved, Nia no link
  else problems := problems || 'board_invite with a personal list still invites people with no link'::text; end if;
  j := public.my_boards();
  select v into rw from jsonb_array_elements(j -> 'mine') v where v ->> 'id' = bd::text;
  if rw ->> 'business_id' = bz::text and rw -> 'business' ->> 'name' = 'Zzds Records' then ok := ok + 1;
  else problems := problems || ('my_boards business ' || coalesce(rw::text, 'missing')); end if;
  perform set_config('request.jwt.claims', cl_t, true);   -- Tom (team, not connected to Fay): the business's links count
  j := public.board_invite_people(bd, array[f]);
  if (j ->> 'invited')::int = 1 then ok := ok + 1; else problems := problems || ('a team member couldn''t invite a follower ' || j::text); end if;
  perform set_config('request.jwt.claims', cl_mo, true);  -- Mo moderates but isn't staff: personal links only
  j := public.board_invite_people(bd, array[g, n]);
  if (j ->> 'invited')::int = 1 and (j -> 'skipped' ->> 'not_linked')::int = 1
  then ok := ok + 1; else problems := problems || ('a moderator who isn''t staff used the business''s links ' || j::text); end if;
  perform set_config('request.jwt.claims', cl_c, true);
  begin perform public.board_invite_people(bd, array[a]); problems := problems || 'a non-moderator invited people to a board'::text;
  exception when raise_exception then ok := ok + 1; end;

  -- 9. promo reach for a business list: who stopped is told apart to an admin only (team_reads)
  perform set_config('request.jwt.claims', cl_a, true);
  j := public.business_list_reach(lb);
  if (j ->> 'members')::int = 3 and (j ->> 'reachable')::int = 1 and (j -> 'skipped' ->> 'stopped')::int = 1 and (j -> 'skipped' ->> 'unavailable')::int = 1
     and j::text !~* 'holiday|snooze'
  then ok := ok + 1; else problems := problems || ('business_list_reach ' || j::text); end if;
  perform set_config('request.jwt.claims', cl_t, true);
  j := public.business_list_reach(lb);
  if j = '{"members": 3, "reachable": 1, "skipped": {"stopped": 0, "unavailable": 2}}' then ok := ok + 1;
  else problems := problems || ('business_list_reach for the team ' || j::text); end if;
  perform set_config('request.jwt.claims', cl_c, true);
  begin perform public.business_list_reach(lb); problems := problems || 'an outsider read a list''s reach'::text;
  exception when insufficient_privilege then ok := ok + 1; end;

  -- 10. import, as Ada. Dry run first.
  perform set_config('request.jwt.claims', cl_a, true);
  rows_ := jsonb_build_array(
    jsonb_build_object('name', 'Ivy Zzdsqa', 'email', 'ivy.zzds@example.test'),   -- 1 added
    jsonb_build_object('name', 'Bad', 'email', 'not an email'),                    -- 2 invalid email
    jsonb_build_object('email', 'IVY.zzds@example.test'),                          -- 3 already (same batch)
    jsonb_build_object('name', 'Blocked', 'email', 'blk.zzds@example.test'),       -- 4 skipped (bounced)
    jsonb_build_object('name', 'Opal', 'email', 'opal.zzds@example.test'),         -- 5 skipped (stranger who stopped it)
    jsonb_build_object('name', 'Whoever', 'email', 'zzds.c@example.test'),         -- 6 added (Cora: a member, connected to Ada)
    jsonb_build_object('name', 'Whoever', 'email', 'zzds.s@example.test'),         -- 7 skipped (Sid: a member, no connection)
    jsonb_build_object('name', 'Whoever', 'email', 'zzds.f@example.test'),         -- 8 already (Fay follows)
    jsonb_build_object('name', repeat('n', 201), 'email', 'long.zzds@example.test'),   -- 9 invalid name
    jsonb_build_object('name', 'Whoever', 'email', 'zzds.w@example.test'),         -- 10 skipped (Wes: connected, switch off)
    jsonb_build_object('name', 'Whoever', 'email', 'zzds.l@example.test'));        -- 11 skipped (Lea: connected, took herself out)
  j := public.business_contacts_import(bz, rows_, 'zz.csv');
  scan := scan || j::text;
  if j -> 'import_id' = 'null'::jsonb and (j ->> 'dry_run')::boolean
     and j -> 'counts' = '{"rows": 11, "added": 2, "already": 2, "skipped": 5, "invalid": 2}'::jsonb
     and jsonb_path_query_array(j -> 'rows', '$[*].verdict') = '["added","invalid","already","skipped","skipped","added","skipped","already","invalid","skipped","skipped"]'::jsonb
     and j -> 'rows' -> 1 ->> 'reason' = 'email' and j -> 'rows' -> 8 ->> 'reason' = 'name'
  then ok := ok + 1; else problems := problems || ('import dry run ' || j::text); end if;
  if (select count(distinct (j -> 'rows' -> k) - 'row') from unnest(array[3, 4, 6, 9, 10]) k) = 1 then ok := ok + 1;
  else problems := problems || 'a refused member (no link, switch off, left) looks different from a stranger who stopped'::text; end if;
  reset role;
  if (select count(*) from public.business_imports where business_id = bz and dry_run and total = 11 and imported_by = a) = 1
     and not exists (select 1 from public.business_imports where business_id = bz and not dry_run)
     and not exists (select 1 from public.business_contacts where business_id = bz and how = 'import')
  then ok := ok + 1; else problems := problems || 'the dry run saved contacts, or wasn''t recorded'::text; end if;
  set local role authenticated;
  j := public.business_contacts_import(bz, rows_, 'zz.csv', false);
  if j ->> 'import_id' is not null and not (j ->> 'dry_run')::boolean and (j -> 'counts' ->> 'added')::int = 2 then ok := ok + 1;
  else problems := problems || ('import real run ' || j::text); end if;
  reset role;
  if (select count(*) from public.business_contacts where business_id = bz and how = 'import' and import_id = (j ->> 'import_id')::uuid
        and ((member_id = c and email is null) or (member_id is null and email = 'ivy.zzds@example.test' and name = 'Ivy Zzdsqa'))) = 2
     and (select imported_by from public.business_imports where id = (j ->> 'import_id')::uuid) = a
     and (select array[skipped_blocked, skipped_stopped] from public.business_imports where id = (j ->> 'import_id')::uuid) = array[1, 4]
  then ok := ok + 1; else problems := problems || 'the import stored the wrong rows'::text; end if;
  set local role authenticated;
  j := public.business_contact_add(bz, 'Jo Zzdsqa', 'jo.zzds@example.test');
  j2 := public.business_contact_add(bz, 'Jo Again', 'JO.zzds@example.test');
  if j ->> 'verdict' = 'added' and j ->> 'import_id' is not null and j2 ->> 'verdict' = 'already' then ok := ok + 1;
  else problems := problems || ('business_contact_add ' || j::text || j2::text); end if;
  j := public.business_imports_list(bz);
  if jsonb_array_length(j) = 3
     and exists (select 1 from jsonb_array_elements(j) v where v ->> 'file_name' = 'zz.csv' and v ->> 'source' = 'file'
                 and v -> 'counts' = '{"rows": 11, "added": 2, "already": 2, "skipped": 5, "invalid": 2}'::jsonb and v ->> 'by_name' = 'Ada Zzdsqa')
     and exists (select 1 from jsonb_array_elements(j) v where v ->> 'source' = 'one')
  then ok := ok + 1; else problems := problems || ('business_imports_list ' || j::text); end if;
  begin perform public.business_contacts_import(bz, '{"name":"x"}'::jsonb); problems := problems || 'import took something that isn''t a list'::text;
  exception when invalid_parameter_value then ok := ok + 1; end;
  begin perform public.business_contacts_import(bz, (select jsonb_agg(jsonb_build_object('email', 'p' || k || '@example.test')) from generate_series(1, 1001) k));
    problems := problems || 'import took 1,001 rows'::text;
  exception when invalid_parameter_value then ok := ok + 1; end;
  -- the daily cap: 5,000 rows checked per business in 24 hours, dry runs included
  reset role;
  insert into public.business_imports (business_id, imported_by, source, dry_run, total) values (bz, a, 'file', true, 4980);   -- 24 already checked today: 5,004
  set local role authenticated;
  begin perform public.business_contacts_import(bz, '[{"email":"cap.zzds@example.test"}]'::jsonb);
    problems := problems || 'an import went past 5,000 rows in 24 hours'::text;
  exception when sqlstate 'FS430' then ok := ok + 1; end;
  begin perform public.business_contact_add(bz, 'Cap', 'cap.zzds@example.test');
    problems := problems || 'adding one person went past the daily cap'::text;
  exception when sqlstate 'FS430' then ok := ok + 1; end;
  -- team, followers and outsiders can't import
  foreach txt in array array[cl_t, cl_f, cl_c] loop
    perform set_config('request.jwt.claims', txt, true);
    begin perform public.business_contacts_import(bz, '[]'::jsonb); problems := problems || 'someone not an admin imported'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin perform public.business_imports_list(bz); problems := problems || 'someone not an admin read the imports'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
  end loop;

  -- 11. Business contacts: "stopped" and the import on the added link, as an admin reads them (what
  --     the rest of the team reads: team_reads_checks.sql)
  perform set_config('request.jwt.claims', cl_a, true);
  j := public.business_contacts_table(bz, 'zzds');
  scan := scan || j::text;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Ivy Zzdsqa';
  if rw ->> 'kind' = 'not_on_app' and rw -> 'links' -> 0 ->> 'type' = 'added' and rw -> 'links' -> 0 ->> 'how' = 'import'
     and rw -> 'links' -> 0 -> 'import' ->> 'file_name' = 'zz.csv' and rw -> 'links' -> 0 ->> 'by_name' = 'Ada Zzdsqa'
     and not (rw ->> 'stopped')::boolean
  then ok := ok + 1; else problems := problems || ('imported row ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = c::text;
  if rw ->> 'kind' = 'member' and rw -> 'links' -> 0 ->> 'how' = 'import' and rw -> 'email' = 'null'::jsonb then ok := ok + 1;
  else problems := problems || ('imported member row ' || coalesce(rw::text, 'missing')); end if;
  if (select (v ->> 'stopped')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = x::text)
     and not (select (v ->> 'stopped')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = hh::text)
     and (j -> 'counts' ->> 'stopped')::int = 1
  then ok := ok + 1; else problems := problems || 'stopped flag or count wrong (or a holiday shows as stopped)'::text; end if;
  if (select (v ->> 'invitable')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = f::text)
     and not (select (v ->> 'invitable')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = x::text)
     and not (select (v ->> 'invitable')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Ivy Zzdsqa')
     and not (select (v ->> 'invitable')::boolean from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = hh::text)
  then ok := ok + 1; else problems := problems || 'invitable: wrong for a follower, someone stopped, an imported person not on the app, or someone away'::text; end if;
  j := public.business_contacts_table(bz, 'zzds', '{"stopped":true}');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = x::text then ok := ok + 1;
  else problems := problems || 'the stopped filter'::text; end if;
  -- and as Tom, on the team and no admin (team_reads): the import is on the link just the same (how, which file, who),
  -- the address isn't, and nothing says who stopped
  perform set_config('request.jwt.claims', cl_t, true);
  j := public.business_contacts_table(bz, 'zzds');
  scan := scan || j::text;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Ivy Zzdsqa';
  if rw ->> 'kind' = 'not_on_app' and rw -> 'links' -> 0 ->> 'type' = 'added' and rw -> 'links' -> 0 ->> 'how' = 'import'
     and rw -> 'links' -> 0 -> 'import' ->> 'file_name' = 'zz.csv' and rw -> 'links' -> 0 ->> 'by_name' = 'Ada Zzdsqa'
  then ok := ok + 1; else problems := problems || ('imported row for the team ' || coalesce(rw::text, 'missing')); end if;
  if rw -> 'email' = 'null'::jsonb and (rw ->> 'email_hidden')::boolean and rw -> 'stopped' = 'null'::jsonb and not (rw ->> 'invitable')::boolean
     and position('ivy.zzds@' in j::text) = 0
  then ok := ok + 1; else problems := problems || ('imported row for the team: address, stopped or invitable ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = c::text;
  if rw ->> 'kind' = 'member' and rw -> 'links' -> 0 ->> 'how' = 'import' and rw -> 'links' -> 0 -> 'import' ->> 'file_name' = 'zz.csv'
     and rw -> 'links' -> 0 ->> 'by_name' = 'Ada Zzdsqa' and rw -> 'email' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('imported member row for the team ' || coalesce(rw::text, 'missing')); end if;
  if (select count(*) from jsonb_array_elements(j -> 'rows') v where v ->> 'id' in (f::text, x::text, hh::text) and v -> 'stopped' = 'null'::jsonb and (v ->> 'invitable')::boolean) = 3
     and (j -> 'counts' ->> 'stopped')::int = 1
  then ok := ok + 1; else problems := problems || 'the team''s rows for a follower, someone stopped and someone away'::text; end if;
  j := public.business_contacts_table(bz, 'zzds', '{"stopped":true}');
  if (j ->> 'total')::int = 0 then ok := ok + 1; else problems := problems || 'the stopped filter for the team'::text; end if;

  -- 12. Settings: which businesses have you, and how (Cora was imported; she's also put in the business list)
  reset role;
  insert into public.list_members (list_id, profile_id, added_by) values (lb, c, a);
  perform set_config('request.jwt.claims', cl_c, true);
  set local role authenticated;
  j := public.my_business_links();
  scan := scan || j::text;
  select v into rw from jsonb_array_elements(j) v where v ->> 'business_id' = bz::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["added"]'::jsonb and rw -> 'links' -> 0 ->> 'how' = 'import'
     and rw -> 'links' -> 0 ->> 'by_name' = 'Ada Zzdsqa' and (rw ->> 'can_remove')::boolean and not (rw ->> 'left')::boolean
     and not (rw ->> 'stopped')::boolean and rw -> 'holiday_until' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('my_business_links imported ' || coalesce(rw::text, 'missing')); end if;
  if j::text !~ 'ZZLISTNAME' and position(lb::text in j::text) = 0 then ok := ok + 1;
  else problems := problems || 'my_business_links shows a list'::text; end if;
  perform public.leave_business_lists(bz);   -- Remove me
  select v into rw from jsonb_array_elements(public.my_business_links()) v where v ->> 'business_id' = bz::text;
  if (rw ->> 'left')::boolean and not (rw ->> 'can_remove')::boolean and rw -> 'links' = '[]'::jsonb then ok := ok + 1;
  else problems := problems || ('after Remove me ' || coalesce(rw::text, 'missing')); end if;
  perform set_config('request.jwt.claims', cl_a, true);
  if not exists (select 1 from jsonb_array_elements(public.business_contacts_table(bz, 'zzds') -> 'rows') v where v ->> 'id' = c::text)
  then ok := ok + 1; else problems := problems || 'still on the business''s list after Remove me'::text; end if;
  reset role;
  if (select removed_by from public.business_contacts where business_id = bz and member_id = c) = c then ok := ok + 1;
  else problems := problems || 'Remove me wasn''t recorded'::text; end if;
  set local role authenticated;
  perform set_config('request.jwt.claims', cl_f, true);
  select v into rw from jsonb_array_elements(public.my_business_links()) v where v ->> 'business_id' = bz::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["follower"]'::jsonb and not (rw ->> 'can_remove')::boolean and not (rw ->> 'stopped')::boolean
  then ok := ok + 1; else problems := problems || ('follower links ' || coalesce(rw::text, 'missing')); end if;
  perform set_config('request.jwt.claims', cl_x, true);
  if (select (v ->> 'stopped')::boolean from jsonb_array_elements(public.my_business_links()) v where v ->> 'business_id' = bz::text)
  then ok := ok + 1; else problems := problems || 'my_business_links: stopped not shown'::text; end if;
  perform set_config('request.jwt.claims', cl_h, true);
  if (select v ->> 'holiday_until' from jsonb_array_elements(public.my_business_links()) v where v ->> 'business_id' = bz::text) is not null
  then ok := ok + 1; else problems := problems || 'my_business_links: holiday not shown'::text; end if;
  perform set_config('request.jwt.claims', cl_g, true);
  select v into rw from jsonb_array_elements(public.my_business_links()) v where v ->> 'business_id' = bz::text;
  if rw -> 'links' -> 0 ->> 'type' = 'guest' and (rw -> 'links' -> 0 ->> 'events')::int = 1 then ok := ok + 1;
  else problems := problems || ('guest links ' || coalesce(rw::text, 'missing')); end if;

  -- 13. holiday over: one note for Hope (ended, an event took place), none for Hal (still away) or Hugo (stopped since)
  reset role;
  perform private.holiday_notes_due();
  perform private.holiday_notes_due();
  if (select count(*) from public.notifications where profile_id = h2 and kind = 'holiday_over' and business_id = bz) = 1
     and not exists (select 1 from public.notifications where profile_id in (hh, h3, h4) and kind = 'holiday_over')
  then ok := ok + 1; else problems := problems || 'holiday notes: not exactly one for Hope, or one for someone still away or stopped'::text; end if;
  perform set_config('request.jwt.claims', cl_h2, true);
  set local role authenticated;
  if not exists (select 1 from jsonb_array_elements(public.my_notifications()) v where v ->> 'kind' = 'holiday_over')
     and exists (select 1 from jsonb_array_elements(public.my_notifications(40, true)) v
                 where v ->> 'kind' = 'holiday_over' and (v -> 'detail' ->> 'events')::int = 1 and v ->> 'business' = 'Zzds Records')
  then ok := ok + 1; else problems := problems || 'my_notifications: the holiday note shows to today''s screen, or not with p_all'::text; end if;
  if public.my_notification_count() = 0 and public.my_notification_count(true) = 1 then ok := ok + 1;
  else problems := problems || 'the badge counts the holiday note for today''s screen, or not with p_all'::text; end if;
  perform public.notifications_seen();
  if public.my_notification_count(true) = 1 then ok := ok + 1; else problems := problems || 'today''s mark-seen marked the holiday note'::text; end if;
  perform public.notifications_seen(true);
  if public.my_notification_count(true) = 0 then ok := ok + 1; else problems := problems || 'mark-seen with p_all left the holiday note'::text; end if;
  reset role;
  -- promos: wire_route (who may open a promo) is unchanged, so Xan, who stopped the business, still opens one sent to his list
  if promo is null or (select via from private.wire_route(promo, x)) = 'list' then ok := ok + 1;
  else problems := problems || 'a member who stopped the business is locked out of a promo sent to their list'::text; end if;
  set local role authenticated;

  -- 14. admin flags: Rex hit the limit on two days; Ida's last requests were ignored; Cora's were accepted
  perform set_config('request.jwt.claims', cl_pam1, true);
  begin perform public.admin_request_flags(); problems := problems || 'admin flags without the authenticator code'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  perform set_config('request.jwt.claims', cl_a, true);
  begin perform public.admin_request_flags(); problems := problems || 'a business admin read the admin flags'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  perform set_config('request.jwt.claims', cl_pam, true);
  j := public.admin_request_flags();
  scan := scan || j::text;
  select v into rw from jsonb_array_elements(j -> 'members') v where v ->> 'id' = r::text;
  if rw -> 'flags' = '["daily_limit"]'::jsonb and (rw ->> 'limit_days')::int = 2 and (rw ->> 'sent_7d')::int = 40 then ok := ok + 1;
  else problems := problems || ('admin flags for Rex ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'members') v where v ->> 'id' = i::text;
  if rw -> 'flags' = '["ignored_or_declined"]'::jsonb and (rw -> 'last_requests' ->> 'ignored')::int = 8 then ok := ok + 1;
  else problems := problems || ('admin flags for Ida ' || coalesce(rw::text, 'missing')); end if;
  if not exists (select 1 from jsonb_array_elements(j -> 'members') v where v ->> 'id' in (c::text, a::text)) then ok := ok + 1;
  else problems := problems || 'admin flags: someone whose requests were accepted is flagged'::text; end if;
  reset role;
  if exists (select 1 from private.admin_audit where actor = pam and action = 'admin_request_flags') then ok := ok + 1;
  else problems := problems || 'admin flags weren''t logged in the audit'::text; end if;

  -- 15. nothing leaked: emails, phone numbers, private notes and messages never in directory, import, list, links or flags
  if scan !~ 'zzds\.n@example|zzds\.c@example|zzds\.s@example|555 0144|555 0155|ZZPLANTED' then ok := ok + 1;
  else problems := problems || ('a leak: ' || substring(scan from '(zzds\.[a-z0-9]+@example[^"]*|555 01[0-9]{2}|ZZPLANTED[^"]*)')); end if;

  -- 16. account deletion still works with the new rows (Rex has requests; Ada made imports)
  begin
    delete from auth.users where id = r;
    if exists (select 1 from public.connection_requests where requester = r or addressee = r) then ok := ok + 1;
    else problems := problems || 'a deleted account''s requests went (since ticket 27 they stay, with a former member)'::text; end if;
  exception when others then problems := problems || ('deleting an account with requests failed: ' || sqlerrm);
  end;
  -- 16b. the same for members made the way real ones are (test_member.sql: the join form's sign-up with its consent
  --      rows, approval, profile, card; Mia also made a business), with a request each, deleted by the path
  --      account-delete takes. Since ticket 27 each is left as a former member. Ria's open request ends: the pending
  --      connection goes, and the request's history row (written here by hand, since connection_request_log adds
  --      none with nobody signed in) stays, closed as withdrawn. No work email: see test_member.sql.
  m_real := pg_temp.test_member('zzds.real', 'Ria');
  m_realb := pg_temp.test_member('zzds.realb', 'Mia', p_business => 'Zzds Mia Ltd');
  insert into public.connections (requester, addressee, status, source) values (m_real, c, 'pending', 'app'), (m_realb, c, 'pending', 'app');
  insert into public.connection_requests (connection_id, requester, addressee, source)
  select id, requester, addressee, 'app' from public.connections where requester = m_real and addressee = c;
  begin
    perform public.prepare_account_delete(m_real);
    delete from auth.users where id = m_real;
    if exists (select 1 from public.profiles where id = m_real and deleted_at is not null)
       and not exists (select 1 from public.connections where requester = m_real and addressee = c)
       and exists (select 1 from public.connection_requests where requester = m_real and addressee = c and outcome = 'withdrawn')
    then ok := ok + 1; else problems := problems || 'a member who joined through the form was not left as a former member whose open request ended (pending connection gone, request kept as withdrawn)'::text; end if;
  exception when others then problems := problems || ('deleting a member who joined through the form failed: ' || sqlerrm); end;
  begin
    perform public.prepare_account_delete(m_realb);
    delete from auth.users where id = m_realb;
    if exists (select 1 from public.profiles where id = m_realb and deleted_at is not null) then ok := ok + 1;
    else problems := problems || 'a member who made a business was not left as a former member'::text; end if;
  exception when others then problems := problems || ('deleting a member who made a business failed: ' || sqlerrm); end;
  -- Ada isn't deleted here (her events and business go through the account-delete flow); the new foreign keys say
  -- what would happen if a profile row were ever deleted (since ticket 27 none is: a former member stays)
  if not exists (select 1 from pg_constraint k
                 where k.contype = 'f' and k.confrelid = 'public.profiles'::regclass
                   and ((k.conrelid = 'public.connection_requests'::regclass and k.confdeltype <> 'c')
                        or (k.conrelid = 'public.business_imports'::regclass and k.confdeltype <> 'n')))
     and (select confdeltype from pg_constraint where conrelid = 'public.business_contacts'::regclass and confrelid = 'public.business_imports'::regclass) = 'n'
  then ok := ok + 1; else problems := problems || 'a new foreign key would block or misbehave on account deletion'::text; end if;
