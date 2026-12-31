-- Checks for the person_blocks migration (new-look 58 part 2, the database: the store, block and unblock, and the doors that
-- connect, save and list).
-- People: Lee blocks Ben. Kit is connected to both and introduced them; Ana is on a business's team with Ben. Lee has a
-- personal card and a work card.
-- The heart of it is part 3: everything Ben can read or call on these paths, after a block, beside the same after what
-- happens to anyone (a disconnect, an ask taken back, a Not now, or nothing at all). The two must be the same.
-- Each part undoes itself by raising 'pb_undo', so every part starts from the same people. A block has one now(), so time
-- passes by moving a row's dates back; a block's own dates are clock_timestamp().
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: lee uuid; ben uuid; kit uuid; ana uuid; cid uuid; cid2 uuid; lcode uuid; wcode uuid; wface uuid; bcode uuid; biz uuid; team uuid; brd uuid; blist uuid; mylist uuid; j jsonb; j2 jsonb; x jsonb; y jsonb; miss text; st text; k text; n int; m int; r record; s record;

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.pb_as(p uuid) returns void language plpgsql as $f$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated; end $f$;
  create or replace function pg_temp.pb_out() returns void language plpgsql as $f$ begin
    reset role; perform set_config('request.jwt.claims', '{}', true); end $f$;
  -- one call as one member: its answer, or its error with the code and detail. p_keep false: undone again
  create or replace function pg_temp.pb_call(p_me uuid, p_sql text, p_keep boolean default true, out o jsonb) language plpgsql as $f$
  declare msg text; code text; det text;
  begin
    begin
      perform pg_temp.pb_as(p_me);
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
      perform pg_temp.pb_out();
      if not p_keep then raise exception 'pb_undo'; end if;
    exception when others then
      get stacked diagnostics msg = message_text, code = returned_sqlstate, det = pg_exception_detail;
      if msg <> 'pb_undo' then o := jsonb_build_object('error', msg, 'code', code, 'detail', det); end if;
    end;
    perform pg_temp.pb_out();
  end $f$;
  create or replace function pg_temp.pb_share(p_by uuid, p_code uuid, p_method text, p_tag text) returns void language plpgsql as $f$
  declare kid uuid;
  begin
    select id into kid from public.cards where code = p_code;
    perform pg_temp.pb_as(p_by); perform public.record_share(kid, p_method, p_tag); perform pg_temp.pb_out();
  end $f$;
  create or replace function pg_temp.pb_age(p_cid uuid, p_by interval) returns void language plpgsql as $f$ begin
    update public.connections set created_at = created_at - p_by where id = p_cid;
    update public.connection_requests set created_at = created_at - p_by where connection_id = p_cid;
  end $f$;
  -- everything a member can read that has to do with one other member, as {what: answer}; an error is an answer too
  create or replace function pg_temp.pb_seen(p_me uuid, p_other uuid, p_cid uuid, p_code uuid, out o jsonb) language plpgsql as $f$
  declare q text[]; a jsonb;
  begin
    o := '{}';
    foreach q slice 1 in array array[
      ['the connections rows', '(select jsonb_agg(to_jsonb(c) order by c.requester, c.addressee) from public.connections c)'],
      ['my_requests', 'public.my_requests()'],
      ['asks_for_me', 'public.asks_for_me()'],
      ['asks_for_me, by id', 'public.asks_for_me(%2$L)'],
      ['card_state', 'public.card_state(''zz'', %3$L)'],
      ['card_state, in person', 'public.card_state(''zz'', %3$L, null, ''zz58bleeshow'')'],
      ['open_card', '(select jsonb_agg(to_jsonb(t)) from public.open_card(null::text, %3$L::uuid, null::uuid, null::text) t)'],
      ['directory_table', 'public.directory_table(''zz58b'', p_limit => 200)'],
      ['directory_table, browsing', 'public.directory_table(p_limit => 500)'],
      ['directory_table, by name', 'public.directory_table(''Lee Zzmember'')'],
      ['my_contacts_table', 'public.my_contacts_table(p_limit => 500)'],
      ['my_contacts_page', '(select jsonb_agg(to_jsonb(t)) from public.my_contacts_page(lim => 200) t)'],
      ['find_member', '(select jsonb_agg(to_jsonb(t)) from public.find_member((select ''@'' || handle from public.profiles where id = %1$L)) t)'],
      ['find_member, by email', '(select jsonb_agg(to_jsonb(t)) from public.find_member(''zz58b.lee@example.test'') t)'],
      ['search_all', 'public.search_all(''zz58b'')'],
      ['search_v2', 'public.search_v2(''zz58b'')'],
      ['search_v2, browsing', 'public.search_v2('''', ''people'')'],
      ['search_v2, by name', 'public.search_v2(''Lee Zzmember'', ''people'')'],
      ['find_member, by business', '(select jsonb_agg(to_jsonb(t) order by t.id, t::text) from public.find_member(''Zz58b'') t)'],
      ['intros_for_me', 'public.intros_for_me()'],
      ['the introductions', '(select jsonb_agg(to_jsonb(t) order by t.id) from public.introductions t)'],
      ['intro_stories', '(select jsonb_agg(to_jsonb(t)) from public.intro_stories(%1$L, auth.uid()) t)'],
      ['my_network', '(select jsonb_agg(to_jsonb(t)) from public.my_network() t)'],
      ['common_connections', '(select jsonb_agg(to_jsonb(t)) from public.common_connections(%1$L) t)'],
      ['events_together', '(select jsonb_agg(to_jsonb(t)) from public.events_together(%1$L) t)'],
      ['contact_emails', '(select jsonb_agg(to_jsonb(t)) from public.contact_emails() t)'],
      ['my_contact_dates', '(select jsonb_agg(to_jsonb(t)) from public.my_contact_dates() t)'],
      ['my_following', 'public.my_following()'],
      ['my_notifications', 'public.my_notifications(100, true)'],
      ['my_notification_count', 'public.my_notification_count(true)'],
      ['the saved contacts', '(select jsonb_agg(to_jsonb(t) order by t.member) from public.saved_contacts t)'],
      ['the notes on contacts', '(select jsonb_agg(to_jsonb(t) order by t.contact) from public.contact_notes t)'],
      ['the first links', '(select jsonb_agg(to_jsonb(t) order by t.member_a, t.member_b) from public.first_links t)'],
      ['who they met', '(select jsonb_agg(to_jsonb(t) order by t.id) from public.met_at t)'],
      ['the follows', '(select jsonb_agg(to_jsonb(t) order by t.follower, t.followed) from public.person_follows t)'],
      ['who is in the lists', '(select jsonb_agg(to_jsonb(t) order by t.list_id, t.id) from public.list_members t)'],
      ['the profile', '(select jsonb_agg(to_jsonb(t)) from (select id, handle, first_name, city from public.profiles where id = %1$L) t)'],
      ['the name', '(select jsonb_agg(to_jsonb(t)) from public.member_names(array[%1$L]::uuid[]) t)'],
      ['my_boards', 'public.my_boards()'],
      ['block_question', 'public.block_question(%1$L)'],
      ['who is on the board', 'public.board_members_list((select (b ->> ''id'')::uuid from jsonb_array_elements(public.my_boards() -> ''mine'') b limit 1))'],
      ['pass_on_card', '(select to_jsonb(t) from public.pass_on_card(%1$L) t)']
    ] loop
      a := pg_temp.pb_call(p_me, format(q[2], p_other, p_cid, p_code));
      o := o || jsonb_build_object(q[1], a);
    end loop;
    o := o || jsonb_build_object('the 20 a day', private.request_quota(p_me));
  end $f$;
  -- the answers of what they can press, each from the same start and undone again. p_out: an ask of theirs is out, so the
  -- calls that ask are among those that must not differ, and so is what can be read after each
  create or replace function pg_temp.pb_pressed(p_me uuid, p_other uuid, p_kit uuid, p_cid uuid, p_code uuid, p_out boolean, out o jsonb) language plpgsql as $f$
  declare q text; a jsonb; after_ jsonb;
  begin
    o := '{}';
    foreach q in array array['public.connection_accept(%2$L)', 'public.connection_decline(%2$L)', 'public.connection_remove(%2$L)', 'public.connection_take_back(%2$L)',
        'public.contact_unsave(%1$L)', 'public.introduce(%1$L, %4$L)', 'public.member_unblock(%1$L)', 'public.member_block(%1$L)', 'public.my_blocks()']
      || case when p_out then array['public.connect_request(%1$L)', 'public.connect_request(%1$L, ''zz58b hello'', ''directory'')', 'public.ask_by_card(''zz'', %3$L)',
        'public.ask_by_card(''zz'', %3$L, null, ''zz58bleeprint'')', 'public.ask_by_card(''zz'', %3$L, null, ''zz58bleeshow'')',
        'public.connect_by_card(''zz'', %3$L)', 'public.connect_by_card(''zz'', %3$L, null, ''zz58bleeshow'')'] else '{}'::text[] end loop
      begin
        a := pg_temp.pb_call(p_me, format(q, p_other, p_cid, p_code, p_kit));
        after_ := pg_temp.pb_seen(p_me, p_other, p_cid, p_code);
        raise exception 'pb_undo';
      exception when others then if sqlerrm <> 'pb_undo' then a := to_jsonb('broke: ' || sqlerrm); end if; end;
      perform pg_temp.pb_out();
      o := o || jsonb_build_object(q, a, q || ', then what they read', after_);
    end loop;
  end $f$;
  -- the same two people after p_act by p_by, undone again
  create or replace function pg_temp.pb_after(p_act text, p_by uuid, p_me uuid, p_kit uuid, p_cid uuid, p_code uuid, p_out boolean, out o jsonb) language plpgsql as $f$
  declare a jsonb;
  begin
    begin
      if p_act <> '' then
        a := pg_temp.pb_call(p_by, format(p_act, p_me, p_cid));
        if a ? 'error' then raise exception 'the act: %', a; end if;
      end if;
      o := pg_temp.pb_seen(p_me, p_by, p_cid, p_code) || pg_temp.pb_pressed(p_me, p_by, p_kit, p_cid, p_code, p_out);
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then o := jsonb_build_object('broke', sqlerrm || p_act); end if; end;
    perform pg_temp.pb_out();
  end $f$;

  lee := pg_temp.test_member('zz58b.lee', 'Lee', p_business => 'Zz58b Lee Works', p_work_email => true, p_searchable => true);
  ben := pg_temp.test_member('zz58b.ben', 'Ben', p_searchable => true);
  kit := pg_temp.test_member('zz58b.kit', 'Kit', p_searchable => true);
  ana := pg_temp.test_member('zz58b.ana', 'Ana', p_searchable => true);
  select code into lcode from public.cards where profile_id = lee and kind = 'personal';
  select code, work_email_id into wcode, wface from public.cards where profile_id = lee and kind = 'work';
  select code into bcode from public.cards where profile_id = ben and kind = 'personal';
  update public.profiles set pass_on = true where id in (lee, ben, kit);
  update public.profiles set find_by_email = true where id = lee;   -- looked up by email below
  perform pg_temp.pb_share(lee, lcode, 'show', 'zz58bleeshow'); perform pg_temp.pb_share(lee, lcode, 'print', 'zz58bleeprint');
  perform pg_temp.pb_share(lee, wcode, 'show', 'zz58bleework'); perform pg_temp.pb_share(ben, bcode, 'show', 'zz58bbenshow');
  insert into public.connections (requester, addressee, status, source, accepted_at) values (kit, lee, 'accepted', 'app', now()), (kit, ben, 'accepted', 'app', now());
  perform pg_temp.pb_share(kit, lcode, 'pass_copy', 'zz58bkitpass');
  insert into public.introductions (introducer, person_a, person_b, note) values (kit, lee, ben, 'Zz58b meet');
  insert into public.boards (slug, name, created_by) values ('zz58b-' || substr(md5(random()::text), 1, 8), 'Zz58b Night Shift', kit) returning id into brd;
  insert into public.board_members (board_id, profile_id, joined_via) values (brd, lee, 'admin'), (brd, ben, 'admin') on conflict do nothing;
  insert into public.boards (slug, name, created_by, archived_at) values ('zz58b-' || substr(md5(random()::text), 1, 8), 'Zz58b Gone', kit, now()) returning id into cid;
  insert into public.board_members (board_id, profile_id, joined_via) values (cid, lee, 'admin'), (cid, ben, 'admin') on conflict do nothing;
  insert into public.boards (slug, name, created_by) values ('zz58b-' || substr(md5(random()::text), 1, 8), 'Zz58b Only Lee', kit) returning id into cid;
  insert into public.board_members (board_id, profile_id, joined_via) values (cid, lee, 'admin') on conflict do nothing;
  insert into public.businesses (name, handle, created_by) values ('Zz58b Records', 'zz58b' || substr(md5(random()::text), 1, 8), ben) returning id into biz;
  insert into public.business_members (business_id, profile_id, role) values (biz, ben, 'admin'), (biz, ana, 'admin') on conflict do nothing;
  insert into public.businesses (name, handle, created_by) values ('Zz58b Team', 'zz58bt' || substr(md5(random()::text), 1, 8), kit) returning id into team;
  insert into public.business_members (business_id, profile_id, role) values (team, ben, 'admin'), (team, lee, 'admin') on conflict do nothing;
  insert into public.business_follows (business_id, profile_id) values (biz, lee);
  insert into public.lists (business_id, name, created_by) values (biz, 'Zz58b guests', ben) returning id into blist;
  insert into public.lists (owner, name, created_by) values (ben, 'Zz58b friends', ben) returning id into mylist;
  insert into public.contact_notes (owner, contact, how_met) values (lee, ben, 'Zz58b at a show'), (ben, lee, 'Zz58b at a show');

  -- 1. the two tables are nobody's, and only members call the three
  begin
    miss := null;
    foreach st in array array['authenticated', 'anon'] loop
      foreach k in array array['private.person_blocks', 'private.block_attempts'] loop
        if has_table_privilege(st, k, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER') or has_any_column_privilege(st, k, 'SELECT, INSERT, UPDATE')
        then miss := concat_ws(', ', miss, st || ' on ' || k); end if;
      end loop;
      foreach k in array array['private.person_blocked(uuid,uuid)', 'private.block_attempt(uuid,uuid,text)', 'private.shared_places(uuid,uuid)', 'private.ask_wait_why(uuid,uuid)', 'private.name_words(uuid)', 'private.named_by(uuid,text[])', 'private.blocks_of(uuid,boolean)', 'private.blockers_of(uuid)'] loop
        if has_function_privilege(st, k, 'EXECUTE') then miss := concat_ws(', ', miss, st || ' calls ' || k); end if;
      end loop;
      foreach k in array array['public.block_question(uuid)', 'public.member_block(uuid)', 'public.member_unblock(uuid)', 'public.my_blocks()'] loop
        if has_function_privilege(st, k, 'EXECUTE') <> (st = 'authenticated') then miss := concat_ws(', ', miss, st || ' and ' || k); end if;
      end loop;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('who may touch blocks: ' || miss); end if;
  exception when others then problems := problems || ('who may touch blocks: ' || sqlerrm); end;
  begin
    -- the store is read in these places and no other
    select string_agg(f, ', ' order by f collate "C") into st from (select z.nspname || '.' || p.proname as f from pg_proc p join pg_namespace z on z.oid = p.pronamespace
      where z.nspname in ('public', 'private') and p.prosrc ~ 'person_blocks|block_attempts' and p.proname not like 'note\_held\_back%' and p.proname <> 'block_before_account_goes'   -- those are the next migration's, and in its test
        and p.proname <> 'admin_report_open') q;   -- the app owner's, a count only: person_reports
    if st = 'private.ask_wait_why, private.block_attempt, private.blockers_of, private.blocks_of, private.person_blocked, public.member_block, public.member_unblock, public.my_blocks' then ok := ok + 1;
    else problems := problems || ('who reads the store: ' || coalesce(st, 'nobody')); end if;
    miss := null;
    if has_table_privilege('authenticated', 'public.person_follows', 'INSERT') or has_any_column_privilege('authenticated', 'public.person_follows', 'INSERT') then miss := 'a member can still follow a person'; end if;
    if not has_table_privilege('authenticated', 'public.person_follows', 'SELECT') or not has_table_privilege('authenticated', 'public.person_follows', 'DELETE') then miss := concat_ws(', ', miss, 'reading or ending a follow went'); end if;
    j := pg_temp.pb_call(ben, 'public.member_block(auth.uid())', false);
    if j ->> 'code' is distinct from 'P0002' then miss := concat_ws(', ', miss, 'blocking yourself: ' || j::text); end if;
    j := pg_temp.pb_call(ben, 'public.member_block(gen_random_uuid())', false);
    if j ->> 'code' is distinct from 'P0002' then miss := concat_ws(', ', miss, 'blocking nobody: ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || miss; end if;
  exception when others then problems := problems || ('who may: ' || sqlerrm); end;
  -- what lists many people reads the caller's blocks once a call, as a set, and never asks about one person at a time
  begin
    miss := null;
    foreach k in array array['public.directory_table(text,jsonb,text,text,integer,integer)', 'private.sv_people(uuid,text[],jsonb,text)', 'public.search_v2(text,text,jsonb,text,integer,integer)', 'public.search_all(text)',
        'public.find_member(text)', 'public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'private.list_pool(uuid)'] loop
      st := (select prosrc from pg_proc where oid = to_regprocedure(k));
      if st is null or st ~ 'person_blocked|note_held_back|person_blocks' or st !~ 'private\.block(s|ers)_of\(' then miss := concat_ws(', ', miss, k); end if;
      if st ~ 'blk uuid' and (select count(*) from regexp_matches(st, 'private\.blocks_of\(', 'g')) <> 1 then miss := concat_ws(', ', miss, k || ' more than once'); end if;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('asks about each person: ' || miss); end if;
  exception when others then problems := problems || ('asks about each person: ' || sqlerrm); end;
  perform pg_temp.pb_out();

  -- 2. connected, and Lee blocks Ben
  begin
    insert into public.connections (requester, addressee, status, source, accepted_at) values (ben, lee, 'accepted', 'app', now()) returning id into cid;
    perform pg_temp.pb_share(ben, lcode, 'pass_copy', 'zz58bbenpass');
    miss := null; x := private.request_quota(ben);
    -- the question before it: the same places, by the same names, whoever asks; nothing of a place only one is on
    j2 := pg_temp.pb_call(lee, format('public.block_question(%L)', ben));
    if j2 -> 'shared' is distinct from '[{"kind": "board", "name": "Zz58b Night Shift"}, {"kind": "team", "name": "Zz58b Team"}]' or pg_temp.pb_call(ben, format('public.block_question(%L)', lee)) -> 'shared' is distinct from j2 -> 'shared'
       or (select string_agg(v ->> 'name', ', ' order by i) from jsonb_array_elements(j2 -> 'businesses') with ordinality b(v, i)) is distinct from 'Zz58b Records, Zz58b Team'
       or (select string_agg(v ->> 'name', ', ' order by i) from jsonb_array_elements(pg_temp.pb_call(ben, format('public.block_question(%L)', lee)) -> 'businesses') with ordinality b(v, i)) is distinct from 'Zz58b Lee Works, Zz58b Team'
       or not j2 -> 'businesses' -> 0 ?& array['id', 'handle'] then miss := 'the question ' || j2::text; end if;
    if pg_temp.pb_call(lee, format('public.block_question(%L)', lee)) <> '{"shared": [], "businesses": []}' or pg_temp.pb_call(lee, 'public.block_question(gen_random_uuid())') <> '{"shared": [], "businesses": []}' or pg_temp.pb_call(lee, 'public.block_question(null)') <> '{"shared": [], "businesses": []}' then miss := concat_ws(', ', miss, 'the question about nobody'); end if;
    -- Ana, not connected to Ben: with a name to go by and no more, no business is named
    update public.profiles set find_level = 'exact' where id = ben;
    if pg_temp.pb_call(ana, format('public.block_question(%L)', ben)) -> 'businesses' is distinct from '[]' or not exists (select 1 from public.profiles where id = ben and find_level = 'exact') then miss := concat_ws(', ', miss, 'businesses of someone seen by name only'); end if;
    update public.profiles set find_level = 'anyone' where id = ben;
    -- his account is being deleted: in no board's list and named on no team, so the question and the answer name neither
    update public.profiles set deleting_at = now() where id = ben;
    if pg_temp.pb_call(lee, format('public.block_question(%L)', ben)) is distinct from '{"shared": [], "businesses": []}' then miss := concat_ws(', ', miss, 'the question while his account goes: ' || pg_temp.pb_call(lee, format('public.block_question(%L)', ben))::text); end if;
    if pg_temp.pb_call(lee, format('public.board_members_list(%L)', brd))::text like '%' || ben || '%' or pg_temp.pb_call(lee, format('(select jsonb_agg(to_jsonb(t)) from public.member_names(array[%L]::uuid[]) t)', ben)) <> 'null' then miss := concat_ws(', ', miss, 'the lists name him'); end if;
    update public.profiles set deleting_at = null where id = ben;
    if private.person_blocked(lee, ben) or not exists (select 1 from public.connections where id = cid and status = 'accepted') then miss := concat_ws(', ', miss, 'the question did something'); end if;
    j := pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    if j is distinct from '{"state": "blocked", "shared": [{"kind": "board", "name": "Zz58b Night Shift"}, {"kind": "team", "name": "Zz58b Team"}]}' then miss := concat_ws(', ', miss, 'the answer ' || j::text); end if;
    if exists (select 1 from public.connections where lee in (requester, addressee) and ben in (requester, addressee)) then miss := concat_ws(', ', miss, 'still connected'); end if;
    if (select count(*) from private.connection_endings where connection_id = cid and ended_by = lee and how = 'removed') <> 1 then miss := concat_ws(', ', miss, 'the ending isn''t recorded'); end if;
    if (select count(*) from public.saved_contacts where removed_at is null and source = 'disconnected' and (owner, member) in ((lee, ben), (ben, lee))) <> 2 then miss := concat_ws(', ', miss, 'not in each other''s contacts'); end if;
    if (select count(*) from public.contact_notes where how_met = 'Zz58b at a show' and (owner, contact) in ((lee, ben), (ben, lee))) <> 2 then miss := concat_ws(', ', miss, 'the notes went'); end if;
    execute 'select count(*) as n, min(blocked_at) as at from private.person_blocks where blocker = $1 and blocked = $2 and ended_at is null' into r using lee, ben;
    if r.n <> 1 or not private.person_blocked(lee, ben) or private.person_blocked(ben, lee) then miss := concat_ws(', ', miss, 'the block''s row'); end if;
    j2 := pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    execute 'select count(*) as n, min(blocked_at) as at from private.person_blocks where blocker = $1 and blocked = $2' into s using lee, ben;
    if j2 is distinct from j or s.n <> 1 or s.at <> r.at then miss := concat_ws(', ', miss, 'blocking twice changed something'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a block while connected: ' || miss); end if;

    -- Ben presses Connect, every way there is; Lee accepting by herself changes nothing
    miss := null;
    update public.profiles set auto_accept = true where id = lee;
    select count(*) into n from public.connection_requests;
    foreach k in array array['public.connect_request(%1$L)', 'public.connect_request(%1$L, ''hi'', ''directory'')', 'public.connect_request(%1$L, null, ''event_invite'')',
        'public.ask_by_card(''zz'', %2$L, null, ''zz58bleeshow'')', 'public.ask_by_card(''zz'', %2$L, null, ''zz58bleeprint'')', 'public.ask_by_card(''zz'', %2$L)',
        'public.ask_by_card(''zz'', %2$L, null, ''zz58bkitpass'')', 'public.ask_by_card(''zz'', %3$L, null, ''zz58bleework'')', 'public.ask_by_card(''zz'', %3$L, %4$L)'] loop
      j := pg_temp.pb_call(ben, format(k, lee, lcode, wcode, wface));
      if j is distinct from '{"state": "unavailable"}' then miss := concat_ws(', ', miss, 'Ben, ' || k || ': ' || j::text); end if;
      if k like '%ask_by_card%' then
        j := pg_temp.pb_call(ben, format(replace(k, 'ask_by_card', 'connect_by_card'), lee, lcode, wcode, wface));
        if j is distinct from 'null' then miss := concat_ws(', ', miss, 'Ben, the old call for ' || k || ': ' || j::text); end if;
      end if;
    end loop;
    foreach k in array array['public.connect_request(%1$L)', 'public.ask_by_card(''zz'', %2$L, null, ''zz58bbenshow'')', 'public.ask_by_card(''zz'', %2$L)'] loop
      j := pg_temp.pb_call(lee, format(k, ben, bcode));
      if j is distinct from '{"state": "blocked"}' then miss := concat_ws(', ', miss, 'Lee, ' || k || ': ' || j::text); end if;
    end loop;
    if pg_temp.pb_call(lee, format('public.connect_by_card(''zz'', %L, null, ''zz58bbenshow'')', bcode)) <> 'null' then miss := concat_ws(', ', miss, 'Lee, the old call'); end if;
    if pg_temp.pb_call(lee, format('public.card_state(''zz'', %L, null, ''zz58bbenshow'')', bcode)) is distinct from jsonb_build_object('state', 'blocked', 'in_person', true, 'member', ben)
       or pg_temp.pb_call(lee, format('public.card_state(''zz'', %L)', bcode)) is distinct from jsonb_build_object('state', 'blocked', 'in_person', false, 'member', ben) then miss := concat_ws(', ', miss, 'card_state for Lee'); end if;
    if pg_temp.pb_call(ben, format('public.card_state(''zz'', %L)', lcode)) <> '{"state": "none", "in_person": false, "asked_you": false}' then miss := concat_ws(', ', miss, 'card_state for Ben'); end if;
    if (select count(*) from public.connection_requests) <> n or exists (select 1 from public.connections where lee in (requester, addressee) and ben in (requester, addressee)) then miss := concat_ws(', ', miss, 'something was made'); end if;
    if private.request_quota(ben) is distinct from x then miss := concat_ws(', ', miss, 'it counted in the 20'); end if;
    execute 'select count(*) as n, count(*) filter (where through = ''request'') as req, count(*) filter (where member = $1 and to_member = $2) as his from private.block_attempts where $1 in (member, to_member)' into r using ben, lee;
    if (r.n, r.req, r.his) is distinct from (2::bigint, 1::bigint, 2::bigint) then miss := concat_ws(', ', miss, 'the attempts: ' || r::text); end if;
    execute 'update private.block_attempts set at = at - interval ''2 minutes'' where member = $1' using ben;
    perform pg_temp.pb_call(ben, format('public.connect_request(%L)', lee));
    execute 'select count(*) from private.block_attempts where member = $1' into m using ben;
    if m <> 3 then miss := concat_ws(', ', miss, 'a later attempt isn''t kept'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('connecting across a block: ' || miss); end if;

    -- Lee's contacts: Ben, saved by the disconnect, is in no row, number or filter; Kit still is; Ben still has Lee; and
    -- unblocked he is back
    miss := null;
    foreach st in array array['blocked', 'unblocked'] loop
      begin
        update public.profiles set city = 'Zz58b Benville' where id = ben;
        if st = 'unblocked' then perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben)); end if;
        foreach k in array array['public.my_contacts_table(p_limit => 500)', 'public.my_contacts_table(p_kind => ''on_app'')', 'public.my_contacts_table(p_q => ''Ben Zzmember'')', 'public.my_contacts_table(p_filters => ''{"city": "Zz58b Benville"}'')'] loop
          j := pg_temp.pb_call(lee, k);
          n := (select count(*) from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = ben::text);
          if n is distinct from (case st when 'blocked' then 0 else 1 end) or (j::text like '%Benville%') is distinct from (st = 'unblocked') then miss := concat_ws(', ', miss, st || ', ' || k || ': ' || coalesce(n::text, left(j::text, 200))); end if;
          if (j ->> 'total')::int is distinct from jsonb_array_length(j -> 'rows') then miss := concat_ws(', ', miss, st || ', ' || k || ': the total ' || coalesce(j ->> 'total', 'none')); end if;
          if k like '%500%' then
            if (j -> 'counts' ->> 'all')::int is distinct from jsonb_array_length(j -> 'rows')
               or (j -> 'counts' ->> 'on_app')::int is distinct from (select count(*)::int from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'on_app') then miss := concat_ws(', ', miss, st || ': the numbers ' || coalesce(j ->> 'counts', 'none')); end if;
            if not exists (select 1 from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = kit::text) then miss := concat_ws(', ', miss, st || ': Kit went'); end if;
          end if;
        end loop;
        if not exists (select 1 from jsonb_array_elements(pg_temp.pb_call(ben, 'public.my_contacts_table(p_limit => 500)') -> 'rows') v where v ->> 'id' = lee::text) then miss := concat_ws(', ', miss, st || ': Ben lost Lee'); end if;
        raise exception 'pb_undo';
      exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
      perform pg_temp.pb_out();
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('whom you block, in your contacts: ' || left(miss, 900)); end if;

    -- finding members. Browsing leaves Ben out of the rows, the numbers and the filters; so do words that are only his
    -- city, his role or a business of his; his name, what he is also known as and his handle find him, marked. Ana, beside
    -- him in every way, is always there and never marked. Unblocked, all of it finds him, unmarked
    miss := null; x := '{}';
    foreach st in array array['blocked', 'unblocked'] loop
      begin
        update public.profiles set city = 'Zz58b Benville', roles = 'Zzfiddler', aka = case id when ben then 'Zzqorvath' end where id in (ben, ana);
        update public.profiles set city = 'Zz58b Anaville' where id = ana;
        if st = 'unblocked' then perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben)); end if;
        for r in select * from (values
            ('browse the directory', 'public.directory_table(p_limit => 500)', 'browse', true), ('the directory, a city', 'public.directory_table(p_filters => ''{"city": "Zz58b Benville"}'')', 'browse', false),
            ('the directory, a role', 'public.directory_table(p_filters => ''{"role": "Zzfiddler"}'')', 'browse', true), ('the directory, only spaces', 'public.directory_table(''  '', p_limit => 500)', 'browse', true),
            ('the directory, words of a city', 'public.directory_table(''Benville'')', 'browse', false), ('the directory, words of a role', 'public.directory_table(''Zzfiddler'')', 'browse', true),
            ('the directory, a name and a role', 'public.directory_table(''Ben Zzfiddler'')', 'browse', false),
            ('the directory, a name', 'public.directory_table(''ben zzmember'')', 'name', false), ('the directory, a first name', 'public.directory_table(''Ben'', p_limit => 500)', 'name', false), ('the directory, also known as', 'public.directory_table(''Zzqorvath'')', 'name', false),
            ('the directory, a handle', 'public.directory_table(''zz58b_ben'')', 'name', false),
            ('browse people', 'public.search_v2('''', ''people'', lim => 50)', 'browse', null), ('people, a role', 'public.search_v2(''Zzfiddler'', ''people'')', 'browse', true), ('people, a city', 'public.search_v2(''Benville'', ''people'')', 'browse', false),
            ('everything, a role', 'public.search_v2(''Zzfiddler'')', 'browse', true), ('people, a name', 'public.search_v2(''Ben Zzmember'', ''people'')', 'name', false), ('everything, a name', 'public.search_v2(''Zzqorvath'')', 'name', false),
            ('the older search, a role', 'public.search_all(''Zzfiddler'')', 'browse', true), ('the older search, a name', 'public.search_all(''Ben Zzmember'')', 'name', false),
            ('the older search, close to a name', 'public.search_all(''Zzqorvoth'')', 'name', false), ('the older search, close to a role', 'public.search_all(''Zzfiddlar'')', 'browse', true),
            ('a business', '(select jsonb_build_object(''rows'', jsonb_agg(to_jsonb(t))) from public.find_member(''Zz58b Records'') t)', 'browse', true),
            ('an exact handle', format('(select jsonb_build_object(''rows'', jsonb_agg(to_jsonb(t))) from public.find_member(%L) t)', (select '@' || handle from public.profiles where id = ben)), 'name', false)) v(what, call, how, ana_too) loop
          j := pg_temp.pb_call(lee, r.call);
          j2 := coalesce(nullif(j -> 'rows', 'null'), j -> 'results' -> 'people', nullif(j -> 'people', '[]'), j -> 'close' -> 'people', '[]');
          select count(*) filter (where v ->> 'id' = ben::text), count(*) filter (where v ->> 'id' = ben::text and v -> 'blocked' = 'true') into n, m from jsonb_array_elements(j2) v;
          if j ? 'error' then miss := concat_ws(', ', miss, r.what || ': ' || left(j::text, 200)); end if;
          if r.what <> 'browse people' and n <> (case when st = 'unblocked' or r.how = 'name' then 1 else 0 end) or r.what = 'browse people' and st = 'blocked' and n <> 0
             or m <> (case when st = 'blocked' and r.how = 'name' and r.what not like 'an exact%' then 1 else 0 end) then miss := concat_ws(', ', miss, st || ', ' || r.what || ': ' || n || ' found, ' || m || ' marked'); end if;
          if r.ana_too is not null and exists (select 1 from jsonb_array_elements(j2) v where v ->> 'id' = ana::text) is distinct from r.ana_too then miss := concat_ws(', ', miss, st || ', ' || r.what || ': Ana'); end if;
          if exists (select 1 from jsonb_array_elements(j2) v where v ->> 'id' <> ben::text and v -> 'blocked' = 'true') then miss := concat_ws(', ', miss, r.what || ': someone else is marked'); end if;
          if r.how = 'browse' and st = 'blocked' and (j -> 'facets')::text like '%Benville%' then miss := concat_ws(', ', miss, r.what || ': the filters name the city'); end if;
          x := x || jsonb_build_object(st || r.what, coalesce(j -> 'counts' ->> 'people', j ->> 'total'));
          if j ? 'rows' and j ? 'counts' then
            if (j -> 'counts' ->> 'all')::int <> (select sum(v.value::int) from jsonb_each_text(j -> 'counts') v where v.key <> 'all') then miss := concat_ws(', ', miss, st || ', ' || r.what || ': the numbers ' || (j ->> 'counts')); end if;
            if m = 1 and (select v from jsonb_array_elements(j2) v where v ->> 'id' = ben::text) @> '{"state": "none", "saved": false, "request": null}' is not true then miss := concat_ws(', ', miss, r.what || ': the row'); end if;
          end if;
        end loop;
        raise exception 'pb_undo';
      exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
      perform pg_temp.pb_out();
    end loop;
    -- one fewer, wherever he is left out
    foreach k in array array['browse the directory', 'the directory, a role', 'browse people', 'people, a role', 'everything, a role'] loop
      if (x ->> ('unblocked' || k))::int is distinct from (x ->> ('blocked' || k))::int + 1 then miss := concat_ws(', ', miss, k || ': ' || coalesce(x ->> ('blocked' || k), 'none') || ' of ' || coalesce(x ->> ('unblocked' || k), 'none')); end if;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('finding someone you block: ' || left(miss, 1500)); end if;

    -- saving, and lists: not for Ben's own; a business's list is the business's, whoever presses; Lee can
    miss := null;
    update public.saved_contacts set removed_at = now() where owner = ben and member = lee;
    if pg_temp.pb_call(ben, format('public.contact_save(%L)', lee)) <> 'false' or exists (select 1 from public.saved_contacts where owner = ben and member = lee and removed_at is null) then miss := 'Ben saved Lee'; end if;
    update public.saved_contacts set removed_at = null where owner = ben and member = lee;
    if pg_temp.pb_call(lee, format('public.contact_save(%L)', ben)) <> 'true' then miss := concat_ws(', ', miss, 'Lee can''t save Ben'); end if;
    if pg_temp.pb_call(ben, format('public.list_add(%L, array[%L, %L]::uuid[])', mylist, lee, kit)) <> '1' or exists (select 1 from public.list_members where list_id = mylist and profile_id = lee) then miss := concat_ws(', ', miss, 'Ben''s own list'); end if;
    j := pg_temp.pb_call(ben, format('public.list_add(%L, array[%L, %L]::uuid[])', blist, lee, kit));
    if j <> '2' then miss := concat_ws(', ', miss, 'the business''s list changed: ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('saving and lists: ' || miss); end if;

    -- whose block it is: Lee's to see, not Ben's, not Kit's; and nobody else is stopped
    miss := null;
    j := pg_temp.pb_call(lee, 'public.my_blocks()');
    if jsonb_array_length(j) <> 1 or j -> 0 ->> 'id' <> ben::text or j -> 0 ->> 'name' <> 'Ben Zzmember' or not j -> 0 ?& array['avatar_path', 'blocked_at', 'first_name', 'last_name'] then miss := 'Lee''s list ' || j::text; end if;
    if pg_temp.pb_call(ben, 'public.my_blocks()') <> '[]' or pg_temp.pb_call(kit, 'public.my_blocks()') <> '[]' then miss := concat_ws(', ', miss, 'someone else''s list'); end if;
    update public.profiles set auto_accept = false where id = lee;
    if pg_temp.pb_call(ana, format('public.connect_request(%L)', lee), false) ->> 'state' <> 'request_sent' or pg_temp.pb_call(ana, format('public.ask_by_card(''zz'', %L)', lcode), false) ->> 'state' <> 'sent'
       or pg_temp.pb_call(kit, format('public.connect_request(%L)', lee), false) ->> 'state' <> 'connected' then miss := concat_ws(', ', miss, 'a third person is stopped'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('whose block it is: ' || miss); end if;

    -- a link Ben passed on while they were connected still connects, and the introduction is recorded
    miss := null;
    cid2 := (pg_temp.pb_call(ana, format('public.ask_by_card(''zz'', %L, null, ''zz58bbenpass'')', lcode)) ->> 'connection_id')::uuid;
    j := pg_temp.pb_call(lee, format('public.connection_accept(%L)', cid2));
    if j ->> 'state' is distinct from 'connected' then miss := 'the passed-on link doesn''t connect ' || j::text; end if;
    if (select count(*) from public.introductions where introducer = ben and person_a = lee and person_b = ana) <> 1 then miss := concat_ws(', ', miss, 'the introduction isn''t recorded'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a card passed on: ' || miss); end if;

    -- unblock: nothing comes back, nothing is lost, and Ben can ask; block again is a new row
    miss := null;
    j := pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
    if j is distinct from '{"state": "unblocked"}' or private.person_blocked(lee, ben) or pg_temp.pb_call(lee, 'public.my_blocks()') <> '[]' then miss := 'still blocked ' || j::text; end if;
    if pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben)) <> '{"state": "unblocked"}' then miss := concat_ws(', ', miss, 'unblocking twice'); end if;
    execute 'select count(*) as n, count(ended_at) as ended, bool_and(ended_at >= blocked_at) as after from private.person_blocks where blocker = $1' into r using lee;
    if r.n <> 1 or r.ended <> 1 or not r.after then miss := concat_ws(', ', miss, 'the dates'); end if;
    if exists (select 1 from public.connections where lee in (requester, addressee) and ben in (requester, addressee)) then miss := concat_ws(', ', miss, 'something came back'); end if;
    if pg_temp.pb_call(ben, format('public.connect_request(%L)', lee), false) ->> 'state' <> 'request_sent' or pg_temp.pb_call(ben, format('public.contact_save(%L)', lee), false) <> 'true' then miss := concat_ws(', ', miss, 'Ben still can''t'); end if;
    if pg_temp.pb_call(lee, format('public.connect_request(%L)', ben), false) ->> 'state' <> 'request_sent' then miss := concat_ws(', ', miss, 'Lee can''t ask'); end if;
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    execute 'select count(*) as n, count(ended_at) as ended from private.person_blocks where blocker = $1' into r using lee;
    if r.n <> 2 or r.ended <> 1 then miss := concat_ws(', ', miss, 'Undo isn''t a new row'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('unblock: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('connected, then blocked: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();

  -- 3. what Ben can read and press after a block, beside the same after what happens to anyone
  foreach st in array array['connected', 'his ask waits', 'his ask waits, put off', 'her ask waits', 'her ask waits, put off', 'nothing between them'] loop
    begin
      cid := gen_random_uuid();
      if st = 'connected' then
        insert into public.connections (id, requester, addressee, status, source, accepted_at) values (cid, ben, lee, 'accepted', 'app', now());
      elsif st like 'his ask%' then
        cid := (pg_temp.pb_call(ben, format('public.connect_request(%L, ''zz58b hello'')', lee)) ->> 'connection_id')::uuid;
        perform pg_temp.pb_age(cid, '3 days');
        if st like '%put off' then perform pg_temp.pb_call(lee, format('public.connection_decline(%L)', cid)); end if;
      elsif st like 'her ask%' then
        cid := (pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'connection_id')::uuid;
        if st like '%put off' then perform pg_temp.pb_call(ben, format('public.connection_decline(%L)', cid)); end if;
      end if;
      -- while his ask waits, the other side of the comparison is nothing done at all
      x := pg_temp.pb_after(case when st = 'connected' then 'public.connection_remove(%2$L)' when st like 'her ask%' then 'public.connection_take_back(%2$L)' else '' end,
                            lee, ben, kit, cid, lcode, st like 'his ask%');
      y := pg_temp.pb_after('public.member_block(%1$L)', lee, ben, kit, cid, lcode, st like 'his ask%');
      miss := null; n := 0;
      if x ? 'broke' or y ? 'broke' then miss := coalesce(x ->> 'broke', y ->> 'broke'); end if;
      for k in select jsonb_object_keys(x || y) loop
        n := n + 1;
        if k not like 'public.%' and jsonb_typeof(x -> k) = 'object' and x -> k ? 'error' then miss := concat_ws(', ', miss, k || ' broke: ' || (x ->> k)); end if;
        if k = 'public.member_block(%1$L)' and x -> k ->> 'state' is distinct from 'blocked' then miss := concat_ws(', ', miss, 'Ben can''t block: ' || (x ->> k)); end if;
        if x -> k is distinct from y -> k then
          if k like '%then what they read' then
            select k || ': ' || string_agg(e.key || ' ' || left(e.value::text, 60) || ' / ' || left((y -> k -> e.key)::text, 60), '; ') into k from jsonb_each(x -> k) e where e.value is distinct from y -> k -> e.key;
          else k := k || ' ' || left(x ->> k, 300) || ' / ' || left(y ->> k, 300); end if;
          miss := concat_ws(', ', miss, 'differs: ' || k);
        end if;
      end loop;
      if miss is null and n > 50 then ok := ok + 1; else problems := problems || ('Ben can tell (' || st || '): ' || coalesce(left(miss, 1500), 'too little compared')); end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('beside anyone (' || st || '): ' || sqlerrm); end if; end;
    perform pg_temp.pb_out();
  end loop;

  -- 4. Ben's ask waits, and Lee blocks him: it is out for him, and never in front of Lee, a fresh scan included
  begin
    miss := null;
    cid := (pg_temp.pb_call(ben, format('public.connect_request(%L, ''zz58b hello'')', lee)) ->> 'connection_id')::uuid;
    perform pg_temp.pb_age(cid, '3 days');
    if jsonb_array_length(pg_temp.pb_call(lee, 'public.asks_for_me()')) <> 1 then miss := 'the ask never reached Lee'; end if;
    -- the row he can read isn't touched, or locked, by the block: its version is a thing he can read too
    select c.ctid::text || c.xmin || ' ' || c.xmax into k from public.connections c where c.id = cid;
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    if k is distinct from (select c.ctid::text || c.xmin || ' ' || c.xmax from public.connections c where c.id = cid) then miss := concat_ws(', ', miss, 'the block touched the row of his ask'); end if;
    x := private.request_quota(ben);
    foreach st in array array['blocked', 'after a scan in person', 'unblocked'] loop
      if st = 'after a scan in person' then
        j := pg_temp.pb_call(ben, format('public.ask_by_card(''zz'', %L, null, ''zz58bleeshow'')', lcode));
        if j ->> 'state' is distinct from 'sent' or (j ->> 'connection_id')::uuid is distinct from cid or (j ->> 'sent_at')::timestamptz is distinct from now() then miss := concat_ws(', ', miss, 'Ben''s scan: ' || j::text); end if;
      elsif st = 'unblocked' then perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben)); end if;
      if pg_temp.pb_call(lee, 'public.asks_for_me()') <> '[]' or pg_temp.pb_call(lee, format('public.asks_for_me(%L)', cid)) <> '[]' then miss := concat_ws(', ', miss, st || ': asks_for_me'); end if;
      if pg_temp.pb_call(lee, 'public.my_requests()') -> 'received' <> '[]' then miss := concat_ws(', ', miss, st || ': my_requests'); end if;
      if pg_temp.pb_call(lee, 'public.my_contacts_table(p_limit => 500)')::text like '%' || ben::text || '%' then miss := concat_ws(', ', miss, st || ': my_contacts_table'); end if;
      j := (select v from jsonb_array_elements(pg_temp.pb_call(lee, 'public.directory_table(''zz58b'', p_limit => 200)') -> 'rows') v where v ->> 'id' = ben::text);
      if j is null or j::text like '%received%' then miss := concat_ws(', ', miss, st || ': directory_table ' || coalesce(j::text, 'no Ben')); end if;
      j := pg_temp.pb_call(lee, format('public.card_state(''zz'', %L)', bcode));
      if j ->> 'state' is distinct from (case when st = 'unblocked' then 'none' else 'blocked' end) or coalesce((j ->> 'asked_you')::boolean, false) then miss := concat_ws(', ', miss, st || ': card_state ' || j::text); end if;
      perform set_config('request.jwt.claims', json_build_object('sub', lee)::text, true);
      if exists (select 1 from private.list_pool(null) v where v.profile_id = ben) then miss := concat_ws(', ', miss, st || ': the lists'); end if;
      perform pg_temp.pb_out();
      if st <> 'unblocked' and pg_temp.pb_call(lee, format('public.connection_accept(%L)', cid), false) is distinct from '{"error": "no such request", "code": "P0002", "detail": "gone"}' then miss := concat_ws(', ', miss, st || ': Lee accepted it'); end if;
      if not exists (select 1 from jsonb_array_elements(pg_temp.pb_call(ben, 'public.my_requests()') -> 'sent') v where v ->> 'connection_id' = cid::text) then miss := concat_ws(', ', miss, st || ': Ben''s ask isn''t sent'); end if;
    end loop;
    if private.request_quota(ben) is distinct from x then miss := concat_ws(', ', miss, 'it counted in the 20'); end if;
    j := pg_temp.pb_call(lee, format('public.connect_request(%L)', ben));   -- both have asked
    if j ->> 'state' is distinct from 'connected' then miss := concat_ws(', ', miss, 'Lee asks while Ben''s waits: ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('Ben''s waiting ask: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('Ben''s waiting ask: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();
  -- ... and once its six weeks are up, or he takes it back, he hears what anyone blocked hears
  begin
    miss := null;
    cid := (pg_temp.pb_call(ben, format('public.connect_request(%L)', lee)) ->> 'connection_id')::uuid;
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    begin
      if pg_temp.pb_call(ben, format('public.connection_take_back(%L)', cid)) ->> 'state' <> 'taken_back' or pg_temp.pb_call(ben, format('public.connect_request(%L)', lee)) <> '{"state": "unavailable"}' then miss := 'taken back'; end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
    perform pg_temp.pb_age(cid, '43 days');
    if pg_temp.pb_call(ben, format('public.connect_request(%L)', lee), false) <> '{"state": "unavailable"}' or pg_temp.pb_call(ben, format('public.ask_by_card(''zz'', %L, null, ''zz58bleeshow'')', lcode)) <> '{"state": "unavailable"}' then miss := concat_ws(', ', miss, 'past six weeks'); end if;
    if (select outcome from public.connection_requests where connection_id = cid) is distinct from 'ran_out' then miss := concat_ws(', ', miss, 'not recorded as run out'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('after Ben''s ask: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('after Ben''s ask: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();

  -- 5. Lee's own ask to Ben waits: the block takes it back, as Cancel request does. With no ask of Lee's waiting, asking
  -- after an unblock isn't held
  begin
    miss := null;
    begin
      perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
      if pg_temp.pb_call(lee, format('public.connect_request(%L)', ben), false) ->> 'state' is distinct from 'request_sent' or pg_temp.pb_call(lee, format('public.ask_by_card(''zz'', %L)', bcode)) ->> 'state' is distinct from 'sent'
         or jsonb_array_length(pg_temp.pb_call(ben, 'public.asks_for_me()')) <> 1 then miss := 'Unblock and connect is held'; end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then miss := sqlerrm; end if; end;
    cid := (pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'connection_id')::uuid;
    perform pg_temp.pb_age(cid, '3 days');
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    if exists (select 1 from public.connections where id = cid) or (select outcome from public.connection_requests where connection_id = cid) is distinct from 'withdrawn' then miss := concat_ws(', ', miss, 'it wasn''t taken back'); end if;
    -- one past its six weeks ends as run out, as Cancel request has it, and holds nothing
    begin
      perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
      update public.connection_requests set created_at = created_at - interval '50 days', outcome_at = outcome_at - interval '50 days' where connection_id = cid;
      cid2 := (pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'connection_id')::uuid;
      perform pg_temp.pb_age(cid2, '43 days');
      perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
      if (select outcome from public.connection_requests where connection_id = cid2) is distinct from 'ran_out' or pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'state' is distinct from 'request_sent' then miss := concat_ws(', ', miss, 'past its six weeks'); end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
    if pg_temp.pb_call(ben, format('public.connection_accept(%L)', cid)) is distinct from '{"error": "no such request", "code": "P0002", "detail": "gone"}' then miss := concat_ws(', ', miss, 'Ben could accept it'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('Lee''s waiting ask: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('Lee''s waiting ask: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();

  -- ... and why Lee has to wait: the block, when it took the ask back; nothing when Lee took it back. Ben never hears it
  miss := null;
  foreach st in array array['the block', 'Lee', 'Lee, then a block', 'the block, met since, then Lee', 'Ben, then a block'] loop
    begin
      if st = 'Ben, then a block' then
        cid := (pg_temp.pb_call(ben, format('public.connect_request(%L)', lee)) ->> 'connection_id')::uuid; perform pg_temp.pb_age(cid, '3 days'); perform pg_temp.pb_call(ben, format('public.connection_take_back(%L)', cid));
      else
        cid := (pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'connection_id')::uuid; perform pg_temp.pb_age(cid, '3 days');
        if st like 'Lee%' then perform pg_temp.pb_call(lee, format('public.connection_take_back(%L)', cid)); end if;
      end if;
      if st <> 'Lee' then perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben)); end if;
      if st like '%met since%' then
        cid := (pg_temp.pb_call(lee, format('public.ask_by_card(''zz'', %L, null, ''zz58bbenshow'')', bcode)) ->> 'connection_id')::uuid; perform pg_temp.pb_age(cid, '1 day'); perform pg_temp.pb_call(lee, format('public.connection_take_back(%L)', cid));
      end if;
      foreach k in array array['public.connect_request(%1$L)', 'public.ask_by_card(''zz'', %2$L)', 'public.card_state(''zz'', %2$L)'] loop
        j := case when st like 'Ben%' then pg_temp.pb_call(ben, format(k, lee, lcode)) else pg_temp.pb_call(lee, format(k, ben, bcode)) end;
        if j ->> 'state' is distinct from 'wait' or j ->> 'because' is distinct from (case when st = 'the block' then 'block' end) or (st <> 'the block' and j ? 'because') then miss := concat_ws(', ', miss, st || ', ' || k || ': ' || j::text); end if;
      end loop;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, st || ': ' || sqlerrm); end if; end;
    perform pg_temp.pb_out();
  end loop;
  if miss is null then ok := ok + 1; else problems := problems || ('why Lee waits: ' || left(miss, 1200)); end if;

  -- ... and Lee can't tell what Ben had done with that ask. Ben does nothing, presses Not now, blocks Lee, or blocks and
  -- unblocks, with accepting automatically off, then on; Lee blocks, unblocks and asks, by a request, by a card's link, by a
  -- scan of Ben's screen. After each step what Lee is answered and can read, the ask's row and record and the day's count
  -- are the same: the first two are told to wait, from the first ask, and reach nobody; the scan asks. (While Ben blocks Lee
  -- the ask itself is 'unavailable', as for anyone blocked.)
  begin
    miss := null; x := null;
    foreach st in array array['nothing', 'Not now', 'blocks', 'blocks and unblocks', 'nothing, automatic', 'Not now, automatic', 'blocks, automatic', 'blocks and unblocks, automatic'] loop
      foreach k in array array['public.connect_request(%1$L, ''zz58b again'')', 'public.ask_by_card(''zz'', %2$L)', 'public.ask_by_card(''zz'', %2$L, null, ''zz58bbenshow'')'] loop
        begin
          cid := (pg_temp.pb_call(lee, format('public.connect_request(%L, ''zz58b hello'')', ben)) ->> 'connection_id')::uuid;
          perform pg_temp.pb_age(cid, '3 days');
          if st like 'Not now%' then perform pg_temp.pb_call(ben, format('public.connection_decline(%L)', cid));
          elsif st like 'blocks%' then perform pg_temp.pb_call(ben, format('public.member_block(%L)', lee)); end if;
          if st like '%unblocks%' then perform pg_temp.pb_call(ben, format('public.member_unblock(%L)', lee)); end if;
          if st like '%automatic' then update public.profiles set auto_accept = true where id = ben; end if;
          y := jsonb_build_object('1. before', pg_temp.pb_seen(lee, ben, cid, bcode));
          y := y || jsonb_build_object('2. the block', pg_temp.pb_call(lee, format('public.member_block(%L)', ben)));
          y := y || jsonb_build_object('3. blocked', pg_temp.pb_seen(lee, ben, cid, bcode));
          y := y || jsonb_build_object('4. the unblock', pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben)));
          y := y || jsonb_build_object('5. unblocked', pg_temp.pb_seen(lee, ben, cid, bcode));
          j := pg_temp.pb_call(lee, format(k, ben, bcode));
          cid2 := (select c.id from public.connections c where c.requester = lee and c.addressee = ben);
          if st in ('blocks', 'blocks, automatic') then
            if j is distinct from '{"state": "unavailable"}' or cid2 is not null then miss := concat_ws(', ', miss, 'Ben blocks Lee: ' || j::text); end if;
          else
            y := y || jsonb_build_object('6. the ask', j, '7. asked', pg_temp.pb_seen(lee, ben, coalesce(cid2, cid), bcode),
              '8. the row', (select to_jsonb(c) from public.connections c where c.id = cid2));
            if k like '%benshow%' then
              if j ->> 'state' is distinct from 'sent' or cid2 is null or cid2 = cid then miss := concat_ws(', ', miss, st || ', the scan: ' || j::text); end if;
            elsif j ->> 'state' is distinct from 'wait' or (j ->> 'until')::timestamptz is distinct from now() - interval '3 days' + private.ask_wait() or cid2 is not null then miss := concat_ws(', ', miss, st || ', ' || k || ': ' || j::text); end if;
          end if;
          y := y || jsonb_build_object('9. the records', (select jsonb_agg(to_jsonb(q) - 'id' order by q.created_at, q.outcome) from public.connection_requests q where q.requester = lee), '9. the day''s count', private.request_quota(lee));
          if cid2 is not null then y := replace(y::text, cid2::text, 'the new ask')::jsonb; end if;
          y := replace(y::text, cid::text, 'the old ask')::jsonb;
          n := jsonb_array_length(pg_temp.pb_call(ben, 'public.asks_for_me()'));
          if n <> (case when k like '%benshow%' and st not in ('blocks', 'blocks, automatic') then 1 else 0 end) then miss := concat_ws(', ', miss, st || ', ' || k || ': in front of Ben ' || n); end if;
          raise exception 'pb_undo';
        exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, st || ': ' || sqlerrm); y := '{}'; end if; end;
        perform pg_temp.pb_out();
        if st = 'nothing' then x := coalesce(x, '{}') || jsonb_build_object(k, y);
        else
          for r in select e.key, e.value from jsonb_each(x -> k) e where st not in ('blocks', 'blocks, automatic') or e.key < '6' or (e.key > '9' and k not like '%benshow%') loop
            if r.value is distinct from y -> r.key then
              miss := concat_ws(', ', miss, st || ', ' || k || ', ' || r.key || ': ' || coalesce((select string_agg(e.key || ' ' || left(e.value::text, 200) || ' / ' || left((y -> r.key -> e.key)::text, 200), '; ')
                from jsonb_each(case when jsonb_typeof(r.value) = 'object' then r.value else '{}' end) e where e.value is distinct from y -> r.key -> e.key), y ->> r.key, 'nothing')); end if;
          end loop;
        end if;
      end loop;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('Lee can tell, or Ben is asked again: ' || left(miss, 1800)); end if;
  exception when others then problems := problems || ('what Ben did with the ask: ' || sqlerrm); end;
  perform pg_temp.pb_out();

  -- ... ten rounds of it after a Not now, a day apart: told to wait until the same day each time, nothing in front of Ben, no
  -- new record; past the first ask's six weeks Lee can ask again
  begin
    miss := null;
    cid := (pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'connection_id')::uuid;
    perform pg_temp.pb_call(ben, format('public.connection_decline(%L)', cid));
    for n in 1..11 loop
      k := case when n <= 10 then '1 day' else '33 days' end;
      update public.connection_requests set created_at = created_at - k::interval, outcome_at = outcome_at - k::interval where requester = lee and addressee = ben;
      update public.connections set created_at = created_at - k::interval where requester = lee and addressee = ben;
      if pg_temp.pb_call(lee, format('public.member_block(%L)', ben)) ->> 'state' is distinct from 'blocked' then miss := concat_ws(', ', miss, 'no block'); end if;
      perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
      j := pg_temp.pb_call(lee, format('public.connect_request(%L)', ben));
      m := jsonb_array_length(pg_temp.pb_call(ben, 'public.asks_for_me()'));
      if n <= 10 and (j ->> 'state' is distinct from 'wait' or (j ->> 'until')::timestamptz is distinct from now() + make_interval(days => 42 - n) or m <> 0
                      or (select count(*) from public.connection_requests where requester = lee) <> 1) then miss := concat_ws(', ', miss, 'round ' || n || ': ' || j::text || ', in front of Ben ' || m); end if;
      if n = 11 and (j ->> 'state' is distinct from 'request_sent' or m <> 1) then miss := concat_ws(', ', miss, 'past the six weeks: ' || j::text); end if;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('Not now, then ten blocks: ' || left(miss, 900)); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('Not now, then ten blocks: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();
  -- ... and connected since: an ask taken back before the two connected holds nothing after a block ends the connection
  begin
    miss := null;
    cid := (pg_temp.pb_call(lee, format('public.connect_request(%L)', ben)) ->> 'connection_id')::uuid;
    perform pg_temp.pb_age(cid, '3 days');
    perform pg_temp.pb_call(ben, format('public.connection_decline(%L)', cid));
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
    update public.connection_requests set outcome_at = now() - interval '2 days' where connection_id = cid;
    cid2 := (pg_temp.pb_call(ben, format('public.connect_request(%L)', lee)) ->> 'connection_id')::uuid;
    if pg_temp.pb_call(lee, format('public.connection_accept(%L)', cid2)) ->> 'state' is distinct from 'connected' then miss := 'not connected since'; end if;
    j := pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    if j ->> 'state' is distinct from 'blocked' or exists (select 1 from public.connections where id = cid2) then miss := concat_ws(', ', miss, 'the block didn''t end it: ' || j::text); end if;
    perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
    j := pg_temp.pb_call(lee, format('public.connect_request(%L)', ben));
    if j ->> 'state' is distinct from 'request_sent' or jsonb_array_length(pg_temp.pb_call(ben, 'public.asks_for_me()')) <> 1 then miss := concat_ws(', ', miss, 'held: ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('connected since, then a block: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('connected since, then a block: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();

  -- 6. each has blocked the other: each hears their own block first, then the other's; unblocking lifts only your own
  begin
    miss := null;
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(ben, format('public.member_block(%L)', lee));
    foreach k in array array['public.connect_request(%1$L)', 'public.ask_by_card(''zz'', %2$L)'] loop
      if pg_temp.pb_call(ben, format(k, lee, lcode)) <> '{"state": "blocked"}' or pg_temp.pb_call(lee, format(k, ben, bcode)) <> '{"state": "blocked"}' then miss := concat_ws(', ', miss, 'not their own first'); end if;
    end loop;
    perform pg_temp.pb_call(ben, format('public.member_unblock(%L)', lee));
    if not private.person_blocked(lee, ben) then miss := concat_ws(', ', miss, 'Ben lifted Lee''s'); end if;
    foreach k in array array['public.connect_request(%1$L)', 'public.ask_by_card(''zz'', %2$L)'] loop
      if pg_temp.pb_call(ben, format(k, lee, lcode)) <> '{"state": "unavailable"}' or pg_temp.pb_call(lee, format(k, ben, bcode)) <> '{"state": "blocked"}' then miss := concat_ws(', ', miss, 'after Ben unblocks'); end if;
    end loop;
    perform pg_temp.pb_call(lee, format('public.member_unblock(%L)', ben));
    if pg_temp.pb_call(ben, format('public.connect_request(%L)', lee)) ->> 'state' is distinct from 'request_sent' then miss := concat_ws(', ', miss, 'after both unblock'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('both have blocked: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('both have blocked: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();

  -- 7. a block and an accept cross: whichever lands first counts, and the two end up not connected either way. One session
  --    can't hold two at once, so: both orders, and that each call takes the pair's lock before it reads a block or a row
  begin
    miss := null;
    cid := (pg_temp.pb_call(ben, format('public.connect_request(%L)', lee)) ->> 'connection_id')::uuid;
    begin
      perform pg_temp.pb_call(lee, format('public.connection_accept(%L)', cid)); perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
      if exists (select 1 from public.connections where id = cid) then miss := 'accept, then block: still connected'; end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, sqlerrm); end if; end;
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(lee, format('public.connection_accept(%L)', cid));
    if exists (select 1 from public.connections where id = cid and status = 'accepted') then miss := concat_ws(', ', miss, 'block, then accept: connected'); end if;
    for r in select p.proname, p.provolatile, position('private.pair_lock(' in p.prosrc) as lk, position('person_blocked(' in p.prosrc) as bl, position('for update' in p.prosrc) as fu
             from pg_proc p where p.oid in (to_regprocedure('public.member_block(uuid)'), to_regprocedure('public.connection_accept(uuid)'), to_regprocedure('public.connect_request(uuid,text,text)'), to_regprocedure('public.ask_by_card(text,uuid,uuid,text)')) loop
      if r.lk = 0 or r.bl < r.lk or r.provolatile <> 'v' or (r.fu > 0 and r.fu < r.lk) then miss := concat_ws(', ', miss, r.proname || ' reads before it locks'); end if;
    end loop;
    if to_regprocedure('public.member_block(uuid)') is null then miss := concat_ws(', ', miss, 'no member_block'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a block and an accept: ' || miss); end if;
    raise exception 'pb_undo';
  exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('a block and an accept: ' || sqlerrm); end if; end;
  perform pg_temp.pb_out();

  -- 8. a card passed on introduces the same after a block as after a disconnect, as read by the one who passed it on, by the
  --    friend who scans it and by the owner: Ben passes Lee's card and Lee blocks him; Kit passes it and Ana, who scans it,
  --    blocks Kit
  foreach st in array array['Lee blocks Ben', 'Ana blocks Kit'] loop
    begin
      miss := null; x := null;
      insert into public.connections (requester, addressee, status, source, accepted_at) values (ben, lee, 'accepted', 'app', now()), (kit, ana, 'accepted', 'app', now());
      perform pg_temp.pb_share(ben, lcode, 'pass_copy', 'zz58bbenpass');
      foreach k in array array['public.connection_remove((select c.id from public.connections c where %1$L in (c.requester, c.addressee)))', 'public.member_block(%1$L)'] loop
        begin
          j := pg_temp.pb_call(case st when 'Lee blocks Ben' then lee else ana end, format(k, case st when 'Lee blocks Ben' then ben else kit end));
          if j ->> 'state' is distinct from (case when k like '%member_block%' then 'blocked' else 'removed' end) then miss := concat_ws(', ', miss, 'the act: ' || j::text); end if;
          cid := (pg_temp.pb_call(ana, format('public.ask_by_card(''zz'', %L, null, %L)', lcode, case st when 'Lee blocks Ben' then 'zz58bbenpass' else 'zz58bkitpass' end)) ->> 'connection_id')::uuid;
          if pg_temp.pb_call(lee, format('public.connection_accept(%L)', cid)) ->> 'state' is distinct from 'connected' then miss := concat_ws(', ', miss, 'not connected'); end if;
          y := '{}';
          for r in select * from (values ('Ben', ben), ('Kit', kit), ('Ana', ana), ('Lee', lee)) v(who, id) loop
            y := y || jsonb_build_object(
              r.who || ', introductions', pg_temp.pb_call(r.id, '(select jsonb_agg(to_jsonb(t) - ''id'' order by to_jsonb(t) - ''id'') from public.introductions t)'),
              r.who || ', my_network', pg_temp.pb_call(r.id, '(select jsonb_agg(jsonb_build_array(e.key, v.value - ''id'', case when e.key <> ''intros'' then v.value end) order by e.key, v.value - ''id'', v.value)
                from public.my_network() t, jsonb_each(to_jsonb(t)) e, jsonb_array_elements(case when jsonb_typeof(e.value) = ''array'' and e.key <> ''contacts'' then e.value else ''[]'' end) v)'));
          end loop;
          if (select count(*) from public.introductions where person_a = lee and person_b = ana and introducer = case st when 'Lee blocks Ben' then ben else kit end) <> 1 then miss := concat_ws(', ', miss, 'not recorded once'); end if;
          raise exception 'pb_undo';
        exception when others then if sqlerrm <> 'pb_undo' then miss := concat_ws(', ', miss, sqlerrm); y := null; end if; end;
        perform pg_temp.pb_out();
        if x is null then x := y;
        elsif x is distinct from y then
          select concat_ws(', ', miss, string_agg('differs: ' || e.key || ' ' || left(e.value::text, 300) || ' / ' || left((y -> e.key)::text, 300), '; ')) into miss from jsonb_each(x) e where e.value is distinct from y -> e.key;
        end if;
      end loop;
      if x::text like '%"error"%' or jsonb_typeof(x -> 'Ben, my_network') is distinct from 'array' then miss := concat_ws(', ', miss, 'nothing read: ' || left(x::text, 300)); end if;
      if miss is null then ok := ok + 1; else problems := problems || ('a card passed on (' || st || '): ' || left(miss, 1200)); end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then problems := problems || ('a card passed on (' || st || '): ' || sqlerrm); end if; end;
    perform pg_temp.pb_out();
  end loop;

  -- 9. an account is deleted. Lee's: her block stays, with its dates, against a profile with no name. Ben's: all of his goes
  foreach st in array array['Lee', 'Ben'] loop
    begin
      miss := null;
      perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben)); perform pg_temp.pb_call(ben, format('public.connect_request(%L)', lee));
      delete from auth.users where id = case st when 'Lee' then lee else ben end;
      if not exists (select 1 from public.profiles where id = case st when 'Lee' then lee else ben end and deleted_at is not null and first_name = '') then miss := 'not deleted'; end if;
      execute 'select count(*) from private.person_blocks where blocker = $1 and blocked = $2 and blocked_at is not null' into m using lee, ben;
      execute 'select count(*) from private.block_attempts where member = $1' into n using ben;
      if st = 'Lee' and (m <> 1 or n <> 1) then miss := concat_ws(', ', miss, 'Lee''s block or the attempt went'); end if;
      if st = 'Ben' and (pg_temp.pb_call(lee, 'public.my_blocks()') <> '[]' or n <> 0 or m <> 0) then miss := concat_ws(', ', miss, 'something of Ben''s stays'); end if;
      if miss is null then ok := ok + 1; else problems := problems || (st || ' deletes the account: ' || miss); end if;
      raise exception 'pb_undo';
    exception when others then if sqlerrm <> 'pb_undo' then problems := problems || (st || ' deletes the account: ' || sqlerrm); end if; end;
    perform pg_temp.pb_out();
  end loop;

  -- 10. the live check stays quiet, and running the migration again changes nothing
  begin
    update private.health_runs set at = now() - interval '1 hour' where id = 1;
    j := public.link_health();
    if j -> 'problems' = '[]' then ok := ok + 1; else problems := problems || ('link_health: ' || coalesce(j ->> 'problems', 'no answer')); end if;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;
  begin
    perform pg_temp.pb_call(lee, format('public.member_block(%L)', ben));
    select md5(string_agg(pg_get_functiondef(p.oid), '' order by p.oid)) into st from pg_proc p join pg_namespace z on z.oid = p.pronamespace
    where z.nspname in ('public', 'private') and p.prosrc ~ 'person_block|block_attempt|''unavailable''';
-- migration again
    select md5(string_agg(pg_get_functiondef(p.oid), '' order by p.oid)) into k from pg_proc p join pg_namespace z on z.oid = p.pronamespace
    where z.nspname in ('public', 'private') and p.prosrc ~ 'person_block|block_attempt|''unavailable''';
    if k = st and private.person_blocked(lee, ben) and (select count(*) from private.former_member_rules where tbl in ('private.person_blocks', 'private.block_attempts')) = 4
    then ok := ok + 1; else problems := problems || 'running it again changed something'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;
  perform pg_temp.pb_out();
