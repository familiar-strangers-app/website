-- Checks for the join_links_door migration (ticket 45): a business page is a door of its own; a second sign-up from an
-- email already on the list keeps its doors against the first (repeat_of) and changes nothing else; a new member is
-- connected to the owner of each proven card or share door, with the row a scan makes.
-- People (pg_temp.test_member): Ana (a business, Zz45 Records, and a work card at it), Cy (passes Ana's card on), Eve
-- (passes it on too, then leaves), Dan (leaves), Mo and Mia (scan Ana's cards through connect_by_card, and she accepts, to compare rows).
-- Joiners are made through pg_temp.zz45_join (the join form's insert, as a stranger) and pg_temp.zz45_profile (approved,
-- signed in, the profile form's insert, as the app does it).
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ana uuid; cy uuid; eve uuid; dan uuid; mo uuid; mia uuid; biz uuid; h_old text; h_new text; code_a uuid; card_a uuid; wcode uuid; wcard uuid; code_d uuid; tag_c text := 'zz45passc1'; tag_e text := 'zz45passe1'; sh_c uuid; sh_e uuid; spre uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid; s6 uuid; s7 uuid; s8 uuid; s9 uuid; s10 uuid; s11 uuid; sp uuid; sf uuid; npre uuid; n2 uuid; n3 uuid; n4 uuid; n5 uuid; n6 uuid; n7 uuid; n9 uuid; em text; em_f text; n int; m int; j jsonb; j2 jsonb; c1 jsonb; c2 jsonb; miss text; snap jsonb; snap2 jsonb; big jsonb; res text; cl text;

-- before:
  update private.join_form_settings set per_minute = 10000 where id;
  perform set_config('request.jwt.claims', '{}', true);
  -- the join form's insert, as a stranger; src_doors only when given
  create or replace function pg_temp.zz45_join(p_key text, p_doors jsonb default null, p_card uuid default null, p_tag text default null) returns uuid
  language plpgsql as $fn$
  declare em text := p_key || '@example.test'; sid uuid; saved text := current_setting('request.jwt.claims', true);
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    execute 'insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_card_code, src_tag, first_landing, utm, language'
      || case when p_doors is not null then ', src_doors' else '' end || ')
      values (''Zz45'', ''Joiner'', $1, ''Lima'', true, ''Yes'', $2, $3, ''/join.html'', ''{}'', ''en''' ||
      case when p_doors is not null then ', $4' else '' end || ')'
      using em, p_card, p_tag, p_doors;
    reset role;
    perform set_config('request.jwt.claims', coalesce(nullif(saved, ''), '{}'), true);
    select s.id into sid from public.signups s where s.email = em;
    return sid;
  end $fn$;
  ana := pg_temp.test_member('zz45.ana', 'Ana', p_business => 'Zz45 Records', p_work_email => true);
  select k.code, k.id into code_a, card_a from public.cards k where k.profile_id = ana and k.kind = 'personal';
  -- a sign-up made through Ana's card before the migration: its profile, made after, still connects
  spre := pg_temp.zz45_join('zz45.pre', jsonb_build_array(jsonb_build_object('k', code_a)), code_a);
-- end before

  update private.join_form_settings set per_minute = 10000 where id;
  perform set_config('request.jwt.claims', '{}', true);
  -- approved, signed in for the first time, the profile form's insert (as the member)
  create or replace function pg_temp.zz45_profile(p_key text) returns uuid
  language plpgsql as $fn$
  declare em text := p_key || '@example.test'; nu uuid := gen_random_uuid(); saved text := current_setting('request.jwt.claims', true);
  begin
    update public.signups set approved = true, welcome_sent_at = now() where email = em;
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', nu, 'authenticated', 'authenticated', em, now(), now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now());
    perform set_config('request.jwt.claims', json_build_object('sub', nu, 'role', 'authenticated', 'email', em)::text, true);
    set local role authenticated;
    insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable, card_photo, auto_accept)
    values (nu, 'zz45_' || substr(md5(random()::text), 1, 8), 'Zz45', 'New', 'Lima', 'Producer', 'en', false, false, false);
    reset role;
    perform set_config('request.jwt.claims', coalesce(nullif(saved, ''), '{}'), true);
    return nu;
  end $fn$;
  -- the join form's second call, as a stranger: what it answers, as text
  create or replace function pg_temp.zz45_repeat(p_email text, p_doors jsonb) returns text
  language plpgsql as $fn$
  declare saved text := current_setting('request.jwt.claims', true); r text;
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    execute 'select public.signup_repeat_doors($1, $2)::text' into r using p_email, p_doors;
    reset role;
    perform set_config('request.jwt.claims', coalesce(nullif(saved, ''), '{}'), true);
    return coalesce(nullif(r, ''), '(nothing)');   -- void reads as ''
  end $fn$;
  -- one connection between two people, as the row is (no id or times)
  create or replace function pg_temp.zz45_conn(a uuid, b uuid) returns jsonb
  language sql as $fn$
    select to_jsonb(x) - 'id' - 'created_at' - 'accepted_at' - 'requester' || jsonb_build_object('accepted', x.accepted_at is not null)
    from public.connections x where least(x.requester, x.addressee) = least(a, b) and greatest(x.requester, x.addressee) = greatest(a, b);
  $fn$;

  if ana is null then
    ana := pg_temp.test_member('zz45.ana', 'Ana', p_business => 'Zz45 Records', p_work_email => true);
    select k.code, k.id into code_a, card_a from public.cards k where k.profile_id = ana and k.kind = 'personal';
  end if;
  select k.code, k.id into wcode, wcard from public.cards k where k.profile_id = ana and k.kind <> 'personal' and k.work_email_id is not null limit 1;
  biz := (select b.id from public.businesses b where b.created_by = ana);
  cy := pg_temp.test_member('zz45.cy', 'Cy');
  eve := pg_temp.test_member('zz45.eve', 'Eve');
  dan := pg_temp.test_member('zz45.dan', 'Dan', p_work_email => true);
  mo := pg_temp.test_member('zz45.mo', 'Mo');
  mia := pg_temp.test_member('zz45.mia', 'Mia');
  select k.code into code_d from public.cards k where k.profile_id = dan and k.kind = 'personal';
  insert into public.card_shares (tag, card_id, sharer_id, method) values (tag_c, card_a, cy, 'pass_copy') returning id into sh_c;
  insert into public.card_shares (tag, card_id, sharer_id, method) values (tag_e, card_a, eve, 'pass_copy') returning id into sh_e;
  -- the business's handle changes: the old one is kept in private.business_handles
  h_old := (select handle from public.businesses where id = biz);
  h_new := 'zz45rec_' || substr(md5(random()::text), 1, 6);
  update public.businesses set handle = h_new where id = biz;

  -- 1. the record and the function: anon may only execute signup_repeat_doors; members may not; nobody reads or writes
  --    the record; the private functions are nobody's; the new columns have no grants
  begin
    if has_function_privilege('anon', 'public.signup_repeat_doors(text, jsonb)', 'execute')
       and not has_function_privilege('authenticated', 'public.signup_repeat_doors(text, jsonb)', 'execute')
       and (select prosecdef from pg_proc where oid = 'public.signup_repeat_doors(text, jsonb)'::regprocedure)
       and (select prorettype = 'void'::regtype from pg_proc where oid = 'public.signup_repeat_doors(text, jsonb)'::regprocedure)
       and not has_function_privilege('anon', 'private.signup_door_add(uuid, text, int, jsonb, timestamptz, uuid, uuid)', 'execute')
       and not has_function_privilege('authenticated', 'private.signup_door_add(uuid, text, int, jsonb, timestamptz, uuid, uuid)', 'execute')
       and not has_function_privilege('anon', 'private.signup_doors_connect()', 'execute')
       and not has_function_privilege('authenticated', 'private.signup_doors_connect()', 'execute')
       and not exists (select 1 from (values ('authenticated'), ('anon')) r(rl),
                         (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) o(op)
                       where has_table_privilege(r.rl, 'public.signup_doors', o.op))
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'signup_doors'
                       and grantee in ('authenticated', 'anon', 'PUBLIC'))
       and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'signup_doors')
       and (select relrowsecurity from pg_class where oid = 'public.signup_doors'::regclass)
       and not exists (select 1 from pg_constraint k where k.conrelid = 'public.signup_doors'::regclass and k.contype = 'f'
                       and (k.confrelid <> 'public.profiles'::regclass or k.confdeltype <> 'a'))
       and (select count(*) from pg_trigger where tgrelid = 'public.profiles'::regclass and tgname = 'signup_doors_connect' and not tgisinternal) = 1
    then ok := ok + 1; else problems := problems || 'grants, rules or trigger wrong'::text; end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 2. a business door: the current handle, an old one (as typed, any case, with @) and a mixed-case one are proven
  --    and credit the business, no person; an unknown handle is kept, claimed, with no credit; the sign-up's single
  --    credit stays as before (no src_* columns: website)
  begin
    s1 := pg_temp.zz45_join('zz45.s1', jsonb_build_array(jsonb_build_object('b', h_new, 'at', '2026-12-20T10:00:00Z'),
            jsonb_build_object('b', '@' || upper(h_old)), jsonb_build_object('b', 'zz45nobody_x'), jsonb_build_object('b', 'bad handle!')));
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.signup_id = s1;
    if s1 is not null and jsonb_array_length(j) = 3
       and j -> 0 ->> 'kind' = 'business' and j -> 0 ->> 'proof' = 'proven' and j -> 0 ->> 'credited_business' = biz::text
       and j -> 0 ->> 'credited_profile' is null and j -> 0 ->> 'src_business' = h_new
       and (j -> 0 ->> 'claimed_at')::timestamptz = '2026-12-20T10:00:00Z'::timestamptz
       and j -> 1 ->> 'kind' = 'business' and j -> 1 ->> 'proof' = 'proven' and j -> 1 ->> 'credited_business' = biz::text
       and j -> 1 ->> 'src_business' = upper(h_old)
       and j -> 2 ->> 'kind' = 'business' and j -> 2 ->> 'proof' = 'claimed' and j -> 2 ->> 'credited_business' is null
       and j -> 2 ->> 'credited_profile' is null and j -> 2 ->> 'src_business' = 'zz45nobody_x'
       and j -> 0 ->> 'repeat_of' is null
       and (select came_via = 'website' and brought_by is null from public.signups where id = s1)
    then ok := ok + 1; else problems := problems || ('business door: ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('business door: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 3. the old form (no b, no repeat call) still signs up: one card door from its src_* columns; a plain one, none
  begin
    s2 := pg_temp.zz45_join('zz45.s2', null, code_a);
    s3 := pg_temp.zz45_join('zz45.s3');
    if s2 is not null and s3 is not null
       and (select string_agg(kind || proof, ',') from public.signup_doors where signup_id = s2) = 'cardproven'
       and not exists (select 1 from public.signup_doors where signup_id = s3)
       and (select came_via = 'card' and brought_by = ana from public.signups where id = s2)
    then ok := ok + 1; else problems := problems || 'the old form no longer signs up as before'::text; end if;
  exception when others then problems := problems || ('old form: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 4. a repeat on a waiting sign-up: kept against it (repeat_of), as one attempt with its own id, resolved like any
  --    door, no member yet; its first doors, its credit, nobody's connections change; the answer is nothing
  begin
    s4 := pg_temp.zz45_join('zz45.s4', jsonb_build_array(jsonb_build_object('e', null, 'k', code_a)), code_a);
    select jsonb_agg(to_jsonb(d) order by d.id) into snap from public.signup_doors d where d.signup_id = s4;
    snap2 := (select to_jsonb(s) from public.signups s where s.id = s4);
    n := (select count(*) from public.connections);
    res := pg_temp.zz45_repeat('  ZZ45.S4@example.test ', jsonb_build_array(jsonb_build_object('k', code_a, 't', tag_c, 'at', '2026-12-20T11:00:00Z'),
             jsonb_build_object('b', h_new), jsonb_build_object('b', h_new), jsonb_build_object('k', 'nope')));
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.repeat_of = s4;
    if res = '(nothing)' and jsonb_array_length(j) = 2
       and j -> 0 ->> 'signup_id' = j -> 1 ->> 'signup_id' and j -> 0 ->> 'signup_id' <> s4::text
       and not exists (select 1 from public.signups where id = (j -> 0 ->> 'signup_id')::uuid)
       and j -> 0 ->> 'kind' = 'share' and j -> 0 ->> 'credited_profile' = cy::text and j -> 0 ->> 'share_id' = sh_c::text
       and j -> 0 ->> 'proof' = 'proven' and (j -> 0 ->> 'claimed_at')::timestamptz = '2026-12-20T11:00:00Z'::timestamptz
       and j -> 0 ->> 'member_id' is null and (j -> 0 ->> 'created_at')::timestamptz = now()
       and j -> 1 ->> 'kind' = 'business' and j -> 1 ->> 'credited_business' = biz::text and (j -> 1 ->> 'position')::int = 2
       and (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d where d.signup_id = s4) = snap
       and (select to_jsonb(s) from public.signups s where s.id = s4) = snap2
       and (select count(*) from public.connections) = n
    then ok := ok + 1; else problems := problems || ('repeat, waiting: ' || res || ' ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('repeat, waiting: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 5. a repeat on a member's email (Ana): the member's id filled; her sign-up's credit, her brought_in_by, her own
  --    doors and her connections unchanged; nobody connected (the door names Dan's card); the answer is nothing
  begin
    em := (select email from auth.users where id = ana);
    sp := (select joined_signup from public.profiles where id = ana);
    snap := (select jsonb_build_object('s', to_jsonb(s), 'b', (select brought_in_by from public.profiles where id = ana),
              'd', (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d where d.signup_id = s.id))
             from public.signups s where s.id = sp);
    n := (select count(*) from public.connections where ana in (requester, addressee));
    m := (select count(*) from public.connections);
    res := pg_temp.zz45_repeat(em, jsonb_build_array(jsonb_build_object('k', code_d)));
    select jsonb_agg(to_jsonb(d) order by d.position) into j from public.signup_doors d where d.repeat_of = sp;
    if res = '(nothing)' and jsonb_array_length(j) = 1 and j -> 0 ->> 'member_id' = ana::text
       and j -> 0 ->> 'kind' = 'card' and j -> 0 ->> 'credited_profile' = dan::text
       and (select jsonb_build_object('s', to_jsonb(s), 'b', (select brought_in_by from public.profiles where id = ana),
              'd', (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d where d.signup_id = s.id))
            from public.signups s where s.id = sp) = snap
       and (select count(*) from public.connections where ana in (requester, addressee)) = n
       and (select count(*) from public.connections) = m
       and pg_temp.zz45_conn(ana, dan) is null
    then ok := ok + 1; else problems := problems || ('repeat, member: ' || res || ' ' || coalesce(j::text, 'no rows')); end if;
  exception when others then problems := problems || ('repeat, member: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 6. nothing stored, the same answer: an email not on the list; a former member's old email and its scrambled one;
  --    no list, not a list, nothing usable; no email
  begin
    miss := null;
    n := (select count(*) from public.signup_doors);
    res := pg_temp.zz45_repeat('zz45.nobody@example.test', jsonb_build_array(jsonb_build_object('k', code_a)));
    if res <> '(nothing)' then miss := concat_ws(', ', miss, 'unknown answered ' || res); end if;
    em_f := (select email from auth.users where id = mia);
    sf := (select joined_signup from public.profiles where id = mia);
    delete from auth.users where id = mia;   -- Mia leaves: her sign-up's email is scrambled
    if (select email from public.signups where id = sf) not like 'former-%@former.invalid' then miss := concat_ws(', ', miss, 'not scrambled'); end if;
    res := pg_temp.zz45_repeat(em_f, jsonb_build_array(jsonb_build_object('k', code_a)));
    if res <> '(nothing)' then miss := concat_ws(', ', miss, 'former answered ' || res); end if;
    res := pg_temp.zz45_repeat((select email from public.signups where id = sf), jsonb_build_array(jsonb_build_object('k', code_a)));
    if res <> '(nothing)' then miss := concat_ws(', ', miss, 'scrambled answered ' || res); end if;
    res := pg_temp.zz45_repeat('zz45.s4@example.test', null);
    res := pg_temp.zz45_repeat('zz45.s4@example.test', jsonb_build_object('k', code_a));
    res := pg_temp.zz45_repeat('zz45.s4@example.test', jsonb_build_array('x', 7, jsonb_build_object('t', 'abcdefgh')));
    res := pg_temp.zz45_repeat(null, jsonb_build_array(jsonb_build_object('k', code_a)));
    if res <> '(nothing)' then miss := concat_ws(', ', miss, 'no email answered ' || res); end if;
    if (select count(*) from public.signup_doors) <> n then miss := concat_ws(', ', miss, 'rows stored'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('repeat, nothing stored: ' || miss); end if;
  exception when others then problems := problems || ('repeat, nothing stored: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 7. the caps: 25 doors in a call keep 20; a sign-up keeps at most 100 repeat doors (the call that reaches it keeps
  --    what fits, the next keeps nothing); the brake: a full minute keeps nothing
  begin
    miss := null;
    s5 := pg_temp.zz45_join('zz45.s5');
    select jsonb_agg(jsonb_build_object('b', 'zz45cap' || g)) into big from generate_series(1, 25) g;
    res := pg_temp.zz45_repeat('zz45.s5@example.test', big);
    if (select count(*) from public.signup_doors where repeat_of = s5) <> 20 then miss := concat_ws(', ', miss, 'not 20 a call'); end if;
    for m in 1 .. 3 loop res := pg_temp.zz45_repeat('zz45.s5@example.test', big); end loop;
    -- 80 kept; 15 more, then 25 (5 fit), then 25 (none)
    select jsonb_agg(jsonb_build_object('b', 'zz45cap' || g)) into j from generate_series(1, 15) g;
    res := pg_temp.zz45_repeat('zz45.s5@example.test', j);
    res := pg_temp.zz45_repeat('zz45.s5@example.test', big);
    if (select count(*) from public.signup_doors where repeat_of = s5) <> 100 then miss := concat_ws(', ', miss, 'not 100: '
      || (select count(*) from public.signup_doors where repeat_of = s5)); end if;
    res := pg_temp.zz45_repeat('zz45.s5@example.test', big);
    if res <> '(nothing)' or (select count(*) from public.signup_doors where repeat_of = s5) <> 100 then miss := concat_ws(', ', miss, 'past 100'); end if;
    if (select count(distinct signup_id) from public.signup_doors where repeat_of = s5) <> 6 then miss := concat_ws(', ', miss, 'attempts'); end if;
    s6 := pg_temp.zz45_join('zz45.s6');
    update private.join_form_settings set per_minute = 1 where id;
    res := pg_temp.zz45_repeat('zz45.s6@example.test', jsonb_build_array(jsonb_build_object('k', code_a)));
    update private.join_form_settings set per_minute = 10000 where id;
    if res <> '(nothing)' or exists (select 1 from public.signup_doors where repeat_of = s6) then miss := concat_ws(', ', miss, 'brake'); end if;
    res := pg_temp.zz45_repeat('zz45.s6@example.test', jsonb_build_array(jsonb_build_object('k', code_a)));
    if not exists (select 1 from public.signup_doors where repeat_of = s6) then miss := concat_ws(', ', miss, 'after the brake'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('caps: ' || miss); end if;
  exception when others then problems := problems || ('caps: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  update private.join_form_settings set per_minute = 10000 where id;

  -- 8. a card door connects the new member to the card's owner (a sign-up made before the migration too): accepted,
  --    a scan, no share; a first_links row appears; the repeats of that sign-up connect nobody, and get the member's id
  begin
    if spre is null then spre := pg_temp.zz45_join('zz45.pre', jsonb_build_array(jsonb_build_object('k', code_a)), code_a); end if;
    res := pg_temp.zz45_repeat('zz45.pre@example.test', jsonb_build_array(jsonb_build_object('k', code_d)));
    npre := pg_temp.zz45_profile('zz45.pre');
    c1 := pg_temp.zz45_conn(npre, ana);
    if (select joined_signup from public.profiles where id = npre) = spre
       and c1 ->> 'status' = 'accepted' and c1 ->> 'source' = 'scan' and c1 ->> 'addressee' = ana::text and (c1 ->> 'accepted')::boolean
       and c1 ->> 'via_share' is null and c1 ->> 'face_id' is null
       and exists (select 1 from public.connections x where x.requester = npre and x.addressee = ana)
       and exists (select 1 from public.first_links f where f.member_a = least(npre, ana) and f.member_b = greatest(npre, ana)
                   and f.source = 'scan' and f.requester = npre)
       and pg_temp.zz45_conn(npre, dan) is null
       and (select count(*) from public.connections where npre in (requester, addressee)) = 1
       -- its repeat, kept while it waited, gets the member's id when the profile is made
       and (select count(*) filter (where member_id = npre) from public.signup_doors where repeat_of = spre) = 1
    then ok := ok + 1; else problems := problems || ('card door: ' || coalesce(c1::text, 'no connection')); end if;
  exception when others then problems := problems || ('card door: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 9. a pass-on share door connects to the card's owner with via_share and the introduction, the same row (column by
  --    column) an accepted scan through connect_by_card leaves for the same card and share; a work card the same, with its face
  begin
    miss := null;
    s7 := pg_temp.zz45_join('zz45.s7', jsonb_build_array(jsonb_build_object('k', code_a, 't', tag_c)), code_a, tag_c);
    n2 := pg_temp.zz45_profile('zz45.s7');
    c1 := pg_temp.zz45_conn(n2, ana);
    perform set_config('request.jwt.claims', json_build_object('sub', mo, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.connect_by_card((select handle from public.profiles where id = ana), code_a, null, tag_c);
    perform set_config('request.jwt.claims', json_build_object('sub', ana, 'role', 'authenticated')::text, true);
    perform public.connection_accept((select id from public.connections where requester = mo and addressee = ana));
    reset role; perform set_config('request.jwt.claims', '{}', true);
    c2 := pg_temp.zz45_conn(mo, ana);
    if c1 is null or c1 is distinct from c2 then miss := concat_ws(', ', miss, 'share row ' || coalesce(c1::text, '-') || ' vs ' || coalesce(c2::text, '-')); end if;
    if c1 ->> 'via_share' is distinct from sh_c::text then miss := concat_ws(', ', miss, 'no via_share'); end if;
    if not exists (select 1 from public.introductions i where i.introducer = cy and i.person_a = ana and i.person_b = n2)
       or not exists (select 1 from public.introductions i where i.introducer = cy and i.person_a = ana and i.person_b = mo)
    then miss := concat_ws(', ', miss, 'introduction'); end if;
    s8 := pg_temp.zz45_join('zz45.s8', jsonb_build_array(jsonb_build_object('k', wcode)), wcode);
    n3 := pg_temp.zz45_profile('zz45.s8');
    c1 := pg_temp.zz45_conn(n3, ana);
    perform set_config('request.jwt.claims', json_build_object('sub', cy, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.connect_by_card((select handle from public.profiles where id = ana), wcode, null, null);
    perform set_config('request.jwt.claims', json_build_object('sub', ana, 'role', 'authenticated')::text, true);
    perform public.connection_accept((select id from public.connections where requester = cy and addressee = ana));
    reset role; perform set_config('request.jwt.claims', '{}', true);
    c2 := pg_temp.zz45_conn(cy, ana);
    if c1 is null or c1 is distinct from c2 or c1 ->> 'face_id' is null then
      miss := concat_ws(', ', miss, 'work card row ' || coalesce(c1::text, '-') || ' vs ' || coalesce(c2::text, '-')); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('share and work card: ' || miss); end if;
  exception when others then problems := problems || ('share and work card: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 10. connects nobody: a claimed door (an invite handle, an unknown code), a business door, an event door
  begin
    s9 := pg_temp.zz45_join('zz45.s9', jsonb_build_array(jsonb_build_object('i', (select handle from public.profiles where id = ana)),
            jsonb_build_object('k', '00000000-0000-4000-8000-000000000045'), jsonb_build_object('b', h_new)));
    n4 := pg_temp.zz45_profile('zz45.s9');
    if (select count(*) from public.signup_doors where signup_id = s9) = 3
       and not exists (select 1 from public.connections where n4 in (requester, addressee))
       and (select joined_signup from public.profiles where id = n4) = s9
    then ok := ok + 1; else problems := problems || 'a claimed or business door connected someone'::text; end if;
  exception when others then problems := problems || ('claimed: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 11. a former owner is skipped and the profile still made; a former pass-on sharer doesn't stop the profile (the
  --     connection made, no introduction)
  begin
    miss := null;
    s10 := pg_temp.zz45_join('zz45.s10', jsonb_build_array(jsonb_build_object('k', code_d), jsonb_build_object('k', code_a, 't', tag_e)), code_a, tag_e);
    delete from auth.users where id = dan;
    delete from auth.users where id = eve;
    if (select count(*) from public.profiles where id in (dan, eve) and deleted_at is not null) <> 2 then miss := concat_ws(', ', miss, 'not former'); end if;
    n5 := pg_temp.zz45_profile('zz45.s10');
    if n5 is null or not exists (select 1 from public.profiles where id = n5) then miss := concat_ws(', ', miss, 'no profile'); end if;
    if pg_temp.zz45_conn(n5, dan) is not null then miss := concat_ws(', ', miss, 'connected to a former owner'); end if;
    if pg_temp.zz45_conn(n5, ana) ->> 'via_share' is distinct from sh_e::text then miss := concat_ws(', ', miss, 'share connection missing'); end if;
    if exists (select 1 from public.introductions i where i.introducer = eve and n5 in (i.person_a, i.person_b)) then miss := concat_ws(', ', miss, 'introduction made'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('former: ' || miss); end if;
  exception when others then problems := problems || ('former: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 12. an existing connection is left exactly as it is: the card door connects, the share door after it to the same
  --     owner changes nothing (no via_share, no introduction); the member's own card connects nobody
  begin
    s11 := pg_temp.zz45_join('zz45.s11', jsonb_build_array(jsonb_build_object('k', code_a), jsonb_build_object('k', code_a, 't', tag_c)), code_a, tag_c);
    n7 := pg_temp.zz45_profile('zz45.s11');
    c1 := pg_temp.zz45_conn(n7, ana);
    if c1 ->> 'via_share' is null and c1 ->> 'status' = 'accepted'
       and (select count(*) from public.connections where n7 in (requester, addressee)) = 1
       and not exists (select 1 from public.introductions i where i.person_b = n7 or i.person_a = n7)
    then ok := ok + 1; else problems := problems || ('existing connection: ' || coalesce(c1::text, 'none')); end if;
  exception when others then problems := problems || ('existing connection: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 13. the "can't"s: a stranger and a member read and write no door; a member can't call the repeat function
  begin
    miss := null;
    for m in 1 .. 2 loop
      if m = 1 then perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', cy, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin select count(*) into n from public.signup_doors; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': select'); end if;
      begin insert into public.signup_doors (signup_id, position, kind, proof, repeat_of) values (s3, 1, 'business', 'proven', s3);
        get diagnostics n = row_count; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': insert'); end if;
      begin update public.signup_doors set repeat_of = null where repeat_of is not null; get diagnostics n = row_count; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': update'); end if;
      begin delete from public.signup_doors where repeat_of is not null; get diagnostics n = row_count; exception when others then n := 0; end;
      if n > 0 then miss := concat_ws(', ', miss, m || ': delete'); end if;
      if m = 2 then
        begin perform public.signup_repeat_doors('zz45.s3@example.test', jsonb_build_array(jsonb_build_object('k', code_a))); n := 1;
        exception when others then n := 0; end;
        if n > 0 then miss := concat_ws(', ', miss, 'a member called the repeat'); end if;
      end if;
      reset role;
    end loop;
    perform set_config('request.jwt.claims', '{}', true);
    -- the owner can't change or delete a repeat door either
    begin update public.signup_doors set repeat_of = null where repeat_of = s4; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'owner changed a repeat'); end if;
    begin delete from public.signup_doors where repeat_of = s4; get diagnostics n = row_count; exception when others then n := 0; end;
    if n > 0 then miss := concat_ws(', ', miss, 'owner deleted a repeat'); end if;
    if not exists (select 1 from public.signup_doors where repeat_of is not null) then miss := concat_ws(', ', miss, 'no repeats'); end if;
    if exists (select 1 from public.signup_doors where repeat_of = s3) then miss := concat_ws(', ', miss, 'a repeat stored for s3'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('can: ' || miss); end if;
  exception when others then problems := problems || ('can''t: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  begin select jsonb_agg(to_jsonb(d) order by d.id) into snap from public.signup_doors d;
  exception when others then snap := null; end;

-- migration again

  -- 14. run twice: nothing changed; a sign-up, a business door, a repeat and a connection still work after it
  begin
    s11 := pg_temp.zz45_join('zz45.twice', jsonb_build_array(jsonb_build_object('b', h_old), jsonb_build_object('k', code_a)));
    res := pg_temp.zz45_repeat('zz45.twice@example.test', jsonb_build_array(jsonb_build_object('b', h_new)));
    n9 := pg_temp.zz45_profile('zz45.twice');
    if (select jsonb_agg(to_jsonb(d) order by d.id) from public.signup_doors d where d.signup_id <> s11 and d.repeat_of is distinct from s11) = snap
       and (select string_agg(kind || proof, ',' order by position) from public.signup_doors where signup_id = s11) = 'businessproven,cardproven'
       and (select count(*) from public.signup_doors where repeat_of = s11) = 1
       and pg_temp.zz45_conn(n9, ana) ->> 'status' = 'accepted'
       and (select count(*) from pg_trigger where tgname in ('signups_doors_bound', 'signup_doors_write', 'signup_doors_member', 'signup_doors_kept', 'signup_doors_connect') and not tgisinternal) = 5
       and (select count(*) from pg_constraint where conrelid = 'public.signup_doors'::regclass and conname = 'signup_doors_kind_check' and pg_get_constraintdef(oid) like '%business%') = 1
    then ok := ok + 1; else problems := problems || 'running the migration again changed something'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
