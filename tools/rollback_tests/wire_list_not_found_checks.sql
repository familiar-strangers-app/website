-- Checks for the wire_list_not_found migration (new look, ticket 124 part 1): an emailed wire whose address names a list
-- we can't find, or that has none of our addresses in To, is held as a draft, limited, with nobody picked, until someone
-- on the business's team picks who gets it.
-- The cast: Olu runs Zz124 Records, with two lists; Lin is on the first list; Fay follows the business; Sam is a stranger
-- to it; Ott runs another business. Emails go in through the pipeline's own functions and are decided by an FS app owner.
-- A held wire is looked at whole: pg_temp.zz124_not_held says what is not as it must be ('' when all is right).
-- Holds on a database that already has the migration. Nothing here is kept.
-- declare: olu uuid; lin uuid; fay uuid; sam uuid; ott uuid; adm uuid; biz uuid; obiz uuid; l1 uuid; l2 uuid; l3 uuid; ol uuid; snd uuid; c_on text; c_off text; c_other text; c_gone text; c_open text; cl_adm text; r jsonb; e record; c record; p1 uuid; p2 uuid; p3 uuid; p4 uuid; i uuid; s text; n int; t text; yes boolean;

  perform set_config('request.jwt.claims', '{}', true);

  -- one email in, the way the pipeline does it: recorded, taken from the queue, read. i is the email's row, r the answer.
  create function pg_temp.zz124_email(p_key text, p_to text[], p_from text, out i uuid, out r jsonb) language plpgsql as $zz$
  begin
    i := public.wire_inbound_record('zz124_' || p_key, p_to, p_from, 'Zz124 ' || p_key, null);
    for k in 1..50 loop   -- the queue hands out 20 at a time, and other rows may be waiting before this one
      exit when (select status from public.wire_inbound where id = i) = 'working';
      perform public.wire_inbound_due(20);
    end loop;
    r := public.wire_inbound_parsed(i, jsonb_build_object('from_address', p_from, 'from_name', 'Zz124', 'subject', 'Zz124 ' || p_key,
      'to', to_jsonb(p_to), 'checks', '{"result":"pass","dmarc":"pass"}'::jsonb, 'text_hash', 'zz124_' || p_key, 'images', '[]'::jsonb,
      'parsed', jsonb_build_object('title', 'Zz124 ' || p_key, 'blocks', '[{"type":"text","runs":[{"text":"hi"}]}]'::jsonb, 'links', '[]'::jsonb)));
  end $zz$;

  -- what is not as it must be on the held wire made from this email
  create function pg_temp.zz124_not_held(p_inbound uuid, p_tag text, p_business uuid, out bad text) language plpgsql as $zz$
  declare p public.wire_promos; w public.wire_inbound;
  begin
    bad := '';
    select * into p from public.wire_promos where inbound_id = p_inbound;
    select * into w from public.wire_inbound where id = p_inbound;
    if p.id is null then bad := ' no wire'; end if;
    if p.state is distinct from 'draft' then bad := bad || ' state=' || coalesce(p.state, 'null'); end if;
    if p.audience is distinct from 'limited' then bad := bad || ' audience=' || coalesce(p.audience, 'null'); end if;
    if p.followers is distinct from false then bad := bad || ' followers'; end if;
    if exists (select 1 from public.wire_promo_lists where promo_id = p.id) then bad := bad || ' a list'; end if;
    if exists (select 1 from public.wire_download_lists where promo_id = p.id) then bad := bad || ' a download list'; end if;
    if p.audience_address_id is not null then bad := bad || ' an address'; end if;
    if p.published_at is not null or p.published_by is not null then bad := bad || ' published_at or published_by'; end if;
    if to_jsonb(p) ->> 'list_missing_at' is null then bad := bad || ' no list_missing_at'; end if;
    if p.business_id is distinct from p_business then bad := bad || ' business'; end if;
    if w.plus_tag is distinct from p_tag then bad := bad || ' tag=' || coalesce(w.plus_tag, 'null'); end if;
    if exists (select 1 from public.wire_audit a where a.target_id in (p.id, w.id) and (a.action in ('auto_published', 'auto_unclaimed', 'publish')
                 or a.detail ->> 'state' in ('published', 'unclaimed'))) then bad := bad || ' the audit says it went on'; end if;
  end $zz$;

  olu := pg_temp.test_member('zz124.olu', 'Olu', 'Zzwire', p_business => 'Zz124 Records');
  ott := pg_temp.test_member('zz124.ott', 'Ott', 'Zzwire', p_business => 'Zz124 Other');
  lin := pg_temp.test_member('zz124.lin', 'Lin', 'Zzwire');
  fay := pg_temp.test_member('zz124.fay', 'Fay', 'Zzwire');
  sam := pg_temp.test_member('zz124.sam', 'Sam', 'Zzwire');
  select id into biz from public.businesses where created_by = olu;
  select id into obiz from public.businesses where created_by = ott;
  select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id
    join private.admin_kind_can k on k.kind = a.kind and k.can = '*' order by a.user_id limit 1;
  cl_adm := json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  insert into public.lists (business_id, name, created_by) values (biz, 'Zz124 radio', olu) returning id into l1;
  insert into public.lists (business_id, name, created_by) values (biz, 'Zz124 sync', olu) returning id into l2;
  insert into public.lists (business_id, name, created_by) values (biz, 'Zz124 short-lived', olu) returning id into l3;
  insert into public.lists (business_id, name, created_by) values (obiz, 'Zz124 theirs', ott) returning id into ol;
  insert into public.list_members (list_id, profile_id, added_by) values (l1, lin, olu);
  insert into public.business_follows (business_id, profile_id) values (biz, fay) on conflict do nothing;
  update public.wire_settings set auto_publish = false where id;

  -- the addresses, made and ended the way the app does it
  perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true);
  set local role authenticated;
  c_on := public.business_audience_address_new(biz, l1, true) ->> 'code';
  c_open := public.business_audience_address_new(biz, l2, false) ->> 'code';
  c_gone := public.business_audience_address_new(biz, l3, true) ->> 'code';
  r := public.business_audience_address_new(biz, l2, true);
  c_off := r ->> 'code';
  perform public.business_audience_address_off((r ->> 'id')::uuid);
  perform public.list_drop(l3);
  perform set_config('request.jwt.claims', json_build_object('sub', ott, 'role', 'authenticated')::text, true);
  c_other := public.business_audience_address_new(obiz, ol, true) ->> 'code';
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- senders: one of the business's we don't remember yet, one nobody's
  insert into public.wire_senders (address, domain, display_name, status, business_id) values ('news@zz124.test', 'zz124.test', 'Zz124', 'unknown', biz);
  insert into public.wire_senders (address, domain, display_name, status) values ('who@zz124-none.test', 'zz124-none.test', 'Zz124 nobody', 'unknown');

  -- 1. each way a list can't be found, approved once by an FS app owner: held, and the answer says draft
  for c in select * from (values
      ('no_such_code', 'zz124-nosuch', 'news@zz124.test', biz, null::text[]),
      ('switched_off', c_off, 'news@zz124.test', biz, null),
      ('another_business', c_other, 'news@zz124.test', biz, null),
      ('deleted_list', c_gone, 'news@zz124.test', biz, null),
      ('empty_tag', '', 'news@zz124.test', biz, null),
      ('no_business', c_on, 'who@zz124-none.test', null::uuid, null),
      ('not_in_to', null, 'news@zz124.test', biz, array['jo+news@label.example', 'Jo <jo@label.example>']),
      ('not_in_to_no_business', null, 'who@zz124-none.test', null, array['jo@label.example']),
      ('nearly_ours_in_to', null, 'news@zz124.test', biz, array['"send-it-to@familiarstrangers.org" <jo@label.example>', 'send-it-to@familiarstrangers.org.label.example', 'tim@familiarstrangers.org']),
      ('empty_to', null, 'news@zz124.test', biz, '{}')) v(what, tag, sender, owner, sent_to) loop
    begin
      select * into e from pg_temp.zz124_email(c.what, coalesce(c.sent_to, array['send-it-to+' || c.tag || '@in.familiarstrangers.org']), c.sender);
      perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
      r := public.admin_wire_decide(e.i, 'approve_once', null);
      t := public.admin_wire_item(e.i) -> 'promo' ->> 'held';
      reset role;
      s := pg_temp.zz124_not_held(e.i, c.tag, c.owner);
      if t is distinct from (array['address', 'list'])[1 + (c.tag is not null)::int] then s := s || ' held=' || coalesce(t, 'null'); end if;
      if s = '' then ok := ok + 1; else problems := problems || (c.what || ':' || s); end if;
      if r ->> 'state' = 'draft' and (r ->> 'promo')::uuid = (select id from public.wire_promos where inbound_id = e.i) then ok := ok + 1;
      else problems := problems || (c.what || ': decide answered ' || r::text); end if;
      if (select array_agg(a.action || '/' || coalesce(a.detail ->> 'state', '-')) from public.wire_audit a where a.target_id = e.i) = array['approve_once/draft'] then ok := ok + 1;
      else problems := problems || (c.what || ': the audit of the approval'); end if;
    exception when others then reset role; problems := problems || (c.what || ': ' || sqlerrm); end;
  end loop;
  select p.id into p1 from public.wire_promos p join public.wire_inbound w on w.id = p.inbound_id where w.resend_id = 'zz124_no_such_code';
  select p.id into p2 from public.wire_promos p join public.wire_inbound w on w.id = p.inbound_id where w.resend_id = 'zz124_switched_off';
  select p.id into p3 from public.wire_promos p join public.wire_inbound w on w.id = p.inbound_id where w.resend_id = 'zz124_another_business';
  select p.id into p4 from public.wire_promos p join public.wire_inbound w on w.id = p.inbound_id where w.resend_id = 'zz124_no_business';

  -- 2. nobody reads a held wire: a follower, a stranger to the business, someone on one of its lists
  for c in select * from (values ('a follower', fay), ('a stranger', sam), ('someone on a list', lin)) v(who, id) loop
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', c.id, 'role', 'authenticated')::text, true); set local role authenticated;
      yes := public.wire_promo(p1, 'feed', null) is null and public.wire_promo(p1, 'link', null) is null
        and not exists (select 1 from jsonb_array_elements(public.wire_feed(null)) x where x ->> 'id' = p1::text)
        and not exists (select 1 from jsonb_array_elements(public.wire_business_promos(biz, null)) x where x ->> 'id' = p1::text)
        and not exists (select 1 from jsonb_array_elements(public.wire_issue(null) -> 'items') x where x ->> 'id' = p1::text);
      reset role;
      if yes then ok := ok + 1; else problems := problems || (c.who || ' can read a held wire'); end if;
    exception when others then reset role; problems := problems || (c.who || ' reading: ' || sqlerrm); end;
  end loop;

  -- 3. nobody puts it on the wire while nobody is picked: not the business, not an FS app owner, taken down or not
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    r := public.wire_promo_edit(p1);
    if r ->> 'held' = 'list' and r ->> 'state' = 'draft' then ok := ok + 1; else problems := problems || ('the editor''s read says held=' || coalesce((r -> 'held')::text, 'missing')); end if;
    r := public.wire_promo_publish(p1);
    reset role;
    if r -> 'published' = 'false'::jsonb and r -> 'needs' @> '[{"kind": "lists"}]' then ok := ok + 1; else problems := problems || ('the business''s publish: ' || r::text); end if;
    -- saving its words and picking nobody leaves it held
    set local role authenticated;
    perform public.wire_promo_save(p1, '{"title": "Zz124 new words"}');
    reset role;
    s := pg_temp.zz124_not_held((select inbound_id from public.wire_promos where id = p1), 'zz124-nosuch', biz);
    if s = '' then ok := ok + 1; else problems := problems || ('held after its words were saved:' || s); end if;
  exception when others then reset role; problems := problems || ('the business''s publish: ' || sqlerrm); end;
  begin
    select inbound_id into i from public.wire_promos where id = p1;
    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    r := public.admin_wire_item(i) -> 'promo';
    if r ->> 'held' = 'list' and r ->> 'state' = 'draft' then ok := ok + 1; else problems := problems || ('App admin''s read: ' || coalesce(r::text, 'null')); end if;
    t := ''; begin perform public.admin_wire_publish(p1); exception when others then t := sqlerrm; end;
    if t = 'list not found' then ok := ok + 1; else problems := problems || ('App admin''s publish of a held wire: ' || coalesce(nullif(t, ''), 'it went on')); end if;
    perform public.admin_wire_take_down(p1, 'zz124');
    t := ''; begin perform public.admin_wire_publish(p1); exception when others then t := sqlerrm; end;
    if t = 'list not found' then ok := ok + 1; else problems := problems || ('App admin''s publish after a take-down: ' || coalesce(nullif(t, ''), 'it went on')); end if;
    r := public.admin_wire_item(i) -> 'promo';
    reset role;
    if r ->> 'state' = 'taken_down' and r ->> 'held' = 'list' then ok := ok + 1; else problems := problems || ('App admin''s read after a take-down: ' || coalesce(r::text, 'null')); end if;
  exception when others then reset role; problems := problems || ('App admin''s publish: ' || sqlerrm); end;

  -- 4. picking a list ends the hold: it goes to that list and nobody else, and the record that it was held stays
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.wire_promo_save(p2, jsonb_build_object('audience', 'limited', 'lists', jsonb_build_array(l1), 'download_lists', jsonb_build_array(l1)));
    if public.wire_promo_edit(p2) -> 'held' = 'null'::jsonb then ok := ok + 1; else problems := problems || 'still held with a list picked'::text; end if;
    r := public.wire_promo_publish(p2);
    reset role;
    if r = '{"published": true}'::jsonb and (select state = 'published' and audience = 'limited' and not followers and published_by = olu and to_jsonb(p) ->> 'list_missing_at' is not null
         from public.wire_promos p where id = p2) then ok := ok + 1; else problems := problems || ('publishing to the list picked: ' || r::text); end if;
    perform set_config('request.jwt.claims', json_build_object('sub', lin, 'role', 'authenticated')::text, true); set local role authenticated;
    if public.wire_promo(p2, 'link', null) is not null then ok := ok + 1; else problems := problems || 'the list picked can''t read it'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true);
    yes := public.wire_promo(p2, 'link', null) is null;
    perform set_config('request.jwt.claims', json_build_object('sub', sam, 'role', 'authenticated')::text, true);
    yes := yes and public.wire_promo(p2, 'link', null) is null;
    reset role;
    if yes then ok := ok + 1; else problems := problems || 'someone off the list picked reads it'::text; end if;
  exception when others then reset role; problems := problems || ('picking a list: ' || sqlerrm); end;

  -- 5. choosing open ends it too
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.wire_promo_save(p3, '{"audience": "open", "followers": true, "lists": [], "download_lists": []}');
    yes := public.wire_promo_edit(p3) -> 'held' = 'null'::jsonb;
    r := public.wire_promo_publish(p3);
    perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true);
    if yes and r = '{"published": true}'::jsonb and public.wire_promo(p3, 'link', null) is not null then ok := ok + 1; else problems := problems || ('choosing open: ' || r::text); end if;
    reset role;
  exception when others then reset role; problems := problems || ('choosing open: ' || sqlerrm); end;

  -- 5b. the same for one held because none of our addresses was in To: read as 'address', refused, then a list picked
  begin
    select p.id into p2 from public.wire_promos p join public.wire_inbound w on w.id = p.inbound_id where w.resend_id = 'zz124_not_in_to';
    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    t := ''; begin perform public.admin_wire_publish(p2); exception when others then t := sqlerrm; end;
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true);
    s := public.wire_promo_edit(p2) ->> 'held';
    r := public.wire_promo_publish(p2);
    if t = 'list not found' and s = 'address' and r -> 'published' = 'false'::jsonb then ok := ok + 1;
    else problems := problems || ('no address of ours: ' || t || ' held=' || coalesce(s, 'null') || ' ' || r::text); end if;
    perform public.wire_promo_save(p2, jsonb_build_object('audience', 'limited', 'lists', jsonb_build_array(l1)));
    s := (public.wire_promo_edit(p2) -> 'held')::text;
    r := public.wire_promo_publish(p2);
    perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true);
    yes := public.wire_promo(p2, 'link', null) is null;
    perform set_config('request.jwt.claims', json_build_object('sub', lin, 'role', 'authenticated')::text, true);
    yes := yes and public.wire_promo(p2, 'link', null) is not null;
    reset role;
    if yes and s = 'null' and r = '{"published": true}'::jsonb then ok := ok + 1; else problems := problems || ('no address of ours, a list picked: held=' || coalesce(s, 'missing') || ' ' || r::text); end if;
  exception when others then reset role; problems := problems || ('no address of ours: ' || sqlerrm); end;

  -- 6. a held wire of nobody's: nobody sends it; a claim on its sender brings it to the business, still a draft, still held
  begin
    select inbound_id into i from public.wire_promos where id = p4;
    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    t := ''; begin perform public.admin_wire_publish(p4); exception when others then t := sqlerrm; end;
    reset role;
    if t = 'list not found' then ok := ok + 1; else problems := problems || ('App admin''s publish with no business: ' || coalesce(nullif(t, ''), 'it went on')); end if;
    select id into snd from public.wire_senders where address = 'who@zz124-none.test';
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    r := public.wire_claim_start(snd, biz, 'admin', true, 'ours', null);
    perform set_config('request.jwt.claims', cl_adm, true);
    t := public.admin_wire_claim_decide((r ->> 'id')::uuid, true, null);
    reset role;
    s := pg_temp.zz124_not_held(i, c_on, biz);
    if t = 'approved' and s = '' then ok := ok + 1; else problems := problems || ('after the claim (' || coalesce(t, 'null') || '):' || s); end if;
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    if public.wire_promo_edit(p4) ->> 'held' = 'list' and public.wire_promo_publish(p4) -> 'published' = 'false'::jsonb then ok := ok + 1; else problems := problems || 'claimed: not held in the editor'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('the claim: ' || sqlerrm); end;

  -- 7. approved and remembered: a draft. The same sender remembered, the automatic switch off, then on: a draft, and the
  --    record says a draft. Remembered with no business and the switch on: the same.
  begin
    insert into public.wire_senders (address, domain, status, business_id) values ('more@zz124.test', 'zz124.test', 'unknown', biz);
    insert into public.wire_senders (address, domain, status) values ('more@zz124-none.test', 'zz124-none.test', 'remembered');
    select * into e from pg_temp.zz124_email('remember', array['send-it-to+zz124-nosuch@in.familiarstrangers.org'], 'more@zz124.test');
    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    r := public.admin_wire_decide(e.i, 'approve_remember', null);
    reset role;
    s := pg_temp.zz124_not_held(e.i, 'zz124-nosuch', biz);
    if s = '' and r ->> 'state' = 'draft' and (select status from public.wire_senders where address = 'more@zz124.test') = 'remembered' then ok := ok + 1;
    else problems := problems || ('approve and remember: ' || r::text || s); end if;
    insert into public.wire_senders (address, domain, status, business_id) values ('third@zz124.test', 'zz124.test', 'unknown', biz);
    select * into e from pg_temp.zz124_email('remember_not_in_to', array['jo@label.example'], 'third@zz124.test');
    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    r := public.admin_wire_decide(e.i, 'approve_remember', null);
    reset role;
    s := pg_temp.zz124_not_held(e.i, null, biz);
    if s = '' and r ->> 'state' = 'draft' then ok := ok + 1; else problems := problems || ('approve and remember, no address of ours: ' || r::text || s); end if;
    update public.wire_settings set auto_publish = true where id;
    select * into e from pg_temp.zz124_email('auto_not_in_to', array['jo@label.example'], 'third@zz124.test');
    s := pg_temp.zz124_not_held(e.i, null, biz);
    select string_agg(a.action, ',') into t from public.wire_audit a where a.target_id = (e.r ->> 'promo')::uuid;
    if s = '' and t = 'auto_draft' then ok := ok + 1; else problems := problems || ('the switch on, no address of ours:' || s || ' audit ' || coalesce(t, 'none')); end if;
    for c in select * from (values ('auto_off', false, 'more@zz124.test', biz), ('auto_on', true, 'more@zz124.test', biz), ('auto_on_nobody', true, 'more@zz124-none.test', null::uuid)) v(what, sw, sender, owner) loop
      update public.wire_settings set auto_publish = c.sw where id;
      select * into e from pg_temp.zz124_email(c.what, array['send-it-to+zz124-nosuch@in.familiarstrangers.org'], c.sender);
      s := pg_temp.zz124_not_held(e.i, 'zz124-nosuch', c.owner);
      select string_agg(a.action, ',') into t from public.wire_audit a where a.target_id = (e.r ->> 'promo')::uuid;
      if s = '' and t = 'auto_draft' then ok := ok + 1; else problems := problems || (c.what || ':' || s || ' audit ' || coalesce(t, 'none')); end if;
    end loop;
    -- the switch still does what it did for an email with no tag
    select * into e from pg_temp.zz124_email('auto_plain', array['send-it-to@in.familiarstrangers.org'], 'more@zz124.test');
    select string_agg(a.action, ',') into t from public.wire_audit a where a.target_id = (e.r ->> 'promo')::uuid;
    if t = 'auto_published' and (select state = 'published' and audience = 'open' from public.wire_promos where inbound_id = e.i) then ok := ok + 1; else problems := problems || ('no tag, the switch on: ' || coalesce(t, 'none')); end if;
  exception when others then reset role; problems := problems || ('remembered senders: ' || sqlerrm); end;
  update public.wire_settings set auto_publish = false where id;

  -- 7b. the one email that says "your promo is on the News wire" waits while every wire of theirs is held: not handed
  --     out, no try counted, nothing let go, nothing stuck, still due. It goes once one is really on, with that title.
  begin
    insert into public.wire_senders (address, domain, status, business_id) values ('queue@zz124.test', 'zz124.test', 'unknown', biz) returning id into snd;
    insert into public.wire_senders (address, domain, status, business_id) values ('both@zz124.test', 'zz124.test', 'unknown', biz);
    insert into public.wire_senders (address, domain, status, approval_email_due_at) values ('nowires@zz124.test', 'zz124.test', 'remembered', now() - interval '1 minute');
    select * into e from pg_temp.zz124_email('queue', array['send-it-to+zz124-nosuch@in.familiarstrangers.org'], 'queue@zz124.test');
    select * into c from pg_temp.zz124_email('both_held', array['send-it-to+zz124-nosuch@in.familiarstrangers.org'], 'both@zz124.test');
    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    p2 := (public.admin_wire_decide(e.i, 'approve_remember', null) ->> 'promo')::uuid;
    perform public.admin_wire_decide(c.i, 'approve_remember', null);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    update public.wire_senders set approval_email_due_at = now() - interval '3 days' where id = snd;
    update public.wire_settings set auto_publish = true where id;
    perform pg_temp.zz124_email('both_on', array['send-it-to@in.familiarstrangers.org'], 'both@zz124.test');
    update public.wire_settings set auto_publish = false where id;
    n := (public.job_health() ->> 'stuck_emails')::int;
    select coalesce(jsonb_object_agg(d.address, d.title), '{}') into r from public.wire_approval_emails_due(1000) d where d.address like '%@zz124.test';
    if not r ? 'queue@zz124.test' then ok := ok + 1; else problems := problems || 'the approval email goes out for a held wire'::text; end if;
    if r ->> 'both@zz124.test' = 'Zz124 both_on' then ok := ok + 1; else problems := problems || ('one held and one on: ' || r::text); end if;
    if r ? 'nowires@zz124.test' then ok := ok + 1; else problems := problems || 'a sender with no wires is not handed out'::text; end if;
    if (select approval_email_due_at = now() - interval '3 days' and approval_email_at is null and approval_email_held_at is null and claim_token_hash is null from public.wire_senders where id = snd)
    then ok := ok + 1; else problems := problems || 'a waiting approval email is not left as it was'::text; end if;
    if not exists (select 1 from private.email_tries where kind = 'wire_approval' and ref = private.email_ref('wire_approval', jsonb_build_object('p_sender', snd)))
       and (public.job_health() ->> 'stuck_emails')::int = n
    then ok := ok + 1; else problems := problems || 'a waiting approval email counts as a try, or as stuck'::text; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    perform public.wire_promo_save(p2, jsonb_build_object('title', 'Zz124 the queue one', 'audience', 'limited', 'lists', jsonb_build_array(l1)));
    reset role;
    if not exists (select 1 from public.wire_approval_emails_due(1000) d where d.sender_id = snd) then ok := ok + 1; else problems := problems || 'handed out with a list picked but the wire not on yet'::text; end if;
    set local role authenticated;
    perform public.wire_promo_publish(p2);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    select d.title into t from public.wire_approval_emails_due(1000) d where d.sender_id = snd;
    if t = 'Zz124 the queue one' and (select tries from private.email_tries where kind = 'wire_approval' and ref = private.email_ref('wire_approval', jsonb_build_object('p_sender', snd))) = 1
    then ok := ok + 1; else problems := problems || ('the approval email once it is on: ' || coalesce(t, 'not handed out')); end if;
  exception when others then reset role; problems := problems || ('the approval email: ' || sqlerrm); end;
  update public.wire_settings set auto_publish = false where id;

  -- 8. which address the tag is read from: ours only, whatever comes first
  for c in select * from (values
      ('theirs, then ours plain', array['jo+news@label.example', 'send-it-to@in.familiarstrangers.org'], null),
      ('ours plain, then theirs', array['send-it-to@in.familiarstrangers.org', 'jo+news@label.example'], null),
      ('theirs, then ours tagged', array['jo+news@label.example', 'send-it-to+zz124-a@in.familiarstrangers.org'], 'zz124-a'),
      ('ours tagged, then theirs', array['send-it-to+zz124-a@in.familiarstrangers.org', 'jo+news@label.example'], 'zz124-a'),
      ('two of ours: the first', array['send-it-to+zz124-b@familiarstrangers.org', 'send-it-to+zz124-a@in.familiarstrangers.org'], 'zz124-b'),
      ('the other domain', array['send-it-to+zz124-a@familiarstrangers.org'], 'zz124-a'),
      ('upper case', array['Send-It-To+ZZ124-A@IN.FamiliarStrangers.org'], 'zz124-a'),
      ('a name in front', array['Familiar Strangers <send-it-to+zz124-a@in.familiarstrangers.org>'], 'zz124-a'),
      ('a quoted name in front', array['"Wire, FS" <Send-it-to+zz124-a@familiarstrangers.org>'], 'zz124-a'),
      ('a name in front of theirs', array['Jo <jo+news@label.example>', 'FS <send-it-to@familiarstrangers.org>'], null),
      ('ours only in someone''s name', array['"send-it-to+zz124-a@in.familiarstrangers.org" <jo@label.example>'], null),
      ('a longer domain', array['send-it-to+zz124-a@in.familiarstrangers.org.label.example'], null),
      ('another domain ending like ours', array['send-it-to+zz124-a@notfamiliarstrangers.org'], null),
      ('another name at our domain', array['tim+zz124-a@familiarstrangers.org'], null),
      ('nothing after the plus', array['send-it-to+@in.familiarstrangers.org'], ''),
      ('no address at all', '{}'::text[], null)) v(what, sent_to, tag) loop
    begin
      n := coalesce(n, 0) + 1;
      i := public.wire_inbound_record('zz124_tag_' || n, c.sent_to, 'news@zz124.test', 'Zz124 tag', null);
      select plus_tag into t from public.wire_inbound where id = i;
      if t is not distinct from c.tag then ok := ok + 1; else problems := problems || (c.what || ': tag ' || coalesce('"' || t || '"', 'none')); end if;
    exception when others then problems := problems || (c.what || ': ' || sqlerrm); end;
  end loop;

  -- 9. and all the way through: no tag of ours is open, as before; a list that is found gets it; an address set not to be
  --    limited is open, with its list
  for c in select * from (values
      ('plain', array['send-it-to@in.familiarstrangers.org'], 'open', null::uuid),
      ('plain_named_upper', array['jo@label.example', 'Familiar Strangers <Send-It-To@FamiliarStrangers.org>'], 'open', null),
      ('theirs_first', array['jo+news@label.example', 'send-it-to@in.familiarstrangers.org'], 'open', null),
      ('theirs_last', array['send-it-to@in.familiarstrangers.org', 'jo+news@label.example'], 'open', null),
      ('found', array['send-it-to+' || c_on || '@in.familiarstrangers.org'], 'limited', l1),
      ('found_theirs_first', array['jo+news@label.example', 'send-it-to+' || c_on || '@in.familiarstrangers.org'], 'limited', l1),
      ('found_theirs_last', array['send-it-to+' || c_on || '@in.familiarstrangers.org', 'jo+news@label.example'], 'limited', l1),
      ('found_upper', array['FS <SEND-IT-TO+' || upper(c_on) || '@FamiliarStrangers.org>'], 'limited', l1),
      ('not_limited', array['send-it-to+' || c_open || '@in.familiarstrangers.org'], 'open', l2)) v(what, sent_to, aud, list) loop
    begin
      select * into e from pg_temp.zz124_email(c.what, c.sent_to, 'news@zz124.test');
      perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
      r := public.admin_wire_decide(e.i, 'approve_once', null);
      s := (public.admin_wire_item(e.i) -> 'promo' -> 'held')::text;
      reset role;
      if r ->> 'state' = 'published' and s = 'null'
         and (select p.state = 'published' and p.audience = c.aud and p.followers and p.published_by = adm and p.published_at is not null and to_jsonb(p) ->> 'list_missing_at' is null
                and (p.audience_address_id is null) = (c.list is null) from public.wire_promos p where p.inbound_id = e.i)
         and (select coalesce(array_agg(g.list_id), '{}') from public.wire_promo_lists g join public.wire_promos p on p.id = g.promo_id where p.inbound_id = e.i) = array_remove(array[c.list], null)
         and (select coalesce(array_agg(g.list_id), '{}') from public.wire_download_lists g join public.wire_promos p on p.id = g.promo_id where p.inbound_id = e.i) = array_remove(array[c.list], null)
      then ok := ok + 1; else problems := problems || (c.what || ': ' || r::text || ' held=' || coalesce(s, 'missing')); end if;
    exception when others then reset role; problems := problems || (c.what || ': ' || sqlerrm); end;
  end loop;

  -- 9b. the notice of an email and the email itself can name different addresses (the notice keeps the first 50): a tag
  --     that only the email itself has counts the same
  for c in select * from (values
      ('late_found', 'send-it-to+' || c_on || '@in.familiarstrangers.org', c_on, false),
      ('late_lost', 'send-it-to+zz124-late@in.familiarstrangers.org', 'zz124-late', true)) v(what, addr, tag, held) loop
    begin
      i := public.wire_inbound_record('zz124_' || c.what, array['jo@label.example'], 'news@zz124.test', 'Zz124 late', null);
      select * into e from pg_temp.zz124_email(c.what, array['jo@label.example', c.addr], 'news@zz124.test');
      perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
      r := public.admin_wire_decide(e.i, 'approve_once', null);
      reset role;
      if e.i = i and (case when c.held then pg_temp.zz124_not_held(e.i, c.tag, biz) = ''
           else (select plus_tag from public.wire_inbound where id = i) = c.tag
             and (select p.audience = 'limited' and p.list_missing_at is null from public.wire_promos p where p.inbound_id = i)
             and (select array_agg(g.list_id) from public.wire_promo_lists g join public.wire_promos p on p.id = g.promo_id where p.inbound_id = i) = array[l1] end)
      then ok := ok + 1; else problems := problems || (c.what || ': ' || r::text || ' ' || (select coalesce(plus_tag, 'no tag') from public.wire_inbound where id = i)); end if;
    exception when others then reset role; problems := problems || (c.what || ': ' || sqlerrm); end;
  end loop;

  -- 10. a draft that was never held isn't held, a limited one with no list included
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', olu, 'role', 'authenticated')::text, true); set local role authenticated;
    p1 := public.wire_promo_new(biz);
    perform public.wire_promo_save(p1, '{"audience": "limited", "lists": []}');
    if public.wire_promo_edit(p1) -> 'held' = 'null'::jsonb then ok := ok + 1; else problems := problems || 'a draft made in the app reads as held'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('a draft made in the app: ' || sqlerrm); end;

  -- 11. who may call what, and the wire tables stay closed
  begin
    if (select bool_and(not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute')
              and (select p.prosecdef and p.proconfig = array['search_path=""'] from pg_proc p where p.oid = f::regprocedure))
            from unnest(array['private.wire_held(uuid)', 'private.wire_held_why(uuid)', 'private.wire_our_address(text)']) f)
    then ok := ok + 1; else problems := problems || 'the helpers'' locks'::text; end if;
  exception when others then problems := problems || ('the helper: ' || sqlerrm); end;
  begin
    if not has_function_privilege('authenticated', 'private.wire_make_promo(uuid, text, uuid)', 'execute') and not has_function_privilege('authenticated', 'private.admin_wire_item_inner(uuid)', 'execute')
       and not has_function_privilege('authenticated', 'public.wire_inbound_record(text, text[], text, text, text)', 'execute') and has_function_privilege('service_role', 'public.wire_inbound_record(text, text[], text, text, text)', 'execute')
       and not has_function_privilege('authenticated', 'public.wire_approval_emails_due(integer)', 'execute') and has_function_privilege('service_role', 'public.wire_approval_emails_due(integer)', 'execute')
       and not has_function_privilege('authenticated', 'public.wire_inbound_parsed(uuid, jsonb)', 'execute') and has_function_privilege('service_role', 'public.wire_inbound_parsed(uuid, jsonb)', 'execute')
       and (select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'))
            from unnest(array['public.admin_wire_decide(uuid, text, uuid)', 'public.admin_wire_publish(uuid)', 'public.admin_wire_item(uuid)', 'public.wire_promo_edit(uuid)']) f)
    then ok := ok + 1; else problems := problems || 'who may call the functions changed'::text; end if;
    if not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name in ('wire_promos', 'wire_inbound') and grantee in ('anon', 'authenticated'))
    then ok := ok + 1; else problems := problems || 'a wire table has a grant'::text; end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
