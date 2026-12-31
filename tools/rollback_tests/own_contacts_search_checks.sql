-- Checks for the own_contacts_search migration (new-look 111 part 1b): the caller's own contacts come up by anything on their card.
-- The cast. Val searches. Cam is connected to Val. Sal is listed and in Val's contacts, not connected. Lis is listed and nothing to
-- Val. Hid is in Val's contacts and not seen in full. Off is a contact Val typed in. Oda is another member, connected to Cam.
-- Mar has a business with a list; Val is on its team. Cam, Sal and Lis have the same fields filled in, each with their own words.
-- One search is written as: s= who search_v2 finds under people, c= who Contacts finds, by first name. A count that isn't the
-- number of rows, in either, is added to it.
--   1. each field of a connection finds them, in both reads, for Val only
--   2. what Val wrote, about each kind of contact
--   3. a typed-in contact
--   4. a list's name brings up everyone on it: rows, total, counts and choices
--   5. phone numbers
--   6. several words
--   7. someone who isn't a connection: none of their fields, and an answer that is the same with the field and without it
--   8. on hold, blocked either way, leaving, gone, no longer connected; a private event: the same
--   9. found_by, the field's name
--  10. what comes back holds no address and no number it didn't; who may call what
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: val uuid; cam uuid; sal uuid; lis uuid; hid uuid; oda uuid; mar uuid; off_ uuid; biz uuid; biz2 uuid; l1 uuid; l2 uuid; l3 uuid; ev uuid; evh uuid; lg uuid; cv uuid; r record; got text; want text; a text; b text; j jsonb; k jsonb; x text; n int;

  perform set_config('request.jwt.claims', '{}', true);
  -- one read as one member; an error is an answer too
  create or replace function pg_temp.oc_call(p_me uuid, p_sql text) returns jsonb language plpgsql as $f$ declare o jsonb; begin
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_me, 'role', 'authenticated')::text, true); set local role authenticated;
      execute 'select ' || p_sql into o;
    exception when others then o := jsonb_build_object('error', sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    return o;
  end $f$;
  -- both reads, whole
  create or replace function pg_temp.oc_both(p_me uuid, p_q text) returns jsonb language sql as $f$
    select jsonb_build_object('all', pg_temp.oc_call(p_me, format('public.search_v2(%L)', p_q)), 'people', pg_temp.oc_call(p_me, format('public.search_v2(%L, ''people'', ''{}'', ''name'', 0, 50)', p_q)),
      'contacts', pg_temp.oc_call(p_me, format('public.my_contacts_table(p_q => %L, p_filters => ''{"choices": true}'')', p_q))) $f$;
  -- who is found, and whether every count says so
  create or replace function pg_temp.oc(p_me uuid, p_q text) returns text language plpgsql as $f$
  declare j jsonb := pg_temp.oc_both(p_me, p_q); s text; c text; ns int; nc int;
  begin
    if j -> 'all' ? 'error' or j -> 'people' ? 'error' or j -> 'contacts' ? 'error' then return left(concat_ws(' ', 'error', j -> 'all' ->> 'error', j -> 'people' ->> 'error', j -> 'contacts' ->> 'error'), 200); end if;
    select coalesce(string_agg(lower(split_part(v ->> 'title', ' ', 1)), ' ' order by lower(v ->> 'title')), ''), count(*) into s, ns from jsonb_array_elements(j -> 'people' -> 'results' -> 'people') v;
    select coalesce(string_agg(lower(split_part(v ->> 'name', ' ', 1)), ' ' order by lower(v ->> 'name')), ''), count(*) into c, nc from jsonb_array_elements(j -> 'contacts' -> 'rows') v;
    return concat_ws(' ', 's=' || s, 'c=' || c,
      case when array[j -> 'people' ->> 'total', j -> 'people' -> 'counts' ->> 'people', j -> 'people' -> 'found' ->> 'people', j -> 'all' -> 'counts' ->> 'people', j -> 'all' -> 'found' ->> 'people'] <> array_fill(ns::text, array[5]) then 'search counts differ' end,
      case when array[j -> 'contacts' ->> 'total', j -> 'contacts' -> 'counts' ->> 'all', j -> 'contacts' -> 'choices' ->> 'all'] <> array_fill(nc::text, array[3]) then 'contacts counts differ' end);
  end $f$;
  -- the same after something the owner of the database does, undone again
  create or replace function pg_temp.oc_after(p_act text, p_me uuid, p_q text, p_whole boolean default false) returns text language plpgsql as $f$ declare o text; begin
    begin
      execute p_act; reset role; perform set_config('request.jwt.claims', '{}', true);
      o := case when p_whole then pg_temp.oc_both(p_me, p_q)::text else pg_temp.oc(p_me, p_q) end;
      raise exception 'oc_undo';
    exception when others then if sqlerrm <> 'oc_undo' then o := 'the act: ' || sqlerrm; end if; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    return o;
  end $f$;
  create or replace function pg_temp.oc_as(p_me uuid, p_sql text) returns text language sql as $f$
    select format('do $do$ begin perform set_config(''request.jwt.claims'', %L, true); set local role authenticated; perform %s; reset role; end $do$', json_build_object('sub', p_me, 'role', 'authenticated'), p_sql) $f$;

  val := pg_temp.test_member('zzoc.val', 'Occaller'); oda := pg_temp.test_member('zzoc.oda', 'Ocoda');
  cam := pg_temp.test_member('zzoccam.signin', 'Occam'); sal := pg_temp.test_member('zzocsal.signin', 'Ocsal', p_searchable => true);
  lis := pg_temp.test_member('zzoclis.signin', 'Oclis', p_searchable => true); hid := pg_temp.test_member('zzochid.signin', 'Ochid');
  mar := pg_temp.test_member('zzoc.mar', 'Ocmar', p_business => 'Zzocmar Cellar');
  select business_id into biz from public.business_members where profile_id = mar;
  insert into public.business_members (business_id, profile_id, role) values (biz, val, 'team');
  for r in select * from (values (cam, 'cam', '0123'), (sal, 'sal', '0456'), (lis, 'lis', '0789'), (hid, 'hid', '0999')) v(id, w, num) loop
    update public.profiles set roles = 'Zz' || r.w || 'role', company = 'Zz' || r.w || 'company', city = 'Zz' || r.w || 'ville', aka = 'Zz' || r.w || 'aka', linkedin = 'https://www.linkedin.com/in/zz' || r.w || 'linked' where id = r.id;
    insert into public.profile_private (id) values (r.id) on conflict do nothing;
    update public.profile_private set channels = jsonb_build_object('whatsapp', '+64 21 555 ' || r.num, 'instagram', 'zz' || r.w || 'insta', 'telegram', '@zz' || r.w || 'tele', 'signal', 'zz' || r.w || 'sig.42') where id = r.id;
    insert into public.businesses (name, handle, created_by) values ('Zz' || r.w || 'firm Works', 'zz' || r.w || 'firm' || substr(md5(random()::text), 1, 6), mar) returning id into biz2;
    insert into public.work_emails (profile_id, email, title, business_id) values (r.id, 'zz' || r.w || '.work@label.test', 'Zz' || r.w || 'title', biz2);
    insert into public.work_emails (profile_id, email, business_typed) values (r.id, 'zz' || r.w || '.two@label.test', 'Zz' || r.w || 'typed');
    insert into public.businesses (name, handle, created_by) values ('Zz' || r.w || 'team Works', 'zz' || r.w || 'team' || substr(md5(random()::text), 1, 6), mar) returning id into biz2;
    insert into public.business_members (business_id, profile_id, role, title) values (biz2, r.id, 'team', 'Zz' || r.w || 'post');
    insert into private.member_other_roles (profile_id, words, place) values (r.id, 'Zz' || r.w || 'other', 1);
  end loop;
  insert into private.member_other_roles (profile_id, role_id, place) select cam, i.id, 2 from public.industry_roles i where i.name_ja = '音楽プロデューサー';
  insert into public.connections (requester, addressee, status, source, accepted_at) values (val, cam, 'accepted', 'app', now()), (cam, oda, 'accepted', 'app', now());
  insert into public.saved_contacts (owner, member, source) values (val, sal, 'member_page'), (val, hid, 'member_page');
  insert into public.offline_contacts (owner, name, company, roles, email, notes, ext_id, links)
    values (val, 'Ocoff Zzmember', 'Zzoffcompany', 'Zzoffrole', 'zzoff@label.test', 'Zzoffoldnote', 'ZZOFF-7', '[{"label": "Zzofflabel", "url": "https://zzoffsite.test/a"}]') returning id into off_;
  -- what Val wrote about each
  insert into public.events (host_id, title, starts_at, visibility, translations) values (mar, 'Zzocnight', now() - interval '3 days', 'members', '{"es-419": {"title": "Zzocnoche"}}') returning id into ev;
  insert into public.events (host_id, business_id, title, starts_at, visibility, email_guests) values (mar, biz2, 'Zzocprivate', now() - interval '3 days', 'members', false) returning id into evh;
  insert into public.my_log_events (owner, name, happened_on) values (val, 'Zzocsupper', current_date - 5) returning id into lg;
  insert into public.lists (owner, name, created_by) values (val, 'Zzoclist', val) returning id into l1;
  insert into public.lists (business_id, name, created_by) values (biz, 'Zzocbizlist', mar) returning id into l2;
  insert into public.lists (owner, name, created_by) values (oda, 'Zzocodalist', oda) returning id into l3;
  insert into public.list_members (list_id, profile_id, added_by) values (l1, cam, val), (l1, sal, val), (l1, hid, val), (l2, cam, mar), (l2, sal, mar), (l2, lis, mar), (l3, cam, oda);
  insert into public.list_members (list_id, offline_id, added_by) values (l1, off_, val);
  for r in select * from (values (cam, 'cam', 'member'), (sal, 'sal', 'member'), (hid, 'hid', 'member'), (off_, 'off', 'offline')) v(id, w, kind) loop
    insert into public.conversations (owner, body, happened_on) values (val, 'Zz' || r.w || 'dated', current_date) returning id into cv;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, val, r.kind, r.id);
    if r.kind = 'member' then
      insert into public.contact_notes (owner, contact, how_met, note, ext_id) values (val, r.id, 'Zz' || r.w || 'howmet', 'Zz' || r.w || 'oldnote', 'ZZ' || r.w || '-9');
      insert into public.contact_tags (owner, contact, tag) values (val, r.id, 'Zz' || r.w || 'tag');
      insert into public.met_at (owner, member_id, event_id) values (val, r.id, ev), (val, r.id, evh);
      insert into public.met_at (owner, member_id, log_event_id) values (val, r.id, lg);
    else insert into public.met_at (owner, offline_id, event_id) values (val, r.id, ev), (val, r.id, evh); end if;
  end loop;
  update public.events set visibility = 'hidden' where id = evh;

  -- 1. a connection, by each field. Tim's own case is the first: the address of someone Val is connected to, typed whole
  for r in select * from (values ('the sign-in email, whole', 'zzoccam.signin@example.test'), ('part of it', 'occam.signin@exam'), ('in capitals', 'ZZOCCAM.Signin@Example.test'), ('a work email', 'zzcam.work@label.test'), ('a second work email', 'zzcam.two@'),
      ('Instagram', 'zzcaminsta'), ('Instagram with an @', '@zzcaminsta'), ('Telegram', 'zzcamtele'), ('Telegram with its @', '@zzcamtele'), ('Signal', 'zzcamsig.42'), ('a phone number', '+64215550123'),
      ('LinkedIn', 'zzcamlinked'), ('LinkedIn, the address', 'https://www.linkedin.com/in/zzcamlinked'), ('the @handle', '@' || (select handle from public.profiles where id = cam)), ('the handle', (select handle from public.profiles where id = cam)),
      ('another name', 'zzcamaka'), ('role', 'zzcamrole'), ('another role', 'zzcamother'), ('another role, in Japanese', '音楽プロデューサー zzcamrole'), ('company', 'zzcamcompany'), ('city', 'zzcamville'),
      ('a work email''s business', 'zzcamfirm'), ('one typed there', 'zzcamtyped'), ('its title', 'zzcamtitle'), ('a team', 'zzcamteam'), ('the title there', 'zzcampost')) v(label, q) loop
    got := pg_temp.oc(val, r.q);
    if got = 's=occam c=occam' then ok := ok + 1; else problems := problems || format('1 %s: %s', r.label, got); end if;
  end loop;
  -- Oda is connected to Cam as well and finds the address, and nothing Val wrote. Sal, Lis and Mar aren't, and find neither
  for r in select * from (values ('Oda, the address', oda, 'zzoccam.signin@example.test', 's=occam c=occam'), ('Oda, the number', oda, '021 555 0123', 's=occam c=occam'), ('Oda, her own list', oda, 'zzocodalist', 's=occam c=occam'), ('Val, Oda''s list', val, 'zzocodalist', 's= c='),
      ('Oda, Val''s note', oda, 'zzcamdated', 's= c='), ('Oda, Val''s Ext ID', oda, 'zzcam-9', 's= c='), ('Oda, Val''s tag', oda, 'zzcamtag', 's= c='), ('Oda, how Val met Cam', oda, 'zzcamhowmet', 's= c='), ('Oda, Val''s list', oda, 'zzoclist', 's= c='),
      ('Sal, the address', sal, 'zzoccam.signin@example.test', 's= c='), ('Mar, the address', mar, 'zzcam.work@label.test', 's= c='), ('Mar, the number', mar, '+64215550123', 's= c=')) v(label, who, q, want) loop
    got := pg_temp.oc(r.who, r.q);
    if got = r.want then ok := ok + 1; else problems := problems || format('1 %s: %s', r.label, got); end if;
  end loop;

  -- 2. what Val wrote. Hid isn't seen in full, so search never gives them; Contacts does, by Val's own words
  for r in select * from (values ('how they met', 'howmet'), ('the older note', 'oldnote'), ('a dated note', 'dated'), ('the Ext ID', '-9'), ('a tag', 'tag')) v(label, q) loop
    got := concat_ws(' | ', pg_temp.oc(val, 'zzcam' || r.q), pg_temp.oc(val, 'zzsal' || r.q), pg_temp.oc(val, 'zzhid' || r.q));
    if got = 's=occam c=occam | s=ocsal c=ocsal | s= c=ochid' then ok := ok + 1; else problems := problems || format('2 %s: %s', r.label, got); end if;
  end loop;
  for r in select * from (values ('the event they met at', 'zzocnight', 's=occam ocoff ocsal c=occam ochid ocoff ocsal'), ('its name in Spanish', 'zzocnoche', 's=occam ocoff ocsal c=occam ochid ocoff ocsal'),
      ('one from Val''s own log', 'zzocsupper', 's=occam ocsal c=occam ochid ocsal'), ('a private event Val can''t see', 'zzocprivate', 's= c=')) v(label, q, want) loop
    got := pg_temp.oc(val, r.q);
    if got = r.want then ok := ok + 1; else problems := problems || format('2 %s: %s', r.label, got); end if;
  end loop;
  got := pg_temp.oc_after(format('update public.events set visibility = ''members'' where id = %L', evh), val, 'zzocprivate');
  if got = 's=occam ocoff ocsal c=occam ochid ocoff ocsal' then ok := ok + 1; else problems := problems || format('2 the private event, once Val can see it: %s', got); end if;

  -- 3. a contact typed in
  for r in select * from (values ('name', 'ocoff'), ('email', 'zzoff@label.test'), ('part of it', 'zzoff@lab'), ('role', 'zzoffrole'), ('company', 'zzoffcompany'), ('the older note', 'zzoffoldnote'), ('a dated note', 'zzoffdated'), ('Ext ID', 'zzoff-7'),
      ('a link', 'https://zzoffsite.test/a'), ('a link''s label', 'zzofflabel')) v(label, q) loop
    got := concat_ws(' | ', pg_temp.oc(val, r.q), pg_temp.oc(oda, r.q));
    if got = 's=ocoff c=ocoff | s= c=' then ok := ok + 1; else problems := problems || format('3 %s: %s', r.label, got); end if;
  end loop;

  -- 4. a list's name. The business's list has Lis on it too, who is no contact of Val's
  j := pg_temp.oc_call(val, 'public.my_contacts_table(p_q => ''zzoclist'', p_filters => ''{"choices": true}'')');
  got := concat_ws(' ', pg_temp.oc(val, 'Zzoclist'), j ->> 'total', j -> 'counts' ->> 'all', j -> 'counts' ->> 'connected', j -> 'counts' ->> 'on_app', j -> 'counts' ->> 'not_on_app', j -> 'choices' ->> 'all',
    (select string_agg((v ->> 'count') || '/' || (v ->> 'whole'), ' ' order by o) from jsonb_array_elements(j -> 'choices' -> 'kind') with ordinality t(v, o)),
    (select (v ->> 'count') || '/' || (v ->> 'whole') from jsonb_array_elements(j -> 'choices' -> 'list') v where v ->> 'value' = l1::text));
  if got = 's=occam ocoff ocsal c=occam ochid ocoff ocsal 4 4 1 2 1 4 1/1 2/2 1/1 4/4' then ok := ok + 1; else problems := problems || format('4 a list of Val''s: %s', got); end if;
  got := pg_temp.oc(val, 'zzocbizlist');
  if got = 's=occam ocsal c=occam ocsal' then ok := ok + 1; else problems := problems || format('4 a list of the business: %s', got); end if;
  got := pg_temp.oc_after(format('delete from public.business_members where business_id = %L and profile_id = %L', biz, val), val, 'zzocbizlist');
  if got = 's= c=' then ok := ok + 1; else problems := problems || format('4 a list of the business, once Val is off its team: %s', got); end if;
  -- the picks narrow what the words find
  j := pg_temp.oc_call(val, 'public.my_contacts_table(p_q => ''zzoclist'', p_filters => ''{"kind": ["connected", "not_on_app"]}'')'); k := pg_temp.oc_call(val, 'public.search_v2(''zzoclist'', ''people'', ''{"linked": "offline"}'')');
  if j ->> 'total' = '2' and k ->> 'total' = '1' and k -> 'counts' ->> 'people' = '3' then ok := ok + 1; else problems := problems || format('4 with a pick: %s, %s', j ->> 'total', k ->> 'total'); end if;

  -- 5. phone numbers, stored as +64 21 555 0123
  for r in select * from (values ('+64 21 555 0123', 'occam'), ('+64-21-555-0123', 'occam'), ('(021) 555 0123', 'occam'), ('021 5550123', 'occam'), ('0215550123', 'occam'), ('55501 23', 'occam'), ('+64 21 5 5 50 123', 'occam'), ('0064215550123', 'occam'),
      ('+64 21 555 0124', ''), ('5550456', ''), ('0123-555-22', ''), ('021 555 0123 occam', 'occam'), ('occam 5550123 zzcamrole', 'occam'), ('ocsal 5550123', '')) v(q, want) loop
    got := pg_temp.oc(val, r.q);
    if got = format('s=%s c=%s', r.want, r.want) then ok := ok + 1; else problems := problems || format('5 %s: %s', r.q, got); end if;
  end loop;
  for r in select * from (values ('digits only', '0215550123'), ('dots', '021.555.0123'), ('full-width digits', '０２１ ５５５ ０１２３')) v(label, stored) loop
    got := pg_temp.oc_after(format('update public.profile_private set channels = %L where id = %L', jsonb_build_object('whatsapp', r.stored), cam), val, '(021) 555-0123');
    if got = 's=occam c=occam' then ok := ok + 1; else problems := problems || format('5 stored with %s: %s', r.label, got); end if;
  end loop;
  -- stored without its country's code: found by the number with it, by itself and by a part. From seven digits up only: a short one
  -- is no end of a longer one, and neither is a number that only ends alike
  for r in select * from (values ('021 555 1234', '+64 21 555 1234', 'occam'), ('021 555 1234', '021 555 1234', 'occam'), ('021 555 1234', '555 1234', 'occam'), ('+64 21 555 1234', '021 555 1234', 'occam'), ('555 1234', '+64 21 555 1234', 'occam'),
      ('551234', '+64 21 555 1234', ''), ('0551234', '+64 21 555 1234', ''), ('1234', '+64 21 555 1234', ''), ('021 555 1234', '+64 21 555 1235', ''), ('021 555 1234', '+64 22 555 1234', ''), ('09 021 555 1234', '+64 21 555 1234', ''), ('021 555 1234', '21 555 1234 99', '')) v(stored, typed, want) loop
    got := pg_temp.oc_after(format('update public.profile_private set channels = %L where id = %L', jsonb_build_object('whatsapp', r.stored, 'signal', '5'), cam), val, r.typed);
    if got = format('s=%s c=%s', r.want, r.want) then ok := ok + 1; else problems := problems || format('5 %s stored, %s typed: %s', r.stored, r.typed, got); end if;
  end loop;
  -- only a way that holds a number is read as one, and only when it is a number: a username's digits aren't
  for r in select * from (values ('{"instagram": "dj2024"}', '2024', 's=occam c=occam', 'instagram'), ('{"telegram": "a1b2c3d4e5f6"}', '123456', 's= c=', null), ('{"instagram": "a1b2c3d4e5f6"}', '123456', 's= c=', null), ('{"signal": "a1b2c3.45"}', '12345', 's= c=', null), ('{"whatsapp": "a1b2c3d4e5f6"}', '123456', 's= c=', null),
      ('{"signal": "dj.2024"}', '2024', 's=occam c=occam', 'signal'), ('{"whatsapp": "dj2024"}', '2024', 's=occam c=occam', 'link'), ('{"telegram": "+64 21 777 1234"}', '021 777 1234', 's= c=', null), ('{"signal": "+64 (21) 777-1234"}', '0217771234', 's=occam c=occam', 'phone'),
      ('{"whatsapp": "021.777.1234", "instagram": "dj217771234"}', '+64 21 777 1234', 's=occam c=occam', 'phone')) v(ways, q, want, by_) loop
    begin
      update public.profile_private set channels = r.ways::jsonb where id = cam;
      got := pg_temp.oc(val, r.q); j := pg_temp.oc_both(val, r.q);
      a := concat_ws(' ', got, j -> 'people' -> 'results' -> 'people' -> 0 ->> 'found_by', j -> 'contacts' -> 'rows' -> 0 ->> 'found_by');
      raise exception 'oc_undo';
    exception when others then if sqlerrm <> 'oc_undo' then a := sqlerrm; end if; end;
    if a = concat_ws(' ', r.want, r.by_, r.by_) then ok := ok + 1; else problems := problems || format('5 %s, "%s": %s', r.ways, r.q, a); end if;
  end loop;
  -- under three digits is no number, and the words that aren't part of one are kept
  begin
    select concat_ws(' ', coalesce(n1.num, 'none'), n1.rest, coalesce(n2.num, 'none'), n2.rest, coalesce(n3.num, 'none'), n3.rest) into got
      from private.search_number(array['%studio%', '%54%']) n1, private.search_number(array['%(021)%', '%ana%', '%555-0123%']) n2, private.search_number('{}') n3;
  exception when others then got := sqlerrm; end;
  if got = 'none {%studio%} %215550123% {%ana%} none {}' then ok := ok + 1; else problems := problems || format('5 the words read as a number: %s', got); end if;
  -- one contact's ways kept in a shape the app doesn't write
  for x in select unnest(array['[]', '"zz"', '[1]', '{"whatsapp": null}']) loop
    got := pg_temp.oc_after(format('update public.profile_private set channels = %L where id = %L', x, cam), val, 'zzcamrole');
    if got = 's=occam c=occam' then ok := ok + 1; else problems := problems || format('5 ways stored as %s: %s', x, got); end if;
  end loop;

  -- 6. several words: each in any field, and all of them
  for r in select * from (values ('zzcamlinked zzoclist zzcam.work@ zzcamdated', 's=occam c=occam'), ('occam zzcamtag 5550123', 's=occam c=occam'), ('zzcamlinked zzsaltag', 's= c='), ('zzcamlinked zznothing', 's= c='), ('zzoclist zzocbizlist', 's=occam ocsal c=occam ocsal')) v(q, want) loop
    got := pg_temp.oc(val, r.q);
    if got = r.want then ok := ok + 1; else problems := problems || format('6 %s: %s', r.q, got); end if;
  end loop;

  -- 7. not connected. Sal and Lis are listed: what a listed member is found by today still finds them; the rest finds nobody
  foreach x in array array['sal', 'lis', 'hid'] loop
    for r in select * from (values ('sign-in email', 'zzoc' || x || '.signin@example.test'), ('work email', 'zz' || x || '.work@label.test'), ('Instagram', 'zz' || x || 'insta'), ('Telegram', 'zz' || x || 'tele'), ('LinkedIn', 'zz' || x || 'linked'),
        ('another role', 'zz' || x || 'other'), ('typed business', 'zz' || x || 'typed'), ('number', '+6421555' || case x when 'sal' then '0456' when 'lis' then '0789' else '0999' end)) v(label, q) loop
      got := pg_temp.oc(val, r.q);
      if got = 's= c=' then ok := ok + 1; else problems := problems || format('7 %s, %s: %s', x, r.label, got); end if;
    end loop;
  end loop;
  -- the address Sal's own card shows is in Sal's row on Contacts, so Contacts finds it; Sal's page doesn't show it to Val
  got := pg_temp.oc_after(format('update public.profile_private set card_shows = card_shows || ''{"email": true}'' where id = %L', sal), val, 'zzocsal.signin@example.test');
  if got = 's= c=ocsal' then ok := ok + 1; else problems := problems || format('7 an address the row shows: %s', got); end if;
  -- the whole answer, near spellings and counts too, is the same with the field and without it: the words as they are, and one letter out
  n := 0;
  for r in select v.*, w.who from (values ('channels', 'zzXinsta', 'zzXinsda', 'update public.profile_private set channels = ''{}'' where id = %L'), ('work emails', 'zzX.work@label.test', 'zzX.wark', 'delete from public.work_emails where profile_id = %L'),
      ('typed business', 'zzXtyped', 'zzXtypad', 'update public.work_emails set business_typed = null where profile_id = %L'), ('LinkedIn', 'zzXlinked', 'zzXlinkad', 'update public.profiles set linkedin = null where id = %L'),
      ('other roles', 'zzXother', 'zzXothar', 'delete from private.member_other_roles where profile_id = %L')) v(label, q, q2, act), (values ('sal', sal), ('lis', lis), ('hid', hid)) w(x, who) loop
    x := case r.who when sal then 'sal' when lis then 'lis' else 'hid' end;
    foreach a in array array[replace(r.q, 'X', x), replace(r.q2, 'X', x)] loop
      -- once deleted, a work address also takes its business out of what a listed member is found by, which these words aren't
      b := pg_temp.oc_after(format(r.act, r.who), val, a, true);
      if b = pg_temp.oc_both(val, a)::text then ok := ok + 1; else problems := problems || format('7 %s, %s, "%s": the answer tells whether it is there: %s', x, r.label, a, left(b, 120)); end if;
    end loop;
  end loop;

  -- a connection's own page can hide something too: the name typed for a work email whose page is linked since
  update public.work_emails set business_typed = 'Zzcamoldname' where profile_id = cam and business_id is not null;
  foreach x in array array['zzcamoldname', 'occam zzcamoldname'] loop
    got := pg_temp.oc(val, x); j := pg_temp.oc_call(val, format('public.my_contacts_table(p_q => %L, p_filters => ''{"choices": true}'')', x));
    if got = 's= c=' and j ->> 'total' = '0' and j -> 'counts' ->> 'all' = '0' then ok := ok + 1; else problems := problems || format('7 the name typed before the page, "%s": %s %s %s', x, got, j ->> 'total', j -> 'counts'); end if;
  end loop;
  foreach x in array array['zzcamoldname', 'zzcamoldnane'] loop   -- the whole answer of both reads, near spellings too, is the one without it
    b := pg_temp.oc_after(format('update public.work_emails set business_typed = null where profile_id = %L and business_id is not null', cam), val, x, true);
    j := pg_temp.oc_both(val, x);
    if b = j::text and coalesce(j -> 'all' -> 'near', '[]')::text !~ 'oldname' then ok := ok + 1; else problems := problems || format('7 the name typed before the page, "%s": the answer tells whether it is there', x); end if;
  end loop;
  got := pg_temp.oc_after(format('update public.work_emails set business_id = null where profile_id = %L and business_id is not null', cam), val, 'zzcamoldname');
  if got = 's=occam c=occam' then ok := ok + 1; else problems := problems || format('7 the typed name while no page is linked: %s', got); end if;

  -- every name and title the page's own read gives, and no other, is what a connection's work is found by
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', val, 'role', 'authenticated')::text, true);
    select string_agg(distinct f.value ->> 1, '; ' order by f.value ->> 1) into a from private.contact_hay() y, jsonb_array_elements(y.fields) f where y.id = cam and f.value ->> 0 = 'business';
    select string_agg(distinct t.n, '; ' order by t.n) into b from (select private.search_norm(w.name) as n from public.member_work(cam) w where w.name is not null
      union select private.search_norm(z.name) from public.business_members bm join public.businesses z on z.id = bm.business_id where bm.profile_id = cam) t;
  exception when others then a := sqlerrm; end;
  perform set_config('request.jwt.claims', '{}', true);
  if a = b then ok := ok + 1; else problems := problems || format('7 the businesses searched aren''t the ones on the page: %s', a); end if;

  -- 8. Cam, no longer to be seen. First what Cam filled in, then what Val wrote
  for r in select * from (values
      ('on hold', format('insert into private.account_holds (member) values (%L)', cam), 's= c=', 's= c=occam'),
      -- a block looks to Val as Cam ending the connection does: the row stays in Contacts, with what Val wrote and nothing of Cam's
      ('Cam ended it', pg_temp.oc_as(cam, format('public.connection_remove(%L)', (select c.id from public.connections c where cam in (c.requester, c.addressee) and val in (c.requester, c.addressee)))), 's= c=', 's= c=occam'),
      ('Cam blocked Val', pg_temp.oc_as(cam, format('public.member_block(%L)', val)), 's= c=', 's= c=occam'),
      ('Val blocked Cam', pg_temp.oc_as(val, format('public.member_block(%L)', cam)), 's= c=', 's= c='),
      ('no longer connected', format('delete from public.connections where %L in (requester, addressee) and %L in (requester, addressee)', cam, val), 's= c=', 's= c='),
      ('leaving', format('update public.profiles set deleting_at = now() where id = %L', cam), 's= c=', 's= c='),
      ('gone', format('delete from auth.users where id = %L', cam), 's= c=', 's= c=occam')) v(label, act, theirs, mine) loop
    foreach x in array array['zzoccam.signin@example.test', 'zzcam.work@label.test', 'zzcaminsta', 'zzcamlinked', '021 555 0123', 'zzcamother', 'zzcamtyped', 'zzcamteam', 'zzcamrole', 'zzcamcompany', 'zzcamville'] loop
      got := pg_temp.oc_after(r.act, val, x);
      if got = r.theirs then ok := ok + 1; else problems := problems || format('8 %s, %s: %s', r.label, x, got); end if;
    end loop;
    foreach x in array array['zzcamhowmet', 'zzcam-9', 'zzcamdated'] loop
      got := pg_temp.oc_after(r.act, val, x);
      -- an account that is gone keeps the name Val knew, which these rows are by
      if got = r.mine then ok := ok + 1; else problems := problems || format('8 %s, Val''s own words, %s: %s', r.label, x, got); end if;
    end loop;
  end loop;
  -- on hold, the whole answer is the same with Cam's fields and without them, near spellings too
  foreach x in array array['zzcaminsta', 'zzcaminsda', '021 555 0123'] loop
    a := pg_temp.oc_after(format('insert into private.account_holds (member) values (%L)', cam), val, x, true);
    b := pg_temp.oc_after(format('insert into private.account_holds (member) values (%L); update public.profile_private set channels = ''{}'' where id = %L', cam, cam), val, x, true);
    if a = b and position('the act' in a) = 0 then ok := ok + 1; else problems := problems || format('8 on hold, "%s": the answer tells whether it is there', x); end if;
  end loop;

  -- 9. found_by, in each read: the field of the first word that isn't in the name, and null when the name has them all
  for r in select * from (values (val, 'zzoccam.signin@example.test', 'email'), (val, 'zzcam.work@label', 'email'), (val, '021 555 0123', 'phone'), (val, 'occam 5550123', 'phone'), (val, 'zzcaminsta', 'instagram'), (val, 'zzcamtele', 'telegram'), (val, 'zzcamsig', 'signal'),
      (val, 'zzcamlinked', 'linkedin'), (val, '@' || (select handle from public.profiles where id = cam), 'handle'), (val, 'zzcamaka', 'aka'), (val, 'zzcamrole', 'role'), (val, 'zzcamother', 'role'), (val, 'zzcamtitle', 'role'), (val, 'zzcampost', 'role'),
      (val, 'zzcamcompany', 'business'), (val, 'zzcamfirm', 'business'), (val, 'zzcamtyped', 'business'), (val, 'zzcamteam', 'business'), (val, 'zzcamville', 'city'), (val, 'zzcam-9', 'ext_id'), (val, 'zzcamtag', 'tag'), (val, 'zzcamhowmet', 'met'), (val, 'zzcamoldnote', 'note'), (val, 'zzcamdated', 'note'),
      (val, 'occam', null), (val, 'zzmember occam', null), (val, 'occam zzcamtag zzcamville', 'tag'), (val, 'occam zzoclist', 'list'), (val, 'occam zzocnight', 'met'), (val, 'occam zzocbizlist', 'list'), (val, 'ocsal zzsalcompany', 'business'), (val, 'zzsaltag', 'tag'),
      (val, 'ocoff', null), (val, 'zzoff@label', 'email'), (val, 'zzoffsite', 'link'), (val, 'zzoffrole', 'role'), (val, 'zzoffcompany', 'business'), (val, 'zzoffoldnote', 'note'), (val, 'zzoff-7', 'ext_id'), (val, 'ocoff zzoclist', 'list')) v(who, q, want) loop
    j := pg_temp.oc_both(r.who, r.q); j := jsonb_build_array(j -> 'people' -> 'results' -> 'people' -> 0, j -> 'contacts' -> 'rows' -> 0, j -> 'all' -> 'results' -> 'people' -> 0);
    if (select count(*) = 3 and bool_and(v ? 'found_by' and v ->> 'found_by' is not distinct from r.want) from jsonb_array_elements(j) v where jsonb_typeof(v) = 'object') then ok := ok + 1;
    else problems := problems || format('9 "%s": %s', r.q, (select string_agg(coalesce(v ->> 'found_by', 'null'), ', ') from jsonb_array_elements(j) v)); end if;
  end loop;
  -- a listed member nothing to Val, by what search found them by already; and with nothing typed, null for everyone
  for r in select * from (values ('zzlisrole', 'role'), ('zzliscompany', 'business'), ('zzlisville', 'city'), ('zzlisteam', 'business'), ('zzlistitle', 'role'), ('oclis', null)) v(q, want) loop
    j := pg_temp.oc_call(val, format('public.search_v2(%L, ''people'') -> ''results'' -> ''people''', r.q));
    -- her name is also in the name of Val's list, so everyone on that comes up with her
    if r.want is null then j := (select jsonb_agg(v) from jsonb_array_elements(j) v where v ->> 'id' = lis::text); end if;
    if jsonb_array_length(j) = 1 and j -> 0 ->> 'id' = lis::text and j -> 0 ? 'found_by' and j -> 0 ->> 'found_by' is not distinct from r.want then ok := ok + 1; else problems := problems || format('9 Lis by "%s": %s', r.q, j -> 0 ->> 'found_by'); end if;
  end loop;
  if (select count(*) > 3 and bool_and(v ? 'found_by' and v ->> 'found_by' is null) from (select jsonb_array_elements(pg_temp.oc_call(val, 'public.search_v2('''', ''people'')') -> 'results' -> 'people') union all select jsonb_array_elements(pg_temp.oc_call(val, 'public.my_contacts_table()') -> 'rows')) t(v))
  then ok := ok + 1; else problems := problems || '9 nothing typed: a field is named, or the key is missing'::text; end if;
  -- on hold, Contacts still has Cam by Val's own words, and says so
  got := null;
  begin
    insert into private.account_holds (member) values (cam);
    got := pg_temp.oc_call(val, 'public.my_contacts_table(p_q => ''occam zzcam-9'') -> ''rows'' -> 0') ->> 'found_by';
    raise exception 'oc_undo';
  exception when others then if sqlerrm <> 'oc_undo' then got := sqlerrm; end if; end;
  if got = 'ext_id' then ok := ok + 1; else problems := problems || format('9 on hold: %s', got); end if;

  -- 10. what comes back
  foreach x in array array['zzoccam.signin@example.test', 'zzcam.work@', 'zzcaminsta', '021 555 0123', 'zzcamlinked', 'zzoclist', 'zzoff@label.test'] loop
    -- but for found_text, the words that were found (its own checks: exact_email_search)
    j := regexp_replace(pg_temp.oc_both(val, x)::text, '"found_text": "[^"]*"', '"found_text": null', 'g')::jsonb;
    if (j -> 'all')::text !~ '(example|label)\.test|555 0|linkedin\.|zzcaminsta' and (j -> 'people')::text !~ '(example|label)\.test|555 0|linkedin\.|zzcaminsta' then ok := ok + 1; else problems := problems || format('10 "%s": search gives a detail back', x); end if;
  end loop;
  j := pg_temp.oc_call(val, 'public.search_v2(''zzcaminsta'', ''people'') -> ''results'' -> ''people'' -> 0'); k := pg_temp.oc_call(val, 'public.search_v2(''occam'', ''people'') -> ''results'' -> ''people'' -> 0');
  if j - 'found_by' - 'found_text' = k - 'found_by' - 'found_text' and j ->> 'id' = cam::text then ok := ok + 1; else problems := problems || format('10 a row in search: %s', j); end if;
  j := pg_temp.oc_call(val, 'public.my_contacts_table(p_q => ''zzcaminsta'') -> ''rows'' -> 0'); k := pg_temp.oc_call(val, 'public.my_contacts_table(p_q => ''occam'') -> ''rows'' -> 0');
  if j - 'found_by' - 'found_text' = k - 'found_by' - 'found_text' and j ->> 'id' = cam::text then ok := ok + 1; else problems := problems || format('10 a row in Contacts: %s', j); end if;
  -- near spellings: none of these words is offered to anyone, Val included
  foreach x in array array['zzcaminsda', 'zzcamlinkad', 'zzcamtypad', 'zzcamothar', 'zzoclisk', 'zzcamhowmat', 'zzcam-8', '021 555 0124'] loop
    j := pg_temp.oc_call(val, format('public.search_v2(%L)', x));
    if jsonb_typeof(j -> 'near') = 'array' and (j -> 'near')::text !~ 'insta|linked|typed|other|oclist|howmet|cam-|555|@' then ok := ok + 1; else problems := problems || format('10 near "%s": %s', x, coalesce(j -> 'near', j)); end if;
  end loop;
  for x in select unnest(array['private.contact_hay()', 'private.search_number(text[])', 'private.search_hit(text,text,text[],text,text[])', 'private.number_hit(text,text)', 'private.search_fields(text[])', 'private.search_field(text[],text,text,text,jsonb)']) loop
    if to_regprocedure(x) is null then problems := problems || ('10 missing: ' || x); continue; end if;
    if has_function_privilege('anon', x, 'execute') or has_function_privilege('authenticated', x, 'execute') then problems := problems || ('10 members can call ' || x); else ok := ok + 1; end if;
  end loop;
  if to_regprocedure('private.contact_hay()') is not null then
    if (select count(*) from private.contact_hay()) = 0 then ok := ok + 1; else problems := problems || '10 nobody signed in gets an answer'::text; end if;
  end if;
  foreach x in array array['public.search_v2(text,text,jsonb,text,integer,integer)', 'public.my_contacts_table(text,text,jsonb,text,text,integer,integer)'] loop
    if has_function_privilege('authenticated', x, 'execute') and not has_function_privilege('anon', x, 'execute') and (select provolatile = 's' and prosecdef from pg_proc where oid = x::regprocedure) then ok := ok + 1; else problems := problems || ('10 who may call ' || x); end if;
  end loop;
