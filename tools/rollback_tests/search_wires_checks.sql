-- Checks for the search_wires migration (new-look 111 part 1): search finds wires, and one filter sheet works across every heading.
-- The cast. Val searches. Any is listed. Mid is on the middle choice and Nob on the third; Cam and Con are on the same two
-- and connected to Val. Lee is listed and blocks Val, Val blocks Ben, Kit is connected to Val and on hold. Mara runs two
-- businesses. Off is a contact Val typed in. The word zzmix is in something of every kind.
-- found is read as one line, in this order: people, businesses, events, boards, notes, wires.
--   1. nobody is found who hasn't chosen it, or is held or blocked; a connection is
--   2. an email address finds nobody but the caller's own contacts, and is in no answer
--   3. which wires are found, for whom, and what comes back of one
--   4. the filter sheet with every kind showing; a private event in no row, count or choice
--   5. the sorts, and what each row brings
--   6. an old-shape call answers as it did
--   7. near spellings: when, from what, and never from something the caller can't find
--   8. who may ask, and that search stays a read
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: val uuid; any_ uuid; mid uuid; nob uuid; cam uuid; con uuid; lee uuid; ben uuid; kit uuid; mar uuid; off_ uuid; b1 uuid; b2 uuid; b3 uuid; brd uuid; brd2 uuid; lst uuid; ev uuid; evh uuid; s1 uuid; s2 uuid; wo uuid; wc uuid; wl uuid; we uuid; ws uuid; wd uuid; wt uuid; wm uuid; j jsonb; j2 jsonb; r record; x text; n int; nop uuid := gen_random_uuid();

  perform set_config('request.jwt.claims', '{}', true);
  -- one search as one member; an error is an answer too
  create or replace function pg_temp.sw(p_me uuid, p_q text, p_kind text default 'all', p_f jsonb default '{}', p_sort text default null, p_off int default 0, p_lim int default 50) returns jsonb
  language plpgsql as $f$ declare o jsonb; begin
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_me, 'role', 'authenticated')::text, true); set local role authenticated;
      o := public.search_v2(p_q, p_kind, p_f, p_sort, p_off, p_lim);
    exception when others then o := jsonb_build_object('error', sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    return o;
  end $f$;
  create or replace function pg_temp.sw_line(p jsonb) returns text language sql as $f$
    select concat_ws(' ', p ->> 'people', p ->> 'businesses', p ->> 'events', p ->> 'boards', p ->> 'notes', p ->> 'wires') $f$;
  -- one field of a kind's rows, in order
  create or replace function pg_temp.sw_rows(p jsonb, p_kind text, p_key text) returns text language sql as $f$
    select string_agg(v ->> p_key, ', ' order by o) from jsonb_array_elements(p -> 'results' -> p_kind) with ordinality t(v, o) $f$;

  val := pg_temp.test_member('zz111.val', 'Val', 'Zzsearcher');
  any_ := pg_temp.test_member('zz111.any', 'Any', 'Zzone', p_work_email => true, p_searchable => true);
  mid := pg_temp.test_member('zz111.mid', 'Zzmid', 'Zzone', p_work_email => true);
  nob := pg_temp.test_member('zz111.nob', 'Zznob', 'Zzone');
  cam := pg_temp.test_member('zz111.cam', 'Cam', 'Zzone');
  con := pg_temp.test_member('zz111.con', 'Con', 'Zzone', p_work_email => true);
  lee := pg_temp.test_member('zz111.lee', 'Lee', 'Zzone', p_searchable => true);
  ben := pg_temp.test_member('zz111.ben', 'Zzben', 'Zzone', p_searchable => true);
  kit := pg_temp.test_member('zz111.kit', 'Zzkit', 'Zzone', p_searchable => true);
  mar := pg_temp.test_member('zz111.mar', 'Mara', 'Zzone', p_business => 'Zzmix Cellar');
  select business_id into b1 from public.business_members where profile_id = mar;
  insert into public.businesses (name, handle, city, created_by) values ('Zzmix Records', 'zzb111r' || substr(md5(random()::text), 1, 6), 'Zzmixtown', mar) returning id into b2;
  insert into public.businesses (name, handle, created_by) values ('Zzquiet', 'zzb111q' || substr(md5(random()::text), 1, 6), mar) returning id into b3;
  update public.businesses set city = 'Zzmixville' where id = b1;
  insert into public.business_follows (business_id, profile_id) values (b2, val);
  update public.profiles set find_level = 'nobody' where id in (nob, con);
  update public.profiles set roles = 'Zzmix booker', company = 'Zzcompany', city = v.city
    from (values (any_, 'Zzmixville'), (mid, 'Zzmidton'), (nob, 'Zznobton'), (cam, 'Zzmixtown'), (con, 'Zzmixtown'), (lee, 'Zzmixtown'), (ben, 'Zzbenton'), (kit, 'Zzkitton')) v(id, city)
    where profiles.id = v.id;
  insert into public.connections (requester, addressee, status, source, accepted_at)
    values (val, cam, 'accepted', 'app', now()), (con, val, 'accepted', 'app', now()), (val, kit, 'accepted', 'app', now());
  insert into public.offline_contacts (owner, name, roles, email) values (val, 'Off Zzone', 'Zzmix agent', 'zztyped@example.test') returning id into off_;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
    values (mar, b1, 'Zzmix soon', now() + interval '10 days', 'Pacific/Auckland', 'Zzhall', 'Zzmixville', 'members') returning id into ev;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility, cancelled)
    values (mar, b1, 'Zzmix far', now() + interval '90 days', 'Pacific/Auckland', 'Zzhall', 'Zzmixtown', 'members', false),
           (mar, b1, 'Zzmix over', now() - interval '40 days', 'Pacific/Auckland', 'Zzhall', 'Zzmixville', 'members', false),
           (mar, b1, 'Zzmix off', now() + interval '9 days', 'Pacific/Auckland', 'Zzhall', 'Zzoffton', 'members', true);
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility, email_guests)
    values (mar, b1, 'Zzmix private', now() + interval '10 days', 'Pacific/Auckland', 'Zzhall', 'Zzprivateton', 'hidden', false) returning id into evh;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, val, 'going', 'public');
  insert into public.my_log_events (owner, name, happened_on, place) values (val, 'Zzmix supper', current_date - 5, 'Zzkitchen');
  insert into public.boards (slug, name, created_by) values ('zz111-board', 'Zz111 board', mar) returning id into brd;
  insert into public.boards (slug, name, created_by) values ('zz111-other', 'Zz111 other', mar) returning id into brd2;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (brd, val, 'member', 'created') on conflict do nothing;
  insert into public.board_posts (board_id, author, kind, title, body, created_at)
    values (brd, mar, 'discussion', 'The new zzmix post', 'Zz', now()), (brd, mar, 'discussion', 'Zzmix post, older', 'Zz', now() - interval '60 days'),
           (brd2, mar, 'discussion', 'Zzmix post elsewhere', 'Zz', now());
  insert into public.conversations (owner, body, happened_on) values (val, 'Zzmix new note', current_date), (val, 'Zzmix old note', current_date - 60), (lee, 'Zzmix of Lee', current_date);
  -- the wires: an open one and its copy, one with no business (its sender's name is an email address), an old one, then the four that are never found
  insert into public.wire_senders (address, domain, display_name, status) values ('zzmailer@zzmailhost.test', 'zzmailhost.test', 'zzmailer@zzmailhost.test', 'remembered') returning id into s1;
  insert into public.wire_senders (address, domain, display_name, status) values ('zz111.label@example.test', 'example.test', 'Zzlabel Person', 'remembered') returning id into s2;
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (b1, 'published', 'Zzmix winter', 'open', now() - interval '1 day') returning id into wo;
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (b2, 'published', 'Zzmix winter', 'open', now() - interval '2 days') returning id into wc;
  update public.wire_promos set dup_group_id = wo where id in (wo, wc);
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s1, 'unclaimed', 'Fresh zzmix', 'open', now() - interval '1 hour') returning id into we;
  insert into public.wire_promos (sender_id, state, title, summary, audience, published_at) values (s2, 'unclaimed', 'An older one', 'About zzmix and zzsummary', 'open', now() - interval '60 days') returning id into ws;
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (b1, 'published', 'Zzmix zzlimited', 'limited', now()) returning id into wl;
  insert into public.lists (business_id, name, created_by) values (b1, 'Zz111 list', mar) returning id into lst;
  insert into public.list_members (list_id, profile_id, added_by) values (lst, val, mar);
  insert into public.wire_promo_lists (promo_id, list_id) values (wl, lst);
  insert into public.wire_promos (business_id, state, title, audience) values (b1, 'draft', 'Zzmix zzdraft', 'open') returning id into wd;
  insert into public.wire_promos (business_id, state, title, audience, published_at, taken_down_at) values (b1, 'taken_down', 'Zzmix zzdown', 'open', now(), now()) returning id into wt;
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (b3, 'published', 'Zzmix zzmuted', 'open', now()) returning id into wm;
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (val, 'business', b3, 'promos', 'muted', 'settings');

  -- 1. people. First with Ben not blocked and Kit not on hold, so each test below has somebody to lose
  begin
    j := pg_temp.sw(val, 'zzmix');
    if j -> 'found' ->> 'people' = '7' and j -> 'cities' ?& array['Zzbenton', 'Zzkitton'] then ok := ok + 1; else problems := problems || format('1 before a block and a hold: %s %s', j -> 'found', j -> 'cities'); end if;
    if pg_temp.sw(val, 'zzkittan') -> 'near' ? 'zzkitton' and pg_temp.sw(val, 'zzbentan') -> 'near' ? 'zzbenton' then ok := ok + 1; else problems := problems || '1 near: before a block and a hold there is no word to lose'::text; end if;
    j2 := pg_temp.sw(val, 'zzmix', 'people');
    perform set_config('request.jwt.claims', json_build_object('sub', lee, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.member_block(val);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if j2 = pg_temp.sw(val, 'zzmix', 'people') and j = pg_temp.sw(val, 'zzmix') and position(lee::text in j2::text) > 0 then ok := ok + 1; else problems := problems || 'someone who has blocked the caller comes up differently'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', val, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.member_block(ben);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    insert into private.account_holds (member) values (kit);
    if pg_temp.sw(any_, 'zzbentan') -> 'near' ? 'zzbenton' then ok := ok + 1; else problems := problems || '1 near: Ben gives no word to someone who can find Ben'::text; end if;
    if private.on_hold(kit) and private.person_blocked(val, ben) and private.person_blocked(lee, val) then ok := ok + 1; else problems := problems || '1 the blocks and the hold were not made'::text; end if;
  exception when others then reset role; problems := problems || ('1 setting up: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
  for r in select v.*, k.kind, f.f from (values ('Ben, by a role', 'zzmix', ben, 'Zzbenton'), ('Ben, by a city', 'zzbenton', ben, 'Zzbenton'), ('Ben, with no words', '', ben, 'Zzbenton'),
        ('Kit, by name', 'zzkit', kit, 'Zzkitton'), ('Kit, by a role', 'zzmix', kit, 'Zzkitton'), ('Kit, with no words', '', kit, 'Zzkitton'),
        ('Mid, by name', 'zzmid', mid, 'Zzmidton'), ('Mid, by a role', 'zzmix', mid, 'Zzmidton'), ('Mid, with no words', '', mid, 'Zzmidton'), ('Mid, by business', 'freelance', mid, 'Zzmidton'),
        ('Nob, by name', 'zznob', nob, 'Zznobton'), ('Nob, by a role', 'zzmix', nob, 'Zznobton'), ('Nob, with no words', '', nob, 'Zznobton')) v(label, q, who, town),
      (values ('all'), ('people')) k(kind),
      (values ('{}'::jsonb), ('{"linked": "contact"}'), ('{"linked": "following"}'), ('{"city": "town"}')) f(f) loop
    j := pg_temp.sw(val, r.q, r.kind, case when r.f ? 'city' then jsonb_build_object('city', r.town) else r.f end);
    if j ? 'error' or position(r.who::text in j::text) > 0 or position(r.town in j::text) > 0 or (r.f ? 'city' and coalesce(j -> 'found' ->> 'people', '0') <> '0') then
      problems := problems || format('1 %s (%s, %s): in the answer', r.label, r.kind, r.f);
    else ok := ok + 1; end if;
  end loop;
  for r in select * from (values ('zzben'), ('zzmid'), ('zznob'), ('zzkit')) v(q) loop
    j := pg_temp.sw(val, r.q);
    x := case when r.q = 'zzben' then '1' else '0' end;   -- whom you block still comes up by their name, marked
    if j -> 'counts' ->> 'people' = x and j -> 'found' ->> 'people' = x and coalesce(j -> 'results' -> 'people' -> 0 ->> 'blocked', 'true') = 'true' then ok := ok + 1;
    else problems := problems || format('1 the count for %s: %s, %s', r.q, j -> 'counts', j -> 'found'); end if;
  end loop;
  for r in select * from (values ('Any, listed', any_, 'any zzone'), ('Cam, a connection on the middle choice', cam, 'cam zzone'), ('Con, a connection on the third', con, 'con zzone'), ('Lee, listed', lee, 'lee zzone')) v(label, who, q) loop
    if position(r.who::text in (pg_temp.sw(val, r.q) -> 'results' -> 'people')::text) > 0 and position(r.who::text in (pg_temp.sw(val, r.q, 'people') -> 'results' -> 'people')::text) > 0
    then ok := ok + 1; else problems := problems || format('1 %s: not found', r.label); end if;
  end loop;

  -- 2. email addresses
  for r in select * from (values ('a sign-in address, listed', 'zz111.any@example.test'), ('a work address, listed', 'zz111.any@work.example.test'),
      ('the middle choice', 'zz111.mid@example.test'), ('a wire''s sender', 'zzmailer'), ('nobody''s address', 'zz111.none@example.test')) v(label, q) loop
    j := pg_temp.sw(val, r.q); j2 := pg_temp.sw(val, r.q, 'people');
    if pg_temp.sw_line(j -> 'found') = '0 0 0 0 0 0' and j2 ->> 'total' = '0' and (position('@' in r.q) = 0 or (j -> 'near' = '[]' and j2 -> 'near' = '[]')) then ok := ok + 1; else problems := problems || format('2 %s: %s, %s', r.label, j -> 'found', j2 ->> 'total'); end if;
  end loop;
  -- a connection's addresses find them once own_contacts_search is in (its own checks say who else and when); they come back only in found_text, on the row of the one connected (exact_email_search)
  foreach x in array array['zz111.con@example.test', 'zz111.con@work.example.test'] loop
    j := pg_temp.sw(val, x, 'people'); j2 := pg_temp.sw(any_, x, 'people');
    if j ->> 'total' = (case when to_regprocedure('private.contact_hay()') is null then '0' else '1' end) and j2 ->> 'total' = '0' and position('@' in regexp_replace(j::text, '"found_text": "[^"]*"', '', 'g')) = 0 then ok := ok + 1;
    else problems := problems || format('2 a connection''s address: %s for the one connected, %s for another', j ->> 'total', j2 ->> 'total'); end if;
  end loop;
  j := pg_temp.sw(val, 'zztyped@example.test', 'people'); j2 := pg_temp.sw(any_, 'zztyped@example.test', 'people');
  if j ->> 'total' = '1' and pg_temp.sw_rows(j, 'people', 'id') = off_::text and j2 ->> 'total' = '0' then ok := ok + 1; else problems := problems || format('2 a typed-in contact: %s for its keeper, %s for another', j ->> 'total', j2 ->> 'total'); end if;
  j := jsonb_build_array(pg_temp.sw(val, 'zzmix'), pg_temp.sw(val, 'zzone', 'people'), pg_temp.sw(val, 'zzmix', 'wires'), pg_temp.sw(val, '', 'people'));
  if j::text !~ '@((work\.)?example|zzmailhost)\.test' then ok := ok + 1; else problems := problems || '2 an address is in an answer'::text; end if;

  -- 3. wires
  if (select via from private.wire_route(wl, val)) is not null and (select via from private.wire_route(wm, val)) is not null then ok := ok + 1; else problems := problems || '3 Val has no way to the limited wire, so the checks below prove nothing'::text; end if;
  for r in select * from (values ('Val', val, 'zzmix', 3), ('Any, who muted nobody', any_, 'zzmix', 4), ('the limited one, on its list', val, 'zzlimited', 0), ('the limited one, not on its list', any_, 'zzlimited', 0),
      ('the limited one, its own admin', mar, 'zzlimited', 0), ('a draft', val, 'zzdraft', 0), ('a draft, its own admin', mar, 'zzdraft', 0), ('one taken down', val, 'zzdown', 0), ('a muted sender''s', val, 'zzmuted', 0), ('the same, not muted', any_, 'zzmuted', 1),
      ('by its summary', val, 'zzsummary', 1), ('by its sender', val, 'zzlabel person', 1), ('by its business', val, 'zzmix cellar winter', 1), ('copies, by a word of both', val, 'winter zzmix', 1)) v(label, who, q, want) loop
    j := pg_temp.sw(r.who, r.q, 'wires'); j2 := pg_temp.sw(r.who, r.q);
    if j ->> 'total' = r.want::text and j -> 'counts' ->> 'wires' = r.want::text and j2 -> 'counts' ->> 'wires' = r.want::text and jsonb_array_length(j -> 'results' -> 'wires') = r.want then ok := ok + 1;
    else problems := problems || format('3 %s: %s', r.label, coalesce(j ->> 'total', j ->> 'error', 'null')); end if;
  end loop;
  j := pg_temp.sw(val, '', 'wires');
  if position(wo::text in j::text) > 0 and position(wc::text in j::text) = 0 and position(wl::text in j::text) = 0 and position(wd::text in j::text) = 0 and position(wt::text in j::text) = 0 and position(wm::text in j::text) = 0
  then ok := ok + 1; else problems := problems || '3 browsing the wires: one is missing, or shouldn''t be there'::text; end if;
  j := pg_temp.sw(val, 'zzmix', 'wires') -> 'results' -> 'wires';
  if (select string_agg(v ->> 'sender', ', ' order by v ->> 'published_at') from jsonb_array_elements(j) v) = 'Zzlabel Person, Zzmix Cellar, zzmailhost.test'
    and (select bool_and((select string_agg(k, ' ' order by k) from jsonb_object_keys(v) k) = 'id published_at sender title') from jsonb_array_elements(j) v)
  then ok := ok + 1; else problems := problems || format('3 what comes back of a wire: %s', j); end if;

  -- 4. the filter sheet, every kind showing. counts is the words alone, whatever the filter
  for r in select * from (values ('no filter', '{}'::jsonb, '5 2 4 2 2 3'), ('a city', '{"city": "ZZMIXVILLE"}', '1 1 2 2 2 3'), ('this month', '{"when": "month"}', '5 2 1 1 1 2'), ('past', '{"when": "past"}', '5 2 2 2 2 3'),
      ('connected', '{"linked": "contact"}', '2 2 4 2 2 3'), ('not on the app', '{"linked": "offline"}', '1 2 4 2 2 3'), ('a city, this month', '{"city": "Zzmixville", "when": "month"}', '1 1 1 1 1 2'),
      ('the private event''s city', '{"city": "Zzprivateton"}', '0 0 0 2 2 3'), ('a filter that isn''t one', '{"colour": "pink"}', '5 2 4 2 2 3')) v(label, f, want) loop
    j := pg_temp.sw(val, 'zzmix', 'all', r.f);
    if pg_temp.sw_line(j -> 'found') = r.want and pg_temp.sw_line(j -> 'counts') = '5 2 4 2 2 3' and position('rivate' in j::text) = 0
      and not exists (select 1 from jsonb_each(j -> 'results') e where jsonb_array_length(e.value) <> least((j -> 'found' ->> e.key)::int, 3))
    then ok := ok + 1; else problems := problems || format('4 %s: found %s, counts %s', r.label, pg_temp.sw_line(j -> 'found'), pg_temp.sw_line(j -> 'counts')); end if;
    if j -> 'cities' = '["Zzmixtown", "Zzmixville"]' then ok := ok + 1; else problems := problems || format('4 %s: the cities offered are %s', r.label, j -> 'cities'); end if;
    -- the same number behind each kind when it is the one picked
    for x in select unnest(array['people', 'businesses', 'events', 'boards', 'notes', 'wires']) loop
      j2 := pg_temp.sw(val, 'zzmix', x, r.f);
      if j2 ->> 'total' = j -> 'found' ->> x and j2 -> 'found' = j -> 'found' and jsonb_array_length(j2 -> 'results' -> x) = (j2 ->> 'total')::int and (select count(*) from jsonb_object_keys(j2 -> 'results')) = 1
      then ok := ok + 1; else problems := problems || format('4 %s, %s picked: %s of %s', r.label, x, j2 ->> 'total', j -> 'found' ->> x); end if;
    end loop;
  end loop;
  -- the private event: for someone who runs it, it is there and its city is offered; for everyone else, nothing of it
  j := pg_temp.sw(mar, 'zzmix', 'all', '{"city": "Zzprivateton"}');
  if j -> 'found' ->> 'events' = '1' and pg_temp.sw_rows(j, 'events', 'id') = evh::text and j -> 'cities' ? 'Zzprivateton' then ok := ok + 1; else problems := problems || '4 whoever runs the private event doesn''t find it'::text; end if;
  j := jsonb_build_array(pg_temp.sw(val, 'zzmix private'), pg_temp.sw(val, 'zzprivateton'), pg_temp.sw(val, '', 'events', '{}', null, 0, 50), pg_temp.sw(val, 'zzmix private', 'events'));
  if position(evh::text in j::text) = 0 and position('Zzprivateton' in j::text) = 0 and j -> 0 -> 'counts' ->> 'events' = '0' and j -> 1 -> 'found' ->> 'events' = '0' and j -> 3 ->> 'total' = '0'
  then ok := ok + 1; else problems := problems || '4 the private event is hinted at'::text; end if;
  -- pages of a filtered kind
  j := pg_temp.sw(val, 'zzmix', 'events', '{"city": "Zzmixville"}', null, 1, 1);
  if j ->> 'total' = '2' and pg_temp.sw_rows(j, 'events', 'title') = 'Zzmix over' then ok := ok + 1; else problems := problems || format('4 a second page: %s, %s', j ->> 'total', pg_temp.sw_rows(j, 'events', 'title')); end if;
  -- nothing typed and every kind showing: nothing, whatever the filter
  j := pg_temp.sw(val, ' ', 'all', '{"city": "Zzmixville"}');
  if j = '{"counts": {}, "results": {}, "total": 0, "found": {}, "cities": [], "near": []}' then ok := ok + 1; else problems := problems || format('4 no words: %s', left(j::text, 200)); end if;

  -- 5. the sorts, and the rows
  for r in select * from (values ('wires, best', 'wires', null, 'title', 'Zzmix winter, Fresh zzmix, An older one'), ('wires, latest', 'wires', 'latest', 'title', 'Fresh zzmix, Zzmix winter, An older one'),
      ('boards, best', 'boards', null, 'title', 'Zzmix post, older, The new zzmix post'), ('boards, latest', 'boards', 'latest', 'title', 'The new zzmix post, Zzmix post, older'),
      ('businesses, best', 'businesses', null, 'name', 'Zzmix Records, Zzmix Cellar'), ('businesses, by name', 'businesses', 'name', 'name', 'Zzmix Cellar, Zzmix Records'),
      ('people, by name', 'people', 'name', 'title', 'Any Zzone, Cam Zzone, Con Zzone, Lee Zzone, Off Zzone'), ('events, latest', 'events', 'latest', 'title', 'Zzmix far, Zzmix soon, Zzmix supper, Zzmix over'),
      ('events, best', 'events', null, 'title', 'Zzmix soon, Zzmix far, Zzmix supper, Zzmix over'), ('notes', 'notes', 'latest', 'body', 'Zzmix new note, Zzmix old note')) v(label, kind, sort, key, want) loop
    x := pg_temp.sw_rows(pg_temp.sw(val, 'zzmix', r.kind, '{}', r.sort), r.kind, r.key);
    if x = r.want then ok := ok + 1; else problems := problems || format('5 %s: %s', r.label, coalesce(x, 'null')); end if;
  end loop;
  x := pg_temp.sw_rows(pg_temp.sw(val, 'zzmix', 'all', '{}', 'latest'), 'wires', 'title');
  if x = 'Fresh zzmix, Zzmix winter, An older one' then ok := ok + 1; else problems := problems || format('5 the sort with every kind showing: %s', coalesce(x, 'null')); end if;
  j := pg_temp.sw(val, 'zzmix soon', 'events') -> 'results' -> 'events' -> 0; j2 := pg_temp.sw(val, 'con zzone', 'people') -> 'results' -> 'people' -> 0;
  if j @> '{"venue": "Zzhall", "city": "Zzmixville", "rsvp": "going", "host": "Zzmix Cellar", "timezone": "Pacific/Auckland", "sub": "Zzmix Cellar · Zzhall · Zzmixville"}' then ok := ok + 1; else problems := problems || format('5 an event''s row: %s', j); end if;
  if j2 @> '{"roles": "Zzmix booker", "company": "Zzcompany", "city": "Zzmixtown", "connected": true}' then ok := ok + 1; else problems := problems || format('5 a person''s row: %s', j2); end if;

  -- 6. an old-shape call: the counts are the words alone, total and the rows are the picked kind's with its own filters
  for r in select * from (values ('people', '{"linked": "contact"}'::jsonb, 2, '5'), ('people', '{"talked": "never"}', 5, '5'), ('people', '{"tag": "zz"}', 0, '5'), ('people', jsonb_build_object('met_at', ev), 0, '5'), ('businesses', '{"following": "true"}', 1, '2'), ('businesses', '{"team": "true"}', 0, '2'),
      ('events', '{"when": "coming"}', 2, '4'), ('events', '{"when": "week"}', 0, '4'), ('events', '{"mine": "going"}', 1, '4'), ('events', jsonb_build_object('host', b1), 3, '4'),
      ('boards', '{"yours": "true"}', 0, '2'), ('boards', '{"answered": "false"}', 2, '2'), ('boards', jsonb_build_object('board', brd, 'post_kind', 'discussion'), 2, '2'), ('notes', '{"written": "month"}', 1, '2'), ('notes', jsonb_build_object('about', off_), 0, '2')) v(kind, f, want, cnt) loop
    j := pg_temp.sw(val, 'zzmix', r.kind, r.f);
    if j ->> 'total' = r.want::text and j -> 'counts' ->> r.kind = r.cnt and jsonb_array_length(j -> 'results' -> r.kind) = r.want and j ? 'facets' then ok := ok + 1;
    else problems := problems || format('6 %s %s: %s, counts %s', r.kind, r.f, coalesce(j ->> 'total', j ->> 'error', 'null'), j -> 'counts'); end if;
  end loop;
  if pg_temp.sw(val, 'zzmix', 'nothing') ->> 'error' = 'unknown kind' and pg_temp.sw(val, 'zzmix', null) ->> 'error' = 'unknown kind' then ok := ok + 1; else problems := problems || '6 a kind that isn''t one is taken'::text; end if;
  j := pg_temp.sw(val, '', 'people') -> 'facets';
  if j ?& array['cities', 'tags', 'met_at'] and (j -> 'cities') ? 'Zzmixtown' and not (j -> 'cities') ?| array['Zzbenton', 'Zzkitton', 'Zzmidton', 'Zznobton'] then ok := ok + 1; else problems := problems || '6 the choices for people'::text; end if;

  -- 7. near spellings. Two posts as the drawing has it, and notes that hold what must never be offered
  insert into public.board_posts (board_id, author, kind, title, body) values (brd, mar, 'discussion', 'Wine', 'Zz'), (brd, mar, 'discussion', 'Time?', 'Zz');
  insert into public.conversations (owner, body, happened_on) values
    (val, 'Write to zzpostbox@zzdomain.test or zzspare @ zzplace about “Zzquince”, see https://zzwebsite.test/zzpath. #[Zzpointed dinner](e:' || evh || ')', current_date),
    (val, repeat('a ', 190) || '#[Zzcuttitle dinner](e:' || evh || ')', current_date), (lee, 'Zzleesecret', current_date);
  j := pg_temp.sw(val, 'wime');
  if j -> 'near' ?& array['wine', 'time'] and jsonb_array_length(j -> 'near') <= 4 and pg_temp.sw(val, 'wime', 'events', '{"when": "month"}') -> 'near' = j -> 'near' then ok := ok + 1; else problems := problems || format('7 as drawn: %s', j -> 'near'); end if;
  -- a word from every kind, and each one offered finds something for the one who gets it
  for r in select * from (values ('a person''s role', 'zzmux', 'zzmix'), ('a contact typed in', 'agemt', 'agent'), ('a business', 'zzquieb', 'zzquiet'), ('a business''s city', 'zzmixtomn', 'zzmixtown'), ('an event''s venue', 'zzhalk', 'zzhall'),
      ('a logged event', 'zzkitchem', 'zzkitchen'), ('a note', 'zzquincy', 'zzquince'), ('a wire''s title', 'wintar', 'winter'), ('a wire''s sender', 'zzlabal', 'zzlabel'), ('one of two words', 'xqxqxq zzhalk', 'zzhall')) v(label, q, want) loop
    j := pg_temp.sw(val, r.q);
    n := 0;
    for x in select jsonb_array_elements_text(j -> 'near') loop
      if exists (select 1 from jsonb_each_text(pg_temp.sw(val, x) -> 'found') e where e.value <> '0') and x !~ '[@.[:space:]]' then n := n + 1; end if;
    end loop;
    if j -> 'near' ? r.want and n = jsonb_array_length(j -> 'near') and n <= 4 then ok := ok + 1; else problems := problems || format('7 %s: %s, of which %s find something', r.label, j -> 'near', n); end if;
  end loop;
  -- each thing Val can't find gives no word; made findable, it does, so there was something to give
  for r in select * from (values ('the middle choice', 'zzmidtan', 'zzmidton', format('update public.profiles set find_level = ''anyone'' where id = %L', mid)),
      ('the third choice', 'zznobtan', 'zznobton', format('update public.profiles set find_level = ''anyone'' where id = %L', nob)),
      ('someone Val blocks', 'zzbentan', 'zzbenton', format('update private.person_blocks set ended_at = now() where blocked = %L', ben)),
      ('someone on hold', 'zzkittan', 'zzkitton', format('update private.account_holds set ended_at = now() where member = %L', kit)),
      ('a private event', 'zzprivatetan', 'zzprivateton', format('update public.events set visibility = ''members'' where id = %L', evh)),
      ('a cancelled event', 'zzofftan', 'zzoffton', 'update public.events set cancelled = false where city = ''Zzoffton'''),
      ('a limited wire, for someone on its list', 'zzlimitad', 'zzlimited', format('update public.wire_promos set audience = ''open'' where id = %L', wl)),
      ('a draft wire', 'zzdraff', 'zzdraft', format('update public.wire_promos set state = ''published'', published_at = now() where id = %L', wd)),
      ('a wire taken down', 'zzdowm', 'zzdown', format('update public.wire_promos set state = ''published'' where id = %L', wt)),
      ('a muted sender''s wire', 'zzmutad', 'zzmuted', format('delete from public.hear_from where profile_id = %L and sender_id = %L', val, b3)),
      ('a board Val isn''t on', 'elsewhera', 'elsewhere', format('insert into public.board_members (board_id, profile_id, role, joined_via) values (%L, %L, ''member'', ''created'')', brd2, val)),
      ('someone else''s note', 'zzleesecrat', 'zzleesecret', format('update public.conversations set owner = %L where body = ''Zzleesecret''', val))) v(label, q, word, act) loop
    j := pg_temp.sw(val, r.q); x := null;
    begin
      execute r.act;
      x := (pg_temp.sw(val, r.q) -> 'near')::text;
      raise exception 'sw_undo';
    exception when others then if sqlerrm <> 'sw_undo' then x := sqlerrm; end if; end;
    if jsonb_typeof(j -> 'near') = 'array' and not j -> 'near' ? r.word and not exists (select 1 from jsonb_each_text(j -> 'counts') e where e.value <> '0') and position('"' || r.word || '"' in coalesce(x, '')) > 0 then ok := ok + 1;
    else problems := problems || format('7 %s: %s, and once findable %s', r.label, j -> 'near', x); end if;
  end loop;
  -- no address nor a part of one, no web address, nothing a note points at
  for r in select * from (values ('zzpostbax', 'zzpostbox'), ('zzdomian', 'zzdomain'), ('zzspara', 'zzspare'), ('zzplaca', 'zzplace'), ('zzwebsita', 'zzwebsite'), ('zzpointad', 'zzpointed'), ('zzcuttitla', 'zzcuttitle'), ('zzmailhosk', 'zzmailhost'), ('zzmailar', 'zzmailer'), ('zztypad', 'zztyped')) v(q, word) loop
    j := pg_temp.sw(val, r.q);
    if jsonb_typeof(j -> 'near') = 'array' and position(r.word in (j -> 'near')::text) = 0 then ok := ok + 1; else problems := problems || format('7 %s: %s', r.word, j -> 'near'); end if;
  end loop;
  -- not when anything was found, under another heading or before the filter
  for r in select * from (values ('found', 'zzmix', 'all', '{}'::jsonb), ('found under another heading', 'zzsummary', 'people', '{}'), ('emptied by a filter', 'con zzone', 'all', '{"city": "Zznowhere"}'), ('no words', '', 'wires', '{}')) v(label, q, kind, f) loop
    j := pg_temp.sw(val, r.q, r.kind, r.f);
    if j -> 'near' = '[]' then ok := ok + 1; else problems := problems || format('7 %s: %s', r.label, j -> 'near'); end if;
  end loop;
  if to_regprocedure('private.search_near(uuid,text)') is not null and not has_function_privilege('authenticated', 'private.search_near(uuid,text)', 'execute') and not has_function_privilege('anon', 'private.search_near(uuid,text)', 'execute')
  then ok := ok + 1; else problems := problems || '7 who may call private.search_near'::text; end if;

  -- 8. who may ask, and a read stays a read
  insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', nop, 'authenticated', 'authenticated', 'zz111.nop@example.test', '{}', '{}', now(), now());
  if pg_temp.sw(nop, 'zzmix') is null and pg_temp.sw(nop, 'zzmux') is null and pg_temp.sw(nop, '', 'people') is null then ok := ok + 1; else problems := problems || '8 a sign-in with no profile gets an answer'::text; end if;
  begin
    delete from auth.users where id = lee;   -- leaves a former member
    if exists (select 1 from public.profiles where id = lee and deleted_at is not null) and pg_temp.sw(lee, 'zzmix') is null and pg_temp.sw(lee, '', 'wires') is null then ok := ok + 1; else problems := problems || '8 a former member gets an answer'::text; end if;
  exception when others then problems := problems || ('8 a former member: ' || sqlerrm); end;
  if not has_function_privilege('anon', 'public.search_v2(text,text,jsonb,text,integer,integer)', 'execute') and has_function_privilege('authenticated', 'public.search_v2(text,text,jsonb,text,integer,integer)', 'execute')
    and (select provolatile = 's' and prosecdef from pg_proc where oid = 'public.search_v2(text,text,jsonb,text,integer,integer)'::regprocedure) then ok := ok + 1; else problems := problems || '8 search_v2: who may call it, or how it runs'::text; end if;
  for x in select 'private.sv_' || k || '(uuid,text[],jsonb,text)' from unnest(array['people', 'businesses', 'events', 'boards', 'notes', 'wires', 'help']) k loop
    if to_regprocedure(x) is null then problems := problems || ('8 missing: ' || x); continue; end if;
    if has_function_privilege('anon', x, 'execute') or has_function_privilege('authenticated', x, 'execute') or (select provolatile <> 's' or not prosecdef from pg_proc where oid = to_regprocedure(x)) then problems := problems || ('8 ' || x);
    else ok := ok + 1; end if;
  end loop;
