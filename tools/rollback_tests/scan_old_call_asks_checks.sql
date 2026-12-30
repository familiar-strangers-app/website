-- Checks for the scan_old_call_asks migration (new-look 120 part 4): the old scan call, connect_by_card, asks too.
-- People: Ada scans; Bob has a personal card and two work cards; Cy passes Bob's card on, then leaves; Dee scans and is
-- scanned; Eve accepts everyone by herself; Fay goes, then is gone; Gil is going; Nob has signed in and has no profile.
-- Covered: the call itself; an ask in person and what Accept leaves; every kind of card; a card passed on by someone who
-- has gone; two who scan each other; the wait; the day's 20; asked or connected already; a Not now; the three errors;
-- accounts that go, on either side; the office account; an error or an answer nobody foresaw; link_health.
-- Between parts the pair's row is taken away by the block's owner with nobody signed in, which holds nobody to the wait.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; bob uuid; cy uuid; dee uuid; eve uuid; fay uuid; gil uuid; ofc uuid; nob uuid := gen_random_uuid(); ev uuid; bcode uuid; acode uuid; dcode uuid; wcode uuid; wface uuid; w2code uuid; w2face uuid; aface uuid; awcode uuid; btoken uuid; cid uuid; cid2 uuid; j jsonb; bef jsonb; rr record; r record; miss text; st text; n int; m int; x text;

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.so_as(p uuid) returns void language plpgsql as $f$ begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated; end $f$;
  create or replace function pg_temp.so_out() returns void language plpgsql as $f$ begin
    reset role; perform set_config('request.jwt.claims', '{}', true); end $f$;
  create or replace function pg_temp.so_code(p uuid) returns uuid language sql as $f$
    select code from public.cards where profile_id = p and kind = 'personal' $f$;
  create or replace function pg_temp.so_share(p_by uuid, p_code uuid, p_method text, p_tag text) returns void language plpgsql as $f$
  declare kid uuid;
  begin
    select id into kid from public.cards where code = p_code;
    perform pg_temp.so_as(p_by); perform public.record_share(kid, p_method, p_tag); perform pg_temp.so_out();
  end $f$;
  create or replace function pg_temp.so_clear(a uuid, b uuid) returns void language plpgsql as $f$ begin
    perform pg_temp.so_out();
    delete from public.connections where least(requester, addressee) = least(a, b) and greatest(requester, addressee) = greatest(a, b);
  end $f$;
  -- the old call as a member: {"id"} or {"error", "code"}
  create or replace function pg_temp.so_scan(p uuid, p_code uuid, p_face uuid default null, p_tag text default null, p_handle text default 'anything') returns jsonb
  language plpgsql as $f$
  declare v uuid; o jsonb;
  begin
    perform pg_temp.so_as(p);
    begin v := public.connect_by_card(p_handle, p_code, p_face, p_tag); o := jsonb_build_object('id', v);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    perform pg_temp.so_out();
    return o;
  end $f$;

  ada := pg_temp.test_member('zz1204.ada', 'Ada', p_business => 'Zz1204 Films', p_work_email => true);
  bob := pg_temp.test_member('zz1204.bob', 'Bob', p_business => 'Zz1204 Records', p_work_email => true);
  cy := pg_temp.test_member('zz1204.cy', 'Cy'); dee := pg_temp.test_member('zz1204.dee', 'Dee'); eve := pg_temp.test_member('zz1204.eve', 'Eve');
  fay := pg_temp.test_member('zz1204.fay', 'Fay'); gil := pg_temp.test_member('zz1204.gil', 'Gil');
  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', nob, 'authenticated', 'authenticated', 'zz1204.nob@example.test', now(), now());
  update public.profiles set pass_on = true where id = bob;
  insert into public.work_emails (profile_id, email, title, position) values (bob, 'zz1204.bob2@work.example.test', 'Freelance', 1) returning id into w2face;
  select k.code into w2code from public.cards k where k.work_email_id = w2face;
  select k.code, k.work_email_id into wcode, wface from public.cards k where k.profile_id = bob and k.kind = 'work' and k.work_email_id <> w2face;
  select k.code, k.work_email_id into awcode, aface from public.cards k where k.profile_id = ada and k.kind = 'work';
  bcode := pg_temp.so_code(bob); acode := pg_temp.so_code(ada); dcode := pg_temp.so_code(dee);
  select card_token into btoken from public.profiles where id = bob;
  insert into public.events (host_id, title, starts_at, timezone, visibility) values (dee, 'Zz1204 night', now() - interval '1 hour', 'UTC', 'members') returning id into ev;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, ada, 'going', 'public'), (ev, bob, 'going', 'public');
  insert into public.connections (requester, addressee, status, source, accepted_at) values (cy, bob, 'accepted', 'app', now());
  perform pg_temp.so_share(bob, bcode, 'show', 'zz1204show'); perform pg_temp.so_share(bob, bcode, 'copy', 'zz1204copy');
  perform pg_temp.so_share(bob, wcode, 'show', 'zz1204work'); perform pg_temp.so_share(dee, dcode, 'show', 'zz1204dee');
  perform pg_temp.so_share(cy, bcode, 'pass_send', 'zz1204pass');

  -- 1. the call itself: arguments, answer, search path, who may call it, and the code it hands them to
  begin
    select p.*, pg_get_function_arguments(p.oid) as args, pg_get_function_result(p.oid) as res into rr from pg_proc p where p.oid = 'public.connect_by_card(text,uuid,uuid,text)'::regprocedure;
    if rr.args = 'p_handle text, p_token uuid, p_face uuid DEFAULT NULL::uuid, p_tag text DEFAULT NULL::text' and rr.res = 'uuid' and rr.prosecdef
       and rr.proconfig = array['search_path=public'] and has_function_privilege('authenticated', rr.oid, 'execute') and not has_function_privilege('anon', rr.oid, 'execute')
       and (select count(*) from pg_proc p where p.proname = 'connect_by_card') = 1
    then ok := ok + 1; else problems := problems || 'the call''s arguments, answer or grants differ'::text; end if;
    if position('public.ask_by_card(p_handle, p_token, p_face, p_tag)' in rr.prosrc) > 0 and rr.prosrc !~* '(insert into|update public|delete from)'
    then ok := ok + 1; else problems := problems || 'the call doesn''t hand its arguments to ask_by_card, or writes by itself'::text; end if;
  exception when others then problems := problems || ('the call: ' || sqlerrm); end;

  -- 2. the code on Bob's screen: asked, in person, nothing of a connection; Bob is shown it and accepts, and the first
  --    link, where they met and the record come from the ask
  begin
    j := pg_temp.so_scan(ada, bcode, null, 'zz1204show'); cid := (j ->> 'id')::uuid;
    select c.*, q.in_person into rr from public.connections c left join public.connection_requests q on q.connection_id = c.id where c.id = cid;
    if rr.status = 'pending' and rr.requester = ada and rr.addressee = bob and rr.source = 'scan' and rr.in_person and rr.accepted_at is null
       and not exists (select 1 from public.first_links where ada in (member_a, member_b)) and not exists (select 1 from public.met_at where owner in (ada, bob))
    then ok := ok + 1; else problems := problems || ('a scan in person: ' || j::text || ' ' || coalesce(rr.status, 'no row')); end if;
    perform pg_temp.so_as(bob); x := public.asks_for_me(cid) -> 0 ->> 'in_person'; perform public.connection_accept(cid); perform pg_temp.so_out();
    if x = 'true' and (select status from public.connections where id = cid) = 'accepted'
       and exists (select 1 from public.first_links f where f.connection_id = cid and f.requester = ada and f.source = 'scan' and f.event_id = ev
                     and f.via_share = (select id from public.card_shares where tag = 'zz1204show'))
       and (select count(*) from public.met_at where event_id = ev and owner in (ada, bob)) = 2
    then ok := ok + 1; else problems := problems || 'Accept after the old call: not shown, not connected, or the first link'::text; end if;
  exception when others then problems := problems || ('a scan in person: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 3. every kind of card link asks, and says which card; only the two shown on a screen are in person
  begin
    miss := null;
    update public.profiles set handle = 'zz1204_new_' || substr(md5(random()::text), 1, 6) where id = bob;   -- links hold the old handle
    for r in select * from (values
        ('no tag', bcode, null::uuid, null::text, null::uuid, false), ('a copied link', bcode, null, 'zz1204copy', null, false),
        ('a tag that has not arrived', bcode, null, 'zz1204nosuch', null, false), ('no tag at all, but odd text', bcode, null, 'No!', null, false),
        ('a work card', wcode, null, null, wface, false), ('a work card on screen', wcode, null, 'zz1204work', wface, true),
        ('the personal card on screen', bcode, null, 'zz1204show', null, true),
        ('an old shared code', btoken, null, null, null, false), ('an old shared code, work', btoken, wface, null, wface, false),
        ('a card passed on', bcode, null, 'zz1204pass', null, false)) v(nm, code, face, tag, want_face, here) loop
      perform pg_temp.so_clear(ada, bob);
      j := pg_temp.so_scan(ada, r.code, r.face, r.tag);
      select c.status, c.source, c.requester, c.face_id, c.face_owner, q.in_person into rr from public.connections c
      left join public.connection_requests q on q.connection_id = c.id where c.id = (j ->> 'id')::uuid;
      if rr.status is distinct from 'pending' or rr.source is distinct from 'scan' or rr.requester is distinct from ada or rr.face_id is distinct from r.want_face
         or rr.face_owner is distinct from (case when r.want_face is not null then bob end) or rr.in_person is distinct from r.here
      then miss := concat_ws(', ', miss, r.nm || ' ' || j::text || ' ' || coalesce(rr.status, 'no row')); end if;
    end loop;
    perform pg_temp.so_clear(ada, bob);
    delete from public.work_emails where id = w2face;
    j := pg_temp.so_scan(ada, w2code);
    if not exists (select 1 from public.connections where id = (j ->> 'id')::uuid and status = 'pending' and face_id is null) then miss := concat_ws(', ', miss, 'a removed work card ' || j::text); end if;
    perform pg_temp.so_clear(ada, bob);
    if miss is null then ok := ok + 1; else problems := problems || ('kinds of card: ' || miss); end if;
  exception when others then problems := problems || ('kinds of card: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 4. a card passed on by someone still here: introduced on Accept. By someone whose account has gone: the scan asks,
  --    Accept connects, and nobody introduced them
  begin
    miss := null;
    j := pg_temp.so_scan(dee, bcode, null, 'zz1204pass');
    if exists (select 1 from public.introductions where introducer = cy) then miss := concat_ws(', ', miss, 'introduced at the scan'); end if;
    perform pg_temp.so_as(bob); perform public.connection_accept((j ->> 'id')::uuid); perform pg_temp.so_out();
    if (select count(*) from public.introductions where introducer = cy and dee in (person_a, person_b)) <> 1 then miss := concat_ws(', ', miss, 'not introduced on Accept'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a card passed on: ' || miss); end if;
  exception when others then problems := problems || ('a card passed on: ' || sqlerrm); end;
  perform pg_temp.so_clear(dee, bob);
  begin
    miss := null;
    perform public.prepare_account_delete(cy); delete from auth.users where id = cy;
    if not exists (select 1 from public.card_shares where tag = 'zz1204pass') then miss := 'the share went, so this tests nothing'; end if;
    j := pg_temp.so_scan(eve, bcode, null, 'zz1204pass'); cid := (j ->> 'id')::uuid;
    if cid is null then miss := concat_ws(', ', miss, 'the scan answered ' || j::text);
    else
      perform pg_temp.so_as(bob); perform public.connection_accept(cid); perform pg_temp.so_out();
      if (select status from public.connections where id = cid) is distinct from 'accepted' then miss := concat_ws(', ', miss, 'not connected'); end if;
      if exists (select 1 from public.introductions where eve in (person_a, person_b)) then miss := concat_ws(', ', miss, 'introduced'); end if;
    end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a sharer who has gone: ' || miss); end if;
  exception when others then problems := problems || ('a sharer who has gone: ' || sqlerrm); end;
  perform pg_temp.so_clear(eve, bob);

  -- 5. each scans the other: connected, and the row keeps the first ask's card and share. Dee showed her personal card to
  --    Ada, then scans Ada's work card
  begin
    miss := null;
    perform pg_temp.so_as(ada); cid := (public.ask_by_card('x', dcode, null, 'zz1204dee') ->> 'connection_id')::uuid; perform pg_temp.so_out();
    j := pg_temp.so_scan(dee, awcode);
    select c.* into rr from public.connections c where c.id = cid;
    if (j ->> 'id')::uuid is distinct from cid or rr.status <> 'accepted' or rr.requester <> ada then miss := concat_ws(', ', miss, 'not connected ' || j::text); end if;
    if rr.face_id is not null or rr.face_owner is not null then miss := concat_ws(', ', miss, 'the row has the second scan''s work card'); end if;
    if rr.via_share is distinct from (select id from public.card_shares where tag = 'zz1204dee') then miss := concat_ws(', ', miss, 'the row lost the first ask''s share'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('each scans the other: ' || miss); end if;
    -- and with the old call both times
    perform pg_temp.so_clear(ada, dee);
    j := pg_temp.so_scan(dee, awcode); st := (select status from public.connections where id = (j ->> 'id')::uuid);
    x := pg_temp.so_scan(ada, dcode)::text;   -- on its own line: the read below sees what it wrote
    if st = 'pending' and x = j::text and (select status = 'accepted' and requester = dee and face_id = aface from public.connections where id = (j ->> 'id')::uuid)
    then ok := ok + 1; else problems := problems || ('each scans the other, the old call twice: the first left ' || coalesce(st, 'nothing')); end if;
  exception when others then problems := problems || ('each scans the other: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 6. asked already: the same ask and id, with a Not now or without; connected already: its id, and the row as it was
  begin
    miss := null;
    j := pg_temp.so_scan(ada, bcode); cid := (j ->> 'id')::uuid;
    select to_jsonb(c) into bef from public.connections c where c.id = cid;
    if bef ->> 'status' is distinct from 'pending' or pg_temp.so_scan(ada, bcode) <> j then miss := concat_ws(', ', miss, 'asked twice ' || j::text); end if;
    perform pg_temp.so_as(bob); perform public.connection_decline(cid); perform pg_temp.so_out();
    x := pg_temp.so_scan(ada, wcode)::text;
    if x <> j::text or (select to_jsonb(c) from public.connections c where c.id = cid) <> bef then miss := concat_ws(', ', miss, 'after a Not now'); end if;
    if (select count(*) from public.connection_requests where connection_id = cid) <> 1 then miss := concat_ws(', ', miss, 'more than one record'); end if;
    update public.connections set status = 'accepted', accepted_at = now() - interval '3 days' where id = cid;
    select to_jsonb(c) into bef from public.connections c where c.id = cid;
    x := pg_temp.so_scan(ada, wcode, null, 'zz1204work')::text; st := pg_temp.so_scan(bob, awcode)::text;
    if x <> j::text or st <> j::text or (select to_jsonb(c) from public.connections c where c.id = cid) <> bef
    then miss := concat_ws(', ', miss, 'connected already'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('a row already there: ' || miss); end if;
  exception when others then problems := problems || ('a row already there: ' || sqlerrm); end;
  perform pg_temp.so_clear(ada, bob);

  -- 7. the wait after taking an ask back: nothing, no error and no row; in person it asks. An ask past its six weeks: a new one
  begin
    miss := null;
    perform pg_temp.so_as(ada); cid := (public.ask_by_card('x', bcode) ->> 'connection_id')::uuid; perform public.connection_take_back(cid); perform pg_temp.so_out();
    j := pg_temp.so_scan(ada, bcode, null, 'zz1204copy');
    if j <> '{"id": null}' or exists (select 1 from public.connections where ada in (requester, addressee) and bob in (requester, addressee)) then miss := concat_ws(', ', miss, 'held ' || j::text); end if;
    j := pg_temp.so_scan(ada, bcode, null, 'zz1204show'); cid := (j ->> 'id')::uuid;
    if (select status from public.connections where id = cid) is distinct from 'pending' then miss := concat_ws(', ', miss, 'in person ' || j::text); end if;
    update public.connections set created_at = now() - interval '43 days' where id = cid;
    update public.connection_requests set created_at = now() - interval '43 days' where requester = ada and addressee = bob;
    j := pg_temp.so_scan(ada, bcode);
    if (j ->> 'id')::uuid = cid or (select status from public.connections where id = (j ->> 'id')::uuid) is distinct from 'pending' then miss := concat_ws(', ', miss, 'past six weeks ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('the wait: ' || miss); end if;
  exception when others then problems := problems || ('the wait: ' || sqlerrm); end;
  perform pg_temp.so_clear(ada, bob);

  -- 8. the 21st ordinary ask of the day: nothing, no error and no row; in person it asks
  begin
    miss := null;
    insert into public.connection_requests (requester, addressee, source, outcome, outcome_at, in_person) select ada, eve, 'app', 'declined', now(), false from generate_series(1, 20);
    j := pg_temp.so_scan(ada, bcode);
    if j <> '{"id": null}' or exists (select 1 from public.connections where ada in (requester, addressee) and bob in (requester, addressee)) then miss := concat_ws(', ', miss, 'ordinary ' || j::text); end if;
    j := pg_temp.so_scan(ada, bcode, null, 'zz1204show');
    if (select status from public.connections where id = (j ->> 'id')::uuid) is distinct from 'pending' then miss := concat_ws(', ', miss, 'in person ' || j::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('the 21st of the day: ' || miss); end if;
  exception when others then problems := problems || ('the 21st of the day: ' || sqlerrm); end;
  perform pg_temp.so_clear(ada, bob);

  -- 9. Eve accepts everyone by herself: not a scan
  begin
    update public.profiles set auto_accept = true where id = eve;
    j := pg_temp.so_scan(dee, pg_temp.so_code(eve));
    if (select status from public.connections where id = (j ->> 'id')::uuid) = 'pending' then ok := ok + 1; else problems := problems || ('accepting by herself: ' || j::text); end if;
  exception when others then problems := problems || ('accepting by herself: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 10. the three errors, word for word, with their code
  begin
    miss := null;
    set local role authenticated;
    begin perform public.connect_by_card('x', bcode); miss := concat_ws(', ', miss, 'nobody signed in');
    exception when others then if sqlerrm <> 'not signed in' or sqlstate <> 'P0001' then miss := concat_ws(', ', miss, 'nobody signed in: ' || sqlerrm); end if; end;
    perform pg_temp.so_out();
    j := '{"error": "card not found", "code": "P0001"}';
    if pg_temp.so_scan(ada, gen_random_uuid()) <> j or pg_temp.so_scan(ada, null) <> j then miss := concat_ws(', ', miss, 'a code nobody has'); end if;
    x := pg_temp.so_code(dee)::text;
    perform pg_temp.so_as(dee); perform public.new_card_codes(array[(select id from public.cards where code = x::uuid)]); perform pg_temp.so_out();
    if pg_temp.so_scan(eve, x::uuid) <> j then miss := concat_ws(', ', miss, 'a code from before a new one'); end if;
    j := '{"error": "own card", "code": "P0001"}';
    if pg_temp.so_scan(bob, bcode) <> j or pg_temp.so_scan(bob, wcode, null, 'zz1204work') <> j then miss := concat_ws(', ', miss, 'your own card'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('the three errors: ' || miss); end if;
  exception when others then problems := problems || ('the three errors: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 11. accounts that go. The card's owner going, then gone: card not found. The one who scans going, gone or with no
  --     profile: refused with ask_by_card's own error; nobody is asked, and an ask already out stays
  begin
    miss := null; x := pg_temp.so_code(fay)::text;
    cid := (pg_temp.so_scan(gil, bcode) ->> 'id')::uuid;
    update public.profiles set deleting_at = now() where id in (fay, gil);
    j := '{"error": "card not found", "code": "P0001"}'; bef := '{"error": "not allowed", "code": "42501"}';
    if pg_temp.so_scan(eve, x::uuid) <> j then miss := concat_ws(', ', miss, 'an owner who is going'); end if;
    if pg_temp.so_scan(gil, acode) <> bef or pg_temp.so_scan(gil, bcode) <> bef then miss := concat_ws(', ', miss, 'going, and scans'); end if;
    if pg_temp.so_scan(nob, bcode) <> bef then miss := concat_ws(', ', miss, 'no profile ' || pg_temp.so_scan(nob, bcode)::text); end if;
    if (select status from public.connections where id = cid) is distinct from 'pending' then miss := concat_ws(', ', miss, 'the ask already out'); end if;
    if exists (select 1 from public.connections where fay in (requester, addressee) or nob in (requester, addressee) or (gil in (requester, addressee) and id <> cid)) then miss := concat_ws(', ', miss, 'a row was made'); end if;
    perform public.prepare_account_delete(fay); delete from auth.users where id = fay;
    if pg_temp.so_scan(eve, x::uuid) <> j then miss := concat_ws(', ', miss, 'an owner who has gone ' || pg_temp.so_scan(eve, x::uuid)::text); end if;
    if pg_temp.so_scan(fay, bcode) <> bef then miss := concat_ws(', ', miss, 'gone, and scans ' || pg_temp.so_scan(fay, bcode)::text); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('accounts that go: ' || miss); end if;
  exception when others then problems := problems || ('accounts that go: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 12. a card of the office account: card not found, and no row. It gets no card of its own, so Eve's is put in its name
  --     here, then put back by undoing the inner block
  begin
    miss := null;
    select p.id into ofc from public.profiles p where p.backoffice and p.deleted_at is null and p.deleting_at is null limit 1;
    if ofc is null then ofc := pg_temp.test_member('zz1204.ofc', 'Office'); update public.profiles set backoffice = true where id = ofc; end if;
    begin
      x := pg_temp.so_code(eve)::text;
      if pg_temp.so_code(ofc) is null then update public.cards set profile_id = ofc where code = x::uuid; else x := pg_temp.so_code(ofc)::text; end if;
      if (private.resolve_card(x::uuid, null)).profile_id is distinct from ofc then miss := 'the card isn''t the office account''s, so this tests nothing'; end if;
      j := pg_temp.so_scan(ada, x::uuid);
      if j <> '{"error": "card not found", "code": "P0001"}' then miss := concat_ws(', ', miss, j::text); end if;
      if exists (select 1 from public.connections where ofc in (requester, addressee)) then miss := concat_ws(', ', miss, 'a row was made'); end if;
      raise exception 'undo' using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; end;
    if miss is null then ok := ok + 1; else problems := problems || ('the office account''s card: ' || miss); end if;
  exception when others then problems := problems || ('the office account''s card: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 13. an error nobody foresaw goes up as it is, and leaves no row: a trigger on connections raises one, then is undone
  begin
    j := null; n := null;
    begin
      create function pg_temp.so_fault() returns trigger language plpgsql as $f$ begin raise exception 'zz1204 unforeseen' using errcode = 'ZZ120'; end $f$;
      create trigger zz1204_fault before insert on public.connections for each row execute function pg_temp.so_fault();
      j := pg_temp.so_scan(ada, bcode, null, 'zz1204show');
      n := (select count(*) from public.connections where ada in (requester, addressee) and bob in (requester, addressee));
      raise exception 'undo' using errcode = 'P0099';
    exception when sqlstate 'P0099' then null; end;
    if j = '{"error": "zz1204 unforeseen", "code": "ZZ120"}' and n = 0 then ok := ok + 1;
    else problems := problems || ('an unforeseen error: ' || coalesce(j::text, 'nothing') || ', rows ' || coalesce(n::text, '-')); end if;
  exception when others then problems := problems || ('an unforeseen error: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 14. ask_by_card stood in for, and put back by undoing the inner block: its errors go up with their own code, 40001 after
  --     one more try (and answered when that one works), and an answer the call doesn't know is an error, never nothing. A
  --     sequence isn't undone, so it counts the tries
  begin
    miss := null;
    create temp sequence so_tries; grant usage, select on sequence so_tries to public;
    for r in select * from (values
        ('a deadlock', $q$raise exception 'stood in' using errcode = '40P01';$q$, '{"error": "stood in", "code": "40P01"}'::jsonb, 1),
        ('a broken reference', $q$raise exception 'stood in' using errcode = '23503';$q$, '{"error": "stood in", "code": "23503"}', 1),
        ('40001 twice', $q$raise exception 'stood in' using errcode = '40001';$q$, '{"error": "stood in", "code": "40001"}', 2),
        ('40001 once', $q$if t = 1 then raise exception 'stood in' using errcode = '40001'; end if; return '{"state": "wait"}';$q$, '{"id": null}', 2),
        ('a new answer', $q$return '{"state": "zz"}';$q$, '{"error": "connect_by_card: no such answer: zz", "code": "P0001"}', 1)) v(nm, does, want, tries) loop
      perform setval('so_tries', 1, false); j := null;
      begin
        execute format($q$create or replace function public.ask_by_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
          returns jsonb language plpgsql volatile security definer set search_path = '' as $b$
          declare t int := nextval('pg_temp.so_tries'); begin %s end $b$ $q$, r.does);
        j := pg_temp.so_scan(ada, bcode);
        raise exception 'undo' using errcode = 'P0099';
      exception when sqlstate 'P0099' then null; end;
      perform pg_temp.so_out();
      n := (select last_value from so_tries where is_called);
      if j is distinct from r.want or n is distinct from r.tries then miss := concat_ws(', ', miss, r.nm || ' ' || coalesce(j::text, 'nothing') || ' after ' || coalesce(n, 0)); end if;
    end loop;
    if position('stood in' in pg_get_functiondef('public.ask_by_card(text,uuid,uuid,text)'::regprocedure)) > 0 then miss := concat_ws(', ', miss, 'the stand-in stayed'); end if;
    if miss is null then ok := ok + 1; else problems := problems || ('errors and answers: ' || miss); end if;
  exception when others then problems := problems || ('errors and answers: ' || sqlerrm); end;
  perform pg_temp.so_out();

  -- 15. link_health expects an ask from its first scan, finds nothing wrong and leaves nobody behind
  begin
    n := (select count(*) from public.profiles) + (select count(*) from public.connections) + (select count(*) from public.connection_requests);
    update private.health_runs set at = now() - interval '1 hour' where id = 1;
    j := public.link_health();
    m := (select count(*) from public.profiles) + (select count(*) from public.connections) + (select count(*) from public.connection_requests);
    st := pg_get_functiondef('public.link_health()'::regprocedure);
    if (j ->> 'ok')::boolean and n = m and st like '%scanning a work card did not ask%' and st not like '%scanning a work card did not connect%'
       and (length(st) - length(replace(st, 'cid := connect_by_card(', ''))) / length('cid := connect_by_card(') = 3 then ok := ok + 1;
    else problems := problems || ('link_health: ' || (j ->> 'problems') || ' rows ' || n || ' ' || m); end if;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;
