-- Checks for the find_three_choices migration (new-look 104 part 2): three choices, and "Find me by email" by itself.
-- People. Before the migration, as old rows: Mov (the middle choice, handle tick off, email on), Any (on 'anyone', handle
--   tick off), Noh (on 'nobody', handle tick off), Key (the middle choice, both as a new member has them).
--   Tar is the one looked for, with a work email. Val looks and isn't connected; Con is connected to Tar; Mara has a business,
--   an event and Tar's address as a contact. Nell has a sign-in and no profile.
--   1. the rows that moved, and searchable in step with the choice on every row
--   2. each choice with the switch on and off: by @handle, by the sign-in email, by the work email, in the directory. An
--      email finds only someone the asker sees in full; to anyone else the answer is the one for an address nobody has
--   3. the same with Tar on hold, and with a block either way
--   4. a save from a copy of the app that still sends the tick, and from one that doesn't
--   5. an event invite to a contact with Tar's address, and Tar's own guest link, both ways of the switch
--   6. who can call what
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: mov uuid; any_ uuid; noh uuid; key_ uuid; tar uuid; val uuid; con uuid; ma uuid; nel uuid := gen_random_uuid(); kid uuid := gen_random_uuid(); ev uuid; oc uuid; tk uuid; bz uuid; hnd text; txt text; got text; want text; n int; j jsonb; j2 jsonb; r record; em text;
-- before:
  mov := pg_temp.test_member('zz104.mov', 'Mov', 'Zzthree');
  any_ := pg_temp.test_member('zz104.any', 'Any', 'Zzthree', p_searchable => true);
  noh := pg_temp.test_member('zz104.noh', 'Noh', 'Zzthree');
  key_ := pg_temp.test_member('zz104.key', 'Key', 'Zzthree');
  update public.profiles set find_level = 'exact', find_by_handle = false, find_by_email = true where id = mov;
  update public.profiles set find_level = 'anyone', find_by_handle = false where id = any_;
  update public.profiles set find_level = 'nobody', find_by_handle = false where id = noh;
