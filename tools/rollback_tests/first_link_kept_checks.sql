-- Checks for the first_link_kept migration (ticket 43): the first link between two members, written once by the
-- database and never changed.
-- People (all through pg_temp.test_member): Ada asks Bob, who accepts; Cy scans Dee's card; Eve tries what members
-- mustn't, against Fay; Fay and Gil were connected before the migration (carried over), then Gil deletes his account.
-- Covered: the record and who may touch it; a request and its acceptance through the functions write one first link
-- on the database's clock; removing and reconnecting (by scan) leave it as it was; a scan asks and Accept connects; the old
-- app's direct writes still work but take the database's clock and only source 'app'; the "can't" list; existing
-- connections carried over; a former member's first links stay; declining.
-- Where connections_no_direct_writes is there (the door function is gone: members hold no direct write on
-- connections), check 1 expects no member write on connections, check 5 adds to skipped and check 11 counts one trigger.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: gone boolean; ada uuid; bob uuid; cy uuid; dee uuid; eve uuid; fay uuid; gil uuid; ev uuid; cid uuid; cid2 uuid; fl jsonb; fl2 jsonb; n int; m int; j jsonb; st text; miss text; dh text; dcode uuid; bh text; bcode uuid; cl_ada text; cl_bob text; cl_cy text; cl_eve text; cl_fay text;

-- before:
  perform set_config('request.jwt.claims', '{}', true);
  fay := pg_temp.test_member('zz43.fay', 'Fay');
  gil := pg_temp.test_member('zz43.gil', 'Gil');
  insert into public.connections (requester, addressee, status, source, created_at, accepted_at)
  values (gil, fay, 'accepted', 'app', '2020-02-27', '2020-03-01');
