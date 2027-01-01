-- Checks for 20261212222308_former_member.sql (ticket 27, with the earlier account deletion fix taken in). The standing deletion test.
-- People, all made by pg_temp.test_member (the join form's sign-up and consent rows, approval, profile, card):
--   Xan: deleted. Made with a business and a work email, given every personal field (marked "zqx" so a scan can find
--        any of it left behind), and a row in every table that points at a member (check 0c fails when a table has
--        none), and in every table that points at a row of his own (one hop: his lists, typed-in contacts, work
--        email, log, conversations, visits, feedback).
--   Yan: untouched, with a business. His history with Xan is taken before and compared after.
--   Zed: the third person in the introduction, the second guest at Xan's event, a connection made through Xan's work
--        face, and a reply that mentions Xan.
--   Wil: hidden for 30 days (may come back): must never look like a former member.
--   Eve: tries to delete her own profile row straight from the table.
--   Hal: stays, and removes a work email the ordinary way.
--   the seed admin, when this runs on staging: a member whose rows were saved long ago.
-- The general rule (check 2b): deleting Xan changes no row that isn't his own, in any table that points at a member
-- or at a row a member owns, besides the changes listed there as meant. So a foreign key that blanks someone else's
-- record (ON DELETE SET NULL, CASCADE) is caught without a hand list.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping. Each setup
-- row is its own step too, so one that can't be written is named and the rest still run.
-- declare: x uuid; y uuid; z uuid; w uuid; e uuid; hh uuid; f uuid; ev_x uuid; ev_y uuid; bd uuid; bdx uuid; post uuid; post_y uuid; rep_y uuid; rep_z uuid; card_x uuid; card_y uuid; lst_x uuid; lst_y uuid; biz_x uuid; biz_y uuid; we uuid; we_x uuid; oc_x uuid; oc_g uuid; lg_x uuid; conv_x uuid; vis_x uuid; fb_x uuid; ftag uuid; ser_x uuid; promo uuid; snd_x uuid; claim_x uuid; ii_m uuid; ii_c uuid; tag_b uuid; ti_x uuid; vic uuid; typ uuid; wid_t uuid; ev_b uuid; snd_v uuid; cr_xw uuid; cr_vx uuid; cl_w text; cl_v text; code_y uuid; q text; wk date := date_trunc('week', current_date)::date; n int; before_y jsonb; after_y jsonb; hdl text; pat text; leak text; miss text; pred text; mask text[]; has boolean; r record; cl_x text; cl_y text; cl_z text; cl_e text; body_y text; body_z text; seed uuid := '5eed0000-0000-4000-8000-000000000001'; deleted_ok boolean := false; yrow jsonb; yrow2 jsonb;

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
  --     (an admin's rights go with their sign-in), private.account_emails, private.person_report_replies, and private.account_holds and
  --     private.account_deletes_asked once they are there (someone on hold may have no profile); the profile no longer hangs off it
  select string_agg(k.conrelid::regclass::text || ' ' || k.conname, ', ') into miss from pg_constraint k
  where k.contype = 'f' and k.confrelid = 'auth.users'::regclass
    and (select n.nspname from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.oid = k.conrelid) not in ('auth', 'storage')
    and k.conname not in ('admins_user_id_fkey', 'account_emails_member_fkey', 'person_report_replies_member_fkey', 'account_holds_member_fkey', 'account_deletes_asked_member_fkey');
  if miss is null then ok := ok + 1; else problems := problems || ('foreign keys to auth.users besides private.admins and those for a hold: ' || miss); end if;

  -- ---------- set up ----------
  x := pg_temp.test_member('zzfm.xan', 'Zqxfirst', 'Zqxlast', 'Zqxcity', p_business => 'Zzfm Xan Business', p_work_email => true);
  y := pg_temp.test_member('zzfm.yan', 'Yan', p_business => 'Zzfm Yan Business');
  z := pg_temp.test_member('zzfm.zed', 'Zed', p_searchable => true);   -- listed, so Yan reads his row (ticket 32)
  w := pg_temp.test_member('zzfm.wil', 'Wil');
  vic := pg_temp.test_member('zzfm.vic', 'Vic');
  hdl := (select handle from public.profiles where id = x);
  biz_x := (select id from public.businesses where created_by = x);
  biz_y := (select id from public.businesses where created_by = y);
  card_x := (select id from public.cards where profile_id = x and kind = 'personal');
  card_y := (select id from public.cards where profile_id = y and kind = 'personal');
  we_x := (select id from public.work_emails where profile_id = x);
  cl_x := json_build_object('sub', x, 'role', 'authenticated')::text;
  cl_w := json_build_object('sub', w, 'role', 'authenticated')::text;
  cl_v := json_build_object('sub', vic, 'role', 'authenticated')::text;
  cl_y := json_build_object('sub', y, 'role', 'authenticated')::text;
  cl_z := json_build_object('sub', z, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', '{}', true);   -- setup rows are written by nobody signed in

  -- everything personal Xan can fill in, marked
  update public.profiles set aka = 'Zqxaka', roles = 'Zqxroles', company = 'Zqxco', linkedin = 'https://zqx.example.test/zqxlink',
    about = '{"en": "Zqxabout"}', interests = '{zqxint}', timezone = 'Pacific/Auckland', avatar_path = 'u/' || x || '/zqxpic.jpg',
    host_interest = 'yes', share_interest = 'yes', searchable = true, card_photo = true
  where id = x;
  update public.profile_private set channels = '{"instagram": "zqxchan"}', work_email = 'zqxwork@example.test', birth_day = 3, birth_month = 4 where id = x;
  -- a new address for his work face, waiting to be confirmed, with its message (ticket 51), as he adds it in the app
  if to_regclass('public.work_email_requests') is not null then
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    perform public.work_email_add('zzfm.xan.new@zqx.example.test', biz_x, 'Zqxtitle', 0, we_x);
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end if;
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
  insert into public.lists (owner, name, created_by) values (x, 'Zqxlist', x) returning id into lst_x;
  insert into public.lists (owner, name, created_by) values (y, 'Yan friends', y) returning id into lst_y;
  insert into public.event_invites (event_id, profile_id, invited_by) values (ev_y, x, y);
  insert into public.event_invites (event_id, profile_id, invited_by, list_id) values (ev_x, y, x, lst_x);   -- through his list
  insert into public.boards (slug, name, created_by, visibility) values ('zzfm-' || substr(md5(random()::text), 1, 8), 'Zzfm board', y, 'private') returning id into bd;
  insert into public.board_members (board_id, profile_id, joined_via, brought_by) values (bd, y, 'created', null), (bd, x, 'invite', y);
  insert into public.board_posts (board_id, author, kind, title, body) values (bd, x, 'discussion', 'A question', 'What do you all think?') returning id into post;
  insert into public.board_replies (post_id, author, body) values (post, y, 'Good question') returning id into rep_y;
  insert into public.contact_notes (owner, contact, how_met, note) values (y, x, 'At the night', 'Yan wrote this'), (x, y, 'zqxhowmet', 'zqxnote');
  insert into public.saved_contacts (owner, member, source) values (y, x, 'contacts'), (x, y, 'contacts');
  insert into public.person_follows (follower, followed) values (y, x), (x, y);
  insert into public.list_members (list_id, profile_id, added_by) values (lst_x, y, x), (lst_y, x, y);
  -- rows that are only Xan's
  insert into public.offline_contacts (owner, name, notes) values (x, 'Zqxoffline', 'zqxofflinenote') returning id into oc_x;
  update public.event_invites set offline_id = oc_x where event_id = ev_x and profile_id = y;   -- and from his contact (hidden events 11)
  insert into public.my_log_events (owner, name, happened_on, notes) values (x, 'Zqxlog', current_date, 'zqxlognote') returning id into lg_x;
  insert into public.conversations (owner, body, log_event_id) values (x, 'zqxconversation', lg_x) returning id into conv_x;
  insert into public.feedback (profile_id, source, body) values (x, 'app', 'zqxfeedback') returning id into fb_x;
  insert into public.email_consents (profile_id, email, scope, granted, source) values (x, 'zzfm.xan@example.test', 'all', false, 'settings');
  -- a guest Xan typed in and put on his event's guest list: the list is the event's, so the guest stays (name and email only)
  insert into public.offline_contacts (owner, name, email, company, roles, links, notes)
    values (x, 'Gina Guest', 'gina.zzfm@example.test', 'Zqxguestco', 'zqxguestroles', '[{"url": "https://zqx.example.test/gina"}]', 'zqxguestnote')
    returning id into oc_g;
  -- Yan's post and Zed's reply mention Xan; Yan's business got the post in its inbox
  body_y := 'Ask @[Zqxfirst Zqxlast](m:' || x || ') and @[Zed](m:' || z || ') about **it**';
  body_z := 'Thanks @[Zqxfirst Zqxlast](m:' || x || ')!';

  -- every other table that points at a member, or at a row of Xan's own: one row each (check 0c says which are missing)
  begin insert into public.member_prefs (id, table_prefs) values (x, '{"contacts": {"zqx": 1}}') on conflict (id) do update set table_prefs = excluded.table_prefs;
  exception when others then problems := problems || ('setup member_prefs: ' || sqlerrm); end;
  begin insert into public.contact_tags (owner, contact, tag) values (x, y, 'zqxtag');
  exception when others then problems := problems || ('setup contact_tags: ' || sqlerrm); end;
  begin insert into public.conversation_links (conversation_id, owner, kind, target) values (conv_x, x, 'member', y);
  exception when others then problems := problems || ('setup conversation_links: ' || sqlerrm); end;
  begin insert into public.met_at (owner, member_id, log_event_id, source) values (x, y, lg_x, 'manual');
  exception when others then problems := problems || ('setup met_at (log): ' || sqlerrm); end;
  begin insert into public.met_at (owner, offline_id, event_id, source) values (x, oc_x, ev_y, 'manual');
  exception when others then problems := problems || ('setup met_at (offline): ' || sqlerrm); end;
  begin insert into public.reminders_sent (event_id, profile_id) values (ev_y, x);
  exception when others then problems := problems || ('setup reminders_sent: ' || sqlerrm); end;
  begin
    vis_x := gen_random_uuid();
    insert into public.visits (id, profile_id, device, locale) values (vis_x, x, 'phone', 'en');
    insert into public.activity (visit_id, profile_id, kind, page) values (vis_x, x, 'zzfm_open', 'home');
  exception when others then problems := problems || ('setup visits/activity: ' || sqlerrm); end;
  begin
    insert into public.feedback_tags (name) values ('Zzfm tag ' || substr(md5(random()::text), 1, 6)) returning id into ftag;
    insert into public.feedback_tag_links (feedback_id, tag_id) values (fb_x, ftag);
  exception when others then problems := problems || ('setup feedback_tag_links: ' || sqlerrm); end;
  begin insert into public.list_optouts (profile_id, business_id) values (x, biz_y);
  exception when others then problems := problems || ('setup list_optouts: ' || sqlerrm); end;
  begin insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (x, 'person', y, 'all', 'muted', 'settings');
  exception when others then problems := problems || ('setup hear_from: ' || sqlerrm); end;
  begin insert into public.email_links (profile_id, sender_kind, sender_id, kind) values (x, 'person', y, 'invites');
  exception when others then problems := problems || ('setup email_links: ' || sqlerrm); end;
  begin insert into public.email_confirms (profile_id, action) values (x, '{"what": "all"}');
  exception when others then problems := problems || ('setup email_confirms: ' || sqlerrm); end;
  begin
    insert into public.member_roles (profile_id, role, granted_by, source) values (x, 'moderator', y, 'admin');
    insert into public.member_roles (profile_id, role, granted_by, source) values (z, 'taste_maker', x, 'admin');
    insert into public.member_roles_log (profile_id, role, action, by) values (x, 'moderator', 'grant', y);
  exception when others then problems := problems || ('setup member_roles: ' || sqlerrm); end;
  begin insert into public.business_follows (business_id, profile_id) values (biz_y, x);
  exception when others then problems := problems || ('setup business_follows: ' || sqlerrm); end;
  begin insert into public.event_organizers (event_id, profile_id) values (ev_y, x);
    insert into public.event_organizers (event_id, profile_id, added_by) values (ev_y, z, x);   -- Xan made Zed an organizer (ticket 14)
  exception when others then problems := problems || ('setup event_organizers: ' || sqlerrm); end;
  begin
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on)
      values (biz_x, x, 'Zzfm Xan series', 'UTC', '19:00', current_date + 7) returning id into ser_x;
    insert into public.series_regulars (series_id, profile_id) values (ser_x, x);
  exception when others then problems := problems || ('setup event_series/series_regulars: ' || sqlerrm); end;
  begin
    insert into public.board_posts (board_id, author, kind, title, body, pinned_by, pinned_at)
      values (bd, y, 'discussion', 'Yan asks', body_y, x, now()) returning id into post_y;
    insert into public.board_replies (post_id, author, body, hidden_by, hidden_at) values (post_y, z, body_z, x, now()) returning id into rep_z;
    insert into public.board_replies (post_id, author, body) values (post_y, x, 'Me too');
    insert into public.board_mentions (post_id, by, profile_id) values (post_y, y, x), (post, x, y);
    insert into public.board_useful (reply_id, profile_id) values (rep_y, x);
    insert into public.board_favs (profile_id, post_id) values (x, post_y);
    insert into public.board_bells (profile_id, post_id, scope, source) values (x, post_y, 'all', 'manual');
    insert into public.board_bells (profile_id, post_id, person_id, source) values (y, post_y, x, 'manual');
    insert into public.board_reports (post_id, reporter, reason) values (post_y, x, 'Off topic');
    insert into public.board_requests (board_id, profile_id) values (bd, x);
    insert into public.board_requests (board_id, profile_id, decided_at, decided_by, approved) values (bd, w, now(), x, true);
    insert into public.board_members (board_id, profile_id, joined_via, brought_by, via_list, role, made_moderator_by, made_moderator_at)
      values (bd, z, 'list_invite', x, lst_x, 'moderator', x, now());
    insert into public.board_invites (board_id, profile_id, invited_by, via_list) values (bd, w, x, lst_x);
    insert into public.boards (slug, name, created_by, visibility) values ('zzfm-' || substr(md5(random()::text), 1, 8), 'Zzfm Xan board', x, 'private') returning id into bdx;
    insert into public.board_tags (name, norm, created_by) values ('Zzfm tag', 'zzfm tag ' || substr(md5(random()::text), 1, 6), x) returning id into tag_b;
    insert into public.board_tag_links (board_id, tag_id, added_by) values (bd, tag_b, x);
    insert into public.notifications (profile_id, kind, board_id, post_id, actor) values (x, 'board_reply', bd, post_y, y), (y, 'board_reply', bd, post, x);
    insert into public.business_inbox (business_id, kind, board_id, post_id, from_profile, excerpt)
      values (biz_y, 'board_mention', bd, post_y, y, private.plain_excerpt(body_y)) returning id into ii_m;
  exception when others then problems := problems || ('setup boards: ' || sqlerrm); end;
  begin
    insert into public.wire_promos (business_id, state, title, came_in_as, created_by, edited_by, published_by, published_at)
      values (biz_y, 'published', 'Zzfm promo', 'builder', x, x, x, now()) returning id into promo;
  exception when others then problems := problems || ('setup wire_promos: ' || sqlerrm); end;
  begin insert into public.wire_tag_values (facet, value) values ('genre', 'zzfm_test') on conflict do nothing;
  exception when others then problems := problems || ('setup wire_tag_values: ' || sqlerrm); end;
  begin insert into public.wire_reach (promo_id, profile_id, via, shown_in) values (promo, x, 'everything', 'feed');
  exception when others then problems := problems || ('setup wire_reach: ' || sqlerrm); end;
  begin insert into public.wire_issue_items (profile_id, week, promo_id, position, via) values (x, wk, promo, 1, 'everything');
  exception when others then problems := problems || ('setup wire_issue_items: ' || sqlerrm); end;
  begin insert into public.wire_events (promo_id, profile_id, kind, source) values (promo, x, 'opened', 'feed');
  exception when others then problems := problems || ('setup wire_events: ' || sqlerrm); end;
  begin insert into public.wire_reactions (promo_id, profile_id, reaction) values (promo, x, 'into_it');
  exception when others then problems := problems || ('setup wire_reactions: ' || sqlerrm); end;
  begin insert into public.wire_prefs (profile_id) values (x) on conflict do nothing;
  exception when others then problems := problems || ('setup wire_prefs: ' || sqlerrm); end;
  begin insert into public.wire_following_log (profile_id, what, value, source) values (x, 'issue', '{"on": true}', 'settings');
  exception when others then problems := problems || ('setup wire_following_log: ' || sqlerrm); end;
  begin insert into public.wire_cover_reminders (week, kind, profile_id) values (wk, 'saturday', x);
  exception when others then problems := problems || ('setup wire_cover_reminders: ' || sqlerrm); end;
  begin insert into public.wire_shares (code, promo_id, profile_id) values (substr(md5(random()::text), 1, 10), promo, x);
  exception when others then problems := problems || ('setup wire_shares: ' || sqlerrm); end;
  begin insert into public.wire_notes (promo_id, profile_id, body) values (promo, x, 'Nice one');
  exception when others then problems := problems || ('setup wire_notes: ' || sqlerrm); end;
  begin insert into public.wire_covers (week, promo_id, picked_by) values (wk, promo, x) on conflict do nothing;
  exception when others then problems := problems || ('setup wire_covers: ' || sqlerrm); end;
  begin insert into public.wire_promo_tags (promo_id, facet, value, confirmed_by) values (promo, 'genre', 'zzfm_test', x);
  exception when others then problems := problems || ('setup wire_promo_tags: ' || sqlerrm); end;
  begin insert into public.wire_disco_playlists (url_key, downloads, how, decided_by) values ('zzfm-' || substr(md5(random()::text), 1, 8), 'yes', 'admin', x);
  exception when others then problems := problems || ('setup wire_disco_playlists: ' || sqlerrm); end;
  begin insert into public.wire_audit (actor, action, target_kind, target_id) values (x, 'zzfm_test', 'promo', promo);
  exception when others then problems := problems || ('setup wire_audit: ' || sqlerrm); end;
  begin insert into public.wire_business_settings (business_id, updated_by) values (biz_y, x) on conflict (business_id) do update set updated_by = x;
  exception when others then problems := problems || ('setup wire_business_settings: ' || sqlerrm); end;
  begin insert into public.wire_settings (id, updated_by, weekly_by) values (true, x, x) on conflict (id) do update set updated_by = x, weekly_by = x;
  exception when others then problems := problems || ('setup wire_settings: ' || sqlerrm); end;
  begin insert into public.wire_download_lists (promo_id, list_id) values (promo, lst_x);
  exception when others then problems := problems || ('setup wire_download_lists: ' || sqlerrm); end;
  begin insert into public.wire_promo_lists (promo_id, list_id) values (promo, lst_x);
  exception when others then problems := problems || ('setup wire_promo_lists: ' || sqlerrm); end;
  begin insert into public.wire_audience_addresses (business_id, code, list_id, created_by, off_by, off_at)
      values (biz_y, 'zzfm-' || substr(md5(random()::text), 1, 8), lst_x, x, x, now());
  exception when others then problems := problems || ('setup wire_audience_addresses: ' || sqlerrm); end;
  begin
    -- Xan's own sender address, a promo that came in from it, and a claim on it that Yan's business decided
    insert into public.wire_senders (address, domain, display_name, profile_id, business_id, brought_in_by, decided_by)
      values ('zqxsender@example.test', 'example.test', 'Zqx Sender', x, biz_x, x, x) returning id into snd_x;
    insert into public.wire_inbound (resend_id, from_address, from_name, sender_id, forwarded_by, decided_by)
      values ('zzfm-' || substr(md5(random()::text), 1, 12), 'zqxsender@example.test', 'Zqx Sender', snd_x, x, x);
    insert into public.wire_claims (sender_id, business_id, claimant, method, status, consent_by, decided_by)
      values (snd_x, biz_y, x, 'admin', 'approved', x, x) returning id into claim_x;
    insert into public.business_inbox (business_id, kind, claim_id, from_profile, excerpt, handled_by, handled_at)
      values (biz_y, 'wire_claim', claim_x, x, 'zqxsender@example.test', x, now()) returning id into ii_c;
    insert into public.business_inbox_notes (item_id, author, body) values (ii_c, x, 'Looked at it');
    -- what came through that address: the promo, and Yan, who joined from it
    update public.wire_promos set sender_id = snd_x where id = promo;
    update public.signups set wire_sender_id = snd_x where lower(email) = 'zzfm.yan@example.test';
    update public.profiles set joined_wire_sender = snd_x where id = y;
  exception when others then problems := problems || ('setup wire senders: ' || sqlerrm); end;
  begin
    insert into public.business_imports (business_id, imported_by, source) values (biz_y, x, 'one');
    insert into public.business_contacts (business_id, member_id, how, added_by) values (biz_y, x, 'list', y);
    insert into public.business_contacts (business_id, member_id, how, added_by, via_list) values (biz_y, z, 'list', x, lst_x);
    insert into public.business_contacts (business_id, offline_id, name, how, added_by, removed_at, removed_by)
      values (biz_y, oc_g, 'Gina Guest', 'guest', x, now(), x);
    insert into public.business_notes (business_id, member_id, author, body) values (biz_y, x, x, 'Met at the night');
  exception when others then problems := problems || ('setup business contacts: ' || sqlerrm); end;
  begin
    insert into public.team_invites (business_id, profile_id, invited_by) values (biz_y, x, y) returning id into ti_x;   -- open, to him
    insert into public.team_invites (business_id, profile_id, invited_by) values (biz_x, w, x);                       -- open, from him
    insert into public.team_invites (business_id, profile_id, invited_by, answer, answered_at, answered_by) values (biz_y, z, y, 'declined', now(), x);
    insert into public.team_places_ended (business_id, profile_id, how, ended_by) values (biz_y, x, 'left', y);
  exception when others then problems := problems || ('setup team: ' || sqlerrm); end;
  begin
    insert into public.guest_invites (event_id, offline_id, invited_by, list_id, message) values (ev_x, oc_g, x, lst_x, 'Come along');
    insert into public.list_members (list_id, offline_id, added_by) values (lst_x, oc_x, x);
    insert into public.lists (business_id, name, created_by) values (biz_y, 'Zzfm Yan list', x);
    insert into public.connections (requester, addressee, status, source, accepted_at, face_id, face_owner)
      values (z, x, 'accepted', 'scan', now(), we_x, x);   -- Zed connected through Xan's work card
    insert into public.card_opens (card_id, viewer_id) values (card_y, x);
    insert into public.email_blocks (email, reason, cleared_at, cleared_by) values ('zzfm.blocked@example.test', 'bounced', now(), x);
    update public.signups set brought_by = x where lower(email) = 'zzfm.yan@example.test';
    -- ticket 44: Yan came in through Xan's card, a door the database keeps (written by name: the table may not be there)
    if to_regclass('public.signup_doors') is not null then
      execute 'insert into public.signup_doors (signup_id, member_id, position, kind, src_card_code, card_id, credited_profile, proof)
               select s.id, $1, 20, ''card'', k.code, k.id, $2, ''proven'' from public.signups s, public.cards k
               where lower(s.email) = ''zzfm.yan@example.test'' and k.id = $3' using y, x, card_x;
    end if;
  exception when others then problems := problems || ('setup the rest: ' || sqlerrm); end;
  -- ticket 29: a name Xan kept for a contact of his who deleted before him (his own row: it goes with the account)
  if to_regclass('public.former_contacts') is not null then
    begin execute 'insert into public.former_contacts (owner, member, name) values ($1, $2, ''Zqxkept'')' using x, z;
    exception when others then problems := problems || ('setup former_contacts: ' || sqlerrm); end;
  end if;
  -- new-look 81: the plan Xan was given (his: it goes with the account), and one he set for Yan (hers: it stays)
  if to_regclass('private.member_plans') is not null then
    begin execute 'insert into private.member_plans (profile_id, plan_key, how, set_by) values ($1, ''tier1'', ''comp'', $2), ($2, ''tier2'', ''comp'', $1)' using x, y;
    exception when others then problems := problems || ('setup member_plans: ' || sqlerrm); end;
  end if;
  -- new-look 133: the mark on Xan, one Xan set for Yan, and the start Xan set (all three stay)
  if to_regclass('private.sandbox_marks') is not null then
    begin
      execute 'insert into private.sandbox_marks (profile_id, sandbox, set_by) values ($1, true, $2), ($2, true, $1)' using x, y;
      execute 'insert into private.real_start (starts_at, set_by) values (now(), $1)' using x;
    exception when others then problems := problems || ('setup sandbox_marks: ' || sqlerrm); end;
  end if;
  -- new-look 111: how many addresses Xan looked up today (it goes too)
  if to_regclass('private.email_lookups') is not null then
    begin execute 'insert into private.email_lookups (member, day) values ($1, current_date), ($2, current_date)' using x, y;
    exception when others then problems := problems || ('setup email_lookups: ' || sqlerrm); end;
  end if;
  -- new-look 128: a day of what Xan did (it goes when Xan does)
  if to_regclass('private.daily_counts') is not null then
    begin execute 'insert into private.daily_counts (member_id, day, activity, device, times, counted) values ($1, current_date, ''card_shared'', ''phone'', 1, 1)' using x;
    exception when others then problems := problems || ('setup daily_counts: ' || sqlerrm); end;
  end if;
  -- new-look 82: Xan's two answers for introductions, with both ticks (his: they go with him)
  if to_regclass('public.profile_story') is not null then
    begin execute 'insert into public.profile_story (id, good_at, how_got_good, good_at_show, how_got_good_show) values ($1, ''Zqxgood'', ''Zqxhow'', true, true)' using x;
    exception when others then problems := problems || ('setup profile_story: ' || sqlerrm); end;
  end if;
  -- new-look 58: a connection and a follow of Xan's that ended earlier (they stay)
  if to_regclass('private.connection_endings') is not null then
    begin
      execute 'insert into private.connection_endings (member_a, member_b, ended_by, how, connection_id, requester) values (least($1, $2), greatest($1, $2), $1, ''removed'', gen_random_uuid(), $1)' using x, z;
      execute 'insert into private.business_follow_endings (business_id, profile_id, ended_by, how) values (gen_random_uuid(), $1, $1, ''removed'')' using x;
    exception when others then problems := problems || ('setup endings: ' || sqlerrm); end;
  end if;
  -- new-look 58 part 2: Xan's block on Zed and Zed's try to ask him (they stay); Yan's block on Xan and his try (they go)
  if to_regclass('private.person_blocks') is not null then
    begin
      execute 'insert into private.person_blocks (blocker, blocked, ended_at) values ($1, $3, now()), ($2, $1, now())' using x, y, z;
      execute 'insert into private.block_attempts (member, to_member, through) values ($3, $1, ''card''), ($1, $2, ''request'')' using x, y, z;
    exception when others then problems := problems || ('setup person_blocks: ' || sqlerrm); end;
  end if;
  -- one report Xan sent and one about Xan (new-look 58 part 3): the one about them goes
  if to_regclass('private.person_reports') is not null then
    begin
      execute 'insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), $1, $3, ''other''), (gen_random_uuid(), $2, $1, ''unsafe'')' using x, y, z;
    exception when others then problems := problems || ('setup person_reports: ' || sqlerrm); end;
    -- the replies to the two of them, one written by Xan, and their emails (new-look 58 part 4)
    if to_regclass('private.person_report_replies') is not null then
      begin
        execute 'insert into private.person_report_replies (send_id, report, member, message, sent_by) select gen_random_uuid(), r.id, r.reporter, ''Thanks'', case when r.reporter = $1 then $2 else $1 end
          from private.person_reports r where $1 in (r.reporter, r.about)' using x, y;
        execute 'insert into private.account_emails (kind, member, reply) select ''report_reply'', r.reporter, a.id from private.person_report_replies a join private.person_reports r on r.id = a.report where $1 in (r.reporter, r.about)' using x;
      exception when others then problems := problems || ('setup person_report_replies: ' || sqlerrm); end;
    end if;
  end if;
  -- a hold on Xan that ended, about that report (new-look 58 part 4): it goes with the account
  if to_regclass('private.account_holds') is not null then
    begin
      execute 'insert into private.account_holds (member, started_by, message, report, email, ended_at, ended_by)
        select $1, $2, ''zqxheld'', r.id, ''zqx@example.test'', now(), $2 from private.person_reports r where r.about = $1' using x, y;
      execute 'insert into private.account_holds (member, started_by, ended_at, ended_by) values ($2, $1, now(), $1)' using x, y;   -- and one Xan started, which stays
      if to_regclass('private.account_emails') is not null then   -- the email about each of the two, still waiting: Xan's goes, Yan's stays
        execute 'insert into private.account_emails (kind, member, hold) select ''account_off_hold'', h.member, h.id from private.account_holds h where $1 in (h.member, h.started_by)' using x;
      end if;
    exception when others then problems := problems || ('setup account_holds: ' || sqlerrm); end;
  end if;
  -- new-look 103 part 4a: Xan's other roles, and an answered offer of a role on the list
  if to_regclass('private.member_other_roles') is not null then
    begin
      execute 'insert into private.member_other_roles (profile_id, words, place) values ($1, ''Tour manager'', 1), ($2, ''Tour manager'', 1)' using x, y;
      execute 'insert into private.role_offers_answered (profile_id, words_key, role_id, used) select $1, ''zzfm'', i.id, false from public.industry_roles i limit 1' using x;
    exception when others then problems := problems || ('setup member_other_roles: ' || sqlerrm); end;
  end if;
  -- new-look 104 part 4: Xan's and Yan's other cities, and when each put a new one on the shared list, through the app's calls
  if to_regprocedure('public.my_other_cities()') is not null then
    begin
      foreach q in array array[cl_x, cl_y] loop
        perform set_config('request.jwt.claims', q, true); set local role authenticated;
        execute 'select public.other_city_add_searched($1, null, ''NZ'', ''R'', $2, ''town'')' using 'Zzfm Harbor ' || case when q = cl_x then 'X' else 'Y' end, case when q = cl_x then 990104921 else 990104922 end;
        reset role;
      end loop;
    exception when others then reset role; problems := problems || ('setup member_other_cities: ' || sqlerrm); end;
    perform set_config('request.jwt.claims', '{}', true);
  end if;
  -- a report Xan sent, in the hold kept from an account deleted earlier (new-look 58 part 4): it stays, by id
  if to_regclass('private.kept_hold_reports') is not null then
    begin
      execute 'with k as (insert into private.kept_holds (email, started_at, deleted_at, ends_at) values (''zzfm.held@example.test'', now(), now(), now() + interval ''1 month'') returning id)
        insert into private.kept_hold_reports (kept, reporter, reason, sent_at) select k.id, $1, ''other'', now() from k' using x;
    exception when others then problems := problems || ('setup kept_hold_reports: ' || sqlerrm); end;
  end if;
  begin
    -- requests still waiting: Xan asked Wil, Vic asked Xan (written by nobody signed in, so their request rows by hand)
    insert into public.connections (requester, addressee, status, source) values (x, w, 'pending', 'app') returning id into cr_xw;
    insert into public.connection_requests (connection_id, requester, addressee, source) values (cr_xw, x, w, 'app');
    insert into public.connections (requester, addressee, status, source) values (vic, x, 'pending', 'app') returning id into cr_vx;
    insert into public.connection_requests (connection_id, requester, addressee, source) values (cr_vx, vic, x, 'app');
  exception when others then problems := problems || ('setup pending requests: ' || sqlerrm); end;
  -- new-look 120: Xan pressed Not now on Vic's request (the record stays, like the request)
  if to_regclass('private.connection_not_nows') is not null then
    begin execute 'insert into private.connection_not_nows (request_id, member) select id, $1 from public.connection_requests where connection_id = $2' using x, cr_vx;
    exception when others then problems := problems || ('setup connection_not_nows: ' || sqlerrm); end;
  end if;
  begin
    -- a venue's newsletter Xan forwarded from his sign-in address, and one that came from his work address; each has
    -- his note above it, and the subject and parsed copy name him (a forward not cut cleanly): the email's own text,
    -- which stays as it was (Tim, 12 Dec)
    insert into public.wire_senders (address, domain, display_name, brought_in_by, brought_in_via)
      values ('zzfm-venue@example.test', 'example.test', 'Zzfm Venue', x, 'forward') returning id into snd_v;
    insert into public.wire_inbound (resend_id, from_address, from_name, sender_id, forwarded_by, forward, parsed, subject)
      values ('zzfm-' || substr(md5(random()::text), 1, 12), 'zzfm.xan@example.test', 'Zqxfirst Zqxlast', snd_v, x,
              '{"from_address": "zzfm-venue@example.test", "from_name": "Zzfm Venue", "note": "Cheers, Zqxfirst Zqxlast"}',
              '{"title": "Zzfm venue night", "blocks": [{"type": "p", "runs": [{"text": "To: Zqxfirst Zqxlast <ZZFM.xan@example.test>"}]}, {"type": "p", "runs": [{"text": "Zzfm venue night on Friday"}]}]}',
              'Fwd: Zqxfirst Zqxlast says come along'),
             ('zzfm-' || substr(md5(random()::text), 1, 12), 'zzfm.xan@work.example.test', 'Zqxfirst Zqxlast', snd_v, null,
              '{"from_address": "zzfm-venue@example.test", "from_name": "Zzfm Venue", "note": "From Zqxfirst at work"}',
              '{"title": "Zzfm venue night", "blocks": [{"type": "p", "runs": [{"text": "zzfm.xan@work.example.test wrote: Zzfm venue night"}]}]}',
              null);
    -- mail from Xan's own sender that Yan forwarded, with Yan's note: his sender fields go, Yan's words stay (3g)
    insert into public.wire_inbound (resend_id, from_address, from_name, sender_id, forwarded_by, forward)
      values ('zzfm-' || substr(md5(random()::text), 1, 12), 'zzfm.yan@example.test', 'Yan', snd_x, y,
              '{"from_address": "zqxsender@example.test", "from_name": "Zqx Sender", "note": "Yan''s own words"}');
    -- and mail Yan forwarded, whose note and parsed copy name Xan: Yan's, so it stays exactly as it was (2b)
    insert into public.wire_inbound (resend_id, from_address, from_name, forwarded_by, forward, parsed)
      values ('zzfm-' || substr(md5(random()::text), 1, 12), 'zzfm.yan@example.test', 'Yan Zzmember', y,
              '{"from_address": "zzfm-other@example.test", "from_name": "Zzfm Other", "note": "Zqxfirst Zqxlast (zzfm.xan@example.test) told me"}',
              '{"title": "Zzfm other night", "blocks": [{"type": "p", "runs": [{"text": "Ask Zqxfirst Zqxlast"}]}]}');
  exception when others then problems := problems || ('setup forwarded mail: ' || sqlerrm); end;
  -- Yan's contact of Xan, as his People list gives it (ticket 29 checks it after); taken before he asks to go, since the list leaves out anyone going
  perform set_config('request.jwt.claims', cl_y, true); set local role authenticated;
  begin
    yrow := (select v from jsonb_array_elements(public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0) -> 'rows') v where v ->> 'id' = x::text);
  exception when others then problems := problems || ('Yan''s contacts before: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if yrow ->> 'name' = 'Zqxfirst Zqxlast' and yrow ->> 'handle' = hdl and yrow ->> 'how_met' = 'At the night' then ok := ok + 1;
  else problems := problems || ('setup: Yan''s contact of Xan before: ' || coalesce(yrow::text, 'missing')); end if;

  -- he asked to go 40 days ago (check 13: the daily job never picks his former member up again)
  update public.profiles set deleting_at = now() - interval '40 days' where id = x;

  -- 0c. every table that points at a member has a row for Xan, and so does every table that points at a row of his
  --     own (one hop), so the checks below see every kind of row a deletion touches. A new table fails here until
  --     this test writes a row into it.
  miss := null;
  for r in select k.conrelid, (select n2.nspname || '.' || c.relname from pg_class c join pg_namespace n2 on n2.oid = c.relnamespace where c.oid = k.conrelid) tbl,
                  string_agg(format('%I = $1', a.attname), ' or ') cond
           from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
           where k.contype = 'f' and k.confrelid = 'public.profiles'::regclass group by k.conrelid loop
    execute format('select exists (select 1 from %s where %s)', r.tbl, r.cond) into has using x;
    if not has then miss := coalesce(miss || ', ', '') || r.tbl; end if;
  end loop;
  for r in select k.conrelid::regclass::text tbl, ca.attname ccol, pa.attname pcol, fr.tbl ptbl,
                  string_agg(format('%I = $1', fr.col), ' or ') cond
           from pg_constraint k
           join pg_attribute ca on ca.attrelid = k.conrelid and ca.attnum = k.conkey[1]
           join pg_attribute pa on pa.attrelid = k.confrelid and pa.attnum = k.confkey[1]
           join private.former_member_rules fr on to_regclass(fr.tbl) = k.confrelid and fr.action in ('delete', 'special')
           where k.contype = 'f' and k.confrelid <> 'public.profiles'::regclass
           group by k.conrelid, ca.attname, pa.attname, fr.tbl loop
    execute format('select exists (select 1 from %s c where c.%I in (select p.%I from %s p where %s))', r.tbl, r.ccol, r.pcol, r.ptbl, r.cond) into has using x;
    if not has then miss := coalesce(miss || ', ', '') || r.tbl || '.' || r.ccol || ' (to ' || r.ptbl || ')'; end if;
  end loop;
  if miss is null then ok := ok + 1; else problems := problems || ('tables with no row for Xan in the test: ' || miss); end if;

  -- 2b, before: every row that isn't Xan's own, in every table that points at a member or at a table of rows a
  --     member owns, hashed. "Xan's own": a column a delete or special rule names is Xan, or the row goes with (a
  --     cascade from) one of his deleted rows. Meant changes to other rows are left out here and checked on their own:
  --     his profile and cards; business events and series handed on (ticket 30); team invites to or from him that
  --     close, and their notes; the members of his own lists; his own sign-up (ticket 28); mentions of him in others'
  --     posts, replies and the business inbox. On mail that is his (fm_rows, listed before he goes, by the same rule make_former_member uses:
  --     forwarded by him, from any address of his, or from his own sender whoever forwarded it), only the sender
  --     address and name and forward (the note) may change; checked in 3g. The rule kept is make_former_member's. Anyone else's mail,
  --     even one that names him, stays exactly as it was.
  create temp table fm_scope (tbl text, pred text, mask text[], rowmask text);
  -- own: forwarded by him or from an address of his, so the note is his and goes; a row his only through his sender
  -- was forwarded by someone else, whose note stays (the same rule as make_former_member's)
  create temp table fm_addrs as select lower(au.email) a from auth.users au where au.id = x
    union select lower(wq.email) from public.work_emails wq where wq.profile_id = x
    union select lower(pq.work_email) from public.profile_private pq where pq.id = x and pq.work_email like '%@%'
    union select lower(ws.address) from public.wire_senders ws where ws.profile_id = x;
  create temp table fm_rows (id uuid, own boolean);
  insert into fm_rows select wi.id, wi.forwarded_by is not distinct from x or lower(wi.from_address) in (select fa.a from fm_addrs fa)
  from public.wire_inbound wi
  where wi.forwarded_by = x
     or wi.sender_id in (select ws.id from public.wire_senders ws where ws.profile_id = x)
     or lower(wi.from_address) in (select fa.a from fm_addrs fa);
  -- the email's own text on his rows, to compare byte for byte after (3g)
  create temp table fm_mail as select wi.id, wi.subject, wi.parsed::text parsed_text, wi.forward from public.wire_inbound wi where wi.id in (select fr3.id from fm_rows fr3);
  create temp table fm_before (tbl text, h text);
  create temp table fm_after (tbl text, h text);
  for r in select distinct n2.nspname || '.' || c.relname tbl, c.oid from pg_constraint k
           join pg_class c on c.oid = k.conrelid join pg_namespace n2 on n2.oid = c.relnamespace
           where k.contype = 'f' and n2.nspname = 'public'
             and (k.confrelid = 'public.profiles'::regclass
                  or k.confrelid in (select to_regclass(fr.tbl) from private.former_member_rules fr where fr.action in ('delete', 'special')))
           union select 'public.profiles', 'public.profiles'::regclass::oid loop
    select string_agg(format('%I = $1', fr.col), ' or ') into pred from private.former_member_rules fr
    where fr.tbl = r.tbl and fr.action in ('delete', 'special');
    select string_agg(format('%I in (select p.%I from %s p where %s)', ca.attname, pa.attname, k.confrelid::regclass::text,
                             (select string_agg(format('p.%I = $1', fr.col), ' or ') from private.former_member_rules fr
                              where to_regclass(fr.tbl) = k.confrelid and fr.action = 'delete')), ' or ')
      into miss from pg_constraint k
      join pg_attribute ca on ca.attrelid = k.conrelid and ca.attnum = k.conkey[1]
      join pg_attribute pa on pa.attrelid = k.confrelid and pa.attnum = k.confkey[1]
    where k.contype = 'f' and k.conrelid = r.oid and k.confdeltype = 'c'
      and exists (select 1 from private.former_member_rules fr where to_regclass(fr.tbl) = k.confrelid and fr.action = 'delete');
    pred := concat_ws(' or ', pred, miss, case r.tbl
      when 'public.profiles' then 'id = $1'
      when 'public.cards' then 'profile_id = $1'
      when 'public.connections' then '(status = ''pending'' and $1 in (requester, addressee))'
      when 'public.connection_requests' then '(outcome is null and $1 in (requester, addressee))'
      when 'public.events' then '(host_id = $1 and business_id is not null)'
      when 'public.event_series' then '(host_id = $1 and business_id is not null)'
      when 'public.team_invites' then '((profile_id = $1 or invited_by = $1) and answer is null)'
      when 'public.notifications' then '(kind = ''team_invite'' and detail ->> ''invite'' in (select i.id::text from public.team_invites i where (i.profile_id = $1 or i.invited_by = $1) and i.answer is null))'
      when 'public.list_members' then 'list_id in (select g.id from public.lists g where g.owner = $1)'
      -- his own sign-up, emptied by ticket 28 (checked in deletion_works_checks.sql)
      when 'public.signups' then '(id in (select p.joined_signup from public.profiles p where p.id = $1) or lower(email) in (select lower(u.email) from auth.users u where u.id = $1))'
      end);
    mask := case r.tbl when 'public.board_posts' then '{body}' when 'public.board_replies' then '{body}'
      when 'public.business_inbox' then '{excerpt}'
      when 'public.event_invites' then '{offline_id}'   -- his contact an invite came from goes, so this empties; the invite stays (hidden events 11)
      else '{}' end;
    insert into fm_scope values (r.tbl, coalesce(nullif(pred, ''), 'false'), mask, case r.tbl
      when 'public.wire_inbound' then 'case when t.id in (select fr2.id from fm_rows fr2 where fr2.own) then ''{from_address,from_name,forward}''::text[] when t.id in (select fr2.id from fm_rows fr2) then ''{from_address,from_name}''::text[] else ''{}''::text[] end'
      else '''{}''::text[]' end);
  end loop;
  for r in select * from fm_scope loop
    execute format('insert into fm_before select %L, md5((to_jsonb(t) - %L::text[] - (%s))::text) from %s t where not coalesce((%s), false)',
                   r.tbl, r.mask, r.rowmask, r.tbl, r.pred) using x;
  end loop;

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
    'invites', (select count(*) from public.event_invites where (profile_id = x and invited_by = y) or (profile_id = y and invited_by = x and list_id = lst_x)),
    'board_place', (select count(*) from public.board_members where board_id = bd and profile_id = x and brought_by = y),
    'post', (select count(*) from public.board_posts where id = post and author = x),
    'reply', (select count(*) from public.board_replies where post_id = post and author = y),
    'yan_note', (select count(*) from public.contact_notes where owner = y and contact = x and note = 'Yan wrote this'),
    'yan_saved', (select count(*) from public.saved_contacts where owner = y and member = x),
    'yan_follows', (select count(*) from public.person_follows where follower = y and followed = x),
    'yan_list', (select count(*) from public.list_members where list_id = lst_y and profile_id = x and added_by = y),
    'face', (select count(*) from public.connections where requester = z and addressee = x and face_id = we_x));
  if (select bool_and(v::text <> '0') from jsonb_each(before_y) j(k, v)) then ok := ok + 1;
  else problems := problems || ('setup: some history rows were not made ' || before_y::text); end if;
  -- ---------- delete Xan, the way account-delete does ----------
  begin
    perform public.prepare_account_delete(x);
    delete from auth.users where id = x;
    deleted_ok := true; ok := ok + 1;
  exception when others then problems := problems || ('deleting Xan failed: ' || sqlerrm); end;

  if deleted_ok then
    -- 2b, after: no row that wasn't Xan's own changed or went, besides the meant changes left out above
    for r in select * from fm_scope loop
      execute format('insert into fm_after select %L, md5((to_jsonb(t) - %L::text[] - (%s))::text) from %s t', r.tbl, r.mask, r.rowmask, r.tbl);
    end loop;
    select string_agg(tbl || ' (' || c || ')', ', ' order by tbl) into miss
    from (select tbl, count(*) c from (select tbl, h from fm_before except all select tbl, h from fm_after) d group by tbl) s;
    if miss is null then ok := ok + 1; else problems := problems || ('rows that weren''t Xan''s changed or went: ' || miss); end if;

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
      'invites', (select count(*) from public.event_invites where (profile_id = x and invited_by = y) or (profile_id = y and invited_by = x and list_id = lst_x)),
      'board_place', (select count(*) from public.board_members where board_id = bd and profile_id = x and brought_by = y),
      'post', (select count(*) from public.board_posts where id = post and author = x),
      'reply', (select count(*) from public.board_replies where post_id = post and author = y),
      'yan_note', (select count(*) from public.contact_notes where owner = y and contact = x and note = 'Yan wrote this'),
      'yan_saved', (select count(*) from public.saved_contacts where owner = y and member = x),
      'yan_follows', (select count(*) from public.person_follows where follower = y and followed = x),
      'yan_list', (select count(*) from public.list_members where list_id = lst_y and profile_id = x and added_by = y),
      'face', (select count(*) from public.connections where requester = z and addressee = x and face_id = we_x));
    if after_y = before_y then ok := ok + 1;
    else problems := problems || ('Yan''s history changed: before ' || before_y::text || ' after ' || after_y::text); end if;

    -- 2c. Yan's contact of Xan, after (ticket 29): still in his People list, by the name he knew him by, marked no
    --     longer on the app, with Yan's own "how we met", list and "met at"; nothing from Xan's profile
    if to_regclass('public.former_contacts') is null then skipped := skipped || 'Yan''s contact after (no ticket 29 here)'::text;
    else
      perform set_config('request.jwt.claims', cl_y, true); set local role authenticated;
      begin
        yrow2 := (select v from jsonb_array_elements(public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0) -> 'rows') v where v ->> 'id' = x::text);
      exception when others then problems := problems || ('Yan''s contacts after: ' || sqlerrm); end;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if yrow2 ->> 'name' = yrow ->> 'name' and (yrow2 ->> 'no_longer_on_app')::boolean and yrow2 ->> 'how_met' = yrow ->> 'how_met'
         and yrow2 -> 'lists' = yrow -> 'lists' and yrow2 -> 'met' = yrow -> 'met'
         and coalesce(yrow2 ->> 'handle', yrow2 ->> 'first_name', yrow2 ->> 'last_name', yrow2 ->> 'aka', yrow2 ->> 'roles', yrow2 ->> 'city',
                      yrow2 ->> 'avatar_path', yrow2 ->> 'business', yrow2 ->> 'email', yrow2 ->> 'phone') is null
      then ok := ok + 1; else problems := problems || ('Yan''s contact of Xan: before ' || coalesce(yrow::text, 'missing') || ' after ' || coalesce(yrow2::text, 'missing')); end if;
    end if;

    -- 3. every row that was only Xan's is gone (each "delete" rule, read from the list), and so are his team places
    --    and his typed-in contacts that no one else's record needs
    miss := null;
    for r in select tbl, col from private.former_member_rules where action = 'delete' loop
      if to_regclass(r.tbl) is not null then
        execute format('select count(*) from %s where %I = $1', r.tbl, r.col) into n using x;
        if n > 0 then miss := coalesce(miss || ', ', '') || r.tbl || '.' || r.col; end if;
      end if;
    end loop;
    if exists (select 1 from public.business_members where profile_id = x) then miss := coalesce(miss || ', ', '') || 'business_members'; end if;
    if exists (select 1 from public.offline_contacts where id = oc_x) then miss := coalesce(miss || ', ', '') || 'offline_contacts'; end if;
    if exists (select 1 from public.list_members where list_id = lst_x) then miss := coalesce(miss || ', ', '') || 'the members of his list'; end if;
    if miss is null then ok := ok + 1; else problems := problems || ('rows of Xan''s own left: ' || miss); end if;

    -- 3a. the plan he was given is gone; the one he set for Yan is as it was, still saying he set it (new-look 81)
    if to_regclass('private.member_other_cities') is null then skipped := skipped || 'other cities (no new-look 104 part 4 here)'::text;
    else
      execute 'select (select count(*) from private.member_other_cities where profile_id = $2) = 1 and (select count(*) from private.member_city_adds where profile_id = $2) = 1
          and not exists (select 1 from private.member_other_cities where profile_id = $1) and not exists (select 1 from private.member_city_adds where profile_id = $1)
          and (select count(*) from public.cities where name like ''Zzfm Harbor _'') = 2' into has using x, y;
      if has then ok := ok + 1; else problems := problems || 'other cities: Xan''s stayed, or Yan''s or the shared list''s went'::text; end if;
    end if;
    if to_regclass('private.member_plans') is null then skipped := skipped || 'plans (no new-look 81 here)'::text;
    else
      execute 'select not exists (select 1 from private.member_plans where profile_id = $1)
                 and (select count(*) from private.member_plans where profile_id = $2 and set_by = $1 and plan_key = ''tier2'' and how = ''comp'') = 1' into has using x, y;
      if has then ok := ok + 1; else problems := problems || 'plans: his own is still there, or the one he set for Yan changed or went'::text; end if;
    end if;

    -- 3b. what other people's records point at is kept, emptied: his work email (Zed's connection through that face),
    --     his list (invites, board places and business contacts made through it), the guest on his event's list
    --     (name and email only), his sender address (promos and claims)
    if exists (select 1 from public.work_emails where id = we_x and email !~* 'zzfm|zqx' and title is null)
       and exists (select 1 from public.lists where id = lst_x and name !~* 'zqx')
       and exists (select 1 from public.offline_contacts where id = oc_g and name = 'Gina Guest' and email = 'gina.zzfm@example.test'
                   and company is null and roles is null and notes is null and links = '[]'::jsonb)
       and exists (select 1 from public.wire_senders where id = snd_x and address !~* 'zqx' and display_name is null)
    then ok := ok + 1; else problems := problems || 'a row others point at went, or still holds his details (work email, list, guest, sender)'::text; end if;

    -- 3c. his team places ended the recorded way, and the open invite to him closed
    if exists (select 1 from public.team_places_ended where business_id = biz_x and profile_id = x and how = 'left')
       and (select answer from public.team_invites where id = ti_x) = 'expired'
       and not exists (select 1 from public.team_invites where profile_id = x and answer is null)
    then ok := ok + 1; else problems := problems || 'team places not recorded as ended, or an invite to him still open'::text; end if;

    -- 3d. mentions of him in other people's posts and replies, and in a business's inbox, say "a former member"
    --     (the marker @[~]); nothing else in their text changes
    if (select body from public.board_posts where id = post_y) = 'Ask @[~](m:' || x || ') and @[Zed](m:' || z || ') about **it**'
       and (select body from public.board_replies where id = rep_z) = 'Thanks @[~](m:' || x || ')!'
       and (select excerpt from public.business_inbox where id = ii_m) = 'Ask @~ and @Zed about it'
    then ok := ok + 1; else problems := problems || ('mentions of him: ' || coalesce((select body from public.board_posts where id = post_y), '?') || ' / '
         || coalesce((select excerpt from public.business_inbox where id = ii_m), '?')); end if;

    -- 3e. mail that came in from his sender address, and the claim on it in Yan's business's inbox, no longer show it
    if not exists (select 1 from public.wire_inbound where sender_id = snd_x and (from_address ~* 'zqx' or from_name ~* 'zqx'))
       and (select excerpt from public.business_inbox where id = ii_c) !~* 'zqx'
    then ok := ok + 1; else problems := problems || 'his sender address is still on incoming mail or the claim'::text; end if;

    -- 3f. requests still waiting ended the way the app ends them (his: withdrawn; to him: declined); the request rows
    --     stay, the pending connections go, and neither Wil nor Vic can make a connection with the former member now
    if (select outcome from public.connection_requests where connection_id = cr_xw) = 'withdrawn'
       and (select outcome from public.connection_requests where connection_id = cr_vx) = 'declined'
       and (select count(*) from public.connection_requests where connection_id in (cr_xw, cr_vx) and outcome_at is not null) = 2
       and not exists (select 1 from public.connections where status = 'pending' and x in (requester, addressee))
    then ok := ok + 1; else problems := problems || 'requests waiting on the former member weren''t ended, or their rows went'::text; end if;
    miss := null;
    perform set_config('request.jwt.claims', cl_w, true); set local role authenticated;
    begin
      update public.connections set status = 'accepted', accepted_at = now() where requester = x and addressee = w;
      get diagnostics n = row_count;
      if n > 0 then miss := 'Wil accepted Xan''s old request'; end if;
    exception when others then null; end;
    begin
      perform public.connect_request(x);
      miss := coalesce(miss || ', ', '') || 'Wil asked the former member';
    exception when others then null; end;
    reset role;
    perform set_config('request.jwt.claims', cl_v, true); set local role authenticated;
    begin
      perform public.connect_request(x);
      miss := coalesce(miss || ', ', '') || 'Vic asked the former member again';
    exception when others then null; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if miss is null and not exists (select 1 from public.connections where x in (requester, addressee) and (w in (requester, addressee) or vic in (requester, addressee)))
       and (select count(*) from public.connection_requests where connection_id in (cr_xw, cr_vx)) = 2
    then ok := ok + 1; else problems := problems || ('after the delete: ' || coalesce(miss, 'a connection with the former member was made')); end if;

    -- 3g. on mail that is his, the structured fields that name him go: the address and name it came from are empty (on
    --     mail from his own sender, that sender's emptied former-…@former.invalid address, which is no one's), and
    --     on mail forwarded by him or from an address of his (forwarded_by is set only for an address the parser knew),
    --     forward has no note but keeps its other keys. On mail someone else forwarded from his sender, the note is
    --     that person's words and stays (Tim, 12 Dec: structured fields that are his
    --     go, text others wrote is not edited). The email's own text, subject and parsed copy, is byte for byte what it
    --     was, even where it names him. The venue's own address stays.
    if not exists (select 1 from public.wire_inbound where id in (select fr4.id from fm_rows fr4)
                     and ((from_address is not null and from_address is distinct from (select s.address from public.wire_senders s
                            where s.id = sender_id and s.profile_id = x and s.address like 'former-%@former.invalid'))
                          or from_name is not null or (id in (select fr5.id from fm_rows fr5 where fr5.own) and forward ? 'note')))
       and not exists (select 1 from fm_mail m join public.wire_inbound wi on wi.id = m.id
                       where wi.subject is distinct from m.subject or wi.parsed::text is distinct from m.parsed_text
                          or wi.forward is distinct from case when m.id in (select fr6.id from fm_rows fr6 where fr6.own) then m.forward - 'note' else m.forward end)
       and exists (select 1 from fm_mail m join fm_rows fr7 on fr7.id = m.id join public.wire_inbound wi on wi.id = m.id
                   where fr7.own and m.forward ->> 'note' = 'From Zqxfirst at work' and not wi.forward ? 'note')
       and (select count(*) from fm_mail m join public.wire_inbound wi on wi.id = m.id) = (select count(*) from fm_rows)
       and (select count(*) from fm_mail where subject ~ 'Zqxfirst' or parsed_text ~ 'Zqxfirst') >= 1
       and exists (select 1 from public.wire_inbound where sender_id = snd_x and forwarded_by = y and forward ->> 'note' = 'Yan''s own words')
       and (select count(*) from public.wire_inbound where sender_id = snd_v and forward ->> 'from_address' = 'zzfm-venue@example.test') = 2
       and exists (select 1 from public.wire_senders where id = snd_v and address = 'zzfm-venue@example.test')
    then ok := ok + 1; else problems := problems || 'forwarded mail: his address, name or note left, the email''s own text changed, or the venue''s went'::text; end if;
    -- 3h. the case that once broke a deletion: a member with aka "Rue" whose forwarded mail has a parsed copy with
    --     booleans, a number, a blocks array and type keys. The deletion goes through; parsed and subject are unchanged.
    typ := pg_temp.test_member('zzfm.typ', 'Type', 'Zqtlast');
    update public.profiles set aka = 'Rue' where id = typ;
    insert into public.wire_inbound (resend_id, from_address, from_name, forwarded_by, subject, forward, parsed)
    values ('zzfm-' || substr(md5(random()::text), 1, 12), 'zzfm.typ@example.test', 'Type Zqtlast', typ, 'Type Zqtlast shares a venue night',
      '{"from_address": "zzfm-venue2@example.test", "from_name": "Zzfm Venue", "subject": "Rue night", "note": "Type here, Rue"}',
      '{"title": "Type Zqtlast presents", "ok": true, "n": 3, "blocks": [{"type": "p", "bold": false, "runs": [{"text": "Rue de Rivoli, Typewriter night. Contact ZZFM.typ@example.test or Type  Zqtlast."}]}, {"type": "heading", "runs": [{"text": "Locks and Rue"}]}], "look": {"type": "dark", "rue": true}}')
    returning id into wid_t;
    begin
      perform public.prepare_account_delete(typ);
      delete from auth.users where id = typ;
      if exists (select 1 from public.profiles where id = typ and deleted_at is not null)
         and exists (select 1 from public.wire_inbound where id = wid_t and from_address is null and from_name is null
                       and subject = 'Type Zqtlast shares a venue night'
                       and forward = '{"from_address": "zzfm-venue2@example.test", "from_name": "Zzfm Venue", "subject": "Rue night"}'::jsonb
                       and parsed::text = '{"title": "Type Zqtlast presents", "ok": true, "n": 3, "blocks": [{"type": "p", "bold": false, "runs": [{"text": "Rue de Rivoli, Typewriter night. Contact ZZFM.typ@example.test or Type  Zqtlast."}]}, {"type": "heading", "runs": [{"text": "Locks and Rue"}]}], "look": {"type": "dark", "rue": true}}'::jsonb::text)
      then ok := ok + 1; else problems := problems || ('a member with aka Rue: her forwarded mail changed wrongly: ' || coalesce((select format('subject=%L forward=%s parsed=%s', subject, forward, parsed) from public.wire_inbound where id = wid_t), 'row gone'));
      end if;
    exception when others then problems := problems || ('deleting a member with aka Rue failed: ' || sqlerrm); end;

    -- 3i. events (ticket 14): he keeps no rights (no organizer place, no team place) and can't be handed an event; the
    --     organizer he added stays, still saying he added them
    insert into public.events (host_id, business_id, title, starts_at, visibility)
    values (y, biz_y, 'Zzfm Yan business night', now() + interval '5 days', 'members') returning id into ev_b;
    perform set_config('request.jwt.claims', cl_y, true); set local role authenticated;
    begin
      pred := (select public.event_hand_on(ev_b, x) ->> 'status');
    exception when others then pred := 'error: ' || sqlerrm; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if pred = 'not_admin' and (select host_id from public.events where id = ev_b) = y
       and not exists (select 1 from public.event_organizers where profile_id = x)
       and not exists (select 1 from public.business_members where profile_id = x)
       and exists (select 1 from public.event_organizers where event_id = ev_y and profile_id = z and added_by = x)
    then ok := ok + 1; else problems := problems || ('events: the former member kept a right or was handed an event, or his record as adder went: ' || coalesce(pred, 'null')); end if;

    -- 4. nothing personal of Xan's is left in any row that still points at him: every foreign key to profiles,
    --    walked from the catalogue, each row read whole (every text, json and array column), plus the search index (his
    --    own entries; Yan's note about him is Yan's, ticket 29). The subject and parsed copy of forwarded mail are the
    --    email's own text, left as it was (Tim, 12 Dec; 3g)
    pat := '(zqx|' || hdl || '|zzfm\.xan@)';
    leak := null;
    for r in select k.conrelid::regclass::text tbl, a.attname col from pg_constraint k
             join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
             where k.contype = 'f' and k.confrelid = 'public.profiles'::regclass
             union select 'public.profiles', 'id' loop
      execute format('select string_agg((to_jsonb(t) - %L::text[])::text, '' '') from %s t where %I = $1',
                     -- by the table itself, not its printed name (regclass prints it without "public." on this search path)
                     -- and the name someone else knew him by, which is theirs to keep (ticket 29; checked in 2c)
                     case when to_regclass(r.tbl) = 'public.wire_inbound'::regclass then '{subject,parsed}'
                          when to_regclass(r.tbl) = to_regclass('public.former_contacts') and r.col = 'member' then '{name}' else '{}' end, r.tbl, r.col) into miss using x;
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
                    'card_token', 'locale', 'backoffice', 'searchable', 'card_photo', 'auto_accept', 'pass_on',
                    'find_level', 'find_by_handle', 'find_by_email')   -- who can find you (ticket 32): nothing personal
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
    -- 11b. his access token, still unexpired, is no longer a member's: the read rules see a stranger, and he can't
    --      bring his row back into view
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    begin
      if not private.is_member() and not exists (select 1 from public.profiles where id = y)
         and not exists (select 1 from public.former_members(array[x]) i)
      then ok := ok + 1; else problems := problems || 'a deleted member''s token still reads as a member'::text; end if;
    exception when others then problems := problems || ('reading with his token: ' || sqlerrm); end;
    begin
      perform public.set_account_deleting(false);
      if exists (select 1 from public.profiles where id = x and deleting_at is null) then
        problems := problems || 'his token brought the former member back into view'::text;
      else ok := ok + 1; end if;
    exception when insufficient_privilege then ok := ok + 1;
              when others then problems := problems || ('set_account_deleting with his token: ' || sqlerrm); end;
    -- 11c. and it can change nothing through the API: every API request first runs the gate PostgREST is set to call
    --      (db_pre_request on authenticator), here followed by each write his token could make before: his private
    --      details, a note, a follow, an RSVP, a request (connect_request), a security-definer function
    --      (set_account_deleting) and a plain table write (saved_contacts). Each is refused, and none is written.
    miss := null;
    foreach q in array array[
      'insert into public.profile_private (id, work_email) values ($1, ''zzfm.back@example.test'')',
      'insert into public.contact_notes (owner, contact, note) values ($1, $2, ''back'')',
      'insert into public.person_follows (follower, followed) values ($1, $2)',
      'insert into public.rsvps (event_id, profile_id, status, visibility) values ($3, $1, ''going'', ''public'')',
      'select public.connect_request($4)',
      'select public.set_account_deleting(true)',
      'insert into public.saved_contacts (owner, member, source) values ($1, $2, ''contacts'')'] loop
      begin
        perform public.api_request_gate();
        execute q using x, y, ev_x, w;
        miss := coalesce(miss || '; ', '') || q;
      exception when insufficient_privilege then null;
                when others then miss := coalesce(miss || '; ', '') || q || ' (' || sqlerrm || ')'; end;
    end loop;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if miss is null and coalesce((select rolconfig from pg_roles where rolname = 'authenticator'), '{}') @> array['pgrst.db_pre_request=public.api_request_gate']
       and not exists (select 1 from public.profile_private where id = x) and not exists (select 1 from public.contact_notes where owner = x)
       and not exists (select 1 from public.person_follows where follower = x) and not exists (select 1 from public.rsvps where event_id = ev_x and profile_id = x)
       and not exists (select 1 from public.saved_contacts where owner = x)
       and not exists (select 1 from public.connections where requester = x and addressee = w)
    then ok := ok + 1; else problems := problems || ('his token could still write: ' || coalesce(miss, 'the gate isn''t set on authenticator, or a row was written')); end if;
    -- 11d. the gate lets everyone else through: a stranger opens a card and an event and joins; Yan reads and writes
    miss := null;
    code_y := (select code from public.cards where id = card_y);
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    begin
      perform public.api_request_gate();
      if (select public.public_event(ev_y)) is null then miss := 'public_event'; end if;
      perform public.open_card(null::text, code_y, null::uuid, null::text);
      perform public.api_request_gate();
      insert into public.signups (first_name, last_name, email, city, host_interest, share_interest, topics, consent, consent_text, first_landing, utm, language)
      values ('Zed', 'Joiner', 'zzfm.joiner@example.test', 'Lima', 'no', 'busy', '{}', true, 'zzfm consent', '/join.html', '{}', 'en');
    exception when others then miss := coalesce(miss || '; ', '') || 'stranger: ' || sqlerrm; end;
    reset role;
    perform set_config('request.jwt.claims', cl_y, true); set local role authenticated;
    begin
      perform public.api_request_gate();
      if not exists (select 1 from public.profiles where id = z) then miss := coalesce(miss || '; ', '') || 'Yan can''t read Zed'; end if;
      perform public.api_request_gate();
      insert into public.contact_notes (owner, contact, note) values (y, z, 'zzfm') on conflict (owner, contact) do update set note = excluded.note;
    exception when others then miss := coalesce(miss || '; ', '') || 'Yan: ' || sqlerrm; end;
    reset role;
    if miss is null then ok := ok + 1; else problems := problems || ('the gate stopped someone it shouldn''t: ' || miss); end if;
    perform set_config('request.jwt.claims', '{}', true);
    -- 11e. every role PostgREST can switch to (the members of authenticator) can run the gate, or every request in
    --      that role (the service role's: account-delete, emails, wire-process) would fail; and link_health() watches it
    select string_agg(r2.rolname, ', ') into miss from pg_auth_members m
      join pg_roles r2 on r2.oid = m.roleid join pg_roles a on a.oid = m.member
    where a.rolname = 'authenticator' and not has_function_privilege(r2.oid, 'public.api_request_gate()', 'execute');
    if miss is null and exists (select 1 from pg_auth_members m join pg_roles r2 on r2.oid = m.roleid join pg_roles a on a.oid = m.member
                                where a.rolname = 'authenticator' and r2.rolname = 'service_role')
       and position('pre-request function' in pg_get_functiondef('public.link_health()'::regprocedure)) > 0
    then ok := ok + 1; else problems := problems || ('roles PostgREST switches to that can''t run the gate, or link_health doesn''t watch it: ' || coalesce(miss, 'service_role isn''t one, or link_health has no pre-request check')); end if;
    -- 11f. the gate fails open: it refuses only a signed-in former member. The service role, empty claims, no claims,
    --      a sub that isn't a uuid and a uuid with no profile all pass
    miss := null;
    foreach q in array array['{"role":"service_role"}', '', '{}', '{"sub":"not-a-uuid","role":"authenticated"}', '{"sub":"","role":"authenticated"}',
                             json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, 'not json'] loop
      perform set_config('request.jwt.claims', q, true);
      begin
        if q like '%service_role%' then set local role service_role; else set local role authenticated; end if;
        perform public.api_request_gate();
      exception when others then miss := coalesce(miss || '; ', '') || quote_literal(q) || ' (' || sqlerrm || ')'; end;
      reset role;
    end loop;
    perform set_config('request.jwt.claims', '{}', true);
    if miss is null then ok := ok + 1; else problems := problems || ('the gate refused a request it should let through: ' || miss); end if;

    -- 12. a former member can't be brought back or written into, in any column, by anyone but make_former_member
    begin
      update public.profiles set first_name = 'Back' where id = x;
      problems := problems || 'the former member could be given a name again'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      update public.profiles set deleted_at = null where id = x;
      problems := problems || 'the former member could be made a member again'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    miss := null;
    foreach pred in array array['handle = ''zzfm_taken_back''', 'searchable = true', 'pass_on = true', 'auto_accept = true', 'deleting_at = null'] loop
      begin
        execute format('update public.profiles set %s where id = $1', pred) using x;
        miss := coalesce(miss || ', ', '') || pred;
      exception when insufficient_privilege then null;
                when others then miss := coalesce(miss || ', ', '') || pred || ' (' || sqlerrm || ')'; end;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('the former member''s row could be changed: ' || miss); end if;
    -- 12b. nor can a living member's row be made into one, except by a deletion
    begin
      update public.profiles set deleted_at = now() where id = z;
      problems := problems || 'a member could be marked deleted directly'::text;
    exception when insufficient_privilege then ok := ok + 1; end;

    -- 13. the daily job never picks a former member up again (he asked 40 days ago); a hidden member is still picked up
    update public.profiles set deleting_at = now() - interval '40 days' where id = w;
    if not exists (select 1 from public.accounts_due_for_delete() i where i = x) and exists (select 1 from public.accounts_due_for_delete() i where i = w)
    then ok := ok + 1; else problems := problems || 'accounts_due_for_delete picks up a former member, or not a hidden one'::text; end if;
    update public.profiles set deleting_at = null where id = w;

    -- 14. the same person joins again: a new sign-in and a new member, never their former member. Their address's
    --     consent history (not the former member's) is linked to the new profile, newest answer winning. The old
    --     handle is retired: no one gets it again, the person themselves included, and nothing starting gone_ either.
    f := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', f, 'authenticated', 'authenticated', 'zzfm.xan@example.test', now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now());
    begin
      insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable) values (f, hdl, 'Xan', 'Again', 'Lima', 'Tester', 'en', false);
      problems := problems || 'the old handle could be taken again by the person who left'::text;
    exception when unique_violation then ok := ok + 1; end;
    begin
      update public.profiles set handle = upper(hdl) where id = y;
      problems := problems || 'the old handle could be taken by someone else'::text;
    exception when unique_violation then ok := ok + 1; end;
    begin
      update public.profiles set handle = 'gone_0123456789abcdef0123' where id = y;
      problems := problems || 'a member could take a gone_ handle'::text;
    exception when unique_violation then ok := ok + 1; end;
    if exists (select 1 from private.retired_handles where hash = encode(sha256(convert_to(lower(hdl), 'UTF8')), 'hex'))
       and not exists (select 1 from private.retired_handles where hash ~* 'zzfm|zqx')
       and not has_table_privilege('authenticated', 'private.retired_handles', 'SELECT')
    then ok := ok + 1; else problems := problems || 'the old handle isn''t kept as a hash, or the list can be read'::text; end if;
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

  -- 22. the shape: created_by may be empty, the consent link is cleared rather than cascaded, the profile no longer
  --     hangs off the sign-in, and the retired handles are closed to everyone
  if (select is_nullable from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'created_by') = 'YES'
     and (select confdeltype from pg_constraint where conname = 'email_consents_profile_id_fkey' and conrelid = 'public.email_consents'::regclass) = 'n'
     and not exists (select 1 from pg_constraint where conname = 'profiles_id_fkey' and conrelid = 'public.profiles'::regclass)
     and exists (select 1 from pg_trigger where tgrelid = 'auth.users'::regclass and tgname = 'auth_user_deleting' and tgenabled <> 'D')
     and not exists (select 1 from information_schema.role_table_grants where table_schema = 'private' and table_name = 'retired_handles' and grantee in ('anon', 'authenticated'))
  then ok := ok + 1; else problems := problems || 'the shape: created_by, the consent foreign key, profiles_id_fkey, the auth trigger or retired_handles grants'::text; end if;
