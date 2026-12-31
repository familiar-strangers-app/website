-- Checks for the account_holds migration (new-look 58 part 4, the database: the app owner puts an account on hold).
-- People: Kit is put on hold. Ana is connected to Kit; Dan is connected to both; Leo saved Kit; Mia reported Kit and has no
-- other tie. Bea runs a business that has Kit in its contacts. Sta is a staff admin, Own an app owner, Nop has a sign-in
-- and no profile, Gho deleted their account.
--   1. who can put a hold on and take it off, and what is refused
--   2. what everyone else reads of Kit: before, during (only the doors listed change, each as listed) and after (as before)
--   3. what is Kit's stays as it was, during and after
--   4. Kit's card, joining through it, and wires from Kit's address; 4b. member_unavailable
--   5. the gate every API call passes, a fault in it too
--   6. what Kit can still do: admin, pictures, messages
--   7. the reports, and the log
--   8. deleting while on hold, with a profile and without; 8b. the day asked for, when a hold ends or starts again
--   9. the live link check
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- Each line of a list below: who asks (or db), the call, and what has to be true of its answer, j.
-- declare: ana uuid; kit uuid; dan uuid; leo uuid; mia uuid; bea uuid; sta uuid; own uuid; nop uuid := gen_random_uuid(); gho uuid; bus uuid; brd uuid; ev uuid; pst uuid; rep uuid; rep2 uuid; lst uuid; tag_ text; j jsonb; j2_ jsonb; b0 jsonb; b1 jsonb; b2 jsonb; k0 jsonb; k1 jsonb; k2 jsonb; w0 jsonb; w1 jsonb; w2 jsonb; k text; st text; n int; m int; n0 int; r record; i0 bigint; c2 text[]; g text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  create temp table ah_who (k text primary key, id uuid, extra text);
  create or replace function pg_temp.ah_claims(p_who text, out cl text) language sql as $f$
    select case when p_who = 'anon' then '{"role":"anon"}' else json_build_object('sub', w.id, 'role', 'authenticated', 'email', (select u.email from auth.users u where u.id = w.id),
      'aal', case when w.extra = 'code' then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when w.extra = 'code' then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text end
    from (select 1) one left join ah_who w on w.k = p_who $f$;
  -- $kit and the like stand for the ids
  create or replace function pg_temp.ah_fill(p text, out q text) language plpgsql as $f$
  declare w record;
  begin
    q := p;
    for w in select * from ah_who order by length(k) desc loop q := replace(q, '$' || w.k, quote_literal(w.id) || '::uuid'); end loop;
  end $f$;
  -- one call as the app makes it (or as the owner of the database): its answer, or its error and code
  create or replace function pg_temp.ah_call(p_who text, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      if p_who <> 'db' then
        perform set_config('request.jwt.claims', pg_temp.ah_claims(p_who), true);
      end if;
      p_sql := pg_temp.ah_fill(p_sql);
      if p_who = 'anon' then set local role anon; elsif p_who <> 'db' then set local role authenticated; end if;
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  -- a list of checks: how many held, and what each of the others answered
  create or replace function pg_temp.ah_list(p_part text, p_list text[], out good int, out bad text[]) language plpgsql as $f$
  declare c text[]; a jsonb; yes boolean;
  begin
    good := 0; bad := '{}';
    foreach c slice 1 in array p_list loop
      a := pg_temp.ah_call(c[2], c[3]);
      begin execute 'select coalesce((select ' || pg_temp.ah_fill(c[4]) || ' from (select $1 as j) x), false)' into yes using a;
      exception when others then yes := false; a := jsonb_build_object('asked', sqlerrm, 'got', a); end;
      if yes then good := good + 1; else bad := bad || format('%s, %s: %s', p_part, c[1], left(a::text, 260)); end if;
    end loop;
  end $f$;
  -- the gate, for someone, on a path: let through (null) or its error
  create or replace function pg_temp.ah_gate(p_who text, p_path text, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', case when p_who like '{%' or p_who = '' then p_who else pg_temp.ah_claims(p_who) end, true);
      perform set_config('request.path', p_path, true);
      if p_who = 'anon' then set local role anon; else set local role authenticated; end if;
      perform public.api_request_gate();
      o := 'null'::jsonb;
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true); perform set_config('request.path', '', true);
  end $f$;
  -- every way Ana (and Bea, for her business) reads of people, Kit among them
  create or replace function pg_temp.ah_doors(out o jsonb) language plpgsql as $f$
  declare c text[];
  begin
    o := '{}';
    foreach c slice 1 in array array[
      ['the directory', 'ana', 'public.directory_table(''zz58h'', p_limit => 200)'],
      ['search_all', 'ana', 'public.search_all(''zz58hkit'')'],
      ['search_v2, all', 'ana', 'public.search_v2(''zz58hkit'')'],
      ['search_v2, people', 'ana', 'public.search_v2(''zz58hkit'', ''people'')'],
      ['search_v2, by a detail', 'ana', 'public.search_v2(''zz58hrole'', ''people'')'],
      ['find by handle', 'ana', '(select jsonb_agg(to_jsonb(f)) from public.find_member(''@zz58hkit'') f)'],
      ['find by email', 'ana', '(select jsonb_agg(to_jsonb(f)) from public.find_member(''zz58h.kit@example.test'') f)'],
      ['find by business', 'mia', '(select jsonb_agg(to_jsonb(f) order by f.id) from public.find_member(''Zz58h Kitworks'') f)'],
      ['her contacts', 'ana', '(select jsonb_agg(x order by x ->> ''id'') from jsonb_array_elements(public.my_contacts_table(p_limit => 500) -> ''rows'') x)'],
      ['her contacts'' count', 'ana', 'public.my_contacts_table(p_limit => 500) -> ''counts'''],
      ['her contacts, by a note', 'ana', 'public.my_contacts_table(p_q => ''zz58hnote'') -> ''total'''],
      ['her contacts, by a detail', 'ana', 'public.my_contacts_table(p_q => ''zz58hrole'') -> ''total'''],
      ['his contacts', 'leo', 'public.my_contacts_table(p_limit => 500) -> ''rows'''],
      ['her contacts, old', 'ana', 'public.my_contacts_page() -> ''items'''],
      ['her contacts, old, by a note', 'ana', 'public.my_contacts_page(''zz58hnote'') -> ''total'''],
      ['her contacts, old, by a detail', 'ana', 'public.my_contacts_page(''zz58hrole'') -> ''total'''],
      ['dates', 'ana', '(select jsonb_agg(to_jsonb(d) order by d.id) from public.my_contact_dates() d)'],
      ['emails', 'ana', '(select jsonb_agg(to_jsonb(d) order by d.id) from public.contact_emails() d)'],
      ['work', 'mia', '(select jsonb_agg(to_jsonb(d)) from public.member_work($kit) d)'],
      ['pass on', 'ana', 'public.pass_on_card($kit)'],
      ['people in common', 'ana', 'public.common_connections($dan)'],
      ['introducing', 'ana', '(select jsonb_agg(to_jsonb(d)) from public.intro_stories($kit, $dan) d)'],
      ['the profile itself', 'ana', '(select jsonb_agg(to_jsonb(p)) from (select id, handle, first_name, last_name, aka, city, roles, company, linkedin from public.profiles where id = $kit) p)'],
      ['the name', 'ana', '(select jsonb_agg(to_jsonb(d)) from public.member_names(array[$kit]) d)'],
      ['a mention', 'ana', 'public.board_mention_search($brd, ''zz58hkit'')'],
      ['the board''s people', 'ana', 'public.board_members_list($brd)'],
      ['the block question', 'ana', 'public.block_question($kit)'],
      ['her network', 'ana', 'public.my_network()'],
      ['a card by its code', 'anon', 'public.public_card(''x'', $code, null)'],
      ['a card''s old code', 'anon', 'public.public_card(''x'', $token, null)'],
      ['a work card', 'anon', 'public.public_card(''x'', $wcode, null)'],
      ['the state of a card', 'ana', 'public.card_state(''x'', $code)'],
      -- what Kit did, and what others wrote: none of it changes
      ['her notes', 'ana', '(select jsonb_agg(to_jsonb(d)) from (select * from public.contact_notes where contact = $kit) d)'],
      ['her connections', 'ana', '(select jsonb_agg(to_jsonb(d) order by d.requester, d.addressee) from public.connections d)'],
      ['Kit''s post', 'ana', 'public.board_post($pst)'],
      ['Kit''s event', 'ana', '(select jsonb_agg(to_jsonb(d)) from (select id, host_id, title, starts_at from public.events where id = $ev) d)'],
      ['Kit''s event, signed out', 'anon', 'public.public_event($ev)'],
      ['Kit''s RSVP', 'ana', '(select jsonb_agg(to_jsonb(d)) from (select event_id, profile_id, status from public.rsvps where event_id = $ev and profile_id = $kit) d)'],
      ['Kit''s business', 'ana', '(select jsonb_agg(to_jsonb(d)) from (select id, name, handle from public.businesses where id = $kbiz) d)'],
      ['a business''s contacts', 'bea', '(select jsonb_agg(x - ''invitable'' order by x ->> ''id'') from jsonb_array_elements(public.business_contacts_table($bus) -> ''rows'') x)'],
      ['a business''s contacts, counts and filters', 'bea', '(select x - ''rows'' from public.business_contacts_table($bus) x)'],
      ['a business''s contacts, by a detail', 'bea', 'public.business_contacts_table($bus, ''zz58hrole'') -> ''total''']] loop
      o := o || jsonb_build_object(c[1], pg_temp.ah_call(c[2], c[3]));
    end loop;
  end $f$;
  -- every row that is Kit's, as it is stored
  create or replace function pg_temp.ah_kits(p uuid, out o jsonb) language plpgsql as $f$
  declare c text[]; a text;
  begin
    o := '{}';
    foreach c slice 1 in array array[['public.profiles', 'id'], ['public.profile_private', 'id'], ['public.connections', 'requester'], ['public.connections', 'addressee'],
      ['public.connection_requests', 'requester'], ['public.contact_notes', 'contact'], ['public.saved_contacts', 'member'], ['public.board_posts', 'author'],
      ['public.board_members', 'profile_id'], ['public.rsvps', 'profile_id'], ['public.events', 'host_id'], ['public.business_members', 'profile_id'], ['public.businesses', 'created_by'],
      ['public.business_contacts', 'member_id'], ['public.business_follows', 'profile_id'], ['public.list_members', 'profile_id'], ['public.work_emails', 'profile_id'], ['public.cards', 'profile_id'], ['public.profile_story', 'id']] loop
      execute format('select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text), ''[]'')::text from %s t where %I = $1', c[1], c[2]) into a using p;
      o := o || jsonb_build_object(c[1] || '.' || c[2], a);
    end loop;
  end $f$;
  -- someone joins through a card's link, all the way to a profile
  create or replace function pg_temp.ah_join(p_key text, p_code uuid, p_tag text, p_admin uuid, out who uuid) language plpgsql as $f$
  declare sid uuid; em text := p_key || '@example.test';
  begin
    who := gen_random_uuid();
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    insert into public.signups (first_name, last_name, email, city, consent, consent_text, src_card_code, src_tag, first_landing, utm, language)
    values ('Zz58hjoin', 'Zzmember', em, 'Lima', true, 'I agree', p_code, p_tag, '/join.html', '{}', 'en') returning id into sid;
    perform set_config('request.jwt.claims', json_build_object('sub', p_admin, 'role', 'authenticated', 'aal', 'aal2',
      'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
    perform public.admin_signup_decide(array[sid], 'approve');
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', who, 'authenticated', 'authenticated', em, now(), '{}', '{}', now(), now());
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated', 'email', em)::text, true);
    set local role authenticated;
    insert into public.profiles (id, handle, first_name, last_name, city, locale) values (who, 'zz58hj' || substr(md5(random()::text), 1, 8), 'Zz58hjoin', 'Zzmember', 'Lima', 'en');
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  -- a wire by email from an address; the pen it went to
  create or replace function pg_temp.ah_wire(p_key text, p_from text, out o jsonb) language plpgsql as $f$
  declare i uuid;
  begin
    i := public.wire_inbound_record('zz58h_' || p_key, array['wire@example.test'], p_from, 'Zz58h ' || p_key, null);
    for k in 1..50 loop
      exit when (select status from public.wire_inbound where id = i) = 'working';
      perform public.wire_inbound_due(20);
    end loop;
    o := public.wire_inbound_parsed(i, jsonb_build_object('from_address', p_from, 'from_name', 'Zz58h', 'subject', 'Zz58h ' || p_key,
      'to', '["wire@example.test"]'::jsonb, 'checks', '{"result":"pass"}'::jsonb, 'text_hash', 'zz58h_' || p_key, 'images', '[]'::jsonb,
      'parsed', jsonb_build_object('title', 'Zz58h ' || p_key, 'blocks', '[{"type":"text","runs":[{"text":"hi"}]}]'::jsonb, 'links', '[]'::jsonb)));
  end $f$;

  -- the day someone asked for their account to be deleted, moved back: on the profile, or where it is kept with none
  create or replace function pg_temp.ah_back(p_who uuid, p_ago interval, out o int) language plpgsql as $f$
  begin
    if exists (select 1 from public.profiles where id = p_who) then update public.profiles set deleting_at = now() - p_ago where id = p_who;
    elsif to_regclass('private.account_deletes_asked') is not null then execute 'update private.account_deletes_asked set asked_at = now() - $2 where member = $1' using p_who, p_ago;
    else execute 'update private.account_holds set deleting_at = now() - $2 where id = (select id from private.account_holds where member = $1 order by started_at desc limit 1)' using p_who, p_ago; end if;
    get diagnostics o = row_count;
    if o <> 1 then raise exception 'no day to move back'; end if;
  end $f$;
  -- a string of steps for someone, then: days since they asked, due or not, whether a deletion has to wait
  create or replace function pg_temp.ah_days(p_who text, p_steps text, out o text) language plpgsql as $f$
  declare s text; a jsonb; who uuid := (select id from ah_who where k = p_who);
  begin
    foreach s in array string_to_array(p_steps, ' ') loop
      if s = 'P' then a := pg_temp.ah_call('own', 'public.admin_hold_put($' || p_who || ', null, null)');
      elsif s = 'E' then a := pg_temp.ah_call('own', 'public.admin_hold_end($' || p_who || ')');
      elsif s = 'D' then a := pg_temp.ah_call(p_who, 'to_jsonb(public.set_account_deleting(true))');
      elsif s = 'K' then a := pg_temp.ah_call(p_who, 'to_jsonb(public.set_account_deleting(false))');
      else perform pg_temp.ah_back(who, substr(s, 2)::int * interval '1 day'); a := null; end if;
      if a ? 'error' then raise exception '%: %', s, a; end if;
    end loop;
    a := pg_temp.ah_call(p_who, 'public.my_hold()');
    o := coalesce(extract(epoch from now() - (a ->> 'deleting_at')::timestamptz)::bigint / 86400 || '', 'none')
      || case when exists (select 1 from public.accounts_due_for_delete() d where d = who) then ' due' else ' no' end
      || case when private.delete_waits(who) then ' waits' else ' free' end;
  end $f$;

  -- the people --------------------------------------------------------------------------------------------------
  kit := pg_temp.test_member('zz58h.kit', 'Zz58hkit', p_business => 'Zz58h Kitworks', p_work_email => true, p_searchable => true);
  ana := pg_temp.test_member('zz58h.ana', 'Zz58hana', p_searchable => true);
  dan := pg_temp.test_member('zz58h.dan', 'Zz58hdan', p_searchable => true);
  leo := pg_temp.test_member('zz58h.leo', 'Zz58hleo');
  mia := pg_temp.test_member('zz58h.mia', 'Zz58hmia');
  bea := pg_temp.test_member('zz58h.bea', 'Zz58hbea', p_business => 'Zz58h Records');
  sta := pg_temp.test_member('zz58h.sta', 'Zz58hsta');
  own := pg_temp.test_member('zz58h.own', 'Zz58hown');
  gho := pg_temp.test_member('zz58h.gho', 'Zz58hgho');
  if not exists (select 1 from public.profiles where backoffice) then   -- a database with no office account
    lst := pg_temp.test_member('zz58h.off', 'Zz58hoff');
    update public.profiles set backoffice = true where id = lst;
  end if;
  perform set_config('request.jwt.claims', '{}', true);
  insert into private.admins (user_id, kind) values (sta, 'staff'), (own, 'super');
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, utm, language) values ('Zz58hnop', 'Zzmember', 'zz58h.nop@example.test', 'Lima', true, 'I agree', '{}', 'en');
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', nop, 'authenticated', 'authenticated', 'zz58h.nop@example.test', now(), '{}', '{}', now(), now());
  update public.profiles set handle = 'zz58hkit', aka = 'Zz58haka', roles = 'Zz58hrole', city = 'Zz58hcity', company = 'Zz58hco', linkedin = 'https://www.linkedin.com/in/zz58h', pass_on = true, find_by_email = true where id = kit;
  update public.profiles set find_by_email = true where id = dan;   -- looked up by email below
  update public.profile_private set channels = '{"whatsapp": "+64 21 555 58"}', card_shows = '{"email": true, "work_email": true, "channels": true}', birth_day = 3, birth_month = 4, birthday_shown = true where id = kit;
  insert into public.profile_story (id, good_at, how_got_good, good_at_show, how_got_good_show) values (kit, 'Zz58hgood', 'Zz58hhow', true, true), (dan, 'Zz58hdangood', 'Zz58hdanhow', true, true);
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ana, kit, 'accepted', 'app', now()), (dan, kit, 'accepted', 'app', now()), (dan, ana, 'accepted', 'app', now());
  insert into public.contact_notes (owner, contact, how_met, note) values (ana, kit, 'Zz58hmet at a gig', 'Zz58hnote owes me a record');
  insert into public.saved_contacts (owner, member, source) values (leo, kit, 'card');
  select id into bus from public.businesses where created_by = bea;
  insert into public.business_contacts (business_id, member_id, how, added_by) values (bus, kit, 'list', bea);
  insert into public.business_follows (business_id, profile_id) values (bus, kit);
  insert into public.boards (slug, name, created_by) values ('zz58h-board', 'Zz58h board', bea) returning id into brd;
  insert into public.board_members (board_id, profile_id, role, joined_via) select brd, x, 'member', 'created' from unnest(array[ana, kit]) x on conflict do nothing;
  insert into public.board_posts (board_id, author, kind, title, body) values (brd, kit, 'discussion', 'Zz58h post', 'Zz58h words') returning id into pst;
  insert into public.events (host_id, title, starts_at, timezone, visibility) values (kit, 'Zz58h gig', now() + interval '5 days', 'Pacific/Auckland', 'public') returning id into ev;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, kit, 'going', 'public');
  insert into private.person_reports (send_id, reporter, about, reason, note) values (gen_random_uuid(), mia, kit, 'unsafe', 'Zz58hwords') returning id into rep;
  insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), mia, leo, 'other') returning id into rep2;
  delete from auth.users where id = gho;
  insert into ah_who values ('sta', sta, 'code'), ('own', own, 'code');
  insert into ah_who (k, id) values ('ana', ana), ('kit', kit), ('dan', dan), ('leo', leo), ('mia', mia), ('bea', bea), ('non', own), ('nop', nop), ('gho', gho),
    ('bus', bus), ('brd', brd), ('pst', pst), ('ev', ev), ('rep', rep), ('oth', rep2), ('made', '00000000-0000-4000-8000-000000000058'),
    ('kbiz', (select id from public.businesses where created_by = kit)), ('code', (select code from public.cards where profile_id = kit and kind = 'personal')),
    ('wcode', (select code from public.cards where profile_id = kit and kind = 'work')), ('token', (select card_token from public.profiles where id = kit)),
    ('acode', (select code from public.cards where profile_id = ana and kind = 'personal')), ('office', (select id from public.profiles where backoffice order by id limit 1));

  b0 := pg_temp.ah_doors(); k0 := pg_temp.ah_kits(kit);
  j := pg_temp.ah_call('own', 'public.admin_reports_page(''all'')'); w0 := j -> 'counts';
  select coalesce(max(id), 0) into i0 from private.admin_audit;

  -- 1. who can ------------------------------------------------------------------------------------------------------
  for r in select * from pg_temp.ah_list('1 who can', array[
    ['a stranger puts one on', 'anon', 'public.admin_hold_put($kit, null, null)', 'j ->> ''code'' = ''42501'''],
    ['a stranger takes one off', 'anon', 'public.admin_hold_end($kit)', 'j ->> ''code'' = ''42501'''],
    ['a stranger asks my_hold', 'anon', 'public.my_hold()', 'j ->> ''code'' = ''42501'''],
    ['a member puts one on', 'mia', 'public.admin_hold_put($kit, null, null)', 'j ->> ''error'' = ''admins only'''],
    ['a member takes one off', 'mia', 'public.admin_hold_end($kit)', 'j ->> ''error'' = ''admins only'''],
    ['a staff admin puts one on', 'sta', 'public.admin_hold_put($kit, null, null)', 'j ->> ''error'' = ''admins only'''],
    ['a staff admin takes one off', 'sta', 'public.admin_hold_end($kit)', 'j ->> ''error'' = ''admins only'''],
    ['the app owner without the code', 'non', 'public.admin_hold_put($kit, null, null)', 'j ->> ''error'' = ''admins only'''],
    ['a member reads the table', 'mia', '(select count(*) from private.account_holds)', 'j ->> ''code'' = ''42501'''],
    ['nobody, null', 'own', 'public.admin_hold_put(null, null, null)', 'j ->> ''error'' = ''no such member'' and j ->> ''code'' = ''P0002'''],
    ['somebody made up', 'own', 'public.admin_hold_put($made, null, null)', 'j ->> ''error'' = ''no such member'''],
    ['somebody made up, taken off', 'own', 'public.admin_hold_end($made)', 'j ->> ''error'' = ''no such member'''],
    ['a former member', 'own', 'public.admin_hold_put($gho, null, null)', 'j ->> ''error'' = ''no such member'''],
    ['the app owner''s own account', 'own', 'public.admin_hold_put($own, null, null)', 'j ->> ''error'' = ''not this account'' and j ->> ''code'' = ''22023'''],
    ['the office account', 'own', 'public.admin_hold_put($office, null, null)', 'j ->> ''error'' = ''not this account'''],
    ['a message too long', 'own', 'public.admin_hold_put($kit, null, repeat(''x'', 2001))', 'j ->> ''error'' = ''message too long'''],
    ['a report about someone else', 'own', 'public.admin_hold_put($kit, $oth, null)', 'j ->> ''error'' = ''no such report'' and j ->> ''code'' = ''P0002'''],
    ['a report made up', 'own', 'public.admin_hold_put($kit, $made, null)', 'j ->> ''error'' = ''no such report'''],
    ['none of that made a hold', 'db', '(select count(*) from private.account_holds where member in ($kit, $own, $office, $gho))', 'j = ''0'''],
    ['taking it off someone not on hold', 'own', 'public.admin_hold_end($leo)', 'j = ''{"state": "off_hold"}'''],
    ['my_hold, not on hold', 'kit', 'public.my_hold()', 'j - ''until'' - ''kept_months'' = ''{"on_hold": false, "deleting_at": null}''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- Kit is put on hold ----------------------------------------------------------------------------------------------
  for r in select * from pg_temp.ah_list('on hold', array[
    ['put on', 'own', 'public.admin_hold_put($kit, $rep, E''  Zz58hmessage why \n'')', 'j = ''{"state": "on_hold"}'''],
    ['the row', 'db', '(select to_jsonb(h) from private.account_holds h where h.member = $kit)',
      'j ->> ''message'' = ''Zz58hmessage why'' and (j ->> ''report'')::uuid = $rep and (j ->> ''started_by'')::uuid = $own and j ->> ''email'' = ''zz58h.kit@example.test'' and j ->> ''ended_at'' is null'],
    ['put on again', 'own', 'public.admin_hold_put($kit, null, ''Zz58hother'')', 'j ->> ''state'' = ''on_hold'''],
    ['still the first', 'db', '(select jsonb_agg(h.message) from private.account_holds h where h.member = $kit)', 'j = ''["Zz58hmessage why"]'''],
    ['my_hold', 'kit', 'public.my_hold()', 'j - ''until'' - ''kept_months'' = ''{"on_hold": true, "deleting_at": null}'''],
    ['another member''s my_hold', 'ana', 'public.my_hold()', 'j - ''until'' - ''kept_months'' = ''{"on_hold": false, "deleting_at": null}'''],
    ['someone with no profile', 'own', 'public.admin_hold_put($nop, null, null)', 'j = ''{"state": "on_hold"}'''],
    ['their my_hold', 'nop', 'public.my_hold()', 'j - ''until'' - ''kept_months'' = ''{"on_hold": true, "deleting_at": null}''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- 2. what everyone else reads -------------------------------------------------------------------------------------
  b1 := pg_temp.ah_doors(); k1 := pg_temp.ah_kits(kit);
  select string_agg(x.key, ', ' order by x.key) into k from jsonb_each(b0) x where x.value ? 'error' or x.value = 'null';
  if k is null then ok := ok + 1; else problems := problems || ('before the hold, nothing to see at: ' || k); end if;
  for r in select * from (values
      ('the directory', '(j ->> ''total'')::int = (b ->> ''total'')::int - 1 and position($kit::text in j::text) = 0 and not (j::text ~ ''Zz58hcity|Zz58hrole'')'),
      ('search_all', 'position($kit::text in j::text) = 0'),
      ('search_v2, all', 'position($kit::text in j::text) = 0 and (j #>> ''{counts,people}'')::int = 0'),
      ('search_v2, people', '(j ->> ''total'')::int = 0 and position(''Zz58hcity'' in j::text) = 0'),
      ('search_v2, by a detail', '(j ->> ''total'')::int = 0'),
      ('find by handle', 'j = ''null'''),
      ('find by email', 'j = ''null'''),
      ('find by business', 'j = ''null'''),
      ('her contacts', '(select jsonb_array_length(j) = jsonb_array_length(b) and x ->> ''kind'' = ''connected'' and x ->> ''name'' = ''Zz58hkit Zzmember'' and x ->> ''how_met'' = ''Zz58hmet at a gig''
          and (x ->> ''email_hidden'')::boolean and x -> ''added'' = y -> ''added'' and x -> ''lists'' = y -> ''lists'' and x -> ''met'' = y -> ''met''
          and num_nulls(x ->> ''email'', x ->> ''phone'', x ->> ''handle'', x ->> ''aka'', x ->> ''roles'', x ->> ''city'', x ->> ''business'', x ->> ''business_handle'') = 8
          and num_nulls(y ->> ''email'', y ->> ''phone'', y ->> ''handle'', y ->> ''aka'', y ->> ''roles'', y ->> ''city'', y ->> ''business'') = 0
          from jsonb_array_elements(j) x, jsonb_array_elements(b) y where x ->> ''id'' = $kit::text and y ->> ''id'' = $kit::text)'),
      ('her contacts, by a detail', 'j = ''0'''),
      ('his contacts', 'j #>> ''{0,name}'' = ''Zz58hkit Zzmember'' and num_nulls(j #>> ''{0,email}'', j #>> ''{0,handle}'', j #>> ''{0,city}'', j #>> ''{0,roles}'') = 4 and (j #>> ''{0,email_hidden}'')::boolean and jsonb_array_length(j) = 1'),
      ('her contacts, old', '(select x ->> ''name'' = ''Zz58hkit Zzmember'' and num_nulls(x ->> ''handle'', x ->> ''aka'', x ->> ''roles'', x ->> ''city'', x ->> ''company'') = 5 from jsonb_array_elements(j) x where x ->> ''id'' = $kit::text)'),
      ('her contacts, old, by a detail', 'j = ''0'''),
      ('dates', '(select jsonb_array_length(j) = jsonb_array_length(b) and x ->> ''first_name'' = ''Zz58hkit'' and x ->> ''connected_on'' is not null and num_nulls(x ->> ''birth_day'', x ->> ''birth_month'', x ->> ''handle'', x ->> ''aka'') = 4 from jsonb_array_elements(j) x where x ->> ''id'' = $kit::text)'),
      ('emails', 'position($kit::text in j::text) = 0 and position($dan::text in j::text) > 0'),
      ('work', 'j = ''null'''),
      ('pass on', 'j = ''null'''),
      ('people in common', 'j = ''{"count": 0, "people": []}'' and (b ->> ''count'')::int = 1'),
      ('introducing', 'j = ''null'''),
      ('the profile itself', 'j = ''null'''),
      ('a mention', 'j -> ''people'' = ''[]'''),
      ('the board''s people', 'position(''zz58hkit'' in j::text) = 0 and position(''Zz58hkit'' in j::text) > 0 and not (j::text ~ ''Zz58h(role|city|co)'')'),
      ('Kit''s post', 'position(''Zz58h words'' in j::text) > 0 and position(''Zz58hkit'' in j::text) > 0 and not (j::text ~ ''zz58hkit|Zz58h(role|city|co|aka)'')'),
      ('the block question', 'not (j::text ~ ''Kitworks'') and b::text ~ ''Kitworks'''),
      ('her network', 'position(''Zz58hkit'' in j::text) > 0 and not (j::text ~ ''zz58hkit|Zz58h(role|city|co|aka)'')'),
      ('a card by its code', 'j = ''null'''),
      ('a card''s old code', 'j = ''null'''),
      ('a work card', 'j = ''null'''),
      ('the state of a card', 'j = ''{"state": "no_card"}''')) d(door, want) loop
    begin
      if b1 -> r.door is not distinct from b0 -> r.door then problems := problems || ('during the hold, ' || r.door || ' is as it was');
      else
        execute 'select coalesce((select ' || pg_temp.ah_fill(r.want) || ' from (select $1 as j, $2 as b) x), false)' into strict st using b1 -> r.door, b0 -> r.door;
        if st::boolean then ok := ok + 1; else problems := problems || format('during the hold, %s: %s', r.door, left((b1 -> r.door)::text, 300)); end if;
      end if;
    exception when others then problems := problems || format('during the hold, %s: %s', r.door, sqlerrm); end;
    b1 := b1 - r.door;
  end loop;
  -- every other door, what Kit did and what others wrote included, is as it was
  select string_agg(x.key || ': ' || left(x.value::text, 160), '; ' order by x.key) into k from jsonb_each(b1) x where x.value is distinct from b0 -> x.key;
  if k is null and (select count(*) from jsonb_object_keys(b1)) >= 13 then ok := ok + 1; else problems := problems || ('changed by the hold and shouldn''t be: ' || coalesce(k, 'too few doors left')); end if;
  -- 3. what is Kit's
  select string_agg(x.key, ', ') into k from jsonb_each(k1) x where x.value is distinct from k0 -> x.key;
  if k is null then ok := ok + 1; else problems := problems || ('the hold changed Kit''s own rows: ' || k); end if;

  -- 4. the card, joining, lists and wires ------------------------------------------------------------------------------
  for r in select * from pg_temp.ah_list('4 the card', array[
    ['open_card, signed out', 'anon', 'public.open_card(''zz58hkit'', $code)', 'j ->> ''code'' = ''FS002'''],
    ['open_card, a member', 'ana', 'public.open_card(''zz58hkit'', $code)', 'j ->> ''code'' = ''FS002'''],
    ['open_card, a work card', 'anon', 'public.open_card(''x'', $wcode)', 'j ->> ''code'' = ''FS002'''],
    ['open_card, an old code', 'anon', 'public.open_card(''x'', $token)', 'j ->> ''code'' = ''FS002'''],
    ['open_card, a made-up code', 'anon', 'public.open_card(''zz58hkit'', $made)', 'j = ''null'''],
    ['open_card, somebody else''s', 'anon', 'public.open_card(''x'', $acode)', 'j ->> ''first_name'' = ''Zz58hana'' or position(''Zz58hana'' in j::text) > 0'],
    ['ask_by_card', 'mia', 'public.ask_by_card(''x'', $code)', 'j = ''{"state": "no_card"}'''],
    ['connect_by_card', 'mia', 'public.connect_by_card(''x'', $code)', 'j ->> ''error'' = ''card not found'''],
    ['neither asked', 'db', '(select count(*) from public.connections where requester = $mia and addressee = $kit)', 'j = ''0''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  -- joining through Kit's card: nobody is connected, who brought them in is recorded; through Ana's, both
  begin
    st := pg_temp.ah_join('zz58h.jo', (select w.id from ah_who w where w.k = 'code'), null, own)::text;
    if not exists (select 1 from public.connections c where st::uuid in (c.requester, c.addressee))
       and exists (select 1 from public.signups s where s.email = 'zz58h.jo@example.test' and s.brought_by = kit and s.came_via is not null)
       and exists (select 1 from public.signup_doors d join public.signups s on s.id = d.signup_id where s.email = 'zz58h.jo@example.test' and d.credited_profile = kit and d.card_id is not null)
    then ok := ok + 1; else problems := problems || format('joining through the card: %s; %s', (select to_jsonb(s) -> 'brought_by' from public.signups s where s.email = 'zz58h.jo@example.test'), (select jsonb_agg(to_jsonb(c)) from public.connections c where st::uuid in (c.requester, c.addressee))); end if;
  exception when others then reset role; problems := problems || ('joining through the card: ' || sqlerrm); end;
  -- a list: someone on hold isn't put on one, and stays on one they are on
  begin
    insert into public.lists (owner, name, created_by) values (leo, 'Zz58h list', leo) returning id into lst;
    insert into ah_who values ('lst', lst);
    j := pg_temp.ah_call('leo', 'public.list_add($lst, array[$kit])');
    if j = '0' then ok := ok + 1; else problems := problems || ('put on a list: ' || j::text); end if;
  exception when others then problems := problems || ('a list: ' || sqlerrm); end;
  -- a wire by email, from an address that is let straight through
  begin
    insert into public.wire_senders (address, domain, status, profile_id, brought_in_via) values ('zz58h.kit@example.test', 'example.test', 'remembered', kit, 'sent'), ('zz58h.kit@work.example.test', 'work.example.test', 'remembered', null, 'sent'),
      ('zz58h.own2@example.test', 'example.test', 'remembered', kit, 'sent'), ('zz58h.dan@example.test', 'example.test', 'remembered', dan, 'sent');
    w1 := jsonb_build_array(pg_temp.ah_wire('kit1', 'zz58h.kit@example.test') -> 'pen', pg_temp.ah_wire('kit2', 'zz58h.kit@work.example.test') -> 'pen',
      pg_temp.ah_wire('kit3', 'zz58h.own2@example.test') -> 'pen', pg_temp.ah_wire('dan', 'zz58h.dan@example.test') -> 'pen');
    if w1 = '["unknown", "unknown", "unknown", null]' then ok := ok + 1; else problems := problems || ('wires from Kit''s sign-in address, work address and sender, and from Dan''s, went to: ' || w1::text); end if;
    if (select count(*) from public.wire_inbound where resend_id like 'zz58h\_kit%' and pen_state = 'waiting') = 3 then ok := ok + 1; else problems := problems || 'a wire from someone on hold isn''t waiting'::text; end if;
  exception when others then problems := problems || ('wires: ' || sqlerrm); end;

  -- 4b. member_unavailable: the box on Kit's profile, for whom it is and nobody else
  for r in select * from pg_temp.ah_list('4b the box', array[
    ['no tie, by id', 'mia', 'public.member_unavailable($kit, null)', 'j = ''true'''],
    ['no tie, by handle', 'mia', 'public.member_unavailable(null, ''zz58hkit'')', 'j = ''true'''],
    ['by handle, as typed', 'mia', 'public.member_unavailable(null, '' @Zz58hKIT '')', 'j = ''true'''],
    ['a business with Kit in its contacts is no tie', 'bea', 'public.member_unavailable($kit, null)', 'j = ''true'''],
    ['a stranger', 'anon', 'public.member_unavailable($kit, null)', 'j ->> ''code'' = ''42501'''],
    ['both given', 'mia', 'public.member_unavailable($kit, ''zz58hkit'')', 'j = ''false'''],
    ['neither given', 'mia', 'public.member_unavailable(null, null)', 'j = ''false'''],
    ['connected, by id', 'ana', 'public.member_unavailable($kit, null)', 'j = ''false'''],
    ['connected, by handle', 'ana', 'public.member_unavailable(null, ''zz58hkit'')', 'j = ''false'''],
    ['saved, by id', 'leo', 'public.member_unavailable($kit, null)', 'j = ''false'''],
    ['saved, by handle', 'leo', 'public.member_unavailable(null, ''zz58hkit'')', 'j = ''false'''],
    ['Kit', 'kit', 'jsonb_build_array(public.member_unavailable($kit, null), public.member_unavailable(null, ''zz58hkit''))', 'j = ''[false, false]'''],
    ['nobody there', 'mia', 'jsonb_build_array(public.member_unavailable($made, null), public.member_unavailable(null, ''zz58hnobody''), public.member_unavailable(null, ''''), public.member_unavailable(null, ''@''), public.member_unavailable(null, ''%''))', 'j = ''[false, false, false, false, false]'''],
    ['a former member', 'mia', 'public.member_unavailable($gho, null)', 'j = ''false'''],
    ['on hold with no profile', 'mia', 'public.member_unavailable($nop, null)', 'j = ''false'''],
    ['asked by someone with no profile', 'nop', 'public.member_unavailable($kit, null)', 'j = ''false'''],
    ['asked by a former member', 'gho', 'public.member_unavailable($kit, null)', 'j = ''false'''],
    ['not on hold', 'mia', '(select jsonb_build_array(public.member_unavailable($dan, null), public.member_unavailable(null, (select f.handle from public.find_member(''zz58h.dan@example.test'') f))))', 'j = ''[false, false]''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  -- what changes it: each tried and undone
  for r in select * from (values
      ('Kit blocks Mia', 'insert into private.person_blocks (blocker, blocked) values ($kit, $mia)', '[false, false]'),
      ('Mia blocks Kit', 'insert into private.person_blocks (blocker, blocked) values ($mia, $kit)', '[false, false]'),
      ('blocks that ended', 'insert into private.person_blocks (blocker, blocked, ended_at) values ($mia, $kit, now()), ($kit, $mia, now())', '[true, true]'),
      ('Mia saved Kit', 'insert into public.saved_contacts (owner, member, source) values ($mia, $kit, ''card'')', '[false, false]'),
      ('Mia saved Kit once', 'insert into public.saved_contacts (owner, member, source, removed_at) values ($mia, $kit, ''card'', now())', '[true, true]'),
      ('a request waits', 'insert into public.connections (requester, addressee, status, source) values ($mia, $kit, ''pending'', ''app'')', '[true, true]'),
      ('Kit is leaving', 'update public.profiles set deleting_at = now() where id = $kit', '[false, false]'),
      ('the hold is off', 'update private.account_holds set ended_at = now() where member = $kit', '[false, false]')) v(label, change, want) loop
    begin
      execute pg_temp.ah_fill(r.change);
      j := pg_temp.ah_call('mia', 'jsonb_build_array(public.member_unavailable($kit, null), public.member_unavailable(null, ''zz58hkit''))');
      raise exception using errcode = 'P0099', message = j::text;
    exception when sqlstate 'P0099' then
      if sqlerrm::jsonb = r.want::jsonb then ok := ok + 1; else problems := problems || format('4b the box, %s: %s', r.label, sqlerrm); end if;
    when others then problems := problems || format('4b the box, %s: %s', r.label, sqlerrm); end;
  end loop;
  -- by handle it says yes exactly where find_member finds that handle off hold; by id it says yes either way
  for r in select * from (values ('anyone', true, true), ('anyone', false, true), ('exact', true, true), ('exact', false, false), ('nobody', true, false)) v(lvl, tick, found_) loop
    begin
      update public.profiles set find_level = r.lvl, find_by_handle = r.tick where id = kit;
      j := pg_temp.ah_call('mia', 'jsonb_build_array(public.member_unavailable($kit, null), public.member_unavailable(null, ''zz58hkit''), exists (select 1 from public.find_member(''@zz58hkit'')))');
      update private.account_holds set ended_at = now() where member = kit;
      j2_ := pg_temp.ah_call('mia', 'to_jsonb(exists (select 1 from public.find_member(''@zz58hkit'')))');
      raise exception using errcode = 'P0099', message = jsonb_build_array(j, j2_)::text;
    exception when sqlstate 'P0099' then
      if sqlerrm::jsonb = jsonb_build_array(jsonb_build_array(true, r.found_, false), r.found_) then ok := ok + 1; else problems := problems || format('4b the box, find me %s, handle %s: %s', r.lvl, r.tick, sqlerrm); end if;
    when others then problems := problems || format('4b the box, find me %s, handle %s: %s', r.lvl, r.tick, sqlerrm); end;
  end loop;

  -- 5. the gate ---------------------------------------------------------------------------------------------------------
  st := '{"error": "account on hold", "code": "FS001"}';
  for r in select * from (values
      ('kit', '/profiles', true), ('kit', '/rpc/my_contacts_table', true), ('kit', '/rpc/connect_request', true), ('kit', '/rpc/find_member', true), ('kit', '/', true),
      ('kit', '', true), ('kit', null, true), ('kit', '/rpc/', true), ('kit', '/rpc/nothing_called_this', true),
      -- the whole path, not how it ends
      ('kit', '/profiles/rpc/my_hold', true), ('kit', '/rpc/my_hold/x', true), ('kit', 'rpc/my_hold', true), ('kit', '/rpc/x_my_hold', true), ('kit', '/rpc/my_hold ', true), ('kit', E'/rpc/my_hold\n', true), ('kit', '/rpc/MY_HOLD', true), ('kit', '/my_hold', true),
      ('kit', '/rpc/my_hold', false), ('kit', '/rpc/set_account_deleting', false), ('kit', '/rpc/my_delete_check', false), ('kit', '/rpc/am_i_approved', false),
      ('nop', '/rpc/my_hold', false), ('nop', '/profiles', true),
      ('ana', '/profiles', false), ('ana', '/rpc/my_contacts_table', false), ('ana', null, false), ('anon', '/rpc/open_card', false), ('anon', '/events', false)) g(who, path, shut) loop
    j := pg_temp.ah_gate(r.who, r.path);
    if j = (case when r.shut then st else 'null' end)::jsonb then ok := ok + 1; else problems := problems || format('the gate, %s at %s: %s', r.who, coalesce(r.path, 'no path'), j); end if;
  end loop;
  -- whatever a signed-out visitor may run, by that rule: every one of them, and nothing else but the four
  k := null; m := 0;
  for r in select p.proname, bool_and(has_function_privilege('anon', p.oid, 'execute')) as open_ from pg_proc p where p.pronamespace = 'public'::regnamespace group by p.proname loop
    j := pg_temp.ah_gate('kit', '/rpc/' || r.proname);
    if r.open_ then m := m + 1; end if;
    if (j = 'null') <> (r.open_ or r.proname in ('my_hold', 'set_account_deleting', 'my_delete_check', 'am_i_approved')) then k := concat_ws(', ', k, r.proname); end if;
  end loop;
  if k is null and m > 10 then ok := ok + 1; else problems := problems || format('the gate lets the wrong calls through (%s open ones): %s', m, k); end if;
  -- a former member, with the words the app knows, and odd claims
  if pg_temp.ah_gate('gho', '/rpc/my_hold') = '{"error": "this account was deleted", "code": "42501"}' then ok := ok + 1; else problems := problems || ('the gate, a former member: ' || pg_temp.ah_gate('gho', '/rpc/my_hold')::text); end if;
  if pg_temp.ah_gate('{"sub":"not an id"}', '/profiles') = 'null' and pg_temp.ah_gate('{}', '/profiles') = 'null' and pg_temp.ah_gate('', '/profiles') = 'null' then ok := ok + 1; else problems := problems || 'the gate: odd claims are refused'::text; end if;
  -- a fault inside the look-up: a former member is still refused, everybody else goes through; a fault in reading the
  -- path refuses, for someone on hold only
  begin
    create or replace function private.on_hold(p_uid uuid) returns boolean language plpgsql stable security definer set search_path = '' as $f$ begin raise exception 'zz58h broken'; end $f$;
    w2 := jsonb_build_array(pg_temp.ah_gate('gho', '/profiles') -> 'code', pg_temp.ah_gate('kit', '/profiles'), pg_temp.ah_gate('ana', '/profiles'));
    raise exception using errcode = 'P0099', message = w2::text;
  exception when sqlstate 'P0099' then
    if sqlerrm::jsonb = '["42501", null, null]' then ok := ok + 1; else problems := problems || ('the gate with a broken look-up: ' || sqlerrm); end if;
  when others then problems := problems || ('the gate with a broken look-up: ' || sqlerrm); end;
  begin
    create or replace function private.hold_lets_through(p_path text) returns boolean language plpgsql stable security definer set search_path = '' as $f$ begin raise exception 'zz58h broken'; end $f$;
    w2 := jsonb_build_array(pg_temp.ah_gate('gho', '/profiles') -> 'code', pg_temp.ah_gate('kit', '/rpc/my_hold') -> 'code', pg_temp.ah_gate('ana', '/profiles'));
    raise exception using errcode = 'P0099', message = w2::text;
  exception when sqlstate 'P0099' then
    if sqlerrm::jsonb = '["42501", "FS001", null]' then ok := ok + 1; else problems := problems || ('the gate when the path can''t be judged: ' || sqlerrm); end if;
  when others then problems := problems || ('the gate when the path can''t be judged: ' || sqlerrm); end;

  -- 6. what Kit can still do ----------------------------------------------------------------------------------------------
  for r in select * from pg_temp.ah_list('6 on hold', array[
    ['a picture in their own folder', 'kit', 'private.can_write_media(''u/'' || $kit || ''/a.webp'')', 'j = ''false'''],
    ['a picture for their business', 'kit', 'private.can_write_media(''b/'' || $kbiz || ''/a.webp'')', 'j = ''false'''],
    ['somebody else''s picture', 'ana', 'private.can_write_media(''u/'' || $ana || ''/a.webp'')', 'j = ''true'''],
    ['a staff admin, before', 'sta', 'jsonb_build_array(private.is_admin(), private.may_remove_photos())', 'j = ''[true, true]'''],
    ['a staff admin put on hold', 'own', 'public.admin_hold_put($sta, null, null)', 'j ->> ''state'' = ''on_hold'''],
    ['is an admin no more', 'sta', 'jsonb_build_array(private.is_admin(), private.may_remove_photos(), public.am_i_admin())', 'j = ''[false, false, false]'''],
    ['taken off', 'own', 'public.admin_hold_end($sta)', 'j ->> ''state'' = ''off_hold'''],
    ['and is again', 'sta', 'jsonb_build_array(private.is_admin(), private.may_remove_photos())', 'j = ''[true, true]'''],
    -- messages: every kind there is, by both ways, stops at the hold, but for signing in and what is about the account itself
    ['messages', 'db', '(select jsonb_object_agg(q.k, q.v) from (select m.class in (''sign_in'', ''account'') as k, jsonb_agg(distinct private.send_verdict($kit, null, ''person'', $ana, m.kind, c)) as v
       from private.message_kinds m, unnest(array[''app'', ''email'']) c group by 1) q)', 'j = ''{"true": ["ok"], "false": ["on_hold"]}'''],
    ['messages, by address', 'db', 'to_jsonb(private.send_verdict(null, ''zz58h.kit@example.test'', ''business'', $bus, ''invites'', ''email''))', 'j = ''"on_hold"'''],
    ['messages to somebody else', 'db', 'to_jsonb(private.send_verdict($ana, null, ''person'', $dan, ''board_reply'', ''app''))', 'j = ''"ok"'' or j ->> ''error'' like ''%no kind%'''],
    ['a team invite', 'bea', 'public.team_invite($bus, $kit, null)', 'j = ''{"status": "unavailable"}''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;

  -- 7. the reports and the log ------------------------------------------------------------------------------------------------
  for r in select * from pg_temp.ah_list('7 reports', array[
    ['on hold only', 'own', 'public.admin_reports_page(''hold'')', '(select bool_and((x ->> ''on_hold'')::boolean) and bool_or(x ->> ''id'' = $rep::text) and not bool_or(x ->> ''id'' = $oth::text) from jsonb_array_elements(j -> ''rows'') x)
       and j -> ''total'' = j #> ''{counts,hold}'''],
    ['all', 'own', 'public.admin_reports_page(''all'')', '(select bool_and((x ->> ''on_hold'')::boolean = (x ->> ''id'' = $rep::text)) from jsonb_array_elements(j -> ''rows'') x where x ->> ''id'' in ($rep::text, $oth::text))'],
    ['a status there isn''t', 'own', 'public.admin_reports_page(''held'')', 'j ->> ''error'' = ''bad status'''],
    ['one opened', 'own', 'public.admin_report_open($rep)', '(j ->> ''hold_since'')::timestamptz = (select h.started_at from private.account_holds h where h.member = $kit and h.ended_at is null) and j ? ''deleting_at'' and j -> ''deleting_at'' = ''null'''],
    ['one about somebody else', 'own', 'public.admin_report_open($oth)', 'j ? ''hold_since'' and j -> ''hold_since'' = ''null'' and j ? ''deleting_at'' and j -> ''deleting_at'' = ''null''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  begin
    j := pg_temp.ah_call('own', 'public.admin_reports_page(''all'')') -> 'counts';
    if (j ->> 'hold')::int = coalesce((w0 ->> 'hold')::int, 0) + 1 and j - 'hold' = w0 - 'hold' then ok := ok + 1; else problems := problems || format('the counts: %s, before %s', j, w0); end if;
    select jsonb_agg(jsonb_build_object('a', a.action, 'm', a.thing_id, 'f', a.args) order by a.id) into j from private.admin_audit a where a.id > i0 and a.action like 'admin_hold%';
    select count(*) into n from private.admin_audit a where a.id > i0 and a.action like 'admin_hold%' and a.actor = own and a.page = 'reports' and a.thing = 'member' and a.did = 'changed' and a.thing_id is not null;
    if n = 6 and jsonb_array_length(j) = 6 and j -> 1 = jsonb_build_object('a', 'admin_hold_put', 'm', kit, 'f', jsonb_build_object('report', rep, 'already', false))
       and j #> '{2,f,already}' = 'true' and j::text !~* 'message|other|example' then ok := ok + 1; else problems := problems || format('the log: %s lines, %s', n, left(j::text, 700)); end if;
  exception when others then problems := problems || ('the counts and the log: ' || sqlerrm); end;

  -- 9. the live link check, with Kit on hold ------------------------------------------------------------------------------------
  begin
    delete from private.health_runs where id = 1;
    j := public.link_health();
    if (j ->> 'ok')::boolean then ok := ok + 1; else problems := problems || ('link_health with someone on hold: ' || (j -> 'problems')::text); end if;
    if position('on_hold' in pg_get_functiondef('private.resolve_card(uuid,uuid)'::regprocedure)) = 0 then raise exception 'resolve_card doesn''t ask'; end if;
    begin   -- and it sees a card that opens when it shouldn't
      create or replace function private.resolve_card(p_token uuid, p_face uuid) returns public.cards language sql stable security definer set search_path = '' as $f$ select private.card_by_link(p_token, p_face) $f$;
      delete from private.health_runs where id = 1;
      j := public.link_health();
      raise exception using errcode = 'P0099', message = (j -> 'problems')::text;
    exception when sqlstate 'P0099' then
      if sqlerrm::jsonb ?& array['the card of someone on hold opens', 'a hold left a card open'] then ok := ok + 1; else problems := problems || ('link_health and an open card: ' || sqlerrm); end if;
    end;
    delete from private.health_runs where id = 1;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;

  -- off again: everything as it was ----------------------------------------------------------------------------------------------
  for r in select * from pg_temp.ah_list('off hold', array[
    ['taken off', 'own', 'public.admin_hold_end($kit)', 'j = ''{"state": "off_hold"}'''],
    ['taken off again', 'own', 'public.admin_hold_end($kit)', 'j = ''{"state": "off_hold"}'''],
    ['the row stays, with who and when', 'db', '(select to_jsonb(h) from private.account_holds h where h.member = $kit)', 'j ->> ''ended_at'' is not null and (j ->> ''ended_by'')::uuid = $own and j ->> ''message'' is not null'],
    ['my_hold', 'kit', 'public.my_hold()', 'j - ''until'' - ''kept_months'' = ''{"on_hold": false, "deleting_at": null}'''],
    ['the report', 'own', 'public.admin_report_open($rep)', 'j -> ''hold_since'' = ''null''']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  b2 := pg_temp.ah_doors(); k2 := pg_temp.ah_kits(kit);
  select string_agg(x.key || ': ' || left(x.value::text, 200), '; ' order by x.key) into k from jsonb_each(b2) x where x.value is distinct from b0 -> x.key;
  if k is null and to_regclass('private.account_holds') is not null then ok := ok + 1; else problems := problems || ('not as before once the hold is off: ' || coalesce(k, 'there is no hold')); end if;
  select string_agg(x.key, ', ') into k from jsonb_each(k2) x where x.value is distinct from k0 -> x.key;
  if k is null then ok := ok + 1; else problems := problems || ('Kit''s own rows after the hold: ' || k); end if;
  if pg_temp.ah_gate('kit', '/profiles') = 'null' and position('Zz58hkit' in pg_temp.ah_call('anon', 'public.open_card(''x'', $code)')::text) > 0 then ok := ok + 1; else problems := problems || 'after the hold: the gate or the card is still shut'::text; end if;

  -- 8b. the day asked for, when a hold ends or starts again: with a profile (kit) and without one (nop) -----------------------------
  -- P put on hold, E taken off, D asked to be deleted, K kept after all, B<n> the day asked for set n days back.
  -- Then: how many days ago my_hold says it was, whether the nightly job has them, and whether a deletion has to wait
  foreach c2 slice 1 in array array[
    ['P D B25', '25', 'no', 'waits'],              ['P D B25 D', '25', 'no', 'waits'],          ['P D B35', '35', 'due', 'free'],
    ['P D B25 E', '25', 'no', 'free'],             ['P D B35 E', '35', 'due', 'free'],          ['P D B25 E D', '0', 'no', 'free'],
    ['P D B25 E P', '25', 'no', 'waits'],          ['P D B25 E P D', '25', 'no', 'waits'],      ['P D B25 E P B35', '35', 'due', 'free'],
    ['P D B35 E P', '35', 'due', 'free'],          ['P D B25 E P E', '25', 'no', 'free'],       ['P D B25 E P E P', '25', 'no', 'waits'],
    ['P D B25 K', 'none', 'no', 'waits'],          ['P D B25 K D', '0', 'no', 'waits'],         ['P D B25 E K', 'none', 'no', 'free'],
    ['P D B25 E K P', 'none', 'no', 'waits'],      ['P D B25 E P K', 'none', 'no', 'waits'],    ['P D B25 E P K E', 'none', 'no', 'free'],
    ['P D B25 E K D', '0', 'no', 'free'],          ['P D B25 K E P D', '0', 'no', 'waits'],     ['P E D B10 P', '10', 'no', 'waits'],
    ['P E D B10 P D E P', '10', 'no', 'waits'],    ['P E P', 'none', 'no', 'waits']] loop
    foreach k in array array['kit', 'nop'] loop
      begin
        g := pg_temp.ah_days(k, c2[1]);
        raise exception using errcode = 'P0099', message = g;
      exception when sqlstate 'P0099' then
        if sqlerrm = c2[2] || ' ' || c2[3] || ' ' || c2[4] then ok := ok + 1; else problems := problems || format('8b %s, %s: %s, expected %s %s %s', k, c2[1], sqlerrm, c2[2], c2[3], c2[4]); end if;
      when others then problems := problems || format('8b %s, %s: %s', k, c2[1], sqlerrm); end;
    end loop;
  end loop;
  begin   -- lifted, no profile: an ordinary deletion, at once or by the nightly job, and the sign-up and the day go with it
    g := pg_temp.ah_days('nop', 'P D B25 E');
    delete from auth.users where id = nop;
    raise exception using errcode = 'P0099', message = (not exists (select 1 from private.account_holds where member = nop)
      and not exists (select 1 from public.signups where email = 'zz58h.nop@example.test' or first_name = 'Zz58hnop')
      and not exists (select 1 from private.account_deletes_asked where member = nop))::text;
  exception when sqlstate 'P0099' then
    if sqlerrm = 'true' then ok := ok + 1; else problems := problems || '8b lifted, no profile: something is left after the deletion'::text; end if;
  when others then problems := problems || ('8b lifted, no profile, deleted: ' || sqlerrm); end;
  begin   -- lifted, then a profile made: the same day, on the profile, and the rest as for anyone with one
    g := pg_temp.ah_days('nop', 'P D B25 E');
    update public.signups set approved = true where email = 'zz58h.nop@example.test';
    perform set_config('request.jwt.claims', pg_temp.ah_claims('nop'), true); set local role authenticated;
    insert into public.profiles (id, handle, first_name, last_name, city, locale) values (nop, 'zz58hnop', 'Zz58hnop', 'Zzmember', 'Lima', 'en');
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (select deleting_at from public.profiles where id = nop) = now() - interval '25 days' then ok := ok + 1; else problems := problems || '8b a profile made after the hold: the day isn''t on it'::text; end if;
    foreach c2 slice 1 in array array[['', '25 no free'], ['P', '25 no waits'], ['D', '25 no waits'], ['E', '25 no free'], ['B35', '35 due free'], ['K', 'none no free'], ['P', 'none no waits']] loop
      g := pg_temp.ah_days('nop', c2[1]);
      if g = c2[2] then ok := ok + 1; else problems := problems || format('8b a profile made after the hold, %s: %s, expected %s', c2[1], g, c2[2]); end if;
    end loop;
    if to_regclass('private.account_deletes_asked') is not null then
      execute 'select count(*) from private.account_deletes_asked where member = $1' into n using nop;
      if n = 0 then ok := ok + 1; else problems := problems || '8b a profile made after the hold: the day is kept twice'::text; end if;
    else problems := problems || '8b there is no account_deletes_asked'::text; end if;
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null;
  when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('8b a profile made after the hold: ' || sqlerrm); end;
  begin   -- on hold with no profile: an invite sent to the address stops too, and starts again off hold
    g := pg_temp.ah_days('nop', 'P');
    k := private.send_verdict(null, 'ZZ58h.nop@example.test', 'person', kit, 'invites', 'email');
    g := pg_temp.ah_days('nop', 'E');
    raise exception using errcode = 'P0099', message = k || ' ' || private.send_verdict(null, 'zz58h.nop@example.test', 'person', kit, 'invites', 'email')
      || ' ' || private.send_verdict(null, 'zz58h.nobody@example.test', 'person', kit, 'invites', 'email');
  exception when sqlstate 'P0099' then
    if sqlerrm = 'on_hold ok ok' then ok := ok + 1; else problems := problems || ('8b an invite to an address on hold, off hold, and a stranger''s: ' || sqlerrm); end if;
  when others then problems := problems || ('8b an invite to an address on hold: ' || sqlerrm); end;
  begin   -- if the day can't be read at all, everyone can still make a profile
    update public.signups set approved = true where email = 'zz58h.nop@example.test';
    execute 'alter table private.account_deletes_asked rename to zz58h_away';
    perform set_config('request.jwt.claims', pg_temp.ah_claims('nop'), true); set local role authenticated;
    insert into public.profiles (id, handle, first_name, last_name, city, locale) values (nop, 'zz58hnop', 'Zz58hnop', 'Zzmember', 'Lima', 'en');
    reset role; perform set_config('request.jwt.claims', '{}', true);
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then ok := ok + 1;
  when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('8b a profile while the day can''t be read: ' || sqlerrm); end;
  begin   -- someone never on hold, with no profile: there is nothing to press it on, so nothing is kept
    delete from private.account_holds where member = nop;
    g := pg_temp.ah_days('nop', 'D');
    raise exception using errcode = 'P0099', message = g;
  exception when sqlstate 'P0099' then
    if sqlerrm = 'none no free' then ok := ok + 1; else problems := problems || ('8b never on hold, no profile: ' || sqlerrm); end if;
  when others then problems := problems || ('8b never on hold, no profile: ' || sqlerrm); end;
  if to_regclass('private.account_deletes_asked') is not null and not has_table_privilege('anon', 'private.account_deletes_asked', 'select, insert, update, delete, truncate, references, trigger')
     and not has_table_privilege('authenticated', 'private.account_deletes_asked', 'select, insert, update, delete, truncate, references, trigger')
  then ok := ok + 1; else problems := problems || '8b the days asked for: no table, or a grant on it'::text; end if;

  -- 8. deleting while on hold --------------------------------------------------------------------------------------------------------
  select count(*) into n0 from private.account_delete_failures;
  for r in select * from pg_temp.ah_list('8 deleting', array[
    ['on hold again: a second row', 'own', 'public.admin_hold_put($kit, null, ''Zz58hsecond'')', 'j ->> ''state'' = ''on_hold'''],
    ['asked to be deleted', 'kit', 'to_jsonb(public.set_account_deleting(true))', 'j <> ''null'''],
    ['my_hold gives the day', 'kit', 'public.my_hold()', '(j ->> ''deleting_at'')::timestamptz = now()'],
    ['so does the report', 'own', 'public.admin_report_open($rep)', '(j ->> ''deleting_at'')::timestamptz = now()']]) loop
    ok := ok + r.good; problems := problems || r.bad;
  end loop;
  begin
    update public.profiles set deleting_at = now() - interval '10 days' where id = kit;
    j := pg_temp.ah_call('kit', 'to_jsonb(public.set_account_deleting(true))');
    if (j #>> '{}')::timestamptz = now() - interval '10 days' then ok := ok + 1; else problems := problems || ('pressed again on hold: ' || j::text); end if;
    if pg_temp.ah_call('anon', 'public.open_card(''x'', $code)') ->> 'code' = 'FS002' then ok := ok + 1; else problems := problems || 'on hold and leaving: the card doesn''t say on hold'::text; end if;
    begin delete from auth.users where id = kit; problems := problems || 'deleted at 10 days, on hold'::text;
    exception when sqlstate 'FS001' then ok := ok + 1; end;
    perform public.account_delete_failed(kit, 'now', 'database', 'Database error deleting user');
    perform public.account_delete_failed(ana, 'now', 'database', 'Zz58h');
    perform public.account_delete_failed(kit, 'daily', 'pictures', 'Zz58h');
    select count(*) into n from private.account_delete_failures;
    if n = n0 + 2 then ok := ok + 1; else problems := problems || format('failures recorded: %s, expected 2', n - n0); end if;
    if not exists (select 1 from public.accounts_due_for_delete() d where d = kit) then ok := ok + 1; else problems := problems || 'due at 10 days'::text; end if;
    -- kept after all
    j := pg_temp.ah_call('kit', 'to_jsonb(public.set_account_deleting(false))');
    if j = 'null' and (select deleting_at from public.profiles where id = kit) is null then ok := ok + 1; else problems := problems || ('kept after all: ' || j::text); end if;
    begin delete from auth.users where id = kit; problems := problems || 'deleted on hold without having asked'::text;
    exception when sqlstate 'FS001' then ok := ok + 1; end;
  exception when others then problems := problems || ('deleting on hold: ' || sqlerrm); end;
  begin   -- the hold lifted in the 30 days: an ordinary deletion again. Undone, to try the other way next
    update public.profiles set deleting_at = now() - interval '10 days' where id = kit;
    j := pg_temp.ah_call('own', 'public.admin_hold_end($kit)');
    j := pg_temp.ah_call('kit', 'to_jsonb(public.set_account_deleting(true))');
    j2_ := pg_temp.ah_call('own', 'public.admin_report_open($rep)');   -- leaving, and not on hold: no day
    if j2_ ? 'deleting_at' and j2_ -> 'deleting_at' = 'null' and j2_ -> 'hold_since' = 'null' then ok := ok + 1; else problems := problems || ('off hold and leaving, the report: ' || j2_::text); end if;
    delete from auth.users where id = kit;
    raise exception using errcode = 'P0099', message = ((j #>> '{}')::timestamptz = now() and exists (select 1 from public.profiles where id = kit and deleted_at is not null))::text;
  exception when sqlstate 'P0099' then
    if sqlerrm = 'true' then ok := ok + 1; else problems := problems || 'lifted: not an ordinary deletion'::text; end if;
  when others then problems := problems || ('lifted: ' || sqlerrm); end;
  begin   -- at 30 days, still on hold: the nightly job's list has them, it goes, and the holds go with it
    update public.profiles set deleting_at = now() - interval '30 days 1 minute' where id = kit;
    if exists (select 1 from public.accounts_due_for_delete() d where d = kit) and exists (select 1 from private.account_holds where member = kit and ended_at is null) then ok := ok + 1; else problems := problems || 'not due at 30 days, or not on hold'::text; end if;
    delete from auth.users where id = kit;
    if exists (select 1 from public.profiles where id = kit and deleted_at is not null) and not exists (select 1 from private.account_holds where member = kit) then ok := ok + 1; else problems := problems || 'at 30 days: the account or its holds are still there'::text; end if;
    if pg_temp.ah_gate('kit', '/rpc/my_hold') ->> 'error' = 'this account was deleted' then ok := ok + 1; else problems := problems || 'deleted at 30 days: the gate doesn''t say so'::text; end if;
    if pg_temp.ah_call('anon', 'public.open_card(''x'', $code)') = 'null' then ok := ok + 1; else problems := problems || 'the card of a deleted account isn''t simply gone'::text; end if;
  exception when others then problems := problems || ('at 30 days: ' || sqlerrm); end;
  -- someone with no profile: the day is kept apart from the hold
  begin
    j := pg_temp.ah_call('nop', 'to_jsonb(public.set_account_deleting(true))');
    if (j #>> '{}')::timestamptz = now() and (pg_temp.ah_call('nop', 'public.my_hold()') ->> 'deleting_at')::timestamptz = now() then ok := ok + 1; else problems := problems || ('no profile, asked: ' || j::text); end if;
    begin delete from auth.users where id = nop; problems := problems || 'no profile: deleted at once'::text;
    exception when sqlstate 'FS001' then ok := ok + 1; end;
    perform pg_temp.ah_back(nop, interval '29 days');
    if not exists (select 1 from public.accounts_due_for_delete() d where d = nop) then ok := ok + 1; else problems := problems || 'no profile: due at 29 days'::text; end if;
    perform pg_temp.ah_back(nop, interval '30 days 1 minute');
    if (select count(*) from public.accounts_due_for_delete() d where d = nop) = 1 then ok := ok + 1; else problems := problems || 'no profile: not due once at 30 days'::text; end if;
    delete from auth.users where id = nop;
    if not exists (select 1 from private.account_holds where member = nop) and not exists (select 1 from public.signups where email = 'zz58h.nop@example.test' or first_name = 'Zz58hnop')
    then ok := ok + 1; else problems := problems || 'no profile: the sign-up or the hold is still there'::text; end if;
  exception when others then problems := problems || ('no profile: ' || sqlerrm); end;
