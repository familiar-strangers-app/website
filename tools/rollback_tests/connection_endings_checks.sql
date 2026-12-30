-- Checks for the connection_endings migration (new-look 58 part 1): the record of who ended a connection or a follow, and
-- what a disconnect leaves behind.
-- People: Ada and Bob are connected; Eve and Fay are connected, then Eve deletes her account; Gil and Hal are connected
-- and the row goes with nobody signed in. Ada runs a business that Bob, Cy and Eve follow, and a second one that Bob
-- follows and that is then deleted.
-- Covered: nobody reads or writes the new tables; each in the other's contacts after a disconnect, someone taken out
-- included; the details stop; asking again; every way a connection or a follow ends; nothing changes or deletes a record.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; eve uuid; fay uuid; gil uuid; hal uuid; biz uuid; biz2 uuid; cid uuid; cid2 uuid; r record; n int; m int; j jsonb; j2 jsonb; st text; miss text; ah text; acode uuid; cl_ada text; cl_bob text; nobody text := '{}';

  perform set_config('request.jwt.claims', nobody, true);
  ada := pg_temp.test_member('zz58.ada', 'Ada');
  bob := pg_temp.test_member('zz58.bob', 'Bob');
  cy := pg_temp.test_member('zz58.cy', 'Cy');
  eve := pg_temp.test_member('zz58.eve', 'Eve');
  fay := pg_temp.test_member('zz58.fay', 'Fay');
  gil := pg_temp.test_member('zz58.gil', 'Gil');
  hal := pg_temp.test_member('zz58.hal', 'Hal');
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  insert into public.connections (requester, addressee, status, source, created_at, accepted_at)
  values (bob, ada, 'accepted', 'scan', '2024-02-27', '2024-03-01') returning id into cid;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (eve, fay, 'accepted', 'app', now()), (gil, hal, 'accepted', 'app', now());
  insert into public.saved_contacts (owner, member, source, removed_at) values (bob, ada, 'card', now());

  insert into public.contact_notes (owner, contact, how_met) values (ada, bob, 'Zz58 at a show');
  insert into public.businesses (name, handle, created_by) values ('Zz58 Records', 'zz58' || substr(md5(random()::text), 1, 8), ada) returning id into biz;
  insert into public.businesses (name, handle, created_by) values ('Zz58 Two', 'zz58t' || substr(md5(random()::text), 1, 8), ada) returning id into biz2;
  insert into public.business_follows (business_id, profile_id) values (biz, bob), (biz, cy), (biz, eve), (biz2, bob);
  insert into public.profile_private (id, birth_day, birth_month, birthday_shown) values (bob, 3, 4, true)
  on conflict (id) do update set birth_day = 3, birth_month = 4, birthday_shown = true;
  select p.handle, k.code into ah, acode from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = ada;

  -- 1. the two tables are nobody's: no grant on them or a column, and no read by a member or a stranger
  begin
    miss := null;
    if exists (select 1 from (values ('authenticated'), ('anon')) x(rl), (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) o(op),
                      (values ('private.connection_endings'), ('private.business_follow_endings')) t(tb)
               where has_table_privilege(x.rl, t.tb, o.op))
       or exists (select 1 from (values ('authenticated'), ('anon')) x(rl), (values ('private.connection_endings'), ('private.business_follow_endings')) t(tb)
                  where has_any_column_privilege(x.rl, t.tb, 'SELECT, INSERT, UPDATE')) then miss := concat_ws(', ', miss, 'a grant'); end if;
    foreach st in array array['authenticated', 'anon'] loop
      perform set_config('request.jwt.claims', case when st = 'anon' then '{"role":"anon"}' else cl_bob end, true); perform set_config('role', st, true);
      begin perform 1 from private.connection_endings; miss := concat_ws(', ', miss, st || ' reads connection endings'); exception when insufficient_privilege then null; end;
      begin perform 1 from private.business_follow_endings; miss := concat_ws(', ', miss, st || ' reads follow endings'); exception when insufficient_privilege then null; end;
      reset role; perform set_config('request.jwt.claims', nobody, true);
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('who may touch the endings: ' || miss); end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
  reset role;

  -- 2. Ada disconnects from Bob: one record saying so and how it had started; each in the other's contacts (Bob had
  --    taken Ada out: back, with Bob's first reason kept); Ada's words still there
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.connection_remove(p_connection => cid); j2 := public.connection_remove(p_connection => cid);
    reset role; perform set_config('request.jwt.claims', nobody, true);
    select * into r from private.connection_endings e where e.connection_id = cid;
    if j ->> 'state' = 'removed' and j2 ->> 'state' = 'none'
       and r.member_a = least(ada, bob) and r.member_b = greatest(ada, bob) and r.ended_by = ada and r.how = 'removed' and r.ended_at = now()
       and r.requester = bob and r.source = 'scan' and r.asked_at = '2024-02-27' and r.connected_at = '2024-03-01'
       and (select count(*) from private.connection_endings e where e.connection_id = cid) = 1
    then ok := ok + 1; else problems := problems || ('the record of the disconnect: ' || coalesce(to_jsonb(r)::text, 'none')); end if;
    if exists (select 1 from public.saved_contacts where owner = ada and member = bob and removed_at is null and source = 'disconnected')
       and exists (select 1 from public.saved_contacts where owner = bob and member = ada and removed_at is null and source = 'card')
       and exists (select 1 from public.contact_notes where owner = ada and contact = bob and how_met = 'Zz58 at a show')
    then ok := ok + 1; else problems := problems || 'after a disconnect: not in each other''s contacts, or the words went'::text; end if;
  exception when others then problems := problems || ('disconnect: ' || sqlerrm); end;
  reset role;

  -- 3. the details stop, both ways, and each is listed as not connected
  begin
    miss := null;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    if exists (select 1 from public.contact_emails() e where to_jsonb(e)::text like '%' || bob::text || '%') then miss := concat_ws(', ', miss, 'contact_emails'); end if;
    if exists (select 1 from public.my_contact_dates() x where x.id = bob and x.birth_day is not null) then miss := concat_ws(', ', miss, 'birthday'); end if;
    j := (select x from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> 'rows') x where x ->> 'id' = bob::text);
    if j is null or j::text like '%zz58.bob@example.test%' then miss := concat_ws(', ', miss, 'the table: ' || coalesce(j::text, 'no row')); end if;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table(p_kind => 'connected', p_limit => 500) -> 'rows') x where x ->> 'id' = bob::text) then miss := concat_ws(', ', miss, 'still under Connected'); end if;
    perform set_config('request.jwt.claims', cl_bob, true);
    if exists (select 1 from public.contact_emails() e where to_jsonb(e)::text like '%' || ada::text || '%') then miss := concat_ws(', ', miss, 'contact_emails, the other way'); end if;
    j := (select x from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> 'rows') x where x ->> 'id' = ada::text);
    if j is null or j::text like '%zz58.ada@example.test%' then miss := concat_ws(', ', miss, 'the table, the other way'); end if;
    if not exists (select 1 from public.member_names(array[ada])) then miss := concat_ws(', ', miss, 'no name to show'); end if;
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if miss is null then ok := ok + 1; else problems := problems || ('after a disconnect: ' || miss); end if;
  exception when others then problems := problems || ('details: ' || sqlerrm); end;
  reset role;

  -- 4. asking again works at once, both ways; ending a waiting request saves nobody and is no ending;
  --    a scan of the code on the other's screen asks too, and Accept connects
  begin
    miss := null;
    delete from public.saved_contacts where (owner, member) in ((ada, bob), (bob, ada));
    foreach st in array array[cl_ada, cl_bob] loop
      perform set_config('request.jwt.claims', st, true); set local role authenticated;
      perform public.connect_request(case when st = cl_ada then bob else ada end, null, 'app');
      reset role; perform set_config('request.jwt.claims', nobody, true);
      select id into cid2 from public.connections where ada in (requester, addressee) and bob in (requester, addressee) and status = 'pending';
      if cid2 is null then miss := concat_ws(', ', miss, 'no request'); end if;
      perform set_config('request.jwt.claims', st, true); set local role authenticated;
      j := public.connection_remove(p_connection => cid2);
      reset role; perform set_config('request.jwt.claims', nobody, true);
      if j ->> 'state' is distinct from 'removed' or exists (select 1 from private.connection_endings where connection_id = cid2)
         or exists (select 1 from public.saved_contacts where (owner, member) in ((ada, bob), (bob, ada))) then miss := concat_ws(', ', miss, 'taking a request back'); end if;
    end loop;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    perform public.record_share((select id from public.cards where code = acode), 'show', 'zz58adashow');
    perform set_config('request.jwt.claims', cl_bob, true);
    cid2 := public.connect_by_card(ah, acode, null, 'zz58adashow');
    perform set_config('request.jwt.claims', cl_ada, true);
    perform public.connection_accept(cid2);
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if not exists (select 1 from public.connections where ada in (requester, addressee) and bob in (requester, addressee) and status = 'accepted') then miss := concat_ws(', ', miss, 'by card'); end if;
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if miss is null then ok := ok + 1; else problems := problems || ('asking again: ' || miss); end if;
  exception when others then problems := problems || ('asking again: ' || sqlerrm); end;
  reset role;

  -- 5. ended with nobody signed in: recorded, by nobody, and saves nobody
  begin
    delete from public.connections where requester = gil and addressee = hal;
    if exists (select 1 from private.connection_endings where member_a = least(gil, hal) and member_b = greatest(gil, hal) and ended_by is null and how = 'other')
       and not exists (select 1 from public.saved_contacts where owner in (gil, hal))
    then ok := ok + 1; else problems := problems || 'a connection ended by nobody signed in: no record, or the wrong one'::text; end if;
  exception when others then problems := problems || ('ended by nobody: ' || sqlerrm); end;

  -- 6. who stopped following: the follower; a business that goes; an account that goes
  begin
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    delete from public.business_follows where business_id = biz and profile_id = bob;
    reset role; perform set_config('request.jwt.claims', cl_ada, true);
    delete from public.business_follows where business_id = biz and profile_id = cy;
    perform set_config('request.jwt.claims', nobody, true);
    if (select count(*) from private.business_follow_endings where business_id = biz and profile_id = bob and ended_by = bob and how = 'removed' and followed_at is not null) = 1
       and (select count(*) from private.business_follow_endings where business_id = biz and profile_id = cy and ended_by is null and how = 'other') = 1
    then ok := ok + 1; else problems := problems || 'who stopped following isn''t recorded as it was'::text; end if;
  exception when others then problems := problems || ('follows: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_bob, true);
    delete from public.businesses where id = biz2;
    perform set_config('request.jwt.claims', nobody, true);
    if (select count(*) from private.business_follow_endings where business_id = biz2 and profile_id = bob and ended_by is null and how = 'other') = 1
    then ok := ok + 1; else problems := problems || 'a business that goes: its follows aren''t recorded as ended by nobody'::text; end if;
  exception when others then problems := problems || ('a business goes: ' || sqlerrm); end;

  -- 7. Eve deletes her account: the deletion goes through; her follow leaves no record; a connection
  --     row that goes later is the account's too
  begin
    delete from auth.users where id = eve;
    if exists (select 1 from public.profiles where id = eve and deleted_at is not null)
       and (select count(*) from private.business_follow_endings where profile_id = eve) = 0
       and not exists (select 1 from public.business_follows where profile_id = eve)
    then ok := ok + 1; else problems := problems || 'deleting an account: not done, or its follow left a record'::text; end if;
    delete from public.connections where requester = eve and addressee = fay;
    if exists (select 1 from private.connection_endings where member_a = least(eve, fay) and member_b = greatest(eve, fay) and ended_by is null and how = 'account_gone')
    then ok := ok + 1; else problems := problems || 'a former member''s connection: the end isn''t recorded'::text; end if;
  exception when others then problems := problems || ('account deleted: ' || sqlerrm); end;
  reset role;

  -- 8. nobody changes or deletes a record of an ending, the database owner included
  begin
    miss := null;
    begin update private.connection_endings set how = 'other'; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'update'); end if; exception when insufficient_privilege then null; end;
    begin delete from private.connection_endings; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'delete'); end if; exception when insufficient_privilege then null; end;
    begin update private.business_follow_endings set how = 'other'; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'update a follow''s'); end if; exception when insufficient_privilege then null; end;
    begin delete from private.business_follow_endings; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'delete a follow''s'); end if; exception when insufficient_privilege then null; end;
    if miss is null then ok := ok + 1; else problems := problems || ('a record of an ending can be changed: ' || miss); end if;
  exception when others then problems := problems || ('kept: ' || sqlerrm); end;

  -- 9. every link from the new tables to a member has its rule for a deleted account
  begin
    if (select count(*) from private.former_member_rules where tbl in ('private.connection_endings', 'private.business_follow_endings')) = 7
    then ok := ok + 1; else problems := problems || 'rules for a deleted account are missing'::text; end if;
  exception when others then problems := problems || ('rules: ' || sqlerrm); end;

  -- 10. run again: no record is added, and the source words still hold
  begin
    n := (select count(*) from private.business_follow_endings); m := (select count(*) from private.connection_endings);
-- migration again
    if (select count(*) from private.business_follow_endings) = n and (select count(*) from private.connection_endings) = m
       and (select count(*) from pg_trigger where tgname in ('connection_ended', 'business_follow_ended') and not tgisinternal) = 2
    then ok := ok + 1; else problems := problems || 'running the migration again changed something'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;
