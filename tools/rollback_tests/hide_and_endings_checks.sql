-- Checks for the hide_and_endings migration (new-look 58 part 1): hiding someone in your own Contacts, and the record of
-- who ended a connection or a follow.
-- People: Ada and Bob are connected; Ada saved Cy, and typed in Oli; Dee is a stranger to Ada; Eve and Fay are connected,
-- then Eve deletes her account; Gil and Hal are connected and the row goes with nobody signed in; Ivy asked Ada and waits.
-- Ada runs a business that Bob, Cy and Eve follow, and a second one that Bob follows and that is then deleted.
-- Covered: who may read and write the new tables; hide and bring back for each kind; what the People table, its counts and
-- the Birthdays view give; a stranger, a waiting request and someone else's typed-in contact refused the same way; hidden
-- through a disconnect and a new scan; each in the other's contacts after a disconnect, someone taken out included; the
-- details stop; asking again; every way a connection or a follow ends; nothing changes or deletes a record.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; dee uuid; eve uuid; fay uuid; gil uuid; hal uuid; ivy uuid; oli uuid; other uuid; biz uuid; biz2 uuid; cid uuid; cid2 uuid; r record; n int; m int; j jsonb; j2 jsonb; st text; st2 text; miss text; ah text; acode uuid; cl_ada text; cl_bob text; cl_ivy text; nobody text := '{}';

  perform set_config('request.jwt.claims', nobody, true);
  ada := pg_temp.test_member('zz58.ada', 'Ada');
  bob := pg_temp.test_member('zz58.bob', 'Bob');
  cy := pg_temp.test_member('zz58.cy', 'Cy');
  dee := pg_temp.test_member('zz58.dee', 'Dee');
  eve := pg_temp.test_member('zz58.eve', 'Eve');
  fay := pg_temp.test_member('zz58.fay', 'Fay');
  gil := pg_temp.test_member('zz58.gil', 'Gil');
  hal := pg_temp.test_member('zz58.hal', 'Hal');
  ivy := pg_temp.test_member('zz58.ivy', 'Ivy');
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_ivy := json_build_object('sub', ivy, 'role', 'authenticated')::text;
  insert into public.connections (requester, addressee, status, source, created_at, accepted_at)
  values (bob, ada, 'accepted', 'scan', '2024-02-27', '2024-03-01') returning id into cid;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (eve, fay, 'accepted', 'app', now()), (gil, hal, 'accepted', 'app', now());
  insert into public.saved_contacts (owner, member, source) values (ada, cy, 'search');
  insert into public.saved_contacts (owner, member, source, removed_at) values (bob, ada, 'card', now());
  insert into public.offline_contacts (owner, name) values (ada, 'Oli Zz58') returning id into oli;
  insert into public.offline_contacts (owner, name) values (bob, 'Pia Zz58') returning id into other;
  insert into public.contact_notes (owner, contact, how_met) values (ada, bob, 'Zz58 at a show');
  insert into public.businesses (name, handle, created_by) values ('Zz58 Records', 'zz58' || substr(md5(random()::text), 1, 8), ada) returning id into biz;
  insert into public.businesses (name, handle, created_by) values ('Zz58 Two', 'zz58t' || substr(md5(random()::text), 1, 8), ada) returning id into biz2;
  insert into public.business_follows (business_id, profile_id) values (biz, bob), (biz, cy), (biz, eve), (biz2, bob);
  insert into public.profile_private (id, birth_day, birth_month, birthday_shown) values (bob, 3, 4, true)
  on conflict (id) do update set birth_day = 3, birth_month = 4, birthday_shown = true;
  select p.handle, k.code into ah, acode from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = ada;

  -- 1. who may touch what: members read their own records and write nothing; the two endings are nobody's
  begin
    if has_column_privilege('authenticated', 'public.contact_records', 'hidden_at', 'SELECT')
       and not has_any_column_privilege('anon', 'public.contact_records', 'SELECT')
       and not exists (select 1 from (values ('authenticated'), ('anon')) x(rl), (values ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) o(op),
                       (values ('public.contact_records'), ('private.connection_endings'), ('private.business_follow_endings')) t(tb)
                       where has_table_privilege(x.rl, t.tb, o.op))
       and not exists (select 1 from (values ('authenticated'), ('anon')) x(rl), (values ('private.connection_endings'), ('private.business_follow_endings')) t(tb)
                       where has_any_column_privilege(x.rl, t.tb, 'SELECT, INSERT, UPDATE'))
       and has_function_privilege('authenticated', 'public.contact_hide(uuid, uuid, boolean)', 'execute')
       and not has_function_privilege('anon', 'public.contact_hide(uuid, uuid, boolean)', 'execute')
       and (select relrowsecurity from pg_class where oid = 'public.contact_records'::regclass)
    then ok := ok + 1; else problems := problems || 'grants on the new tables or the function'::text; end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;

  -- 2. hide each kind; twice is the same; the table, its counts, the search, Hidden's own list and Birthdays
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.my_contacts_table(p_limit => 500);
    n := (j ->> 'total')::int;
    select count(*) into m from public.my_contact_dates() x where x.id = bob and x.birth_day = 3;
    if (j -> 'facets' ->> 'hidden')::int = 0 and m = 1
       and (select count(*) from jsonb_array_elements(j -> 'rows') x where x ->> 'id' in (bob::text, cy::text, oli::text)) = 3
    then ok := ok + 1; else problems := problems || ('before hiding: ' || coalesce(j ->> 'facets', 'null')); end if;
    perform public.contact_hide(p_member => bob); perform public.contact_hide(p_member => cy);
    j2 := public.contact_hide(p_offline => oli); perform public.contact_hide(p_offline => oli);
    j := public.my_contacts_table(p_limit => 500);
    if (j2 ->> 'hidden')::boolean and (j ->> 'total')::int = n - 3 and (j -> 'counts' ->> 'all')::int = n - 3 and (j -> 'facets' ->> 'hidden')::int = 3
       and not exists (select 1 from jsonb_array_elements(j -> 'rows') x where x ->> 'id' in (bob::text, cy::text, oli::text))
       and not exists (select 1 from public.my_contact_dates() x where x.id = bob)
    then ok := ok + 1; else problems := problems || ('hidden people still counted or listed: ' || (j - 'rows')::text); end if;
    j := public.my_contacts_table(p_filters => '{"hidden":"true"}', p_limit => 500);
    j2 := public.my_contacts_table(p_q => 'oli zz58', p_filters => '{"hidden":"true"}');
    if (j ->> 'total')::int = 3 and jsonb_array_length(j -> 'rows') = 3 and (j -> 'counts' ->> 'all')::int = n - 3 and (j -> 'facets' ->> 'hidden')::int = 3
       and (j2 ->> 'total')::int = 1 and (j2 -> 'facets' ->> 'hidden')::int = 1
    then ok := ok + 1; else problems := problems || ('the Hidden choice: ' || (j - 'rows')::text); end if;
    perform public.contact_hide(p_member => cy, p_on => false); perform public.contact_hide(p_offline => oli, p_on => false);
    j2 := public.contact_hide(p_offline => oli, p_on => false);
    j := public.my_contacts_table(p_limit => 500);
    if not (j2 ->> 'hidden')::boolean and (j ->> 'total')::int = n - 1 and (j -> 'facets' ->> 'hidden')::int = 1
    then ok := ok + 1; else problems := problems || ('bringing back: ' || (j - 'rows')::text); end if;
    reset role; perform set_config('request.jwt.claims', nobody, true);
  exception when others then problems := problems || ('hide: ' || sqlerrm); end;
  reset role;

  -- 3. only people in your contacts, and the refusal reads the same whoever the id is
  begin
    perform set_config('request.jwt.claims', cl_ivy, true); set local role authenticated;
    perform public.connect_request(ada, null, 'app');
    perform set_config('request.jwt.claims', cl_ada, true);
    st := null; miss := null;
    begin perform public.contact_hide(p_member => gen_random_uuid()); exception when others then st := sqlstate || sqlerrm; end;
    st2 := null; begin perform public.contact_hide(p_member => dee); exception when others then st2 := sqlstate || sqlerrm; end;
    if st is null or st2 is distinct from st then miss := concat_ws(', ', miss, 'a stranger'); end if;
    st2 := null; begin perform public.contact_hide(p_member => ivy); exception when others then st2 := sqlstate || sqlerrm; end;
    if st2 is distinct from st then miss := concat_ws(', ', miss, 'a waiting request'); end if;
    st2 := null; begin perform public.contact_hide(p_offline => other); exception when others then st2 := sqlstate || sqlerrm; end;
    if st2 is distinct from st then miss := concat_ws(', ', miss, 'someone else''s typed-in contact'); end if;
    st2 := null; begin perform public.contact_hide(p_member => bob, p_offline => oli); exception when others then st2 := sqlstate; end;
    if st2 is null then miss := concat_ws(', ', miss, 'two people at once'); end if;
    st2 := null; begin perform public.contact_hide(); exception when others then st2 := sqlstate; end;
    if st2 is null then miss := concat_ws(', ', miss, 'nobody'); end if;
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if miss is null then ok := ok + 1; else problems := problems || ('contact_hide took, or answered differently for: ' || miss); end if;
  exception when others then problems := problems || ('refusals: ' || sqlerrm); end;
  reset role;

  -- 4. Bob can't learn Ada hid him, by the table or by any direct write; a stranger reads nothing
  begin
    miss := null;
    perform set_config('request.jwt.claims', cl_bob, true); set local role authenticated;
    select count(*) into n from public.contact_records;
    if n > 0 then miss := concat_ws(', ', miss, 'read'); end if;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> 'rows') x where x ->> 'id' = ada::text) is not true
       or (public.my_contacts_table() -> 'facets' ->> 'hidden')::int <> 0 then miss := concat_ws(', ', miss, 'his own table changed'); end if;
    begin insert into public.contact_records (owner, member, hidden_at) values (bob, dee, now()); miss := concat_ws(', ', miss, 'insert'); exception when others then null; end;
    begin update public.contact_records set hidden_at = null; miss := concat_ws(', ', miss, 'update'); exception when others then null; end;
    begin delete from public.contact_records; miss := concat_ws(', ', miss, 'delete'); exception when others then null; end;
    begin perform 1 from private.connection_endings; miss := concat_ws(', ', miss, 'connection endings'); exception when others then null; end;
    begin perform 1 from private.business_follow_endings; miss := concat_ws(', ', miss, 'follow endings'); exception when others then null; end;
    reset role;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    begin perform 1 from public.contact_records; miss := concat_ws(', ', miss, 'a stranger reads'); exception when others then null; end;
    begin perform public.contact_hide(p_member => ada); miss := concat_ws(', ', miss, 'a stranger hides'); exception when others then null; end;
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if miss is null then ok := ok + 1; else problems := problems || ('someone else can: ' || miss); end if;
  exception when others then problems := problems || ('privacy: ' || sqlerrm); end;
  reset role;

  -- 5. Ada disconnects from Bob: one record saying so and how it had started; each in the other's contacts (Bob had
  --    taken Ada out: back, with his first reason kept); Bob still hidden for Ada; her words still there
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
       and exists (select 1 from public.contact_records where owner = ada and member = bob and hidden_at is not null)
       and exists (select 1 from public.contact_notes where owner = ada and contact = bob and how_met = 'Zz58 at a show')
    then ok := ok + 1; else problems := problems || 'after a disconnect: not in each other''s contacts, not hidden any more, or the words went'::text; end if;
  exception when others then problems := problems || ('disconnect: ' || sqlerrm); end;
  reset role;

  -- 6. the details stop, both ways, and each is listed as not connected
  begin
    miss := null;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    perform public.contact_hide(p_member => bob, p_on => false);
    if exists (select 1 from public.contact_emails() e where to_jsonb(e)::text like '%' || bob::text || '%') then miss := concat_ws(', ', miss, 'contact_emails'); end if;
    if exists (select 1 from public.my_contact_dates() x where x.id = bob and x.birth_day is not null) then miss := concat_ws(', ', miss, 'birthday'); end if;
    j := (select x from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> 'rows') x where x ->> 'id' = bob::text);
    if j is null or j::text like '%zz58.bob@example.test%' then miss := concat_ws(', ', miss, 'the table: ' || coalesce(j::text, 'no row')); end if;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table(p_status => 'connected', p_limit => 500) -> 'rows') x where x ->> 'id' = bob::text) then miss := concat_ws(', ', miss, 'still under Connected'); end if;
    perform set_config('request.jwt.claims', cl_bob, true);
    if exists (select 1 from public.contact_emails() e where to_jsonb(e)::text like '%' || ada::text || '%') then miss := concat_ws(', ', miss, 'contact_emails, the other way'); end if;
    j := (select x from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> 'rows') x where x ->> 'id' = ada::text);
    if j is null or j::text like '%zz58.ada@example.test%' then miss := concat_ws(', ', miss, 'the table, the other way'); end if;
    if not exists (select 1 from public.member_names(array[ada])) then miss := concat_ws(', ', miss, 'no name to show'); end if;
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if miss is null then ok := ok + 1; else problems := problems || ('after a disconnect: ' || miss); end if;
  exception when others then problems := problems || ('details: ' || sqlerrm); end;
  reset role;

  -- 7. asking again works at once, both ways; ending a waiting request saves nobody and is no ending; hidden stays
  --    through a new connection by card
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
    insert into public.saved_contacts (owner, member, source) values (ada, bob, 'disconnected');
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    perform public.contact_hide(p_member => bob);
    perform set_config('request.jwt.claims', cl_bob, true);
    perform public.connect_by_card(ah, acode, null, null);
    perform set_config('request.jwt.claims', cl_ada, true);
    if not exists (select 1 from jsonb_array_elements(public.my_contacts_table(p_filters => '{"hidden":"true"}', p_limit => 500) -> 'rows') x where x ->> 'id' = bob::text)
    then miss := concat_ws(', ', miss, 'a new card scan undid hidden'); end if;
    reset role; perform set_config('request.jwt.claims', nobody, true);
    if miss is null then ok := ok + 1; else problems := problems || ('asking again: ' || miss); end if;
  exception when others then problems := problems || ('asking again: ' || sqlerrm); end;
  reset role;

  -- 8. ended with nobody signed in: recorded, by nobody, and saves nobody
  begin
    delete from public.connections where requester = gil and addressee = hal;
    if exists (select 1 from private.connection_endings where member_a = least(gil, hal) and member_b = greatest(gil, hal) and ended_by is null and how = 'other')
       and not exists (select 1 from public.saved_contacts where owner in (gil, hal))
    then ok := ok + 1; else problems := problems || 'a connection ended by nobody signed in: no record, or the wrong one'::text; end if;
  exception when others then problems := problems || ('ended by nobody: ' || sqlerrm); end;

  -- 9. who stopped following: the follower; a business that goes; an account that goes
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

  -- 10. Eve deletes her account: the deletion goes through; her follow ends as the account's; whom she hid goes; Fay,
  --     who has her as a former member, can hide her; a connection row that goes later is the account's too
  begin
    insert into public.contact_records (owner, member, hidden_at) values (eve, fay, now());
    delete from auth.users where id = eve;
    if exists (select 1 from public.profiles where id = eve and deleted_at is not null)
       and (select count(*) from private.business_follow_endings where profile_id = eve and ended_by is null and how = 'account_gone') = 1   -- 0 with keep_when_account_goes false
       and not exists (select 1 from public.contact_records where owner = eve)
    then ok := ok + 1; else problems := problems || 'deleting an account: not done, or its follow or hidden people wrong'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true); set local role authenticated;
    j := public.contact_hide(p_member => eve);
    reset role; perform set_config('request.jwt.claims', nobody, true);
    delete from public.connections where requester = eve and addressee = fay;
    if (j ->> 'hidden')::boolean
       and exists (select 1 from private.connection_endings where member_a = least(eve, fay) and member_b = greatest(eve, fay) and ended_by is null and how = 'account_gone')
    then ok := ok + 1; else problems := problems || 'a former member: can''t be hidden, or the end isn''t recorded'::text; end if;
  exception when others then problems := problems || ('account deleted: ' || sqlerrm); end;
  reset role;

  -- 11. nobody changes or deletes a record of an ending, the database owner included
  begin
    miss := null;
    begin update private.connection_endings set how = 'other'; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'update'); end if; exception when insufficient_privilege then null; end;
    begin delete from private.connection_endings; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'delete'); end if; exception when insufficient_privilege then null; end;
    begin update private.business_follow_endings set how = 'other'; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'update a follow''s'); end if; exception when insufficient_privilege then null; end;
    begin delete from private.business_follow_endings; get diagnostics n = row_count; if n > 0 then miss := concat_ws(', ', miss, 'delete a follow''s'); end if; exception when insufficient_privilege then null; end;
    if miss is null then ok := ok + 1; else problems := problems || ('a record of an ending can be changed: ' || miss); end if;
  exception when others then problems := problems || ('kept: ' || sqlerrm); end;

  -- 12. every link from the new tables to a member has its rule for a deleted account
  begin
    if (select count(*) from private.former_member_rules where tbl in ('public.contact_records', 'private.connection_endings', 'private.business_follow_endings')) = 9
    then ok := ok + 1; else problems := problems || 'rules for a deleted account are missing'::text; end if;
  exception when others then problems := problems || ('rules: ' || sqlerrm); end;

  -- 13. run again: nothing hidden is lost, no record is added, and the source words still hold
  begin
    n := (select count(*) from public.contact_records); m := (select count(*) from private.connection_endings);
-- migration again
    if (select count(*) from public.contact_records) = n and (select count(*) from private.connection_endings) = m
       and (select count(*) from pg_trigger where tgname in ('connection_ended', 'business_follow_ended') and not tgisinternal) = 2
    then ok := ok + 1; else problems := problems || 'running the migration again changed something'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;
