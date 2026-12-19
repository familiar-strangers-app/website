-- Checks for the every_door_kept migration (ticket 44): every door a new person came through before signing up is
-- kept as its own row in public.signup_doors, credited by the database, and nobody but the database writes it.
-- People (pg_temp.test_member): Ada (a business, Zz44 Records, and a work card at it), Bob (hosts a night), Cy
-- (shares Ada's card), Pre (signed up through Ada's card before the migration: carried over). Everyone else is a
-- sign-up only, made as a stranger through pg_temp.zz44_join, the join form's insert.
-- Covered: the record, its grants and foreign keys; the old form's single door; card then event; a share tag saved
-- and not; a guest invite with a business and a list; a business face; an invite handle (claimed); an unknown code;
-- identical neighbours; malformed and oversized lists; a plain sign-up; a waiting sign-up keeps its rows; the member's
-- id filled once at profile creation, then nothing changes; the "can't"s as a stranger and a member; the sign-up's own
-- person never credited; carried over; run twice.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; pre uuid; biz uuid; code_a uuid; card_a uuid; wcode uuid; wcard uuid; code_p uuid; ev_b uuid; ev_z uuid; lst uuid; oc uuid; gtok uuid; gid uuid; shid uuid; snd uuid; prm uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; s10 uuid; s11 uuid; s12 uuid; s13 uuid; spre uuid; nu uuid; em text; n int; m int; j jsonb; j2 jsonb; miss text; cl_cy text; cl_nu text; big jsonb; carried jsonb; before_all jsonb;

-- before:
  update private.join_form_settings set per_minute = 10000 where id;
  perform set_config('request.jwt.claims', '{}', true);
  pre := pg_temp.test_member('zz44.pre', 'Pre');
  select k.code into code_p from public.cards k where k.profile_id = pre and k.kind = 'personal';
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_card_code, first_landing, utm, language)
  values ('Old', 'Zz44', 'zz44.old@example.test', 'Lima', true, 'Yes', code_p, '/join.html', '{}', 'en');
  reset role; perform set_config('request.jwt.claims', '{}', true);
