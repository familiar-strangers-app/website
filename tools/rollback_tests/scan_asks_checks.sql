-- Checks for the scan_asks migration (new-look 120 part 1): a scan asks, and both people say yes.
-- People: Ada asks; Bob shows his code; Cy copied a link to his; Dee accepts everyone by herself; Eve, Fay, Gil, Hal,
-- Ida, Jo and Kit each have one part below, and Lou, Max, Ned, Ora, Pat, Quy and Rae are made for checks 23 to 26. Bob and Ada are both down for an event that is on now.
-- Covered: who may touch the record; a scan in person, from a copied link, with a tag nobody knows, and of a card passed
-- on; what an accepted ask leaves; accepting by itself; Not now, with everything the asker can read compared before and
-- after; asking again; taking back and the wait; what crosses; the 20 a day; the old call; the nightly job; an account
-- that goes; the office account; the card's page; link_health; a card passed on by someone who has gone; a new code; two
-- who scan each other; a second event.
-- A block has one now(), so time passes here by moving a row's own dates back.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; dee uuid; eve uuid; fay uuid; gil uuid; hal uuid; ida uuid; jo uuid; kit uuid; ofc uuid; ev uuid; bcode uuid; dcode uuid; fcode uuid; gcode uuid; kcode uuid; cid uuid; cid2 uuid; j jsonb; j2 jsonb; miss text; st text; n int; m int; x text; bef jsonb; aft jsonb; rr record; k text; w interval := interval '42 days'; lou uuid; max_ uuid; ned uuid; ora uuid; pat uuid; quy uuid; rae uuid; ev2 uuid; wcode uuid; wface uuid; kid uuid;

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.sa_as(p uuid) returns void language plpgsql as $f$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated; end $f$;
  create or replace function pg_temp.sa_out() returns void language plpgsql as $f$ begin
    reset role; perform set_config('request.jwt.claims', '{}', true); end $f$;
  -- a member's card and a share of it, made the way the app makes one: the card's code
  create or replace function pg_temp.sa_card(p uuid) returns uuid language sql as $f$
    select code from public.cards where profile_id = p and kind = 'personal' $f$;
  create or replace function pg_temp.sa_share(p_by uuid, p_of uuid, p_method text, p_tag text) returns void language plpgsql as $f$
  declare kid uuid;
  begin
    select id into kid from public.cards where profile_id = p_of and kind = 'personal';
    perform pg_temp.sa_as(p_by); perform public.record_share(kid, p_method, p_tag); perform pg_temp.sa_out();
  end $f$;
  -- time passes for the ask between two members: its row and its open record move back
  create or replace function pg_temp.sa_age(p_cid uuid, p_by interval) returns void language plpgsql as $f$ begin
    update public.connections set created_at = created_at - p_by where id = p_cid;
    update public.connection_requests set created_at = created_at - p_by, outcome_at = outcome_at - p_by where connection_id = p_cid;
  end $f$;
  -- everything a member can read that has to do with one ask, as {what: answer}; an error is an answer too
  create or replace function pg_temp.sa_seen(p_me uuid, p_other uuid, p_cid uuid, p_code uuid, out o jsonb) language plpgsql as $f$
  declare v jsonb; q text[];
  begin
    o := '{}';
    foreach q slice 1 in array array[
      ['the connections row', 'select to_jsonb(c) || jsonb_build_object(''ctid'', c.ctid::text, ''xmin'', c.xmin::text, ''xmax'', c.xmax::text) from public.connections c where c.id = $2'],
      ['their connections', 'select jsonb_agg(to_jsonb(c) order by c.id) from public.connections c'],
      ['my_requests', 'select public.my_requests()'],
      ['asks_for_me', 'select public.asks_for_me() || coalesce(public.asks_for_me($2), ''[]'')'],
      ['card_state', 'select public.card_state(''zz'', $3)'],
      ['directory_table', 'select public.directory_table(''zz120'', p_limit => 200)'],
      ['my_contacts_table', 'select public.my_contacts_table(p_limit => 500)'],
      ['my_contacts_page', 'select jsonb_agg(to_jsonb(t)) from public.my_contacts_page(lim => 200) t'],
      ['intros_for_me', 'select public.intros_for_me()'],
      ['search_all', 'select public.search_all(''zz120'')'],
      ['search_v2', 'select public.search_v2(''zz120'')'],
      ['my_network', 'select jsonb_agg(to_jsonb(t)) from public.my_network() t'],
      ['common_connections', 'select jsonb_agg(to_jsonb(t)) from public.common_connections($1) t'],
      ['events_together', 'select jsonb_agg(to_jsonb(t)) from public.events_together($1) t'],
      ['contact_emails', 'select jsonb_agg(to_jsonb(t)) from public.contact_emails() t'],
      ['my_contact_dates', 'select jsonb_agg(to_jsonb(t)) from public.my_contact_dates() t'],
      ['my_email_prefs', 'select public.my_email_prefs()'],
      ['my_notifications', 'select public.my_notifications(100, true)'],
      ['my_notification_count', 'select to_jsonb(public.my_notification_count(true))'],
      ['their saved contacts', 'select jsonb_agg(to_jsonb(t) order by t.member) from public.saved_contacts t'],
      ['their first links', 'select jsonb_agg(to_jsonb(t) order by t.member_a, t.member_b) from public.first_links t'],
      ['who they met', 'select jsonb_agg(to_jsonb(t) order by t.id) from public.met_at t'],
      ['their introductions', 'select jsonb_agg(to_jsonb(t) order by t.id) from public.introductions t'],
      ['the profile', 'select jsonb_agg(to_jsonb(t)) from (select id, handle, first_name from public.profiles where id = $1) t']
    ] loop
      perform pg_temp.sa_as(p_me);
      begin execute q[2] into v using p_other, p_cid, p_code; o := o || jsonb_build_object(q[1], coalesce(v, 'null'::jsonb));
      exception when others then o := o || jsonb_build_object(q[1], 'error ' || sqlerrm); end;
      perform pg_temp.sa_out();
    end loop;
    o := o || jsonb_build_object('the 20 a day', private.request_quota(p_me));
  end $f$;

  ada := pg_temp.test_member('zz120.ada', 'Ada');
  bob := pg_temp.test_member('zz120.bob', 'Bob', p_searchable => true);
  cy := pg_temp.test_member('zz120.cy', 'Cy', p_searchable => true);
  dee := pg_temp.test_member('zz120.dee', 'Dee', p_searchable => true);
  eve := pg_temp.test_member('zz120.eve', 'Eve', p_searchable => true);
  fay := pg_temp.test_member('zz120.fay', 'Fay', p_searchable => true);
  gil := pg_temp.test_member('zz120.gil', 'Gil', p_searchable => true);
  hal := pg_temp.test_member('zz120.hal', 'Hal');
  ida := pg_temp.test_member('zz120.ida', 'Ida');
  jo := pg_temp.test_member('zz120.jo', 'Jo');
  kit := pg_temp.test_member('zz120.kit', 'Kit');
  bcode := pg_temp.sa_card(bob); dcode := pg_temp.sa_card(dee); fcode := pg_temp.sa_card(fay); gcode := pg_temp.sa_card(gil); kcode := pg_temp.sa_card(kit);
  update public.profiles set pass_on = true where id = bob;
  insert into public.events (host_id, title, starts_at, timezone, visibility) values (cy, 'Zz120 night', now() - interval '1 hour', 'UTC', 'members') returning id into ev;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, ada, 'going', 'public'), (ev, bob, 'maybe', 'public');
  perform pg_temp.sa_share(bob, bob, 'show', 'zz120bobshow'); perform pg_temp.sa_share(bob, bob, 'copy', 'zz120bobcopy');
  perform pg_temp.sa_share(dee, dee, 'show', 'zz120deeshow'); perform pg_temp.sa_share(fay, fay, 'show', 'zz120fayshow');
  perform pg_temp.sa_share(gil, gil, 'show', 'zz120gilshow'); perform pg_temp.sa_share(kit, kit, 'show', 'zz120kitshow');

  -- 1. who may touch the record of a Not now, and who may call what
  begin
    miss := null;
    foreach st in array array['authenticated', 'anon'] loop
      if has_table_privilege(st, 'private.connection_not_nows', 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
         or has_any_column_privilege(st, 'private.connection_not_nows', 'SELECT, INSERT, UPDATE') then miss := concat_ws(', ', miss, st || ' has a grant'); end if;
      if has_table_privilege(st, 'public.connection_requests', 'SELECT') or has_any_column_privilege(st, 'public.connection_requests', 'SELECT') then miss := concat_ws(', ', miss, st || ' reads the requests'); end if;
    end loop;
    foreach st in array array['ask_by_card(text,uuid,uuid,text)', 'card_state(text,uuid,uuid,text)', 'asks_for_me(uuid)', 'connection_take_back(uuid)',
        'connect_request(uuid,text,text)', 'connection_accept(uuid)', 'connection_decline(uuid)', 'connection_remove(uuid)', 'my_requests()', 'connect_by_card(text,uuid,uuid,text)'] loop
      if not has_function_privilege('authenticated', 'public.' || st, 'execute') then miss := concat_ws(', ', miss, 'members can''t call ' || st); end if;
      if has_function_privilege('anon', 'public.' || st, 'execute') then miss := concat_ws(', ', miss, 'a stranger calls ' || st); end if;
    end loop;
    if miss is null then ok := ok + 1; else problems := problems || ('grants: ' || miss); end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
  -- the row a member reads is sent to nobody by itself
  if not exists (select 1 from pg_publication_tables where schemaname = 'public' and tablename in ('connections', 'connection_requests')) then ok := ok + 1;
  else problems := problems || 'connections is in a publication'::text; end if;

  -- 2. Ada scans the code on Bob's screen: asked, in person, and nothing of a connection yet
  begin
    perform pg_temp.sa_as(ada);
    j := public.ask_by_card('anything', bcode, null, 'zz120bobshow'); cid := (j ->> 'connection_id')::uuid;
    perform pg_temp.sa_out();
    select c.*, q.in_person, q.outcome, q.via_share as q_share, q.event_id as q_event into rr
    from public.connections c join public.connection_requests q on q.connection_id = c.id where c.id = cid;
    if j ->> 'state' = 'sent' and (j ->> 'sent_at')::timestamptz = now() and rr.status = 'pending' and rr.source = 'scan' and rr.requester = ada and rr.addressee = bob
       and rr.accepted_at is null and rr.in_person and rr.outcome is null and rr.event_id = ev and rr.q_event = ev and rr.q_share = rr.via_share
       and rr.via_share = (select id from public.card_shares where tag = 'zz120bobshow')
    then ok := ok + 1; else problems := problems || ('a scan in person: ' || coalesce(j::text, 'null') || ' ' || coalesce(to_jsonb(rr)::text, 'no row')); end if;
    if not exists (select 1 from public.first_links where ada in (member_a, member_b)) and not exists (select 1 from public.met_at where owner in (ada, bob))
       and not exists (select 1 from public.introductions where ada in (person_a, person_b)) and not private.are_connected(ada, bob)
    then ok := ok + 1; else problems := problems || 'the first press already left something of a connection'::text; end if;
  exception when others then problems := problems || ('a scan in person: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 3. what Bob is shown: Ada, in person, his own card, the event; one by id; none for anyone else
  begin
    perform pg_temp.sa_as(bob); j := public.asks_for_me(); j2 := public.asks_for_me(cid);
    perform pg_temp.sa_as(cy); st := public.asks_for_me(cid)::text; perform pg_temp.sa_out();
    if jsonb_array_length(j) = 1 and j = j2 and st = '[]' and j -> 0 -> 'person' ->> 'id' = ada::text and j -> 0 -> 'person' ->> 'first_name' = 'Ada'
       and (j -> 0 ->> 'in_person')::boolean and j -> 0 -> 'card' ->> 'kind' = 'personal' and j -> 0 -> 'event' ->> 'title' = 'Zz120 night'
       and j -> 0 ->> 'source' = 'scan' and (j -> 0 ->> 'sent_at')::timestamptz = now()
    then ok := ok + 1; else problems := problems || ('asks_for_me: ' || coalesce(j::text, 'null')); end if;
    -- Ada's profile isn't open to Bob, so he gets her name and picture and no more, as on her page
    if (j -> 0 -> 'person' ->> 'handle' is null) = (not private.sees_in_full(bob, ada)) and j::text not like '%example.test%'
    then ok := ok + 1; else problems := problems || 'asks_for_me gives more than the profile shows'::text; end if;
  exception when others then problems := problems || ('asks_for_me: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 4. Not now: nothing Ada can read differs, one count per read. Bob knows Cy, who introduced Ada and Bob
  begin
    insert into public.connections (requester, addressee, status, source, accepted_at) values (cy, bob, 'accepted', 'app', now()), (cy, ada, 'accepted', 'app', now());
    insert into public.introductions (introducer, person_a, person_b) values (cy, ada, bob);
    bef := pg_temp.sa_seen(ada, bob, cid, bcode);
    perform pg_temp.sa_as(bob); j := public.connection_decline(cid); j2 := public.connection_remove(cid); perform pg_temp.sa_out();
    aft := pg_temp.sa_seen(ada, bob, cid, bcode);
    if j = '{"state": "declined"}' and j2 = '{"state": "removed"}' and exists (select 1 from public.connections where id = cid and status = 'pending')
       and (select count(*) from private.connection_not_nows v join public.connection_requests q on q.id = v.request_id
            where q.connection_id = cid and v.member = bob and v.at = now() and q.outcome is null) = 1
    then ok := ok + 1; else problems := problems || ('Not now isn''t kept beside the ask: ' || coalesce(j::text, 'null') || coalesce(j2::text, 'null')); end if;
    for k in select jsonb_object_keys(bef) loop
      if bef ->> k like 'error %' then problems := problems || ('Ada''s read ' || k || ' broke: ' || (bef ->> k));
      elsif bef -> k is not distinct from aft -> k then ok := ok + 1;
      else problems := problems || ('after a Not now, Ada''s read differs: ' || k); end if;
    end loop;
  exception when others then problems := problems || ('Not now: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 5. Bob no longer gets it, in any of his reads; Ada is put back among the people introduced to him
  begin
    miss := null;
    perform pg_temp.sa_as(bob);
    if public.my_requests() -> 'received' <> '[]' then miss := concat_ws(', ', miss, 'my_requests'); end if;
    if public.asks_for_me() <> '[]' or public.asks_for_me(cid) <> '[]' then miss := concat_ws(', ', miss, 'asks_for_me'); end if;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> 'rows') v where v ->> 'id' = ada::text) then miss := concat_ws(', ', miss, 'my_contacts_table'); end if;
    if public.intros_for_me()::text not like '%' || ada::text || '%' then miss := concat_ws(', ', miss, 'intros_for_me'); end if;
    reset role;   -- the lists' own read, as Bob, from the block's owner: members can't call it themselves
    if exists (select 1 from private.list_pool(null) v where v.profile_id = ada) then miss := concat_ws(', ', miss, 'the lists'); end if;
    perform pg_temp.sa_out();
    if miss is null then ok := ok + 1; else problems := problems || ('after Bob''s Not now, still his: ' || miss); end if;
  exception when others then problems := problems || ('Bob''s reads: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 6. the same second press and second scan, with and without a Not now: the answers and the rows are alike. Ada's ask to
  --    Bob has one; her ask to Fay, made the same way and three days old like it, doesn't
  begin
    miss := null;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, fay, 'maybe', 'public');
    perform pg_temp.sa_as(ada); cid2 := (public.ask_by_card('x', fcode, null, 'zz120fayshow') ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    perform pg_temp.sa_age(cid, '3 days'); perform pg_temp.sa_age(cid2, '3 days');
    perform pg_temp.sa_as(ada);
    j := public.ask_by_card('x', bcode, null, 'zz120bobcopy') - 'connection_id'; j2 := public.ask_by_card('x', fcode, null, null) - 'connection_id';
    if j is distinct from j2 or j ->> 'state' <> 'sent' or (j ->> 'sent_at')::timestamptz <> now() - interval '3 days' then miss := concat_ws(', ', miss, 'a second press ' || j::text || j2::text); end if;
    j := public.connect_request(bob) - 'connection_id'; j2 := public.connect_request(fay) - 'connection_id';
    if j is distinct from j2 or j ->> 'state' <> 'request_sent' then miss := concat_ws(', ', miss, 'connect_request ' || j::text || j2::text); end if;
    perform pg_temp.sa_as(bob); st := public.asks_for_me()::text;
    if st <> '[]' then miss := concat_ws(', ', miss, 'an ordinary press put it to Bob again'); end if;
    perform pg_temp.sa_as(ada);
    j := public.ask_by_card('x', bcode, null, 'zz120bobshow') - 'connection_id'; j2 := public.ask_by_card('x', fcode, null, 'zz120fayshow') - 'connection_id';
    if j is distinct from j2 or j ->> 'state' <> 'sent' or (j ->> 'sent_at')::timestamptz <> now() then miss := concat_ws(', ', miss, 'a second scan ' || j::text || j2::text); end if;
    if (select to_jsonb(c) - 'id' - 'addressee' - 'via_share' from public.connections c where c.id = cid)
       is distinct from (select to_jsonb(c) - 'id' - 'addressee' - 'via_share' from public.connections c where c.id = cid2) then miss := concat_ws(', ', miss, 'the rows'); end if;
    perform pg_temp.sa_out();
    if miss is null then ok := ok + 1; else problems := problems || ('with and without a Not now: ' || miss); end if;
    -- and the scan in person put it to Bob again, as a fresh ask
    perform pg_temp.sa_as(bob); j := public.asks_for_me(cid); perform pg_temp.sa_out();
    if jsonb_array_length(j) = 1 and (j -> 0 ->> 'sent_at')::timestamptz = now()
       and (select array_agg(q.outcome order by q.created_at) from public.connection_requests q where q.connection_id = cid) = array['asked_again', null]
    then ok := ok + 1; else problems := problems || ('a second scan is no fresh ask: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('second scan: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 7. Bob accepts: connected, and every record from the ask
  begin
    perform pg_temp.sa_as(bob); j := public.connection_accept(cid); perform pg_temp.sa_out();
    select f.* into rr from public.first_links f where f.member_a = least(ada, bob) and f.member_b = greatest(ada, bob);
    if j ->> 'state' = 'connected' and (select status = 'accepted' and accepted_at = now() from public.connections where id = cid)
       and rr.source = 'scan' and rr.requester = ada and rr.event_id = ev and rr.via_share = (select id from public.card_shares where tag = 'zz120bobshow') and rr.connection_id = cid
    then ok := ok + 1; else problems := problems || ('accepting a scan: ' || coalesce(to_jsonb(rr)::text, 'no first link')); end if;
    if (select count(*) from public.met_at where event_id = ev and source = 'scan' and (owner, member_id) in ((ada, bob), (bob, ada))) = 2
       and (select outcome = 'accepted' and outcome_at = now() from public.connection_requests where connection_id = cid order by outcome = 'accepted' desc limit 1)
    then ok := ok + 1; else problems := problems || 'accepting a scan: not met for both, or the record not accepted'::text; end if;
  exception when others then problems := problems || ('accepting a scan: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 8. ordinary asks: a copied link, a tag nobody knows, and a card passed on, whose sharer introduced the two on Accept
  begin
    miss := null;
    perform pg_temp.sa_share(cy, bob, 'pass_show', 'zz120cypass');
    perform pg_temp.sa_as(eve); cid := (public.ask_by_card('x', bcode, null, 'zz120bobcopy') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(hal); cid2 := (public.ask_by_card('x', bcode, null, 'zz120nosuch') ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    if (select in_person from public.connection_requests where connection_id = cid) is distinct from false
       or (select method from public.card_shares s join public.connections c on c.via_share = s.id where c.id = cid) is distinct from 'copy' then miss := concat_ws(', ', miss, 'a copied link'); end if;
    if (select in_person from public.connection_requests where connection_id = cid2) is distinct from false
       or (select via_share from public.connections where id = cid2) is not null then miss := concat_ws(', ', miss, 'a tag that has not arrived'); end if;
    perform pg_temp.sa_as(ida); cid := (public.ask_by_card('x', bcode, null, 'zz120cypass') ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    if (select in_person from public.connection_requests where connection_id = cid) is distinct from false then miss := concat_ws(', ', miss, 'a card passed on'); end if;
    if exists (select 1 from public.introductions where ida in (person_a, person_b)) then miss := concat_ws(', ', miss, 'introduced at the first press'); end if;
    perform pg_temp.sa_as(bob); perform public.connection_accept(cid); perform pg_temp.sa_out();
    if (select count(*) from public.introductions where introducer = cy and person_a = bob and person_b = ida) <> 1 then miss := concat_ws(', ', miss, 'not introduced on Accept'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('ordinary asks: ' || miss); end if;
  exception when others then problems := problems || ('ordinary asks: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 9. Dee accepts everyone by herself: not an ask from a card, in person or not; still an ordinary request
  begin
    update public.profiles set auto_accept = true where id = dee;
    perform pg_temp.sa_as(ada); cid := (public.ask_by_card('x', dcode, null, 'zz120deeshow') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(eve); cid2 := (public.ask_by_card('x', dcode) ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(hal); j := public.connect_request(dee); perform pg_temp.sa_out();
    if (select count(*) from public.connections where id in (cid, cid2) and status = 'pending') = 2 and j ->> 'state' = 'connected'
    then ok := ok + 1; else problems := problems || ('accepting by herself: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('accepting by herself: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 10. the one who pressed Not now asks the other later: connected, by either call
  begin
    perform pg_temp.sa_as(eve); cid := (public.connect_request(gil) ->> 'connection_id')::uuid; cid2 := (public.connect_request(kit) ->> 'connection_id')::uuid;
    x := null;
    perform pg_temp.sa_as(gil);
    if (select v ->> 'state' from jsonb_array_elements(public.directory_table('zz120', p_limit => 200) -> 'rows') v where v ->> 'id' = eve::text) = 'request_received' then x := 'received'; end if;
    perform public.connection_decline(cid);
    x := x || (select v ->> 'state' from jsonb_array_elements(public.directory_table('zz120', p_limit => 200) -> 'rows') v where v ->> 'id' = eve::text);
    if x is distinct from 'receivednone' then problems := problems || ('the directory, before and after a Not now: ' || coalesce(x, 'nothing')); else ok := ok + 1; end if;
    j := public.connect_request(eve);
    perform pg_temp.sa_as(kit); perform public.connection_decline(cid2); perform pg_temp.sa_out();
    x := pg_temp.sa_card(eve)::text;
    perform pg_temp.sa_as(kit); j2 := public.ask_by_card('x', x::uuid); perform pg_temp.sa_out();
    if j ->> 'state' = 'connected' and j2 ->> 'state' = 'connected_now' and (select count(*) from public.connections where id in (cid, cid2) and status = 'accepted') = 2
       and (select count(*) from public.connection_requests where connection_id in (cid, cid2) and outcome = 'accepted') = 2
    then ok := ok + 1; else problems := problems || ('asking after a Not now: ' || coalesce(j::text, 'null') || coalesce(j2::text, 'null')); end if;
  exception when others then problems := problems || ('asking after a Not now: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 11. taking back doesn't shorten the wait: asked ten days ago, so 32 days are left; both ordinary calls say so, a scan
  --     in person goes through, and once the six weeks are over an ordinary one does too
  begin
    miss := null;
    perform pg_temp.sa_as(hal); cid := (public.ask_by_card('x', fcode) ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    perform pg_temp.sa_age(cid, '10 days');
    perform pg_temp.sa_as(hal); j := public.connection_take_back(cid);
    if j ->> 'state' <> 'taken_back' or (j ->> 'until')::timestamptz <> now() - interval '10 days' + w then miss := concat_ws(', ', miss, 'taking back ' || j::text); end if;
    j := public.ask_by_card('x', fcode); j2 := public.connect_request(fay);
    if j ->> 'state' <> 'wait' or (j ->> 'until')::timestamptz <> now() - interval '10 days' + w then miss := concat_ws(', ', miss, 'the card ' || j::text); end if;
    if j2 ->> 'state' <> 'wait' or j2 ->> 'until' <> j ->> 'until' or j2 -> 'connection_id' <> 'null' or (j2 ->> 'new')::boolean then miss := concat_ws(', ', miss, 'connect_request ' || j2::text); end if;
    if public.card_state('x', fcode) ->> 'state' <> 'wait' or public.card_state('x', fcode, null, 'zz120fayshow') ->> 'state' <> 'none' then miss := concat_ws(', ', miss, 'card_state'); end if;
    j := public.ask_by_card('x', fcode, null, 'zz120fayshow'); cid2 := (j ->> 'connection_id')::uuid;
    if j ->> 'state' <> 'sent' then miss := concat_ws(', ', miss, 'in person ' || j::text); end if;
    perform public.connection_remove(cid2); perform pg_temp.sa_out();
    perform pg_temp.sa_age(cid, '32 days'); perform pg_temp.sa_age(cid2, '42 days');
    perform pg_temp.sa_as(hal); j := public.connect_request(fay); perform pg_temp.sa_out();
    if j ->> 'state' <> 'request_sent' then miss := concat_ws(', ', miss, 'after six weeks ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('the wait: ' || miss); end if;
  exception when others then problems := problems || ('the wait: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 12. what holds nobody: an ask taken back before the migration, the other person's own ask, and a wait from before the
  --     two were connected and disconnected
  begin
    miss := null;
    insert into public.connection_requests (requester, addressee, source, outcome, outcome_at) values (ida, gil, 'app', 'withdrawn', now());
    if private.ask_wait_until(ida, gil) is not null then miss := concat_ws(', ', miss, 'an old ask'); end if;
    update public.connection_requests set in_person = false where requester = ida and addressee = gil;
    if private.ask_wait_until(ida, gil) is null or private.ask_wait_until(gil, ida) is not null then miss := concat_ws(', ', miss, 'the other person'); end if;
    update public.connection_requests set created_at = now() - interval '9 days', outcome_at = now() - interval '8 days' where requester = ida and addressee = gil;
    insert into public.connections (requester, addressee, status, source, accepted_at) values (gil, ida, 'accepted', 'app', now()) returning id into cid;
    perform pg_temp.sa_as(ida); perform public.connection_remove(cid); j := public.connect_request(gil); perform pg_temp.sa_out();
    if j ->> 'state' <> 'request_sent' then miss := concat_ws(', ', miss, 'after a disconnect ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('held by mistake: ' || miss); end if;
  exception when others then problems := problems || ('held by mistake: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 13. crossing, one order then the other: whichever lands first counts, and there is one outcome
  begin
    miss := null;
    perform pg_temp.sa_as(jo); cid := (public.ask_by_card('x', gcode, null, 'zz120gilshow') ->> 'connection_id')::uuid; cid2 := (public.ask_by_card('x', fcode, null, 'zz120fayshow') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(gil); perform public.connection_accept(cid);
    perform pg_temp.sa_as(jo); j := public.connection_take_back(cid);
    if j ->> 'state' <> 'they_said_yes' or j ->> 'connection_id' <> cid::text then miss := concat_ws(', ', miss, 'the take-back that lost ' || j::text); end if;
    perform pg_temp.sa_as(gil); j := public.connection_decline(cid);
    if j ->> 'state' <> 'none' or j ->> 'gone' is distinct from 'true' then miss := concat_ws(', ', miss, 'a Not now after the yes ' || j::text); end if;
    perform pg_temp.sa_as(jo); j := public.connection_take_back(cid2); j2 := public.connection_take_back(cid2);
    if j ->> 'state' <> 'taken_back' or j2 ->> 'state' <> 'gone' then miss := concat_ws(', ', miss, 'taking back twice'); end if;
    perform pg_temp.sa_as(fay);
    begin perform public.connection_accept(cid2); miss := concat_ws(', ', miss, 'an Accept after the take-back');
    exception when no_data_found then get stacked diagnostics st = pg_exception_detail; if st <> 'gone' then miss := concat_ws(', ', miss, 'the Accept that lost isn''t told it is gone'); end if; end;
    if public.connection_decline(cid2) ->> 'gone' is distinct from 'true' then miss := concat_ws(', ', miss, 'the Not now that lost'); end if;
    perform pg_temp.sa_out();
    if not (select status = 'accepted' from public.connections where id = cid) or exists (select 1 from public.connections where id = cid2)
       or exists (select 1 from public.first_links where member_a = least(jo, fay) and member_b = greatest(jo, fay)) then miss := concat_ws(', ', miss, 'more than one outcome'); end if;
    -- two sessions can't meet in one block, so the lock is shown by reading: each call takes the pair's lock first
    foreach st in array array['public.ask_by_card(text,uuid,uuid,text)', 'public.connect_request(uuid,text,text)', 'public.connection_accept(uuid)',
        'public.connection_remove(uuid)', 'public.connection_take_back(uuid)', 'private.ask_not_now(uuid,uuid)'] loop
      if position('private.pair_lock(' in pg_get_functiondef(st::regprocedure)) = 0 then miss := concat_ws(', ', miss, st || ' takes no lock'); end if;
    end loop;
    if pg_get_functiondef('private.ask_not_now(uuid,uuid)'::regprocedure) ~* '(for update|update public\.connections|delete from)' then miss := concat_ws(', ', miss, 'a Not now touches the row'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('crossing: ' || miss); end if;
  exception when others then problems := problems || ('crossing: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 14. the 21st ordinary ask of the day is refused by either call; one in person goes through and isn't counted
  begin
    miss := null;
    delete from public.connections where kit in (requester, addressee) and status = 'pending';
    insert into public.connection_requests (requester, addressee, source, outcome, outcome_at, in_person)
    select kit, ada, 'app', 'declined', now(), false from generate_series(1, 20);
    perform pg_temp.sa_as(kit);
    j := public.ask_by_card('x', fcode);
    if j ->> 'state' <> 'limit' or j ->> 'resets_at' is null or (j -> 'requests' ->> 'left')::int <> 0 then miss := concat_ws(', ', miss, 'by card ' || j::text); end if;
    begin perform public.connect_request(fay); miss := concat_ws(', ', miss, 'by request'); exception when sqlstate 'FS429' then null; end;
    j := public.ask_by_card('x', fcode, null, 'zz120fayshow');
    if j ->> 'state' <> 'sent' then miss := concat_ws(', ', miss, 'in person ' || j::text); end if;
    perform pg_temp.sa_out();
    if (private.request_quota(kit) ->> 'used')::int <> 20 then miss := concat_ws(', ', miss, 'in person was counted'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('the 20 a day: ' || miss); end if;
  exception when others then problems := problems || ('the 20 a day: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 15. the old call: an id, and an ask, the one already waiting too (scan_old_call_asks; without it, the call as scan_asks leaves it)
  begin
    perform pg_temp.sa_as(gil); cid := public.connect_by_card('x', kcode, null, null);
    perform pg_temp.sa_as(kit); cid2 := public.connect_by_card('x', fcode, null, null); perform pg_temp.sa_out();
    if position('ask_by_card' in pg_get_functiondef('public.connect_by_card(text,uuid,uuid,text)'::regprocedure)) > 0 then
      if (select count(*) from public.connections where id in (cid, cid2) and status = 'pending' and source = 'scan') = 2
         and not exists (select 1 from public.first_links where connection_id in (cid, cid2))
         and (select count(*) from public.connection_requests where connection_id = cid2) = 1
      then ok := ok + 1; else problems := problems || 'connect_by_card doesn''t ask'::text; end if;
    elsif (select count(*) from public.connections where id in (cid, cid2) and status = 'accepted') = 2
       and (select count(*) from public.first_links where connection_id in (cid, cid2) and source = 'scan') = 2
       and (select outcome from public.connection_requests where connection_id = cid2) = 'accepted'
    then ok := ok + 1; else problems := problems || 'connect_by_card doesn''t answer as before'::text; end if;
  exception when others then problems := problems || ('connect_by_card: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 16. the nightly job: past six weeks an ask ends for both and is kept as run out, with a Not now or without; a day short
  --     it stays; a second run finds nothing; one past it can't be accepted before the job has run; then asking works
  begin
    miss := null;
    delete from public.connections where status = 'pending' and jo in (requester, addressee);
    delete from public.connection_requests where jo in (requester, addressee);
    perform pg_temp.sa_as(jo); cid := (public.connect_request(ada) ->> 'connection_id')::uuid; cid2 := (public.connect_request(eve) ->> 'connection_id')::uuid;
    x := public.connect_request(ida) ->> 'connection_id';
    perform pg_temp.sa_as(eve); perform public.connection_decline(cid2); perform pg_temp.sa_out();
    perform pg_temp.sa_age(cid, '42 days'); perform pg_temp.sa_age(cid2, '42 days'); perform pg_temp.sa_age(x::uuid, '41 days');
    perform pg_temp.sa_as(ada);
    begin perform public.connection_accept(cid); miss := concat_ws(', ', miss, 'accepted past six weeks'); exception when no_data_found then null; end;
    if public.asks_for_me(cid) <> '[]' or public.my_requests()::text like '%' || cid::text || '%' then miss := concat_ws(', ', miss, 'still shown to Ada'); end if;
    perform pg_temp.sa_as(jo);
    if public.my_requests()::text like '%' || cid::text || '%' or public.my_requests()::text like '%' || cid2::text || '%' then miss := concat_ws(', ', miss, 'still shown to Jo'); end if;
    perform pg_temp.sa_out();
    perform private.asks_run_out(); n := private.asks_run_out();
    if n <> 0 then miss := concat_ws(', ', miss, 'a second run ended ' || n); end if;
    if exists (select 1 from public.connections where id in (cid, cid2)) or not exists (select 1 from public.connections where id = x::uuid and status = 'pending') then miss := concat_ws(', ', miss, 'the rows'); end if;
    if (select count(*) from public.connection_requests where connection_id in (cid, cid2) and outcome = 'ran_out' and outcome_at = now()) <> 2 then miss := concat_ws(', ', miss, 'not kept as run out'); end if;
    perform pg_temp.sa_as(jo); j := public.connect_request(ada); j2 := public.connect_request(eve); perform pg_temp.sa_out();
    if j ->> 'state' <> 'request_sent' or j2 ->> 'state' <> 'request_sent' then miss := concat_ws(', ', miss, 'asking again ' || j::text || j2::text); end if;
    if (select count(*) from cron.job where jobname = 'asks-run-out' and command like '%private.asks_run_out()%') <> 1 then miss := concat_ws(', ', miss, 'no nightly job, or two'); end if;
    if private.ask_wait() <> w then miss := concat_ws(', ', miss, 'the length'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('six weeks: ' || miss); end if;
  exception when others then problems := problems || ('six weeks: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 17. an event somebody isn't down for by name stays off the waiting row, which both read; the connection has it
  begin
    delete from public.rsvps where event_id = ev and profile_id = fay;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, gil, 'going', 'anonymous');
    perform pg_temp.sa_as(ada); cid := (public.ask_by_card('x', gcode, null, 'zz120gilshow') ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    if (select event_id from public.connections where id = cid) is null and (select event_id from public.connection_requests where connection_id = cid) = ev then
      perform pg_temp.sa_as(gil); perform public.connection_accept(cid); perform pg_temp.sa_out();
      if (select event_id from public.connections where id = cid) = ev and (select event_id from public.first_links where connection_id = cid) = ev
         and (select count(*) from public.met_at where event_id = ev and (owner, member_id) in ((ada, gil), (gil, ada))) = 2
      then ok := ok + 1; else problems := problems || 'the event was lost on Accept'::text; end if;
    else problems := problems || 'the waiting row''s event, or the record''s'::text; end if;
  exception when others then problems := problems || ('the event: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 18. the card's page: each state
  begin
    miss := null;
    perform pg_temp.sa_as(bob); if public.card_state('x', bcode) <> '{"state": "own_card"}' or public.ask_by_card('x', bcode) <> '{"state": "own_card"}' then miss := concat_ws(', ', miss, 'your own'); end if;
    if public.card_state('x', gen_random_uuid()) <> '{"state": "no_card"}' or public.ask_by_card('x', gen_random_uuid()) <> '{"state": "no_card"}' then miss := concat_ws(', ', miss, 'no card'); end if;
    if public.card_state('x', kcode, null, 'zz120kitshow') <> '{"state": "none", "in_person": true, "asked_you": false}' then miss := concat_ws(', ', miss, 'none'); end if;
    perform pg_temp.sa_as(ada); j := public.card_state('x', bcode); j2 := public.card_state('x', dcode);
    if j ->> 'state' <> 'connected' or (j ->> 'since')::timestamptz <> now() or not (j ->> 'you_asked')::boolean or j -> 'event' ->> 'title' <> 'Zz120 night'
       or j -> 'person' ->> 'email' <> 'zz120.bob@example.test' or j -> 'card' ->> 'kind' <> 'personal' or j ->> 'source' <> 'scan' then miss := concat_ws(', ', miss, 'connected ' || j::text); end if;
    if j2 ->> 'state' <> 'asked' or (j2 ->> 'sent_at')::timestamptz <> now() or (j2 ->> 'ask_again_from')::timestamptz <> now() + w or j2::text like '%@example.test%' then miss := concat_ws(', ', miss, 'asked ' || j2::text); end if;
    if public.ask_by_card('x', bcode) ->> 'state' <> 'already_connected' then miss := concat_ws(', ', miss, 'asking a connection'); end if;
    perform pg_temp.sa_out(); x := pg_temp.sa_card(ada)::text;
    perform pg_temp.sa_as(dee); if not (public.card_state('x', x::uuid) ->> 'asked_you')::boolean then miss := concat_ws(', ', miss, 'they asked you'); end if;
    perform pg_temp.sa_out();
    if public.card_state('x', bcode) is not null then miss := concat_ws(', ', miss, 'nobody signed in'); end if;
    begin perform public.ask_by_card('x', bcode); miss := concat_ws(', ', miss, 'nobody signed in asks'); exception when insufficient_privilege then null; end;
    if miss is null then ok := ok + 1; else problems := problems || ('the card''s page: ' || miss); end if;
  exception when others then problems := problems || ('the card''s page: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 19. the office account neither asks nor is asked
  begin
    select p.id into ofc from public.profiles p where p.backoffice and p.deleted_at is null and p.deleting_at is null limit 1;
    if ofc is null then
      ofc := pg_temp.test_member('zz120.ofc', 'Office');
      update public.profiles set backoffice = true where id = ofc;
    end if;
    x := coalesce(pg_temp.sa_card(ofc)::text, gen_random_uuid()::text); miss := null;
    perform pg_temp.sa_as(ada); if public.ask_by_card('x', x::uuid) ->> 'state' <> 'no_card' then miss := concat_ws(', ', miss, 'asked'); end if;
    perform pg_temp.sa_as(ofc);
    begin perform public.ask_by_card('x', kcode); miss := concat_ws(', ', miss, 'asks'); exception when insufficient_privilege then null; end;
    perform pg_temp.sa_out();
    if miss is null then ok := ok + 1; else problems := problems || ('the office account: ' || miss); end if;
  exception when others then problems := problems || ('the office account: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 20. an account that goes, with an ask waiting each way: neither is left, neither person is asked or shown it
  begin
    miss := null;
    delete from public.connections where hal in (requester, addressee);
    x := pg_temp.sa_card(hal)::text;
    perform pg_temp.sa_as(hal); cid := (public.connect_request(bob) ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(gil); cid2 := (public.connect_request(hal) ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(hal); perform public.connection_decline(cid2); perform pg_temp.sa_out();
    update public.profiles set deleting_at = now() where id = hal;
    perform pg_temp.sa_as(ida); j := public.ask_by_card('x', x::uuid); perform pg_temp.sa_as(bob); j2 := public.asks_for_me(cid); perform pg_temp.sa_out();
    if j ->> 'state' <> 'no_card' or j2 <> '[]' then miss := concat_ws(', ', miss, 'while it goes ' || j::text || j2::text); end if;
    perform public.prepare_account_delete(hal); delete from auth.users where id = hal;
    if exists (select 1 from public.connections where hal in (requester, addressee)) or exists (select 1 from public.connection_requests where connection_id in (cid, cid2) and outcome is null)
    then miss := concat_ws(', ', miss, 'an ask is left'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('an account that goes: ' || miss); end if;
  exception when others then problems := problems || ('an account that goes: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 21. which functions know of a Not now at all: these, each for the member who pressed it (or the app's admins)
  begin
    select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text) into st from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where s.nspname in ('public', 'private') and p.prosrc ~ 'connection_not_nows|ask_put_off|ask_not_now'
      and (s.nspname || '.' || p.proname) <> all (array['private.ask_put_off', 'private.ask_not_now', 'public.connection_decline', 'public.connection_remove', 'public.my_requests',
        'public.asks_for_me', 'public.card_state', 'public.my_contacts_table', 'public.directory_table', 'private.list_pool', 'public.intros_for_me', 'private.guest_connect_to', 'public.admin_request_flags',
        'public.member_block', 'public.ask_by_card', 'public.member_away']);   -- new-look 58: a block puts the ask off for the one who blocked
    select count(distinct s.nspname || '.' || p.proname) into n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where s.nspname in ('public', 'private') and p.prosrc ~ 'connection_not_nows|ask_put_off|ask_not_now';
    if st is null and n = (case when to_regprocedure('public.member_block(uuid)') is null then 13 else 15 end) + (case when to_regprocedure('public.member_away(uuid,text)') is null then 0 else 1 end) then ok := ok + 1; else problems := problems || ('who knows of a Not now: ' || n || ' functions, new: ' || coalesce(st, 'none')); end if;
    -- a waiting scan is no connection in the admin's figures
    st := pg_get_functiondef(coalesce(to_regprocedure('private.admin_stats_inner(date,date,text)'), to_regprocedure('public.admin_stats(date,date,text)')));
    if st !~ 'from public\.connections c where c\.via_share' and st ~ 'where c\.status = ''accepted'' and c\.via_share in' then ok := ok + 1;
    else problems := problems || 'admin_stats counts a waiting scan as a connection'::text; end if;
  exception when others then problems := problems || ('who knows of a Not now: ' || sqlerrm); end;

  -- 22. link_health tries an ask and an accept, finds nothing wrong and leaves nobody behind
  begin
    n := (select count(*) from public.profiles) + (select count(*) from public.connections) + (select count(*) from public.connection_requests);
    update private.health_runs set at = now() - interval '1 hour' where id = 1;
    j := public.link_health();
    m := (select count(*) from public.profiles) + (select count(*) from public.connections) + (select count(*) from public.connection_requests);
    if (j ->> 'ok')::boolean and n = m and pg_get_functiondef('public.link_health()'::regprocedure) like '%scanning a card did not ask%' then ok := ok + 1;
    else problems := problems || ('link_health: ' || (j ->> 'problems') || ' rows ' || n || ' ' || m); end if;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;

  -- the people of checks 23 to 26, made outside them so that one failing leaves the others theirs. Quy has a work card too
  lou := pg_temp.test_member('zz120.lou', 'Lou'); max_ := pg_temp.test_member('zz120.max', 'Max');
  ned := pg_temp.test_member('zz120.ned', 'Ned'); ora := pg_temp.test_member('zz120.ora', 'Ora'); pat := pg_temp.test_member('zz120.pat', 'Pat');
  quy := pg_temp.test_member('zz120.quy', 'Quy', p_business => 'Zz120 Records', p_work_email => true); rae := pg_temp.test_member('zz120.rae', 'Rae');
  select k.id into kid from public.cards k where k.profile_id = quy and k.kind = 'personal';
  select k.code, k.work_email_id into wcode, wface from public.cards k where k.profile_id = quy and k.kind = 'work' and k.removed_at is null;
  perform pg_temp.sa_as(quy); perform public.record_share((select id from public.cards where code = wcode), 'show', 'zz120quywork'); perform pg_temp.sa_out();

  -- 23. a card passed on by a contact whose account then went (Lou), or is going (Max): Accept, and scanning each other,
  --     still connect the two, and nobody introduced them
  begin
    miss := null;
    insert into public.connections (requester, addressee, status, source, accepted_at) values (lou, bob, 'accepted', 'app', now()), (max_, bob, 'accepted', 'app', now());
    perform pg_temp.sa_share(lou, bob, 'pass_send', 'zz120loupass'); perform pg_temp.sa_share(max_, bob, 'pass_send', 'zz120maxpass');
    perform pg_temp.sa_as(ned); cid := (public.ask_by_card('x', bcode, null, 'zz120loupass') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(ora); cid2 := (public.ask_by_card('x', bcode, null, 'zz120maxpass') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(bob); perform public.connect_request(pat); perform pg_temp.sa_out();
    perform public.prepare_account_delete(lou); delete from auth.users where id = lou;
    update public.profiles set deleting_at = now() where id = max_;
    if not exists (select 1 from public.card_shares where tag = 'zz120loupass') then miss := concat_ws(', ', miss, 'Lou''s share went, so this tests nothing'); end if;
    perform pg_temp.sa_as(bob);
    begin perform public.connection_accept(cid); exception when others then miss := concat_ws(', ', miss, 'Accept, gone: ' || sqlerrm); end;
    begin perform public.connection_accept(cid2); exception when others then miss := concat_ws(', ', miss, 'Accept, going: ' || sqlerrm); end;
    perform pg_temp.sa_as(pat);
    begin j := public.ask_by_card('x', bcode, null, 'zz120loupass'); if j ->> 'state' <> 'connected_now' then miss := concat_ws(', ', miss, 'both scan ' || j::text); end if;
    exception when others then miss := concat_ws(', ', miss, 'both scan: ' || sqlerrm); end;
    perform pg_temp.sa_out();
    if (select count(*) from public.connections where status = 'accepted' and requester in (ned, ora) and addressee = bob) <> 2 then miss := concat_ws(', ', miss, 'not connected'); end if;
    if exists (select 1 from public.introductions where person_a in (ned, ora, pat) or person_b in (ned, ora, pat)) then miss := concat_ws(', ', miss, 'introduced'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a sharer who has gone: ' || miss); end if;
  exception when others then problems := problems || ('a sharer who has gone: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 24. in person ends with "Make a new code": an older tag, or a tag of the owner's other card, is an ordinary ask, counted,
  --     and refused like one past the 20; a tag made since is in person. The same scan sent twice is one ask
  begin
    miss := null;
    perform pg_temp.sa_share(quy, quy, 'show', 'zz120quyold');
    perform pg_temp.sa_as(quy); perform public.new_card_codes(array[kid]); perform pg_temp.sa_out();
    update public.card_shares set created_at = now() - interval '2 hours' where tag = 'zz120quyold';
    update public.cards set code_changed_at = now() - interval '1 hour' where id = kid;
    x := pg_temp.sa_card(quy)::text;
    perform pg_temp.sa_share(quy, quy, 'show', 'zz120quynew');
    perform pg_temp.sa_as(rae);
    if (public.card_state('x', x::uuid, null, 'zz120quyold') ->> 'in_person')::boolean then miss := concat_ws(', ', miss, 'card_state, an old tag'); end if;
    if (public.card_state('x', x::uuid, null, 'zz120quywork') ->> 'in_person')::boolean then miss := concat_ws(', ', miss, 'card_state, the other card''s tag'); end if;
    if not (public.card_state('x', x::uuid, null, 'zz120quynew') ->> 'in_person')::boolean then miss := concat_ws(', ', miss, 'card_state, a new tag'); end if;
    if not (public.card_state('x', wcode, null, 'zz120quywork') ->> 'in_person')::boolean then miss := concat_ws(', ', miss, 'card_state, the work card'); end if;
    j := public.ask_by_card('x', x::uuid, null, 'zz120quyold'); cid := (j ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    if j ->> 'state' <> 'sent' or (select bool_or(in_person) from public.connection_requests where connection_id = cid) is distinct from false
       or (private.request_quota(rae) ->> 'used')::int <> 1 then miss := concat_ws(', ', miss, 'asking with an old tag ' || j::text); end if;
    perform pg_temp.sa_as(rae); perform public.ask_by_card('x', x::uuid, null, 'zz120quywork'); perform pg_temp.sa_out();
    if (select count(*) from public.connection_requests where connection_id = cid) <> 1 then miss := concat_ws(', ', miss, 'the other card''s tag asked afresh'); end if;
    perform pg_temp.sa_as(rae); perform public.ask_by_card('x', x::uuid, null, 'zz120quynew'); j := public.ask_by_card('x', x::uuid, null, 'zz120quynew'); perform pg_temp.sa_out();
    if j ->> 'state' <> 'sent' or (select count(*) from public.connection_requests where connection_id = cid and in_person and outcome is null) <> 1
       or (select count(*) from public.connection_requests where connection_id = cid) <> 2 then miss := concat_ws(', ', miss, 'a new tag, sent twice'); end if;
    perform pg_temp.sa_age(cid, '2 minutes');
    perform pg_temp.sa_as(rae); perform public.ask_by_card('x', x::uuid, null, 'zz120quynew'); perform pg_temp.sa_out();
    if (select count(*) from public.connection_requests where connection_id = cid and outcome = 'asked_again') <> 2 then miss := concat_ws(', ', miss, 'a later scan is no fresh ask'); end if;
    insert into public.connection_requests (requester, addressee, source, outcome, outcome_at, in_person) select pat, ada, 'app', 'declined', now(), false from generate_series(1, 20);
    perform pg_temp.sa_as(pat);
    if public.ask_by_card('x', x::uuid, null, 'zz120quyold') ->> 'state' <> 'limit' then miss := concat_ws(', ', miss, 'an old tag past the 20'); end if;
    j := public.ask_by_card('x', wcode, null, 'zz120quywork'); perform pg_temp.sa_out();
    if j ->> 'state' <> 'sent' or (select in_person from public.connection_requests where connection_id = (j ->> 'connection_id')::uuid and outcome is null) is distinct from true then miss := concat_ws(', ', miss, 'the work card in person ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a new code: ' || miss); end if;
  exception when others then problems := problems || ('a new code: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 25. each scans the other: the first link is the first ask's, its card, owner and share. When the first was no scan, it
  --     takes the scan's
  begin
    miss := null;
    perform pg_temp.sa_share(ned, ned, 'show', 'zz120nedshow');
    x := pg_temp.sa_card(ned)::text;
    perform pg_temp.sa_as(quy); cid := (public.ask_by_card('x', x::uuid, null, 'zz120nedshow') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(ned); j := public.ask_by_card('x', wcode, null, 'zz120quywork');
    perform pg_temp.sa_as(quy); cid2 := (public.connect_request(ora) ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(ora); j2 := public.ask_by_card('x', wcode, null, 'zz120quywork'); perform pg_temp.sa_out();
    if j ->> 'state' <> 'connected_now' or j2 ->> 'state' <> 'connected_now' then miss := concat_ws(', ', miss, j::text || j2::text); end if;
    select f.* into rr from public.first_links f where f.connection_id = cid;
    if rr.requester is distinct from quy or rr.source <> 'scan' or rr.face_id is not null or rr.face_owner is not null
       or rr.via_share is distinct from (select id from public.card_shares where tag = 'zz120nedshow') then miss := concat_ws(', ', miss, 'the first scan''s ' || coalesce(to_jsonb(rr)::text, 'none')); end if;
    select f.* into rr from public.first_links f where f.connection_id = cid2;
    if rr.requester is distinct from quy or rr.source <> 'app' or rr.face_id is distinct from wface or rr.face_owner is distinct from quy
       or rr.via_share is distinct from (select id from public.card_shares where tag = 'zz120quywork') then miss := concat_ws(', ', miss, 'filled from the scan ' || coalesce(to_jsonb(rr)::text, 'none')); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('each scans the other: ' || miss); end if;
  exception when others then problems := problems || ('each scans the other: ' || sqlerrm); end;
  perform pg_temp.sa_out();

  -- 26. asked at one event, then in person at a later one where the asker isn't down by name: the waiting row names neither,
  --     and the first link and where they met are the later one. With no event on, the waiting row looks the same, and the
  --     first link has the event the ask had
  begin
    miss := null;
    perform pg_temp.sa_share(rae, rae, 'show', 'zz120raeshow'); x := pg_temp.sa_card(rae)::text;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, ned, 'going', 'public'), (ev, rae, 'going', 'public'), (ev, ora, 'going', 'public');
    perform pg_temp.sa_as(ned); cid := (public.ask_by_card('x', x::uuid, null, 'zz120raeshow') ->> 'connection_id')::uuid;
    perform pg_temp.sa_as(ora); cid2 := (public.ask_by_card('x', x::uuid, null, 'zz120raeshow') ->> 'connection_id')::uuid; perform pg_temp.sa_out();
    if (select count(*) from public.connections where id in (cid, cid2) and event_id = ev) <> 2 then miss := concat_ws(', ', miss, 'the first event'); end if;
    perform pg_temp.sa_age(cid, '1 day'); perform pg_temp.sa_age(cid2, '1 day');
    update public.events set starts_at = now() - interval '1 day' where id = ev;
    insert into public.events (host_id, title, starts_at, timezone, visibility) values (cy, 'Zz120 later', now() - interval '1 hour', 'UTC', 'members') returning id into ev2;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev2, ned, 'going', 'anonymous'), (ev2, rae, 'going', 'public');
    perform pg_temp.sa_as(ned); perform public.ask_by_card('x', x::uuid, null, 'zz120raeshow');
    perform pg_temp.sa_as(ora); perform public.ask_by_card('x', x::uuid, null, 'zz120raeshow'); perform pg_temp.sa_out();
    if (select event_id from public.connections where id = cid) is not null then miss := concat_ws(', ', miss, 'the waiting row names an event'); end if;
    if (select event_id from public.connections where id = cid2) is not null then miss := concat_ws(', ', miss, 'no event on: the waiting row differs'); end if;
    if (select event_id from public.connection_requests where connection_id = cid2 and outcome is null) is distinct from ev then miss := concat_ws(', ', miss, 'no event on: the record lost its own'); end if;
    perform pg_temp.sa_as(rae); perform public.connection_accept(cid); perform public.connection_accept(cid2); perform pg_temp.sa_out();
    if (select event_id from public.first_links where connection_id = cid2) is distinct from ev then miss := concat_ws(', ', miss, 'no event on: the first link'); end if;
    if (select event_id from public.first_links where connection_id = cid) is distinct from ev2 then miss := concat_ws(', ', miss, 'the first link'); end if;
    if (select array_agg(distinct event_id) from public.met_at where owner in (ned, rae) and member_id in (ned, rae)) is distinct from array[ev2] then miss := concat_ws(', ', miss, 'where they met'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a second event: ' || miss); end if;
  exception when others then problems := problems || ('a second event: ' || sqlerrm); end;
  perform pg_temp.sa_out();