-- end before

  perform set_config('request.jwt.claims', '{}', true);
  ada := pg_temp.test_member('zz43.ada', 'Ada');
  bob := pg_temp.test_member('zz43.bob', 'Bob');
  cy := pg_temp.test_member('zz43.cy', 'Cy');
  dee := pg_temp.test_member('zz43.dee', 'Dee');
  eve := pg_temp.test_member('zz43.eve', 'Eve');
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_cy := json_build_object('sub', cy, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  gone := to_regprocedure('private.connections_member_door()') is null;   -- connections_no_direct_writes is there
  insert into public.events (host_id, title, starts_at, timezone) values (ada, 'Zz43 night', now() + interval '5 days', 'UTC') returning id into ev;
  select p.handle, k.code into dh, dcode from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = dee;
  select p.handle, k.code into bh, bcode from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = bob;

  -- 1. the record: members read their own pairs only and write nothing; strangers nothing; connections' member grants
  --    are exactly what the live app sends; the functions are members' only
  begin
    if to_regclass('public.first_links') is not null
       and has_table_privilege('authenticated', 'public.first_links', 'SELECT') is false
       and has_column_privilege('authenticated', 'public.first_links', 'created_at', 'SELECT')
       and not has_column_privilege('anon', 'public.first_links', 'created_at', 'SELECT')
       and not exists (select 1 from (values ('authenticated'), ('anon')) r(rl), (values ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) o(op)
                       where has_table_privilege(r.rl, 'public.first_links', o.op))
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'first_links'
                       and grantee in ('authenticated', 'anon') and privilege_type <> 'SELECT')
       and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'connections'
                       and grantee in ('authenticated', 'anon') and privilege_type in ('INSERT', 'UPDATE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'))
       and (select coalesce(string_agg(column_name, ',' order by column_name), '') from information_schema.column_privileges
            where table_schema = 'public' and table_name = 'connections' and grantee = 'authenticated' and privilege_type = 'INSERT')
           = (case when gone then '' else 'addressee,requester,source' end)
       and (select coalesce(string_agg(column_name, ',' order by column_name), '') from information_schema.column_privileges
            where table_schema = 'public' and table_name = 'connections' and grantee = 'authenticated' and privilege_type = 'UPDATE')
           = (case when gone then '' else 'accepted_at,status' end)
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'connections'
                       and grantee = 'anon' and privilege_type in ('INSERT', 'UPDATE'))
       and has_function_privilege('authenticated', 'public.connection_accept(uuid)', 'execute')
       and has_function_privilege('authenticated', 'public.connection_decline(uuid)', 'execute')
       and has_function_privilege('authenticated', 'public.connection_remove(uuid)', 'execute')
       and not has_function_privilege('anon', 'public.connection_accept(uuid)', 'execute')
       and not has_function_privilege('anon', 'public.connection_remove(uuid)', 'execute')
       and not has_function_privilege('authenticated', 'private.first_link_write()', 'execute')
    then ok := ok + 1; else problems := problems || 'the record or the grants are wrong, or open to members'::text; end if;
  exception when others then problems := problems || ('the record: ' || sqlerrm); end;
  reset role;

  -- 2. Ada asks Bob (connect_request), Bob accepts (connection_accept): one first link, Ada asked, source app, the
  --    database's clock; the connection's accepted time is the database's too
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    cid := (public.connect_request(bob, null, 'app') ->> 'connection_id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    st := public.connection_accept(cid) ->> 'state';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    select to_jsonb(f) into fl from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob);
    if st = 'connected' and (select accepted_at = now() and status = 'accepted' from public.connections where id = cid)
       and fl ->> 'requester' = ada::text and fl ->> 'source' = 'app' and (fl ->> 'created_at')::timestamptz = now()
       and fl ->> 'connection_id' = cid::text and not (fl ->> 'carried_over')::boolean
    then ok := ok + 1; else problems := problems || ('request and accept: ' || coalesce(st, 'null') || ' ' || coalesce(fl::text, 'no first link')); end if;
  exception when others then problems := problems || ('request and accept: ' || sqlerrm); end;
  reset role;

  -- 3. Bob removes the connection (connection_remove), then Ada scans Bob's card and Bob accepts: the first link is exactly as it was
  begin
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    st := public.connection_remove(cid) ->> 'state';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    n := (select count(*) from public.connections where id = cid);
    if st = 'removed' and n = 0 and (select to_jsonb(f) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = fl
    then ok := ok + 1; else problems := problems || ('remove: ' || coalesce(st, 'null') || ', rows left ' || n); end if;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    cid2 := public.connect_by_card(bh, bcode, null, null);
    perform set_config('request.jwt.claims', cl_bob, true); perform public.connection_accept(cid2);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (select status from public.connections where id = cid2) = 'accepted'
       and (select count(*) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = 1
       and (select to_jsonb(f) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = fl
    then ok := ok + 1; else problems := problems || 'reconnecting changed the first link, or the scan didn''t connect'::text; end if;
  exception when others then problems := problems || ('remove and reconnect: ' || sqlerrm); end;
  reset role;

  -- 4. Cy scans Dee's card: asked, and connected when Dee accepts; first link source scan
  begin
    perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
    cid := public.connect_by_card(dh, dcode, null, null);
    reset role;
    st := (select status from public.connections where id = cid);
    perform set_config('request.jwt.claims', json_build_object('sub', dee, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.connection_accept(cid);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if st = 'pending' and (select status from public.connections where id = cid) = 'accepted'
       and exists (select 1 from public.first_links f where f.member_a = least(cy, dee) and f.member_b = greatest(cy, dee)
                   and f.requester = cy and f.source = 'scan' and f.connection_id = cid and f.created_at = now())
    then ok := ok + 1; else problems := problems || 'a scan didn''t ask, connect on Accept, or write its first link'::text; end if;
  exception when others then problems := problems || ('scan: ' || sqlerrm); end;
  reset role;

  -- 5. the old app's direct writes still work (the live app until the merge): Eve asks Fay with the app's insert,
  --    Fay accepts with the app's update sending her phone's time; the database's clock wins, the first link is written.
  --    Once connections_no_direct_writes is there these writes are refused (its own test checks that), so this skips.
  begin
    -- the suite runs this file's migration in front (for the carry-over), which brings the door and the grants back
    -- inside the block but not the write rules, so the rules being gone also means the later migration is there
    if gone or not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'connections' and policyname = 'send a request') then
      skipped := skipped || 'the old app''s direct writes (connections_no_direct_writes took them away)'::text;
    else
    perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
    insert into public.connections (requester, addressee, source) values (eve, fay, 'app') returning id into cid;
    reset role;
    perform set_config('request.jwt.claims', cl_fay, true); set local role authenticated;
    update public.connections set status = 'accepted', accepted_at = '2016-06-01' where id = cid;
    get diagnostics n = row_count;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if n = 1 and (select accepted_at = now() and created_at = now() from public.connections where id = cid)
       and exists (select 1 from public.first_links f where f.member_a = least(eve, fay) and f.member_b = greatest(eve, fay)
                   and f.requester = eve and f.source = 'app' and f.created_at = now())
    then ok := ok + 1; else problems := problems || 'the old app''s insert and accept: refused, or the phone''s time stood'::text; end if;
    end if;
  exception when others then problems := problems || ('the old app''s writes: ' || sqlerrm); end;
  reset role;

  -- 6. "can't", as Eve: each counts the rows it changed; a refusal counts as none
  miss := null;
  perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
  begin insert into public.first_links (member_a, member_b, requester, source) values (least(eve, ada), greatest(eve, ada), eve, 'event');
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'insert a first link'); end if;
  begin update public.first_links set created_at = '2015-01-01', source = 'event' where eve in (member_a, member_b);
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'change a first link'); end if;
  begin delete from public.first_links where eve in (member_a, member_b);
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'delete a first link'); end if;
  begin insert into public.connections (requester, addressee, source, created_at) values (eve, ada, 'app', '2015-01-01');
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'backdate a request'); end if;
  begin insert into public.connections (requester, addressee, source, accepted_at) values (eve, ada, 'app', '2015-01-01');
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'insert with an accepted time'); end if;
  begin insert into public.connections (requester, addressee, source, event_id) values (eve, ada, 'app', ev);
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'tie a request to an event'); end if;
  begin insert into public.connections (requester, addressee, source) values (eve, ada, 'event');
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'request with source event'); end if;
  begin insert into public.connections (requester, addressee, source) values (eve, ada, 'directory');
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'request with source directory'); end if;
  begin insert into public.connections (requester, addressee, source) values (ada, eve, 'app');
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'make a request as someone else'); end if;
  begin update public.connections set requester = addressee, addressee = requester where eve in (requester, addressee);
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'swap the sides of a connection'); end if;
  begin update public.connections set source = 'event', event_id = ev, created_at = '2015-01-01' where eve in (requester, addressee);
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'change how a connection was made'); end if;
  reset role;
  -- re-dating an accepted connection (Fay is the addressee of Eve's): the row may be written, the time stays
  perform set_config('request.jwt.claims', cl_fay, true); set local role authenticated;
  begin update public.connections set accepted_at = '2010-01-01' where requester = eve and addressee = fay; exception when others then null; end;
  begin update public.connections set accepted_at = '2010-01-01', status = 'accepted' where requester = gil and addressee = fay; exception when others then null; end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if exists (select 1 from public.connections where accepted_at < '2020-01-01' and fay in (requester, addressee)) then miss := concat_ws(', ', miss, 're-date an accepted connection'); end if;
  begin
    if exists (select 1 from public.first_links where created_at < now() - interval '1 day' and eve in (member_a, member_b)) then miss := concat_ws(', ', miss, 'a first link was backdated'); end if;
  exception when others then miss := concat_ws(', ', miss, 'no first links: ' || sqlerrm); end;
  -- even a function or the database owner can't change one
  begin update public.first_links set source = 'event' where member_a = least(eve, fay) and member_b = greatest(eve, fay);
    get diagnostics n = row_count; exception when others then n := 0; end;
  if n > 0 then miss := concat_ws(', ', miss, 'the owner changed a first link'); end if;
  if miss is null then ok := ok + 1; else problems := problems || ('a member can: ' || miss); end if;
  reset role;

  -- 7. a stranger reads no first link and calls none of the functions
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    begin select count(*) into n from public.first_links; exception when others then n := 0; end;
    begin perform public.connection_remove(cid); n := n + 1; exception when others then null; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if n = 0 then ok := ok + 1; else problems := problems || 'a stranger reads first links or calls the functions'::text; end if;
  exception when others then problems := problems || ('stranger: ' || sqlerrm); end;
  reset role;

  -- 8. a member reads only the first links of their own pairs
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    select count(*) filter (where not (ada in (member_a, member_b))), count(*) filter (where member_a = least(ada, bob) and member_b = greatest(ada, bob))
      into n, m from public.first_links;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if n = 0 and m = 1 then ok := ok + 1;
    else problems := problems || 'a member reads someone else''s first links, or not their own'::text; end if;
  exception when others then problems := problems || ('own pairs: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 9. declining: Eve asks Ada, Ada declines; the request is ended as declined, no first link. This tests the
  --    connection_decline in this test's own migration, which the block runs; today's is tested by scan_asks_checks.sql
  begin
    perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
    cid := (public.connect_request(ada, null, 'app') ->> 'connection_id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    st := public.connection_decline(cid) ->> 'state';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if st = 'declined' and not exists (select 1 from public.connections where id = cid)
       and (select outcome from public.connection_requests where connection_id = cid) = 'declined'
       and not exists (select 1 from public.first_links where member_a = least(eve, ada) and member_b = greatest(eve, ada))
    then ok := ok + 1; else problems := problems || ('decline: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('decline: ' || sqlerrm); end;
  reset role;

  -- 10. carried over: Fay and Gil, connected before the migration, from the accepted time, marked
  begin
    select to_jsonb(f) into fl2 from public.first_links f where f.member_a = least(fay, gil) and f.member_b = greatest(fay, gil);
    if fl2 is not null and (fl2 ->> 'carried_over')::boolean and (fl2 ->> 'created_at')::timestamptz = '2020-03-01'::timestamptz
       and fl2 ->> 'requester' = gil::text
    then ok := ok + 1;
    elsif fl2 is not null and not (fl2 ->> 'carried_over')::boolean then skipped := skipped || 'carry-over (the migration was already there: the trigger wrote it)'::text;
    else problems := problems || ('carry-over: ' || coalesce(fl2::text, 'no first link')); end if;
  exception when others then problems := problems || ('carry-over: ' || sqlerrm); end;

-- migration again

  -- 11. run twice: nothing changed, nothing written again
  begin
    if (select to_jsonb(f) from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob)) = fl
       and (select to_jsonb(f) from public.first_links f where f.member_a = least(fay, gil) and f.member_b = greatest(fay, gil)) = fl2
       and (select count(*) from pg_trigger where tgrelid = 'public.connections'::regclass and tgname in ('first_link_write', 'connections_member_door'))
           = (case when gone then 1 else 2 end)
    then ok := ok + 1; else problems := problems || 'running the migration again changed a first link'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;

  -- 12. Gil deletes his account: he becomes a former member, the first link with Fay stays exactly as it was
  begin
    perform public.prepare_account_delete(gil);
    delete from auth.users where id = gil;
    if (select deleted_at is not null from public.profiles where id = gil)
       and (select to_jsonb(f) from public.first_links f where f.member_a = least(fay, gil) and f.member_b = greatest(fay, gil)) = fl2
    then ok := ok + 1; else problems := problems || 'a former member''s first link changed or went'::text; end if;
  exception when others then problems := problems || ('former member: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