-- end before

  update private.join_form_settings set per_minute = 10000 where id;
  perform set_config('request.jwt.claims', '{}', true);
  -- the join form's insert, as a stranger; src_doors only when given (so this runs where the column isn't)
  create or replace function pg_temp.zz44_join(p_key text, p_doors jsonb default null, p_card uuid default null, p_tag text default null,
    p_event uuid default null, p_invite uuid default null, p_code text default null) returns uuid
  language plpgsql as $fn$
  declare em text := p_key || '@example.test'; sid uuid; saved text := current_setting('request.jwt.claims', true);
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    execute 'insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_card_code, src_tag, src_event,
      src_invite, invite_code, first_landing, utm, language' || case when p_doors is not null then ', src_doors' else '' end || ')
      values (''Zz44'', ''Joiner'', $1, ''Lima'', true, ''Yes'', $2, $3, $4, $5, $6, ''/join.html'', ''{}'', ''en''' ||
      case when p_doors is not null then ', $7' else '' end || ')'
      using em, p_card, p_tag, p_event, p_invite, p_code, p_doors;
    reset role;
    perform set_config('request.jwt.claims', coalesce(nullif(saved, ''), '{}'), true);
    select s.id into sid from public.signups s where s.email = em;
    return sid;
  end $fn$;

  ada := pg_temp.test_member('zz44.ada', 'Ada', p_business => 'Zz44 Records', p_work_email => true);
  bob := pg_temp.test_member('zz44.bob', 'Bob');
  cy := pg_temp.test_member('zz44.cy', 'Cy');
  cl_cy := json_build_object('sub', cy, 'role', 'authenticated')::text;
  select k.code, k.id into code_a, card_a from public.cards k where k.profile_id = ada and k.kind = 'personal';
  select k.code, k.id into wcode, wcard from public.cards k where k.profile_id = ada and k.kind <> 'personal' and k.work_email_id is not null limit 1;
  biz := (select b.id from public.businesses b where b.created_by = ada);
  insert into public.events (host_id, title, starts_at, timezone) values (bob, 'Zz44 Bob night', now() + interval '5 days', 'UTC') returning id into ev_b;
  insert into public.events (host_id, business_id, title, starts_at, timezone) values (ada, biz, 'Zz44 label night', now() + interval '6 days', 'UTC') returning id into ev_z;
  insert into public.lists (business_id, name, created_by) values (biz, 'Zz44 regulars', ada) returning id into lst;
  insert into public.offline_contacts (owner, name, email) values (ada, 'Zz44 Guest', 'zz44.guest@example.test') returning id into oc;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, list_id) values (ev_z, oc, ada, biz, lst)
    returning id, link_token into gid, gtok;
  insert into public.card_shares (tag, card_id, sharer_id, method) values ('zz44saved1', card_a, cy, 'copy') returning id into shid;
  insert into public.wire_senders (address, domain, display_name) values ('zz44-venue@example.test', 'example.test', 'Zz44 Venue') returning id into snd;
  insert into public.wire_promos (sender_id) values (snd) returning id into prm;

  -- 1. the record: no grants or rules for strangers or members; anon may send src_doors and nothing reads it; the
  --    foreign keys go to profiles only, with no delete action; a former member's rows are kept
  begin
    if to_regclass('public.signup_doors') is not null
       and not exists (select 1 from (values ('authenticated'), ('anon')) r(rl),
                         (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) o(op)
                       where has_table_privilege(r.rl, 'public.signup_doors', o.op))
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'signup_doors'
                       and grantee in ('authenticated', 'anon', 'PUBLIC'))
       and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'signup_doors')
       and (select relrowsecurity from pg_class where oid = 'public.signup_doors'::regclass)
       and has_column_privilege('anon', 'public.signups', 'src_doors', 'INSERT')
       and not has_column_privilege('anon', 'public.signups', 'src_doors', 'SELECT')
       and not has_column_privilege('authenticated', 'public.signups', 'src_doors', 'SELECT')
       and not has_column_privilege('anon', 'public.signups', 'src_doors', 'UPDATE')
       and (select string_agg(a.attname || ':' || k.confdeltype::text || k.confupdtype::text, ',' order by a.attname)
            from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
            where k.conrelid = 'public.signup_doors'::regclass and k.contype = 'f' and k.confrelid = 'public.profiles'::regclass)
           = 'credited_profile:aa,member_id:aa'
       and not exists (select 1 from pg_constraint k where k.conrelid = 'public.signup_doors'::regclass and k.contype = 'f'
                       and (k.confrelid <> 'public.profiles'::regclass or k.confdeltype <> 'a'))
       and (select count(*) from private.former_member_rules where tbl = 'public.signup_doors' and action = 'keep'
            and col in ('member_id', 'credited_profile')) = 2
       and not has_function_privilege('anon', 'private.signup_doors_write()', 'execute')
       and not has_function_privilege('authenticated', 'private.signup_door_add(uuid, text, int, jsonb, timestamptz)', 'execute')
    then ok := ok + 1; else problems := problems || 'the record: grants, rules, foreign keys or former-member rules wrong'::text; end if;
  exception when others then problems := problems || ('the record: ' || sqlerrm); end;
  reset role;

  -- 2. the old form (main, which sends no list): one door from its src_* columns. A card page link sends the card
  --    code and the handle together: one row, the card, credited to its owner, proven
  begin
    s1 := pg_temp.zz44_join('zz44.s1', null, code_a, null, null, null, 'zz44_somebody');
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.signup_id = s1;
    if s1 is not null and jsonb_array_length(j) = 1 and j -> 0 ->> 'kind' = 'card' and j -> 0 ->> 'credited_profile' = ada::text
       and j -> 0 ->> 'card_id' = card_a::text and j -> 0 ->> 'proof' = 'proven' and (j -> 0 ->> 'position')::int = 1
       and j -> 0 ->> 'claimed_at' is null and j -> 0 ->> 'invite_code' = 'zz44_somebody' and j -> 0 ->> 'member_id' is null
       and (select came_via = 'card' and brought_by = ada from public.signups where id = s1)
    then ok := ok + 1; else problems := problems || ('old form: ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('old form: ' || sqlerrm); end;
  reset role;

  -- 3. card then event: two rows, two credits; the sign-up's summary is still the latest door (the event)
  begin
    s2 := pg_temp.zz44_join('zz44.s2', jsonb_build_array(jsonb_build_object('k', code_a, 'at', '2026-12-01T10:00:00Z'),
                                                         jsonb_build_object('e', ev_b, 'at', '2026-12-02T10:00:00Z')), null, null, ev_b);
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.signup_id = s2;
    if jsonb_array_length(j) = 2
       and j -> 0 ->> 'kind' = 'card' and j -> 0 ->> 'credited_profile' = ada::text and j -> 0 ->> 'proof' = 'proven'
       and (j -> 0 ->> 'claimed_at')::timestamptz = '2026-12-01T10:00:00Z'::timestamptz
       and j -> 1 ->> 'kind' = 'event' and j -> 1 ->> 'credited_profile' = bob::text and j -> 1 ->> 'event_id' = ev_b::text
       and j -> 1 ->> 'proof' = 'proven' and (j -> 1 ->> 'position')::int = 2
       and (select came_via = 'event' and brought_by = bob from public.signups where id = s2)
    then ok := ok + 1; else problems := problems || ('card then event: ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('card then event: ' || sqlerrm); end;
  reset role;

  -- 4. a share tag that was saved credits the sharer; one that wasn't stays the card, for its owner, tag kept
  begin
    s3 := pg_temp.zz44_join('zz44.s3', jsonb_build_array(jsonb_build_object('k', code_a, 't', 'zz44saved1'),
                                                         jsonb_build_object('k', code_a, 't', 'zz44lost99')), code_a, 'zz44lost99');
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.signup_id = s3;
    if jsonb_array_length(j) = 2
       and j -> 0 ->> 'kind' = 'share' and j -> 0 ->> 'credited_profile' = cy::text and j -> 0 ->> 'share_id' = shid::text
       and j -> 0 ->> 'src_tag' = 'zz44saved1' and j -> 0 ->> 'proof' = 'proven'
       and j -> 1 ->> 'kind' = 'card' and j -> 1 ->> 'credited_profile' = ada::text and j -> 1 ->> 'share_id' is null
       and j -> 1 ->> 'src_tag' = 'zz44lost99' and j -> 1 ->> 'proof' = 'proven'
    then ok := ok + 1; else problems := problems || ('shares: ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('shares: ' || sqlerrm); end;
  reset role;

  -- 5. a guest invite made through a business's list: the inviter and the business credited, the list kept; and a
  --    business face credits the business as well as its owner
  begin
    s4 := pg_temp.zz44_join('zz44.s4', jsonb_build_array(jsonb_build_object('e', ev_z, 'g', gtok), jsonb_build_object('k', wcode)),
                            wcode, null, ev_z, gtok);
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.signup_id = s4;
    if jsonb_array_length(j) = 2
       and j -> 0 ->> 'kind' = 'event_invite' and j -> 0 ->> 'credited_profile' = ada::text and j -> 0 ->> 'credited_business' = biz::text
       and j -> 0 ->> 'guest_invite_id' = gid::text and j -> 0 ->> 'list_id' = lst::text and j -> 0 ->> 'event_id' = ev_z::text
       and j -> 0 ->> 'src_invite' = gtok::text and j -> 0 ->> 'proof' = 'proven'
       and j -> 1 ->> 'kind' = 'card' and j -> 1 ->> 'card_id' = wcard::text and j -> 1 ->> 'credited_profile' = ada::text
       and j -> 1 ->> 'credited_business' = biz::text
    then ok := ok + 1; else problems := problems || ('guest invite and business face: ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('guest invite and business face: ' || sqlerrm); end;
  reset role;

  -- 6. an invite handle credits its holder, claimed; an unknown card code is kept with no credit, claimed; a news wire
  --    door keeps its ids; identical neighbours count once
  begin
    s5 := pg_temp.zz44_join('zz44.s5', jsonb_build_array(
      jsonb_build_object('i', '@' || (select handle from public.profiles where id = bob), 'at', '2026-12-03T00:00:00Z'),
      jsonb_build_object('i', (select handle from public.profiles where id = bob), 'at', '2026-12-04T00:00:00Z'),
      jsonb_build_object('k', '00000000-0000-4000-8000-000000000044'),
      jsonb_build_object('ws', snd, 'wp', prm)));
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.signup_id = s5;
    if jsonb_array_length(j) = 3
       and j -> 0 ->> 'kind' = 'invite_link' and j -> 0 ->> 'credited_profile' = bob::text and j -> 0 ->> 'proof' = 'claimed'
       and (j -> 0 ->> 'claimed_at')::timestamptz = '2026-12-03T00:00:00Z'::timestamptz
       and j -> 1 ->> 'kind' = 'card' and j -> 1 ->> 'credited_profile' is null and j -> 1 ->> 'card_id' is null
       and j -> 1 ->> 'src_card_code' = '00000000-0000-4000-8000-000000000044' and j -> 1 ->> 'proof' = 'claimed'
       and j -> 2 ->> 'kind' = 'news_wire' and j -> 2 ->> 'wire_sender_id' = snd::text and j -> 2 ->> 'wire_promo_id' = prm::text
       and j -> 2 ->> 'credited_profile' is null
    then ok := ok + 1; else problems := problems || ('handle, unknown code, wire, neighbours: ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('handle, unknown code, wire, neighbours: ' || sqlerrm); end;
  reset role;

  -- 7. malformed and oversized lists never refuse the sign-up: bad entries are skipped; a list of nothing usable
  --    falls back to the src_* columns; not an array is set aside; 25 doors keep the first 20; one far too big is set
  --    aside; a plain sign-up with no door gets no rows
  begin
    miss := null;
    s6 := pg_temp.zz44_join('zz44.s6', jsonb_build_array('x', 7, jsonb_build_object('k', 'nope'), jsonb_build_object('t', 'abcdefgh'),
            jsonb_build_object('e', ev_b, 'at', 'not a time'), jsonb_build_object('wp', prm), '{}'::jsonb));
    if s6 is null or (select count(*) from public.signup_doors where signup_id = s6) <> 1
       or (select kind || coalesce(claimed_at::text, '-') from public.signup_doors where signup_id = s6) <> 'event-'
    then miss := concat_ws(', ', miss, 'bad entries'); end if;
    s7 := pg_temp.zz44_join('zz44.s7', jsonb_build_array('x', jsonb_build_object('k', 'nope')), code_a);
    if s7 is null or (select string_agg(kind, ',') from public.signup_doors where signup_id = s7) is distinct from 'card'
    then miss := concat_ws(', ', miss, 'nothing usable: no fallback'); end if;
    s8 := pg_temp.zz44_join('zz44.s8', jsonb_build_object('k', code_a), null, null, ev_b);
    if s8 is null or (select src_doors from public.signups where id = s8) is not null
       or (select string_agg(kind, ',') from public.signup_doors where signup_id = s8) is distinct from 'event'
    then miss := concat_ws(', ', miss, 'not an array'); end if;
    select jsonb_agg(jsonb_build_object('e', case when g % 2 = 0 then ev_b else ev_z end, 'at', '2026-12-01T00:00:00Z')) into big
    from generate_series(1, 25) g;
    s9 := pg_temp.zz44_join('zz44.s9', big);
    if s9 is null or (select count(*) from public.signup_doors where signup_id = s9) <> 20
       or (select jsonb_array_length(src_doors) from public.signups where id = s9) <> 20
    then miss := concat_ws(', ', miss, 'oversized: not 20'); end if;
    s10 := pg_temp.zz44_join('zz44.s10', jsonb_build_array(jsonb_build_object('e', ev_b, 'junk', repeat('z', 20000))), null, null, ev_b);
    if s10 is null or (select src_doors from public.signups where id = s10) is not null
       or (select count(*) from public.signup_doors where signup_id = s10) <> 1
    then miss := concat_ws(', ', miss, 'too big'); end if;
    s11 := pg_temp.zz44_join('zz44.s11');
    if s11 is null or exists (select 1 from public.signup_doors where signup_id = s11) then miss := concat_ws(', ', miss, 'plain sign-up'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('lists: ' || miss); end if;
  exception when others then problems := problems || ('lists: ' || sqlerrm); end;
  reset role;

  -- 8. the sign-up's own person is never credited (a former member coming back through their old card)
  begin
    em := (select email from auth.users where id = ada);
    perform private.signup_door_add(gen_random_uuid(), em, 1, jsonb_build_object('k', code_a), null);
    if exists (select 1 from public.signup_doors d join auth.users u on lower(u.email) = em where d.src_card_code = code_a
               and d.credited_profile is null and d.kind = 'card' and d.proof = 'proven')
    then ok := ok + 1; else problems := problems || 'the sign-up''s own person was credited'::text; end if;
  exception when others then problems := problems || ('own person: ' || sqlerrm); end;

  -- 9. a waiting sign-up keeps its rows; approving changes none of them
  begin
    select jsonb_agg(to_jsonb(d) order by d.id) into before_all from public.signup_doors d where d.signup_id in (s2, s3, s4);
    update public.signups set approved = true where id = s3;
    if jsonb_array_length(before_all) = 6 and not coalesce((select approved from public.signups where id = s2), false)
       and (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d where d.signup_id in (s2, s3, s4)) = before_all
    then ok := ok + 1; else problems := problems || 'a waiting or approved sign-up lost or changed its doors'::text; end if;
  exception when others then problems := problems || ('waiting: ' || sqlerrm); end;

  -- 10. the member's id is filled when the profile is made (from the sign-up profiles_joined picks), once
  begin
    s12 := pg_temp.zz44_join('zz44.s12', jsonb_build_array(jsonb_build_object('k', code_a), jsonb_build_object('e', ev_b)), null, null, ev_b);
    update public.signups set approved = true, welcome_sent_at = now() where id = s12;
    nu := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', nu, 'authenticated', 'authenticated', 'zz44.s12@example.test', now(), now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now());
    cl_nu := json_build_object('sub', nu, 'role', 'authenticated', 'email', 'zz44.s12@example.test')::text;
    perform set_config('request.jwt.claims', cl_nu, true); set local role authenticated;
    insert into public.profiles (id, handle, first_name, last_name, city, roles, about, locale, interests, host_interest, share_interest, searchable, card_photo, auto_accept)
    values (nu, 'zz44_new_' || substr(md5(random()::text), 1, 6), 'Zz44', 'New', 'Lima', 'Producer', '{}', 'en', '{}', 'no', 'busy', false, false, false);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (select joined_signup from public.profiles where id = nu) = s12
       and (select count(*) filter (where member_id = nu) from public.signup_doors where signup_id = s12) = 2
       and not exists (select 1 from public.signup_doors where member_id = nu and signup_id <> s12)
       and (select brought_in_by from public.profiles where id = nu) = bob
    then ok := ok + 1; else problems := problems || 'the member''s id wasn''t filled at profile creation'::text; end if;
  exception when others then problems := problems || ('member id: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 11. even the database owner (a function, the service) changes nothing once written: not the member's id again,
  --     not back to empty, no other column, no delete; the one fill is the only change, and only from empty
  begin
    miss := null;
    select jsonb_agg(to_jsonb(d) order by d.id) into j from public.signup_doors d;
    begin update public.signup_doors set member_id = ada where signup_id = s12; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'change the member'); end if;
    begin update public.signup_doors set member_id = null where signup_id = s12; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'empty the member'); end if;
    begin update public.signup_doors set credited_profile = cy where signup_id = s2; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'change the credit'); end if;
    begin update public.signup_doors set member_id = bob, proof = 'proven' where signup_id = s5; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'fill the member and change the proof'); end if;
    begin delete from public.signup_doors where signup_id = s2; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'delete'); end if;
    if (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d) is distinct from j then miss := concat_ws(', ', miss, 'rows changed'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('the owner can: ' || miss); end if;
  exception when others then problems := problems || ('owner changes: ' || sqlerrm); end;

  -- 12. the "can't"s: a stranger and a member (Cy, credited above) select, insert, update and delete nothing
  begin
    miss := null;
    for m in 1 .. 2 loop
      if m = 1 then perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
      else perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated; end if;
      begin select count(*) into n from public.signup_doors; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': select'); end if;
      begin insert into public.signup_doors (signup_id, position, kind, proof, credited_profile) values (s11, 1, 'card', 'proven', cy);
        get diagnostics n = row_count; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': insert'); end if;
      begin update public.signup_doors set credited_profile = cy; get diagnostics n = row_count; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': update'); end if;
      begin delete from public.signup_doors; get diagnostics n = row_count; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': delete'); end if;
      begin select count(*) into n from public.signups where src_doors is not null; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': read src_doors'); end if;
      reset role;
    end loop;
    perform set_config('request.jwt.claims', '{}', true);
    if to_regclass('public.signup_doors') is null then miss := concat_ws(', ', miss, 'no record'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('can: ' || miss); end if;
  exception when others then problems := problems || ('can''t: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 13. carried over: the sign-up made through Pre's card before the migration has one row from its single credit
  begin
    spre := (select id from public.signups where email = 'zz44.old@example.test');
    select to_jsonb(d) into carried from public.signup_doors d where d.signup_id = spre;
    if spre is null then skipped := skipped || 'carry-over (built without its before part)'::text;
    elsif carried ->> 'proof' = 'carried_over' and carried ->> 'kind' = 'card' and carried ->> 'credited_profile' = pre::text
       and carried ->> 'src_card_code' = code_p::text and (carried ->> 'position')::int = 1
       and (select count(*) from public.signup_doors where signup_id = spre) = 1
       and (carried ->> 'created_at')::timestamptz = (select created_at from public.signups where id = spre)
    then ok := ok + 1;
    elsif carried ->> 'proof' = 'proven' then skipped := skipped || 'carry-over (the migration was already there: the trigger wrote it)'::text;
    else problems := problems || ('carry-over: ' || coalesce(carried::text, 'no row')); end if;
  exception when others then problems := problems || ('carry-over: ' || sqlerrm); end;
  begin select jsonb_agg(to_jsonb(d) order by d.id) into before_all from public.signup_doors d;
  exception when others then before_all := null; end;

-- migration again

  -- 14. run twice: nothing changed, nothing written again; the live form still signs up after it
  begin
    s13 := pg_temp.zz44_join('zz44.s13', null, code_a);
    if (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d where d.signup_id <> s13) = before_all
       and (select count(*) from public.signup_doors where signup_id = s13) = 1
       and (select count(*) from pg_trigger where tgname in ('signups_doors_bound', 'signup_doors_write', 'signup_doors_member', 'signup_doors_kept') and not tgisinternal) = 4
    then ok := ok + 1; else problems := problems || 'running the migration again changed the record'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