-- end before
-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  -- one member's saves and calls, as the app makes them
  create or replace function pg_temp.f3_as(p uuid) returns void language plpgsql as $f$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated; end $f$;
  create or replace function pg_temp.f3_out() returns void language plpgsql as $f$ begin
    reset role; perform set_config('request.jwt.claims', '{}', true); end $f$;
  -- what find_member gives p_me for p_q about p_who: 'none', 'name' (no city, role or business) or 'full'; and by what
  create or replace function pg_temp.f3_find(p_me uuid, p_who uuid, p_q text, out o text) language plpgsql as $f$ begin
    perform pg_temp.f3_as(p_me);
    select case when f.city is null and f.roles is null and f.company is null and f.aka is null then 'name' when f.city = 'Zz104 town' then 'full' else 'odd' end
      || case when f.matched = case when p_q like '@%' then 'handle' else 'email' end and f.first_name = 'Tar' and f.handle is not null then '' else ' odd' end
    into o from public.find_member(p_q) f where f.id = p_who;
    o := coalesce(o, 'none');
    perform pg_temp.f3_out();
  exception when others then perform pg_temp.f3_out(); o := 'error ' || sqlerrm; end $f$;
  -- a member's own save, and how the row stands after it: the choice, handle, email, searchable
  create or replace function pg_temp.f3_save(p_me uuid, p_set text, out o text) language plpgsql as $f$ begin
    perform pg_temp.f3_as(p_me);
    execute 'update public.profiles set ' || p_set || ' where id = $1' using p_me;
    perform pg_temp.f3_out();
    select concat_ws(' ', p.find_level, p.find_by_handle, p.find_by_email, p.searchable) into o from public.profiles p where p.id = p_me;
  exception when others then perform pg_temp.f3_out(); o := 'error ' || sqlerrm; end $f$;

  -- 1. the rows that moved
  for r in select * from (values ('handle tick off on the middle choice', mov, 'nobody t t f'), ('handle tick off on anyone', any_, 'anyone t f t'),
      ('handle tick off on nobody', noh, 'nobody t f f'), ('nothing to move', key_, 'exact t f f')) v(label, who, want) loop
    select concat_ws(' ', p.find_level, p.find_by_handle, p.find_by_email, p.searchable) into txt from public.profiles p where p.id = r.who;
    if txt = r.want then ok := ok + 1; else problems := problems || format('1 %s: %s', r.label, coalesce(txt, 'null')); end if;
  end loop;
  select count(*) into n from public.profiles where deleted_at is null and find_by_handle is not true;
  if n = 0 then ok := ok + 1; else problems := problems || format('1 %s members with the handle tick off', n); end if;
  select count(*) into n from public.profiles where searchable is distinct from (coalesce(find_level, 'exact') = 'anyone');
  if n = 0 then ok := ok + 1; else problems := problems || format('1 searchable disagrees with the choice on %s rows', n); end if;

  tar := pg_temp.test_member('zz104.tar', 'Tar', 'Zzthree', p_business => 'Zz104 Tarco', p_work_email => true);
  val := pg_temp.test_member('zz104.val', 'Val', 'Zzthree');
  con := pg_temp.test_member('zz104.con', 'Con', 'Zzthree');
  ma := pg_temp.test_member('zz104.ma', 'Mara', 'Zzthree', p_business => 'Zz104 Main');
  update public.profiles set city = 'Zz104 town', roles = 'Zz104 role' where id = tar;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (tar, con, 'accepted', 'app', now());
  select '@' || handle into hnd from public.profiles where id = tar;
  select email into em from public.work_emails where profile_id = tar;
  if em is not null then ok := ok + 1; else problems := problems || 'no work email to try'::text; end if;

  -- 2. each choice, with the switch on and off. For Val, then for Con: @handle, sign-in email, work email; then the directory
  for r in select * from (values
      ('anyone', true, 'full full full, full full full, listed'), ('anyone', false, 'full none none, full none none, listed'),
      ('exact', true, 'name none none, full full full, not'), ('exact', false, 'name none none, full none none, not'),
      ('nobody', true, 'none none none, full none none, not'), ('nobody', false, 'none none none, full none none, not')) v(lvl, sw, want) loop
    txt := pg_temp.f3_save(tar, format('find_level = %L, find_by_email = %L', r.lvl, r.sw));
    got := concat_ws(' ', pg_temp.f3_find(val, tar, hnd), pg_temp.f3_find(val, tar, 'zz104.tar@example.test'), pg_temp.f3_find(val, tar, em)) || ', '
      || concat_ws(' ', pg_temp.f3_find(con, tar, upper(hnd)), pg_temp.f3_find(con, tar, ' ZZ104.tar@Example.test '), pg_temp.f3_find(con, tar, em)) || ', ';
    begin
      perform pg_temp.f3_as(val);
      j := public.directory_table('Zz104 town');
      perform pg_temp.f3_out();
      got := got || case when j::text like '%' || tar || '%' then 'listed' else 'not' end;
    exception when others then perform pg_temp.f3_out(); got := got || sqlerrm; end;
    if got = r.want then ok := ok + 1; else problems := problems || format('2 %s, switch %s: %s (%s)', r.lvl, r.sw, got, txt); end if;
    if private.found_by_email(tar) = (r.sw and r.lvl <> 'nobody') then ok := ok + 1; else problems := problems || format('2 found_by_email, %s, switch %s', r.lvl, r.sw); end if;
  end loop;
  -- the middle choice, switch on, asked by a stranger: the very answer an address nobody has gets, for either address
  begin
    perform pg_temp.f3_save(tar, 'find_level = ''exact'', find_by_email = true');
    perform pg_temp.f3_as(val);
    select jsonb_build_array((select jsonb_agg(to_jsonb(f)) from public.find_member('zz104.tar@example.test') f), (select jsonb_agg(to_jsonb(f)) from public.find_member(em) f),
      (select jsonb_agg(to_jsonb(f)) from public.find_member('zz104.nobody@example.test') f)) into j;
    perform pg_temp.f3_out();
    if j = '[null, null, null]' then ok := ok + 1; else problems := problems || '2 a stranger can tell a member''s address from one nobody has'::text; end if;
  exception when others then perform pg_temp.f3_out(); problems := problems || ('2 a stranger''s answer: ' || sqlerrm); end;
  -- a row the trigger never filled: the middle choice, switch off
  begin
    alter table public.profiles disable trigger profiles_find_level;
    update public.profiles set find_level = null, find_by_handle = null, find_by_email = null where id = tar;
    alter table public.profiles enable trigger profiles_find_level;
    got := pg_temp.f3_find(val, tar, hnd) || ' ' || pg_temp.f3_find(val, tar, 'zz104.tar@example.test');
    if got = 'name none' then ok := ok + 1; else problems := problems || ('2 empty values: ' || got); end if;
  exception when others then problems := problems || ('2 empty values: ' || sqlerrm); end;
  -- an address nobody has, half of one, and a former or missing profile
  perform pg_temp.f3_save(tar, 'find_level = ''anyone'', find_by_email = true');
  got := concat_ws(' ', pg_temp.f3_find(val, tar, 'zz104.nobody@example.test'), pg_temp.f3_find(val, tar, 'zz104.tar@example'), pg_temp.f3_find(tar, tar, 'zz104.tar@example.test'));
  if got = 'none none none' then ok := ok + 1; else problems := problems || ('2 not an exact address, or your own: ' || got); end if;
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', nel, 'authenticated', 'authenticated', 'zz104.nell@example.test', now(), '{}', '{}', now(), now());
  got := pg_temp.f3_find(nel, tar, hnd) || ' ' || pg_temp.f3_find(nel, tar, 'zz104.tar@example.test');
  if got = 'none none' then ok := ok + 1; else problems := problems || ('2 asked by someone with no profile: ' || got); end if;

  -- 3. on hold: found by nobody, connected or not. A block either way: the exact ways answer as they did, and the business way leaves Tar out
  for r in select * from (values ('anyone'), ('exact')) v(lvl) loop
    perform pg_temp.f3_save(tar, format('find_level = %L, find_by_email = true', r.lvl));
    txt := concat_ws(' ', pg_temp.f3_find(val, tar, hnd), pg_temp.f3_find(val, tar, 'zz104.tar@example.test'), pg_temp.f3_find(val, tar, em));
    begin
      insert into private.account_holds (member) values (tar);
      got := concat_ws(' ', pg_temp.f3_find(val, tar, hnd), pg_temp.f3_find(val, tar, 'zz104.tar@example.test'), pg_temp.f3_find(val, tar, em),
        pg_temp.f3_find(con, tar, hnd), pg_temp.f3_find(con, tar, 'zz104.tar@example.test'), pg_temp.f3_find(con, tar, em));
      raise exception using errcode = 'P0099', message = got;
    exception when sqlstate 'P0099' then
      if sqlerrm = 'none none none none none none' then ok := ok + 1; else problems := problems || format('3 on hold, %s: %s', r.lvl, sqlerrm); end if;
    when others then problems := problems || format('3 on hold, %s: %s', r.lvl, sqlerrm); end;
    for n in 1..2 loop
      begin
        insert into private.person_blocks (blocker, blocked) values (case n when 1 then tar else val end, case n when 1 then val else tar end);
        got := concat_ws(' ', pg_temp.f3_find(val, tar, hnd), pg_temp.f3_find(val, tar, 'zz104.tar@example.test'), pg_temp.f3_find(val, tar, em));
        perform pg_temp.f3_as(val);
        got := got || case when exists (select 1 from public.find_member('Zz104 Tarco') f where f.id = tar) then ' by the business' else '' end;
        perform pg_temp.f3_out();
        raise exception using errcode = 'P0099', message = got;
      exception when sqlstate 'P0099' then
        if sqlerrm = txt || (case when n = 1 and r.lvl = 'anyone' then ' by the business' else '' end) then ok := ok + 1; else problems := problems || format('3 a block, way %s, %s: %s, without it %s', n, r.lvl, sqlerrm, txt); end if;
      when others then perform pg_temp.f3_out(); problems := problems || format('3 a block, way %s, %s: %s', n, r.lvl, sqlerrm); end;
    end loop;
  end loop;

  -- 4. saves. A copy of the app that still has the tick sends all three; this one sends the one thing that changed
  for r in select * from (values
      ('old: the email tick, by someone who was moved', 'nobody', true, 'find_level = ''exact'', find_by_handle = false, find_by_email = true', 'nobody t t f'),
      ('old: the handle tick on again', 'nobody', false, 'find_level = ''exact'', find_by_handle = true, find_by_email = false', 'exact t f f'),
      ('old: the handle tick off', 'exact', true, 'find_level = ''exact'', find_by_handle = false, find_by_email = true', 'nobody t t f'),
      ('old: anyone, with the tick off', 'exact', false, 'find_level = ''anyone'', find_by_handle = false, find_by_email = false', 'anyone t f t'),
      ('old: nobody, with the tick off', 'anyone', true, 'find_level = ''nobody'', find_by_handle = false, find_by_email = true', 'nobody t t f'),
      ('older: the search switch on', 'exact', true, 'searchable = true', 'anyone t t t'),
      ('older: the search switch off', 'anyone', false, 'searchable = false', 'exact t f f'),
      ('the third choice', 'anyone', true, 'find_level = ''nobody''', 'nobody t t f'),
      ('back to the middle choice', 'nobody', true, 'find_level = ''exact''', 'exact t t f'),
      ('to the first choice', 'nobody', false, 'find_level = ''anyone''', 'anyone t f t'),
      ('the switch on', 'exact', false, 'find_by_email = true', 'exact t t f'),
      ('the switch off', 'anyone', true, 'find_by_email = false', 'anyone t f t'),
      ('something else entirely', 'nobody', true, 'card_photo = true', 'nobody t t f')) v(label, lvl, sw, sets, want) loop
    update public.profiles set find_level = r.lvl, find_by_handle = true, find_by_email = r.sw where id = key_;
    got := pg_temp.f3_save(key_, r.sets);
    if got = r.want then ok := ok + 1; else problems := problems || format('4 %s: %s', r.label, got); end if;
  end loop;
  -- the first-time form of that copy, with the tick off; and a form that sends neither
  begin
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', kid, 'authenticated', 'authenticated', 'zz104.kid@example.test', now(), '{}', '{}', now(), now());
    insert into public.profiles (id, handle, first_name, last_name, city, locale, find_level, find_by_handle, find_by_email)
    values (kid, 'zz104_kid_' || substr(md5(random()::text), 1, 6), 'Kid', 'Zzthree', 'Lima', 'en', 'exact', false, false);
    select concat_ws(' ', p.find_level, p.find_by_handle, p.find_by_email, p.searchable) into got from public.profiles p where p.id = kid;
    if got = 'nobody t f f' then ok := ok + 1; else problems := problems || ('4 a new profile with the tick off: ' || got); end if;
    select concat_ws(' ', p.find_level, p.find_by_handle, p.find_by_email, p.searchable) into got from public.profiles p where p.id = val;
    if got = 'exact t f f' then ok := ok + 1; else problems := problems || ('4 a new profile that sends nothing: ' || got); end if;
  exception when others then problems := problems || ('4 a new profile: ' || sqlerrm); end;

  -- 5. inviting a contact with Tar's address: Tar's own invite only when an email can find Tar, else a guest's like any address
  select business_id into bz from public.business_members where profile_id = ma;
  for r in select * from (values ('anyone', true, false, '1 0 invite'), ('anyone', false, false, '0 1 guest'), ('exact', true, false, '1 0 invite'),
      ('exact', false, false, '0 1 guest'), ('nobody', true, false, '0 1 guest'), ('anyone', true, true, '0 0')) v(lvl, sw, held, want) loop
    begin
      update public.profiles set find_level = r.lvl, find_by_email = r.sw where id = tar;
      if r.held then insert into private.account_holds (member) values (tar); end if;
      insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
      values (ma, bz, 'Zz104 night', now() + interval '5 days', 'Pacific/Auckland', 'Lima', 'public') returning id into ev;
      insert into public.offline_contacts (owner, name, email) values (ma, 'Zz104 Tar', 'zz104.tar@example.test') returning id into oc;
      perform pg_temp.f3_as(ma);
      j := public.invite_people_to_event(ev, null, array[oc]);
      perform pg_temp.f3_out();
      got := concat_ws(' ', j ->> 'invited', j ->> 'guests', case when exists (select 1 from public.event_invites where event_id = ev and profile_id = tar) then 'invite' end,
        case when exists (select 1 from public.guest_invites where event_id = ev and guest_email = 'zz104.tar@example.test') then 'guest' end);
      -- Tar's own guest link, opened signed in and answered, whichever way the switch is
      if got like '%guest' then
        select link_token into tk from public.guest_invites where event_id = ev;
        perform pg_temp.f3_as(tar);
        j2 := public.guest_invite_view(tk);
        got := got || case when j2 ->> 'event_id' = ev::text and not coalesce((j2 ->> 'not_yours')::boolean, false) then '' else ', the link does not open' end
          || case when (public.guest_rsvp(tk, 'going') ->> 'ok')::boolean then '' else ', the link does not answer' end;
        perform pg_temp.f3_out();
      end if;
      raise exception using errcode = 'P0099', message = got;
    exception when sqlstate 'P0099' then
      if sqlerrm = r.want then ok := ok + 1; else problems := problems || format('5 %s, switch %s, on hold %s: %s', r.lvl, r.sw, r.held, sqlerrm); end if;
    when others then perform pg_temp.f3_out(); problems := problems || format('5 %s, switch %s, on hold %s: %s', r.lvl, r.sw, r.held, sqlerrm); end;
  end loop;

  -- 6. who can call what; find_member's answer has the shape it had
  if not has_function_privilege('anon', 'public.find_member(text)', 'execute') and has_function_privilege('authenticated', 'public.find_member(text)', 'execute')
     and not exists (select 1 from unnest(array['private.found_by_email(uuid)', 'private.found_by_handle_off_hold(uuid,uuid)', 'private.found_by_handle(uuid,uuid)', 'private.profiles_find_level()']) f(fn),
       unnest(array['anon', 'authenticated']) w(who) where has_function_privilege(w.who, f.fn, 'execute'))
  then ok := ok + 1; else problems := problems || '6 the grants'::text; end if;
  if pg_get_function_result('public.find_member(text)'::regprocedure) = 'TABLE(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, company text, roles text, city text, matched text)'
  then ok := ok + 1; else problems := problems || '6 find_member''s answer changed shape'::text; end if;
  perform set_config('request.jwt.claims', '{}', true);
