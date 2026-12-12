-- Checks for 20261212200000_former_member.sql (ticket 27, with the earlier account deletion fix taken in). The standing deletion test.
-- People, all made by pg_temp.test_member (the join form's sign-up and consent rows, approval, profile, card):
--   Xan: deleted. Made with a business and a work email, given every personal field (marked "zqx" so a scan can find
--        any of it left behind), and a row in each table that ties him to Yan: who brought Yan in, a connection and
--        its request, an introduction, a card share, an event he hosts that Yan goes to, his RSVP to Yan's event,
--        "met at" both ways, invites both ways, a board place Yan gave him, a post, notes, saved contacts, follows,
--        groups both ways; and rows that are only his (notes, log, conversation, typed-in contact, feedback, group).
--   Yan: untouched. His history with Xan is taken before and compared after.
--   Zed: the third person in the introduction, and the second guest at Xan's event.
--   Wil: hidden for 30 days (may come back): must never look like a former member.
--   Eve: tries to delete her own profile row straight from the table.
--   Hal: stays, and removes a work email the ordinary way.
--   the seed admin, when this runs on staging: a member whose rows were saved long ago.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: x uuid; y uuid; z uuid; w uuid; e uuid; hh uuid; f uuid; ev_x uuid; ev_y uuid; bd uuid; post uuid; card_x uuid; grp_x uuid; grp_y uuid; biz_x uuid; we uuid; n int; before_y jsonb; after_y jsonb; hdl text; pat text; leak text; miss text; r record; cl_y text; cl_z text; cl_e text; seed uuid := '5eed0000-0000-4000-8000-000000000001'; deleted_ok boolean := false;

  -- ---------- 0. the catalogue: every foreign key to a member has been thought about ----------
  -- 0a. each foreign key to public.profiles, in any of our schemas, is named in private.former_member_rules
  begin
    select string_agg(k.conrelid::regclass::text || '.' || a.attname, ', ') into miss
    from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
    where k.contype = 'f' and k.confrelid = 'public.profiles'::regclass
      and not exists (select 1 from private.former_member_rules fr
                      where fr.tbl = (select n.nspname || '.' || c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.oid = k.conrelid)
                        and fr.col = a.attname);
    if miss is null then ok := ok + 1; else problems := problems || ('foreign keys to profiles not in former_member_rules: ' || miss); end if;
  exception when others then problems := problems || ('the rules list: ' || sqlerrm); end;
  -- 0b. the only foreign keys to the sign-in itself, outside Supabase's own auth tables, are private.admins
  --     (an admin's rights go with their sign-in); the profile no longer hangs off it
  select string_agg(k.conrelid::regclass::text || ' ' || k.conname, ', ') into miss from pg_constraint k
  where k.contype = 'f' and k.confrelid = 'auth.users'::regclass
    and (select n.nspname from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.oid = k.conrelid) not in ('auth', 'storage')
    and k.conname <> 'admins_user_id_fkey';
  if miss is null then ok := ok + 1; else problems := problems || ('foreign keys to auth.users besides private.admins: ' || miss); end if;

  -- ---------- set up ----------
  x := pg_temp.test_member('zzfm.xan', 'Zqxfirst', 'Zqxlast', 'Zqxcity', p_business => 'Zzfm Xan Business', p_work_email => true);
  y := pg_temp.test_member('zzfm.yan', 'Yan');
  z := pg_temp.test_member('zzfm.zed', 'Zed');
  w := pg_temp.test_member('zzfm.wil', 'Wil');
  hdl := (select handle from public.profiles where id = x);
  biz_x := (select id from public.businesses where created_by = x);
  card_x := (select id from public.cards where profile_id = x and kind = 'personal');
  cl_y := json_build_object('sub', y, 'role', 'authenticated')::text;
  cl_z := json_build_object('sub', z, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', '{}', true);   -- setup rows are written by nobody signed in

  -- everything personal Xan can fill in, marked
  update public.profiles set aka = 'Zqxaka', roles = 'Zqxroles', company = 'Zqxco', linkedin = 'https://zqx.example.test/zqxlink',
    about = '{"en": "Zqxabout"}', interests = '{zqxint}', timezone = 'Pacific/Auckland', avatar_path = 'u/' || x || '/zqxpic.jpg',
    host_interest = 'yes', share_interest = 'yes', searchable = true, card_photo = true
  where id = x;
  update public.profile_private set channels = '{"instagram": "zqxchan"}', work_email = 'zqxwork@example.test', birth_day = 3, birth_month = 4 where id = x;
  -- history with Yan (and Zed)
  update public.profiles set brought_in_by = x where id = y;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (x, y, 'accepted', 'app', now());
  insert into public.connection_requests (connection_id, requester, addressee, source, message, outcome, outcome_at)
    values ((select id from public.connections where requester = x and addressee = y), x, y, 'app', 'Hello there', 'accepted', now());
  insert into public.introductions (introducer, person_a, person_b, note) values (x, y, z, 'You two should talk');
  insert into public.card_shares (tag, card_id, sharer_id, method) values ('zzfmshare1', card_x, x, 'copy');
  insert into public.events (host_id, title, starts_at, visibility) values (x, 'Zzfm Xan night', now() - interval '3 days', 'members') returning id into ev_x;
  insert into public.events (host_id, title, starts_at, visibility) values (y, 'Zzfm Yan night', now() - interval '2 days', 'members') returning id into ev_y;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_x, y, 'going', 'public'), (ev_x, z, 'going', 'public'),
    (ev_y, x, 'going', 'public'), (ev_y, y, 'going', 'public');
  insert into public.met_at (owner, member_id, event_id, source) values (y, x, ev_y, 'scan'), (x, y, ev_y, 'scan');
  insert into public.event_invites (event_id, profile_id, invited_by) values (ev_y, x, y), (ev_x, y, x);
  insert into public.boards (slug, name, created_by, visibility) values ('zzfm-' || substr(md5(random()::text), 1, 8), 'Zzfm board', y, 'private') returning id into bd;
  insert into public.board_members (board_id, profile_id, joined_via, brought_by) values (bd, y, 'created', null), (bd, x, 'invite', y);
  insert into public.board_posts (board_id, author, kind, title, body) values (bd, x, 'discussion', 'A question', 'What do you all think?') returning id into post;
  insert into public.board_replies (post_id, author, body) values (post, y, 'Good question');
  insert into public.contact_notes (owner, contact, how_met, note) values (y, x, 'At the night', 'Yan wrote this'), (x, y, 'zqxhowmet', 'zqxnote');
  insert into public.saved_contacts (owner, member, source) values (y, x, 'contacts'), (x, y, 'contacts');
  insert into public.person_follows (follower, followed) values (y, x), (x, y);
  insert into public.groups (owner, name, created_by) values (x, 'Zqxgroup', x) returning id into grp_x;
  insert into public.groups (owner, name, created_by) values (y, 'Yan friends', y) returning id into grp_y;
  insert into public.group_members (group_id, profile_id, added_by) values (grp_x, y, x), (grp_y, x, y);
  -- rows that are only Xan's
  insert into public.offline_contacts (owner, name, notes) values (x, 'Zqxoffline', 'zqxofflinenote');
  insert into public.conversations (owner, body) values (x, 'zqxconversation');
  insert into public.my_log_events (owner, name, happened_on, notes) values (x, 'Zqxlog', current_date, 'zqxlognote');
  insert into public.feedback (profile_id, source, body) values (x, 'app', 'zqxfeedback');
  insert into public.email_consents (profile_id, email, scope, granted, source) values (x, 'zzfm.xan@example.test', 'all', false, 'settings');

  -- Yan's history with Xan, before
  before_y := jsonb_build_object(
    'brought_in_by', (select brought_in_by from public.profiles where id = y),
    'connection', (select count(*) from public.connections where requester = x and addressee = y and status = 'accepted'),
    'request', (select count(*) from public.connection_requests where requester = x and addressee = y),
    'intro', (select count(*) from public.introductions where introducer = x and person_a = y and person_b = z),
    'share', (select count(*) from public.card_shares where sharer_id = x and card_id = card_x),
    'xan_event', (select count(*) from public.events where id = ev_x and host_id = x),
    'rsvps_at_xan', (select count(*) from public.rsvps where event_id = ev_x and status = 'going'),
    'xan_rsvp_at_yan', (select count(*) from public.rsvps where event_id = ev_y and profile_id = x and status = 'going'),
    'met', (select count(*) from public.met_at where owner = y and member_id = x and event_id = ev_y),
    'invites', (select count(*) from public.event_invites where (profile_id = x and invited_by = y) or (profile_id = y and invited_by = x)),
    'board_place', (select count(*) from public.board_members where board_id = bd and profile_id = x and brought_by = y),
    'post', (select count(*) from public.board_posts where id = post and author = x),
    'reply', (select count(*) from public.board_replies where post_id = post and author = y),
    'yan_note', (select count(*) from public.contact_notes where owner = y and contact = x and note = 'Yan wrote this'),
    'yan_saved', (select count(*) from public.saved_contacts where owner = y and member = x),
    'yan_follows', (select count(*) from public.person_follows where follower = y and followed = x),
    'yan_group', (select count(*) from public.group_members where group_id = grp_y and profile_id = x and added_by = y));
  if (select bool_and(v::text <> '0') from jsonb_each(before_y) j(k, v)) then ok := ok + 1;
  else problems := problems || ('setup: some history rows were not made ' || before_y::text); end if;

  -- ---------- delete Xan, the way account-delete does ----------
  begin
    perform public.prepare_account_delete(x);
    delete from auth.users where id = x;
    deleted_ok := true; ok := ok + 1;
  exception when others then problems := problems || ('deleting Xan failed: ' || sqlerrm); end;

  if deleted_ok then
    -- 1. the sign-in is gone; the former member is there, flagged
    if not exists (select 1 from auth.users where id = x)
       and exists (select 1 from public.profiles where id = x and deleted_at is not null and deleting_at is not null and first_name = '' and last_name = '')
    then ok := ok + 1; else problems := problems || 'after the delete: no former member, or the sign-in is still there'::text; end if;

    -- 2. Yan's history with Xan is all still there
    after_y := jsonb_build_object(
      'brought_in_by', (select brought_in_by from public.profiles where id = y),
      'connection', (select count(*) from public.connections where requester = x and addressee = y and status = 'accepted'),
      'request', (select count(*) from public.connection_requests where requester = x and addressee = y),
      'intro', (select count(*) from public.introductions where introducer = x and person_a = y and person_b = z),
      'share', (select count(*) from public.card_shares where sharer_id = x and card_id = card_x),
      'xan_event', (select count(*) from public.events where id = ev_x and host_id = x),
      'rsvps_at_xan', (select count(*) from public.rsvps where event_id = ev_x and status = 'going'),
      'xan_rsvp_at_yan', (select count(*) from public.rsvps where event_id = ev_y and profile_id = x and status = 'going'),
      'met', (select count(*) from public.met_at where owner = y and member_id = x and event_id = ev_y),
      'invites', (select count(*) from public.event_invites where (profile_id = x and invited_by = y) or (profile_id = y and invited_by = x)),
      'board_place', (select count(*) from public.board_members where board_id = bd and profile_id = x and brought_by = y),
      'post', (select count(*) from public.board_posts where id = post and author = x),
      'reply', (select count(*) from public.board_replies where post_id = post and author = y),
      'yan_note', (select count(*) from public.contact_notes where owner = y and contact = x and note = 'Yan wrote this'),
      'yan_saved', (select count(*) from public.saved_contacts where owner = y and member = x),
      'yan_follows', (select count(*) from public.person_follows where follower = y and followed = x),
      'yan_group', (select count(*) from public.group_members where group_id = grp_y and profile_id = x and added_by = y));
    if after_y = before_y then ok := ok + 1;
    else problems := problems || ('Yan''s history changed: before ' || before_y::text || ' after ' || after_y::text); end if;

    -- 3. every row that was only Xan's is gone (each "delete" rule, read from the list)
    miss := null;
    for r in select tbl, col from private.former_member_rules where action = 'delete' loop
      if to_regclass(r.tbl) is not null then
        execute format('select count(*) from %s where %I = $1', r.tbl, r.col) into n using x;
        if n > 0 then miss := coalesce(miss || ', ', '') || r.tbl || '.' || r.col; end if;
      end if;
    end loop;
    if miss is null and not exists (select 1 from public.offline_contacts where owner = x) then ok := ok + 1;
    else problems := problems || ('rows of Xan''s own left: ' || coalesce(miss, 'offline_contacts')); end if;

    -- 4. nothing personal of Xan's is left in any row that still points at him: every foreign key to profiles,
    --    walked from the catalogue, each row read whole (every text, json and array column), plus the search index (his
    --    own entries; Yan's note about him is Yan's, ticket 29)
    pat := '(zqx|' || hdl || '|zzfm\.xan@)';
    leak := null;
    for r in select k.conrelid::regclass::text tbl, a.attname col from pg_constraint k
             join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
             where k.contype = 'f' and k.confrelid = 'public.profiles'::regclass
             union select 'public.profiles', 'id' loop
      execute format('select string_agg(to_jsonb(t)::text, '' '') from %s t where %I = $1', r.tbl, r.col) into miss using x;
      if miss ~* pat then leak := coalesce(leak || '; ', '') || r.tbl || '.' || r.col || ': ' || substring(miss from '(?i)(.{0,30}' || pat || '.{0,30})'); end if;
    end loop;
    if exists (select 1 from private.search_text where owner = x or (kind = 'profile' and key = x)) then leak := coalesce(leak || '; ', '') || 'search_text'; end if;
    if leak is null then ok := ok + 1; else problems := problems || ('left behind: ' || leak); end if;

    -- 5. the profile row itself, column by column: anything not known to be safe must be empty. A column added later
    --    shows up here until it is emptied by make_former_member or added to this list.
    select string_agg(k || '=' || v::text, ', ') into miss from public.profiles p, jsonb_each(to_jsonb(p)) j(k, v)
    where p.id = x and jsonb_typeof(v) <> 'null'
      and k not in ('id', 'handle', 'created_at', 'updated_at', 'deleted_at', 'deleting_at', 'joined_at', 'joined_via', 'joined_signup',
                    'joined_card', 'joined_share', 'joined_event', 'joined_wire_sender', 'joined_wire_promo', 'brought_in_by',
                    'card_token', 'locale', 'backoffice', 'searchable', 'card_photo', 'auto_accept', 'pass_on')
      and not (k in ('first_name', 'last_name') and v = '""'::jsonb)
      and not (k = 'about' and v = '{}'::jsonb) and not (k = 'interests' and v = '[]'::jsonb);
    if miss is null and (select not searchable and not card_photo and handle !~* 'zzfm' from public.profiles where id = x)
    then ok := ok + 1; else problems := problems || ('the former member''s row still holds: ' || coalesce(miss, 'a switch or the handle')); end if;

    -- 6. Xan's consent rows stay, with the address, and no longer point at him (the form's two and the one from Settings)
    select count(*) into n from public.email_consents where lower(email) = 'zzfm.xan@example.test' and profile_id is null;
    if n = 3 and not exists (select 1 from public.email_consents where profile_id = x) then ok := ok + 1;
    else problems := problems || ('Xan''s consent rows kept without the link: ' || n || ', expected 3'); end if;

    -- 7. his business is still there (ticket 30 hands it on), and his card link no longer opens
    if exists (select 1 from public.businesses where id = biz_x) and private.resolve_card((select code from public.cards where id = card_x), null) is null
    then ok := ok + 1; else problems := problems || 'Xan''s business went, or his card still opens'::text; end if;

    -- ---------- what other members see ----------
    perform set_config('request.jwt.claims', cl_y, true); set local role authenticated;
    begin
      -- 8. Yan can't read the former member's row, and he's in no search or directory
      if not exists (select 1 from public.profiles where id = x)
         and not exists (select 1 from public.search_all('Zqx') s where s::text ~* x::text)
         and not exists (select 1 from public.find_member(hdl) s where s::text ~* x::text)
      then ok := ok + 1; else problems := problems || 'Yan can still find or read the former member'::text; end if;
    exception when others then problems := problems || ('reading as Yan: ' || sqlerrm); end;
    reset role;
    -- 9. hidden is not former: Wil hides for 30 days; asked which of Xan, Wil and Yan are former members, only Xan
    perform set_config('request.jwt.claims', '{}', true);
    update public.profiles set deleting_at = now() where id = w;
    perform set_config('request.jwt.claims', cl_y, true); set local role authenticated;
    begin
      if (select array_agg(i) from public.former_members(array[x, w, y]) i) = array[x] then ok := ok + 1;
      else problems := problems || 'former_members() didn''t answer with only the former member'::text; end if;
    exception when others then problems := problems || ('former_members: ' || sqlerrm); end;
    -- 10. the RSVPs: Xan's "going" to Yan's night still counts, without a name (Yan hosts: he sees every row; the
    --     name isn't readable); and Zed, a guest at Xan's night, still sees both guests there
    if (select count(*) from public.rsvps where event_id = ev_y and status = 'going') = 2
       and not exists (select 1 from public.profiles where id in (select profile_id from public.rsvps where event_id = ev_y) and id = x)
    then ok := ok + 1; else problems := problems || 'Xan''s RSVP no longer counts at Yan''s night'::text; end if;
    reset role;
    perform set_config('request.jwt.claims', cl_z, true); set local role authenticated;
    if (select count(*) from public.rsvps where event_id = ev_x and status = 'going') = 2 then ok := ok + 1;
    else problems := problems || 'the guests at the former member''s event changed'::text; end if;
    -- 11. a stranger to all this can't ask: strangers get nothing from former_members
    reset role;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    begin
      perform public.former_members(array[x]);
      problems := problems || 'a stranger could ask former_members'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);

    -- 12. a former member can't be brought back or written into
    begin
      update public.profiles set first_name = 'Back' where id = x;
      problems := problems || 'the former member could be given a name again'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      update public.profiles set deleted_at = null where id = x;
      problems := problems || 'the former member could be made a member again'::text;
    exception when insufficient_privilege then ok := ok + 1; end;

    -- 13. the daily job never picks a former member up again, even long after; a hidden member is still picked up
    update public.profiles set deleting_at = now() - interval '40 days' where id in (x, w);
    if not exists (select 1 from public.accounts_due_for_delete() i where i = x) and exists (select 1 from public.accounts_due_for_delete() i where i = w)
    then ok := ok + 1; else problems := problems || 'accounts_due_for_delete picks up a former member, or not a hidden one'::text; end if;
    update public.profiles set deleting_at = null where id = w;

    -- 14. the same person joins again: a new sign-in and a new member, never their former member. Their address's
    --     consent history (not the former member's) is linked to the new profile, newest answer winning.
    f := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', f, 'authenticated', 'authenticated', 'zzfm.xan@example.test', now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now());
    insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable)
    values (f, 'zzfm_back_' || substr(md5(random()::text), 1, 6), 'Xan', 'Again', 'Lima', 'Tester', 'en', false);
    if f <> x and (select deleted_at from public.profiles where id = x) is not null
       and (select count(*) from public.email_consents where profile_id = f) = 3
       and private.newest_consent(f, 'all') is false and private.newest_consent(f, 'invites') is true
       and not exists (select 1 from public.connections where f in (requester, addressee))
       and (select brought_in_by from public.profiles where id = y) = x
    then ok := ok + 1; else problems := problems || 'joining again: not a new member, or tied to the former member'::text; end if;
  end if;

  -- ---------- deleting is all or nothing, and only one way ----------
  -- 15. a sign-in with no profile can still be deleted
  f := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', f, 'authenticated', 'authenticated', 'zzfm.nobody@example.test', now(), '{}', '{}', now(), now());
  begin
    delete from auth.users where id = f;
    ok := ok + 1;
  exception when others then problems := problems || ('deleting a sign-in with no profile: ' || sqlerrm); end;
  -- 16. a profile row can't be deleted by anyone, even the database owner: so no foreign key's ON DELETE ever runs
  begin
    delete from public.profiles where id = y;
    problems := problems || 'a profile row could be deleted'::text;
  exception when insufficient_privilege then ok := ok + 1;
            when others then problems := problems || ('deleting a profile row: ' || sqlerrm); end;
  -- 17. a profile can't be made without a sign-in behind it
  begin
    insert into public.profiles (id, handle, first_name, last_name, locale) values (gen_random_uuid(), 'zzfm_nosignin', 'No', 'One', 'en');
    problems := problems || 'a profile was made with no sign-in'::text;
  exception when foreign_key_violation then ok := ok + 1;
            when others then problems := problems || ('a profile with no sign-in: ' || sqlerrm); end;

  -- 18. Eve, signed in, deletes her own profile row: refused. The grant and the rule are gone for members and strangers.
  e := pg_temp.test_member('zzfm.eve', 'Eve');
  cl_e := json_build_object('sub', e, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', cl_e, true); set local role authenticated;
  begin
    delete from public.profiles where id = e;
    get diagnostics n = row_count;
    problems := problems || ('direct profile delete not refused, rows: ' || n);
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if exists (select 1 from public.profiles where id = e and deleted_at is null)
     and not has_table_privilege('authenticated', 'public.profiles', 'DELETE') and not has_table_privilege('anon', 'public.profiles', 'DELETE')
     and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'profiles' and cmd in ('DELETE', 'ALL'))
     and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'profiles' and grantee in ('anon', 'authenticated'))
  then ok := ok + 1; else problems := problems || 'a DELETE grant, rule or table-wide grant is still on profiles'::text; end if;

  -- 19. the consent record is still append-only for a member who stays (Yan): no delete, no edit, no unlinking, no moving
  begin
    delete from public.email_consents where profile_id = y;
    problems := problems || 'consent rows could be deleted'::text;
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent delete: ' || sqlerrm); end if;
  end;
  begin
    update public.email_consents set granted = not granted where profile_id = y;
    problems := problems || 'consent rows could be edited'::text;
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent edit: ' || sqlerrm); end if;
  end;
  begin
    update public.email_consents set profile_id = null where profile_id = y;
    problems := problems || 'consent rows could be unlinked from a living member'::text;
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent unlink: ' || sqlerrm); end if;
  end;
  begin
    update public.email_consents set profile_id = z where profile_id = y;
    problems := problems || 'consent rows could be moved to another member'::text;
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent move: ' || sqlerrm); end if;
  end;

  -- 20. Hal stays and removes a work email: that face's card is marked removed and kept, as before
  hh := pg_temp.test_member('zzfm.hal', 'Hal', p_work_email => true);
  we := (select id from public.work_emails where profile_id = hh);
  delete from public.work_emails where id = we;
  select count(*) into n from public.cards where profile_id = hh and kind = 'work' and removed_at is not null and work_email_id is null;
  if n = 1 and exists (select 1 from public.cards where profile_id = hh and kind = 'personal' and removed_at is null) then ok := ok + 1;
  else problems := problems || ('removing a work email for a member who stays: removed work cards ' || n || ', expected 1'); end if;

  -- 21. a member whose rows were saved long ago (staging's seed admin), deleted the same way. Skipped where there is
  --     no seed admin (production).
  if exists (select 1 from public.profiles where id = seed and deleted_at is null) then
    begin
      perform public.prepare_account_delete(seed);
      delete from auth.users where id = seed;
      if exists (select 1 from public.profiles where id = seed and deleted_at is not null and first_name = '') and not exists (select 1 from auth.users where id = seed)
      then ok := ok + 1; else problems := problems || 'the seed admin is not a former member after the delete'::text; end if;
    exception when others then problems := problems || ('delete failed for the seed admin: ' || sqlerrm); end;
  else skipped := skipped || 'the seed admin (not on this database)'::text; end if;

  -- 22. the shape: created_by may be empty, the consent link is cleared rather than cascaded, and the profile no
  --     longer hangs off the sign-in
  if (select is_nullable from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'created_by') = 'YES'
     and (select confdeltype from pg_constraint where conname = 'email_consents_profile_id_fkey' and conrelid = 'public.email_consents'::regclass) = 'n'
     and not exists (select 1 from pg_constraint where conname = 'profiles_id_fkey' and conrelid = 'public.profiles'::regclass)
     and exists (select 1 from pg_trigger where tgrelid = 'auth.users'::regclass and tgname = 'auth_user_deleting' and tgenabled <> 'D')
  then ok := ok + 1; else problems := problems || 'the shape: created_by, the consent foreign key, profiles_id_fkey or the auth trigger'::text; end if;
