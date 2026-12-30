-- Checks for the connections_no_direct_writes migration (ticket 43, second half): members and strangers hold no direct
-- write on connections; every way the app connects still works, through the functions.
-- People (all through pg_temp.test_member): Ada asks Bob, who accepts, then removes it; Ada scans Cy's card; Dee
-- accepts everyone at once; Eve asks Fay, who declines; Gil asks Fay, then Gil deletes his account; Hal and Ida are
-- connected to each other, not to Ada; Ada and Eve are connected.
-- Covered: the grants and rules; direct insert, update and delete refused with a permission error, as a member (on a
-- row of their own and on someone else's) and as a stranger; request, accept, remove, scan, auto-accept, decline and
-- deletion's clean-up of pending rows through the definer paths; the first link written once and unchanged;
-- members still read their own connections and no one else's; link_health(); the migration run a second time.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; dee uuid; eve uuid; fay uuid; gil uuid; hal uuid; ida uuid; own uuid; other uuid; cid uuid; fl jsonb; n int; m int; st text; ch text; cc uuid; got text; r record; cl_ada text; cl_bob text; cl_eve text; cl_gil text;

  perform set_config('request.jwt.claims', '{}', true);
  ada := pg_temp.test_member('zz43b.ada', 'Ada');
  bob := pg_temp.test_member('zz43b.bob', 'Bob');
  cy := pg_temp.test_member('zz43b.cy', 'Cy');
  dee := pg_temp.test_member('zz43b.dee', 'Dee');
  eve := pg_temp.test_member('zz43b.eve', 'Eve');
  fay := pg_temp.test_member('zz43b.fay', 'Fay');
  gil := pg_temp.test_member('zz43b.gil', 'Gil');
  hal := pg_temp.test_member('zz43b.hal', 'Hal');
  ida := pg_temp.test_member('zz43b.ida', 'Ida');
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_gil := json_build_object('sub', gil, 'role', 'authenticated')::text;
  select p.handle, k.code into ch, cc from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = cy;
  -- rows to aim the direct writes at, made as the database owner: one of Ada's own, one between two others
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ada, eve, 'accepted', 'app', now()) returning id into own;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (hal, ida, 'accepted', 'app', now()) returning id into other;

  -- 1. the grants and rules: no write for members or strangers, table-wide or by column; no write rule; the door gone;
  --    reading stays (members' SELECT, the "see own connections" rule) and the first link's triggers are there
  begin
    select string_agg(grantee || ' ' || privilege_type, ', ') into got from information_schema.role_table_grants
    where table_schema = 'public' and table_name = 'connections' and grantee in ('anon', 'authenticated', 'PUBLIC') and privilege_type <> 'SELECT';
    if got is null then ok := ok + 1; else problems := problems || ('table-wide writes left: ' || got); end if;
    select string_agg(distinct grantee || ' ' || privilege_type, ', ') into got from information_schema.column_privileges
    where table_schema = 'public' and table_name = 'connections' and grantee in ('anon', 'authenticated', 'PUBLIC') and privilege_type <> 'SELECT';
    if got is null then ok := ok + 1; else problems := problems || ('column writes left: ' || got); end if;
    select string_agg(policyname || ' (' || cmd || ')', ', ') into got from pg_policies
    where schemaname = 'public' and tablename = 'connections' and cmd <> 'SELECT';
    if got is null then ok := ok + 1; else problems := problems || ('write rules left: ' || got); end if;
    if not exists (select 1 from pg_trigger where tgrelid = 'public.connections'::regclass and tgname = 'connections_member_door')
       and to_regprocedure('private.connections_member_door()') is null
    then ok := ok + 1; else problems := problems || 'the door trigger or its function is still there'::text; end if;
    if has_table_privilege('authenticated', 'public.connections', 'SELECT')
       and not has_any_column_privilege('anon', 'public.connections', 'SELECT')
       and exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'connections' and policyname = 'see own connections' and cmd = 'SELECT')
       and (select count(*) from pg_trigger where tgrelid = 'public.connections'::regclass and tgname = 'first_link_write') = 1
       and (select count(*) from pg_trigger where tgrelid = 'public.first_links'::regclass and tgname = 'first_links_kept') = 1
    then ok := ok + 1; else problems := problems || 'reading connections, or the first link''s triggers, changed'::text; end if;
  exception when others then problems := problems || ('the grants: ' || sqlerrm); end;
  reset role;

  -- 2. direct writes refused with a permission error (not zero rows), as Ada and as a stranger, own row and another's
  begin
    for r in select * from (values
      ('insert a request of your own', format('insert into public.connections (requester, addressee, source) values (%L, %L, %L)', ada, bob, 'app')),
      ('insert a row for two others', format('insert into public.connections (requester, addressee, source) values (%L, %L, %L)', hal, bob, 'app')),
      ('update your own connection', format('update public.connections set status = %L, accepted_at = now() where id = %L', 'accepted', own)),
      ('update someone else''s', format('update public.connections set status = %L where id = %L', 'pending', other)),
      ('delete your own connection', format('delete from public.connections where id = %L', own)),
      ('delete someone else''s', format('delete from public.connections where id = %L', other))) v(nm, q),
      (values ('member'), ('stranger')) w(who) loop
      begin
        n := null;
        if r.who = 'member' then
          perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
        else
          perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
        end if;
        begin execute r.q; get diagnostics n = row_count;
        exception when insufficient_privilege then n := -1; end;
        reset role; perform set_config('request.jwt.claims', '{}', true);
        if n = -1 then ok := ok + 1; else problems := problems || ('as a ' || r.who || ', ' || r.nm || ': no permission error (' || n || ' rows)'); end if;
      exception when others then problems := problems || ('as a ' || r.who || ', ' || r.nm || ': the check broke: ' || sqlerrm); end;
      reset role; perform set_config('request.jwt.claims', '{}', true);
    end loop;
    if (select count(*) from public.connections where id in (own, other) and status = 'accepted') = 2
       and not exists (select 1 from public.connections where bob in (requester, addressee))
    then ok := ok + 1; else problems := problems || 'a refused direct write still changed a row'::text; end if;
  exception when others then problems := problems || ('direct writes: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 3. Ada asks Bob (connect_request), Bob accepts (connection_accept): connected, one first link on the database's clock
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    cid := (public.connect_request(bob, null, 'app') ->> 'connection_id')::uuid;
    reset role;
    st := (select status from public.connections where id = cid);
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    st := st || ' ' || (public.connection_accept(cid) ->> 'state');
    reset role; perform set_config('request.jwt.claims', '{}', true);
    select to_jsonb(f) into fl from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob);
    if st = 'pending connected' and (select status = 'accepted' and accepted_at = now() from public.connections where id = cid)
       and fl ->> 'requester' = ada::text and fl ->> 'source' = 'app' and (fl ->> 'created_at')::timestamptz = now()
    then ok := ok + 1; else problems := problems || ('request and accept: ' || coalesce(st, 'null') || ' ' || coalesce(fl::text, 'no first link')); end if;
  exception when others then problems := problems || ('request and accept: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 4. Bob removes it (connection_remove); the row goes, the first link stays exactly as it was
  begin
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    st := public.connection_remove(cid) ->> 'state';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if st = 'removed' and not exists (select 1 from public.connections where id = cid)
       and (select to_jsonb(f) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = fl
    then ok := ok + 1; else problems := problems || ('remove: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('remove: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 5. Ada scans Cy's card (the old call, connect_by_card): asked, and connected when Cy accepts; first link source scan
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    cid := public.connect_by_card(ch, cc, null, null);
    reset role;
    st := (select status from public.connections where id = cid);
    perform set_config('request.jwt.claims', json_build_object('sub', cy, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.connection_accept(cid);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if st = 'pending' and (select status from public.connections where id = cid) = 'accepted'
       and exists (select 1 from public.first_links f where f.member_a = least(ada, cy) and f.member_b = greatest(ada, cy)
                   and f.requester = ada and f.source = 'scan' and f.created_at = now())
    then ok := ok + 1; else problems := problems || 'a scan didn''t ask, connect on Accept, or write its first link'::text; end if;
  exception when others then problems := problems || ('scan: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 6. Dee accepts everyone at once: Bob's request (connect_request) is accepted by the trigger
  begin
    update public.profiles set auto_accept = true where id = dee;
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    cid := (public.connect_request(dee, null, 'app') ->> 'connection_id')::uuid;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (select status = 'accepted' and accepted_at = now() from public.connections where id = cid)
       and exists (select 1 from public.first_links f where f.member_a = least(bob, dee) and f.member_b = greatest(bob, dee))
    then ok := ok + 1; else problems := problems || 'auto-accept didn''t accept, or wrote no first link'::text; end if;
  exception when others then problems := problems || ('auto-accept: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 7. Eve asks Fay, Fay declines (connection_decline): the request stays waiting, no first link
  begin
    perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
    cid := (public.connect_request(fay, null, 'app') ->> 'connection_id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true); set local role authenticated;
    st := public.connection_decline(cid) ->> 'state';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if st = 'declined'
       and exists (select 1 from public.connections where id = cid and status = 'pending')
       and (select count(*) from public.connection_requests where connection_id = cid and outcome is null) = 1
       and not exists (select 1 from public.first_links where member_a = least(eve, fay) and member_b = greatest(eve, fay))
    then ok := ok + 1; else problems := problems || ('decline: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('decline: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 8. members still read their own connections and no one else's
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    select count(*) filter (where ada in (requester, addressee)), count(*) filter (where not ada in (requester, addressee)) into n, m from public.connections;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if n = (select count(*) from public.connections where ada in (requester, addressee)) and n >= 2 and m = 0
    then ok := ok + 1; else problems := problems || ('reading own connections: ' || n || ' own, ' || m || ' others'''); end if;
  exception when others then problems := problems || ('reading own connections: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

-- migration again

  -- 9. run twice: still no write for members, the first link as it was
  begin
    if not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'connections'
                   and grantee in ('anon', 'authenticated', 'PUBLIC') and privilege_type <> 'SELECT')
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'connections'
                   and grantee in ('anon', 'authenticated', 'PUBLIC') and privilege_type <> 'SELECT')
       and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'connections' and cmd <> 'SELECT')
       and (select to_jsonb(f) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = fl
    then ok := ok + 1; else problems := problems || 'the migration run again left a write, or changed a first link'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;

  -- 10. Gil asks Fay, then deletes his account: make_former_member clears his pending request; no one can change a
  --     first link, even the database owner
  begin
    perform set_config('request.jwt.claims', cl_gil, true); set local role authenticated;
    cid := (public.connect_request(fay, null, 'app') ->> 'connection_id')::uuid;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    n := (select count(*) from public.connections where id = cid and status = 'pending');
    perform public.prepare_account_delete(gil);
    delete from auth.users where id = gil;
    if n = 1 and (select deleted_at is not null from public.profiles where id = gil)
       and not exists (select 1 from public.connections where gil in (requester, addressee))
    then ok := ok + 1; else problems := problems || 'deleting an account didn''t clear its pending request'::text; end if;
  exception when others then problems := problems || ('former member: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  begin
    begin update public.first_links set source = 'event' where member_a = least(ada, bob) and member_b = greatest(ada, bob);
      get diagnostics n = row_count; exception when others then n := 0; end;
    if n = 0 and (select to_jsonb(f) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = fl
    then ok := ok + 1; else problems := problems || 'a first link was changed'::text; end if;
  exception when others then problems := problems || ('first link kept: ' || sqlerrm); end;

  -- 11. link_health() still answers ok
  begin
    fl := public.link_health();
    if (fl ->> 'ok')::boolean then ok := ok + 1; else problems := problems || ('link_health: ' || (fl -> 'problems')::text); end if;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
