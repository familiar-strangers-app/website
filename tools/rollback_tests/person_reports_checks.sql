-- Checks for the person_reports migration (new-look 58 part 3, the database: a member reports another, the app owner reads it).
-- People: Ana reports Kit; so does Leo. Bea runs a business that Kit is on the team of. Sta is a staff admin, Own a super admin.
--   1. sending: one report for one id, whose id it is, what is refused
--   2. nobody else gets anything: the table, and every admin call, the count included
--   3. the list, the open, done and the count, as the app owner
--   4. the log: one line a call, ids and plain facts only, and no answer when the line can't be written
--   5. Kit sees no difference in any call after a report
--   6. deleting Ana's account, then Kit's
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ana uuid; kit uuid; leo uuid; bea uuid; sta uuid; own uuid; gho uuid; biz uuid; s1 uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); r1 uuid; r2 uuid; r3 uuid; code_ uuid; cl_own text; cl_sta text; cl_non text; base jsonb; c0 jsonb; c1 jsonb; j jsonb; j2 jsonb; x jsonb; y jsonb; k text; st text; n int; i0 bigint; r record; who record;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.pr_claims(who uuid, code boolean, out cl text) language sql as $f$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', case when code then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text $f$;
  -- one call as the app makes it: its answer, or its error and code
  create or replace function pg_temp.pr_call(cl text, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl like '%"anon"%' then set local role anon; else set local role authenticated; end if;
      execute 'select to_jsonb(q) from (select ' || p_sql || ' as a) q' into o;
      o := coalesce(o -> 'a', 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  create or replace function pg_temp.pr_send(p_me uuid, p_id uuid, p_about uuid, p_reason text, p_note text) returns jsonb language sql as $f$
    select pg_temp.pr_call(pg_temp.pr_claims(p_me, false), format('public.member_report(%L, %L, %L, %L)', p_id, p_about, p_reason, p_note)) $f$;
  -- what a member can read or call that has to do with them, another member or a report
  create or replace function pg_temp.pr_seen(p_me uuid, p_other uuid, p_code uuid, out o jsonb) language plpgsql as $f$
  declare q text; a jsonb;
  begin
    o := '{}';
    foreach q in array array['public.card_state(''zz'', %2$L)', 'public.my_requests()', 'public.asks_for_me()', 'public.my_blocks()',
      'public.block_question(%1$L)', 'public.my_contacts_table(p_limit => 500)', 'public.directory_table(''zz58r'', p_limit => 200)',
      'public.search_all(''zz58r'')', 'public.search_v2(''zz58r'')', 'public.my_notifications(100, true)', 'public.my_notification_count(true)',
      'public.my_invites()', 'public.my_boards()', 'public.my_plan()',
      '(select jsonb_agg(to_jsonb(p) order by p.id) from (select id, handle, first_name, last_name, city, roles, updated_at from public.profiles) p)',
      '(select jsonb_agg(to_jsonb(c) order by c.requester, c.addressee) from public.connections c)',
      'public.admin_reports_open_count()', 'public.admin_reports_page()', 'public.member_report(null, %1$L, ''other'', null)'] loop
      a := pg_temp.pr_call(pg_temp.pr_claims(p_me, true), format(q, p_other, p_code));
      o := o || jsonb_build_object(q, a);
    end loop;
  end $f$;

  ana := pg_temp.test_member('zz58r.ana', 'Zz58rana', p_searchable => true);
  kit := pg_temp.test_member('zz58r.kit', 'Zz58rkit', p_searchable => true);
  leo := pg_temp.test_member('zz58r.leo', 'Zz58rleo');
  bea := pg_temp.test_member('zz58r.bea', 'Zz58rbea', p_business => 'Zz58r Records');
  sta := pg_temp.test_member('zz58r.sta', 'Zz58rsta');
  own := pg_temp.test_member('zz58r.own', 'Zz58rown');
  gho := pg_temp.test_member('zz58r.gho', 'Zz58rgho');
  perform set_config('request.jwt.claims', '{}', true);
  select id into biz from public.businesses where created_by = bea;
  insert into public.business_members (business_id, profile_id, role) values (biz, kit, 'team');
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ana, kit, 'accepted', 'app', now());
  update public.profiles set roles = 'DJ', city = 'Auckland', avatar_path = 'u/' || id || '/zz58r.jpg' where id = kit;
  insert into private.admins (user_id, kind) values (sta, 'staff'), (own, 'super');
  cl_own := pg_temp.pr_claims(own, true); cl_sta := pg_temp.pr_claims(sta, true); cl_non := pg_temp.pr_claims(own, false);
  select code into code_ from public.cards where profile_id = ana and kind = 'personal';
  delete from auth.users where id = gho;

  -- 1. sending --------------------------------------------------------------------------------------------------
  base := pg_temp.pr_seen(kit, ana, code_);
  c0 := pg_temp.pr_call(cl_own, 'public.admin_reports_page(''all'')') -> 'counts';
  begin
    j := pg_temp.pr_send(ana, s1, kit, 'unsafe', E'  Zz58rnote two rude replies \n');
    if j = '{"state": "sent"}' then ok := ok + 1; else problems := problems || format('a report: %s', j); end if;
    j := pg_temp.pr_send(ana, s1, kit, 'unsafe', E'  Zz58rnote two rude replies \n');
    select count(*), min(id::text)::uuid into n, r1 from private.person_reports where reporter = ana;
    if j = '{"state": "sent"}' and n = 1 then ok := ok + 1; else problems := problems || format('the same id twice: %s, %s rows', j, n); end if;
    if exists (select 1 from private.person_reports where id = r1 and about = kit and reason = 'unsafe' and note = 'Zz58rnote two rude replies' and first_opened_at is null and done_at is null)
    then ok := ok + 1; else problems := problems || 'the row isn''t what was sent'::text; end if;
    -- an id of hers used before says sent for the same words only
    select jsonb_agg(to_jsonb(p) order by p.id) into x from private.person_reports p where p.reporter = ana;
    j := pg_temp.pr_send(ana, s1, kit, 'unsafe', 'Zz58rnote two rude replies');
    if j = '{"state": "sent"}' then ok := ok + 1; else problems := problems || format('the same words, trimmed: %s', j); end if;
    for r in select * from (values ('another reason', kit, 'other', 'Zz58rnote two rude replies'), ('another note', kit, 'unsafe', 'Zz58rnote changed'),
        ('no note', kit, 'unsafe', null), ('another person', leo, 'unsafe', 'Zz58rnote two rude replies')) v(what, about, reason, note) loop
      j := pg_temp.pr_send(ana, s1, r.about, r.reason, r.note);
      if j = '{"error": "already used", "code": "22023"}' then ok := ok + 1; else problems := problems || format('an id used before, %s: %s', r.what, j); end if;
    end loop;
    select jsonb_agg(to_jsonb(p) order by p.id) into y from private.person_reports p where p.reporter = ana;
    if x = y then ok := ok + 1; else problems := problems || 'an id used before changed a row'::text; end if;
    -- Ana's id from somebody else, Kit included: answered as any id is, theirs alone, and Ana's row as it was
    select to_jsonb(p) into x from private.person_reports p where p.id = r1;
    j := pg_temp.pr_send(leo, s1, kit, 'other', null); j2 := pg_temp.pr_send(leo, gen_random_uuid(), ana, 'other', null);
    if j = '{"state": "sent"}' and j = j2 then ok := ok + 1; else problems := problems || format('somebody else''s id: %s, a new one: %s', j, j2); end if;
    if pg_temp.pr_send(kit, s1, ana, 'pretending', 'Zz58rnote of Kit') = j2 then ok := ok + 1; else problems := problems || 'somebody else''s id, by the one reported, is answered differently'::text; end if;
    select to_jsonb(p) into y from private.person_reports p where p.id = r1;
    if x = y and (select count(*) from private.person_reports where send_id = s1) = 3 then ok := ok + 1; else problems := problems || format('somebody else''s id: the row was %s, now %s', x, y); end if;
    delete from private.person_reports where reporter = kit or about = ana;
  exception when others then problems := problems || ('sending: ' || sqlerrm); end;
  for r in select * from (values
      ('no reason', kit, null::text, null::text, 'bad reason', '22023'), ('an empty reason', kit, '', null, 'bad reason', '22023'), ('a wrong reason', kit, 'rude', null, 'bad reason', '22023'),
      ('yourself', ana, 'other', null, 'no such member', 'P0002'), ('nobody', null::uuid, 'other', null, 'no such member', 'P0002'),
      ('someone who isn''t a member', gen_random_uuid(), 'other', null, 'no such member', 'P0002'), ('a former member', gho, 'other', null, 'no such member', 'P0002'),
      ('a business', biz, 'other', null, 'no such member', 'P0002'), ('a long note', kit, 'other', repeat('é', 2001), 'note too long', '22023')) v(what, about, reason, note, err, code) loop
    j := pg_temp.pr_send(ana, gen_random_uuid(), r.about, r.reason, r.note);
    if j = jsonb_build_object('error', r.err, 'code', r.code) then ok := ok + 1; else problems := problems || format('%s: %s', r.what, j); end if;
  end loop;
  j := pg_temp.pr_send(ana, null, kit, 'other', null);
  if j = '{"error": "no id", "code": "22023"}' then ok := ok + 1; else problems := problems || format('no id: %s', j); end if;
  j := pg_temp.pr_call('{"role":"anon"}', format('public.member_report(%L, %L, ''other'', null)', gen_random_uuid(), kit));
  if j ->> 'code' = '42501' then ok := ok + 1; else problems := problems || format('a stranger reports: %s', j); end if;
  j := pg_temp.pr_send(gho, gen_random_uuid(), kit, 'other', null);
  if j = '{"error": "not allowed", "code": "42501"}' then ok := ok + 1; else problems := problems || format('a former member reports: %s', j); end if;
  begin
    if (select count(*) from private.person_reports where reporter = ana) = 1 then ok := ok + 1; else problems := problems || 'a refused report left a row'::text; end if;
    j := pg_temp.pr_send(ana, s2, kit, 'unwanted', repeat('é', 2000));
    if j = '{"state": "sent"}' and exists (select 1 from private.person_reports where send_id = s2 and note = repeat('é', 2000)) then ok := ok + 1; else problems := problems || format('2,000 characters: %s', j); end if;
    delete from private.person_reports where send_id = s2;
    j := pg_temp.pr_send(ana, s2, kit, 'unwanted', '   ');
    if j = '{"state": "sent"}' and exists (select 1 from private.person_reports where send_id = s2 and note is null) then ok := ok + 1; else problems := problems || format('an empty note: %s', j); end if;
    j := pg_temp.pr_send(ana, s2, kit, 'unwanted', null); j2 := pg_temp.pr_send(ana, s2, kit, 'unwanted', 'Zz58rnote added');
    if j = '{"state": "sent"}' and j2 = '{"error": "already used", "code": "22023"}' and exists (select 1 from private.person_reports where send_id = s2 and note is null) then ok := ok + 1;
    else problems := problems || format('no note, then again, then with one: %s, %s', j, j2); end if;
    begin update private.person_reports set note = repeat('x', 2001) where send_id = s2; problems := problems || 'the table takes a longer note'::text;
    exception when check_violation then ok := ok + 1; end;
    select id into r2 from private.person_reports where reporter = leo and about = kit;
    select id into r3 from private.person_reports where send_id = s2;
    update private.person_reports set sent_at = now() - case id when r1 then interval '1 hour' when r2 then interval '2 hours' else interval '3 hours' end where id in (r1, r2, r3);
  exception when others then problems := problems || ('the note: ' || sqlerrm); end;

  -- 2. nobody else ----------------------------------------------------------------------------------------------
  for who in select * from (values ('a stranger', '{"role":"anon"}', false), ('the one reported', pg_temp.pr_claims(kit, true), false), ('the one who sent it', pg_temp.pr_claims(ana, true), false),
      ('a business''s admin', pg_temp.pr_claims(bea, true), false), ('a staff admin', cl_sta, true), ('a super admin without the code', cl_non, false)) v(name, cl, st) loop
    foreach k in array array['public.admin_reports_page()', 'public.admin_reports_page(''all'')', format('public.admin_report_open(%L)', r1), format('public.admin_report_open(%L)', gen_random_uuid()),
        format('public.admin_report_done(%L)', r1), format('public.admin_report_done(%L)', gen_random_uuid())] loop
      j := pg_temp.pr_call(who.cl, k);
      if who.name = 'a stranger' and j ->> 'code' = '42501' or j = '{"error": "admins only", "code": "P0001"}' then ok := ok + 1; else problems := problems || format('%s, %s: %s', who.name, left(k, 40), left(j::text, 90)); end if;
    end loop;
    j := pg_temp.pr_call(who.cl, 'public.admin_reports_open_count()');
    if j = 'null' or who.name = 'a stranger' and j ->> 'code' = '42501' then ok := ok + 1; else problems := problems || format('%s, the count: %s', who.name, j); end if;
    foreach k in array array['(select count(*) from private.person_reports)', '(select count(*) from private.person_reports where false)'] loop
      j := pg_temp.pr_call(who.cl, k);
      if j ->> 'code' = '42501' then ok := ok + 1; else problems := problems || format('%s reads the table: %s', who.name, j); end if;
    end loop;
  end loop;
  begin
    select string_agg(ro || ' ' || pr, ', ') into st from unnest(array['anon', 'authenticated']) ro, unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) pr
    where has_table_privilege(ro, 'private.person_reports', pr);
    if st is null then ok := ok + 1; else problems := problems || ('granted on the table: ' || st); end if;
    if obj_description('private.person_blocks'::regclass) !~ 'only through private.person_blocked' and obj_description('private.person_blocks'::regclass) ~ 'admin_report_open' then ok := ok + 1;
    else problems := problems || 'the comment on private.person_blocks leaves out who else reads it'::text; end if;
    if not exists (select 1 from private.admin_kind_can where can = 'reports') then ok := ok + 1; else problems := problems || 'a kind has reports by name'::text; end if;
    if exists (select 1 from private.person_reports where id = r1 and first_opened_at is null and done_at is null) then ok := ok + 1; else problems := problems || 'a refused call changed the report'::text; end if;
  exception when others then problems := problems || ('the store: ' || sqlerrm); end;

  -- 3. the app owner --------------------------------------------------------------------------------------------
  begin
    -- three people have blocked Kit: one twice, one whose block has ended
    insert into private.person_blocks (blocker, blocked, ended_at) values (ana, kit, now()), (ana, kit, null), (leo, kit, now()), (bea, kit, null), (kit, ana, null);
    j := pg_temp.pr_call(cl_own, 'public.admin_reports_page(''all'')'); c1 := j -> 'counts';
    if (c1 ->> 'open')::int = (c0 ->> 'open')::int + 3 and (c1 ->> 'all')::int = (c0 ->> 'all')::int + 3 and c1 -> 'done' = c0 -> 'done' and j -> 'total' = c1 -> 'all'
    then ok := ok + 1; else problems := problems || format('the counts: %s, before %s', c1, c0); end if;
    if pg_temp.pr_call(cl_own, 'public.admin_reports_open_count()') = c1 -> 'open' then ok := ok + 1; else problems := problems || 'the menu''s count isn''t the page''s'::text; end if;
    j := pg_temp.pr_call(cl_own, 'public.admin_reports_page(p_limit => 200)');
    select jsonb_agg(e -> 'id' order by o) into x from jsonb_array_elements(j -> 'rows') with ordinality t(e, o) where e ->> 'id' in (r1::text, r2::text, r3::text);
    if x = jsonb_build_array(r1, r2, r3) then ok := ok + 1; else problems := problems || format('newest first: %s', x); end if;
    select e - 'sent_at' - 'on_hold' - 'hold_message' - 'kind' into x from jsonb_array_elements(j -> 'rows') e where e ->> 'id' = r1::text;   -- on_hold: account_holds_checks.sql; kind: kept_holds_checks.sql
    if x = jsonb_build_object('id', r1, 'about', 'Zz58rkit Zzmember', 'reason', 'unsafe', 'from', 'Zz58rana Zzmember', 'status', 'open', 'new', true) then ok := ok + 1; else problems := problems || format('a row: %s', x); end if;
    foreach k in array array['about', 'reason', 'from', 'sent_at', 'status'] loop
      foreach st in array array['asc', 'desc'] loop
        x := pg_temp.pr_call(cl_own, format('public.admin_reports_page(''all'', %L, %L, 200)', k, st));
        if jsonb_array_length(x -> 'rows') = least((c1 ->> 'all')::int, 200) then ok := ok + 1; else problems := problems || format('sorted by %s %s: %s', k, st, left(x::text, 90)); end if;
      end loop;
    end loop;
    -- the order of each, both ways, with the three made to differ in everything; undone after
    begin
      update private.person_reports set about = bea, first_opened_at = now(), done_at = now() where id = r2;
      update private.person_reports set about = leo, reporter = bea, first_opened_at = now() where id = r3;
      for r in select * from (values ('about', array[r2, r1, r3]), ('from', array[r1, r3, r2]), ('reason', array[r3, r1, r2]), ('sent_at', array[r3, r2, r1]), ('status', array[r2, r3, r1])) v(k, ids) loop
        foreach st in array array['asc', 'desc'] loop
          x := pg_temp.pr_call(cl_own, format('public.admin_reports_page(''all'', %L, %L, 200)', r.k, st));
          select jsonb_agg(e -> 'id' order by o) into y from jsonb_array_elements(x -> 'rows') with ordinality t(e, o) where e ->> 'id' in (r1::text, r2::text, r3::text);
          if y = (case st when 'asc' then to_jsonb(r.ids) else jsonb_build_array(r.ids[3], r.ids[2], r.ids[1]) end) then ok := ok + 1; else problems := problems || format('the order by %s %s: %s', r.k, st, y); end if;
        end loop;
      end loop;
      raise exception 'pr_undo';
    exception when others then if sqlerrm <> 'pr_undo' then problems := problems || ('the order: ' || sqlerrm); end if; end;
    x := pg_temp.pr_call(cl_own, 'public.admin_reports_page(''all'', p_limit => 1)'); y := pg_temp.pr_call(cl_own, 'public.admin_reports_page(''all'', p_limit => 1, p_offset => 1)');
    if jsonb_array_length(x -> 'rows') = 1 and jsonb_array_length(y -> 'rows') = 1 and x -> 'rows' <> y -> 'rows' and x -> 'total' = c1 -> 'all' then ok := ok + 1; else problems := problems || 'one at a time'::text; end if;
    if pg_temp.pr_call(cl_own, 'public.admin_reports_page(''zz'')') ->> 'error' = 'bad status' and pg_temp.pr_call(cl_own, 'public.admin_reports_page(p_sort => ''note'')') ->> 'error' = 'bad sort' then ok := ok + 1;
    else problems := problems || 'a made-up status or sort is taken'::text; end if;
    -- opening it
    j := pg_temp.pr_call(cl_own, format('public.admin_report_open(%L)', r1));
    if j - 'sent_at' - 'hold_since' - 'deleting_at' - 'hold_email' - 'can_reply' - 'replies' - 'reporters' - 'only_admin' - 'kind' - 'hold_until' - 'kept_months' = jsonb_build_object('id', r1, 'about', 'Zz58rkit Zzmember', 'reason', 'unsafe', 'from', 'Zz58rana Zzmember', 'status', 'open', 'new', false, 'note', 'Zz58rnote two rude replies',
        'about_id', kit, 'about_line', 'DJ · Auckland', 'avatar_path', 'u/' || kit || '/zz58r.jpg', 'from_first', 'Zz58rana', 'about_first', 'Zz58rkit', 'reported', 3, 'blocked_by', 3) and j ? 'sent_at'
    then ok := ok + 1; else problems := problems || format('opened: %s', j); end if;
    select to_jsonb(p) into x from private.person_reports p where id = r1;
    perform pg_temp.pr_call(cl_own, format('public.admin_report_open(%L)', r1));
    select to_jsonb(p) into y from private.person_reports p where id = r1;
    if x = y and x ->> 'first_opened_at' is not null and x ->> 'done_at' is null then ok := ok + 1; else problems := problems || 'opening twice moves the first time'::text; end if;
    j := pg_temp.pr_call(cl_own, 'public.admin_reports_page(p_limit => 200)');
    select jsonb_agg(e -> 'new' order by o) into x from jsonb_array_elements(j -> 'rows') with ordinality t(e, o) where e ->> 'id' in (r1::text, r2::text, r3::text);
    if x = '[false, true, true]' then ok := ok + 1; else problems := problems || format('new until it is opened: %s', x); end if;
    -- done, twice
    j := pg_temp.pr_call(cl_own, format('public.admin_report_done(%L)', r1));
    select to_jsonb(p) into x from private.person_reports p where id = r1;
    j2 := pg_temp.pr_call(cl_own, format('public.admin_report_done(%L)', r1));
    select to_jsonb(p) into y from private.person_reports p where id = r1;
    if j = '{"state": "done"}' and j = j2 and x = y and x ->> 'done_at' is not null then ok := ok + 1; else problems := problems || format('done twice: %s, %s', j, j2); end if;
    j := pg_temp.pr_call(cl_own, 'public.admin_reports_page(''done'', p_limit => 200)');
    if (j #>> '{counts,open}')::int = (c1 ->> 'open')::int - 1 and (j #>> '{counts,done}')::int = (c1 ->> 'done')::int + 1 and j -> 'total' = j #> '{counts,done}'
       and exists (select 1 from jsonb_array_elements(j -> 'rows') e where e ->> 'id' = r1::text and e ->> 'status' = 'done') and not exists (select 1 from jsonb_array_elements(j -> 'rows') e where e ->> 'id' = r2::text)
       and pg_temp.pr_call(cl_own, 'public.admin_reports_open_count()') = j #> '{counts,open}' then ok := ok + 1; else problems := problems || format('the counts after done: %s', j -> 'counts'); end if;
    foreach k in array array['public.admin_report_open', 'public.admin_report_done'] loop
      j := pg_temp.pr_call(cl_own, format('%s(%L)', k, gen_random_uuid()));
      if j = '{"error": "no such report", "code": "P0002"}' then ok := ok + 1; else problems := problems || format('%s, one that isn''t there: %s', k, j); end if;
    end loop;
  exception when others then problems := problems || ('the app owner: ' || sqlerrm); end;

  -- 4. the log --------------------------------------------------------------------------------------------------
  for r in select * from (values
      ('public.admin_reports_page(''all'')', 'admin_reports_page', 'opened', null::uuid, '{"status": "all"}'::jsonb), (format('public.admin_report_open(%L)', r2), 'admin_report_open', 'opened', r2, '{}'),
      (format('public.admin_report_done(%L)', r2), 'admin_report_done', 'changed', r2, '{"already": false}'), (format('public.admin_report_done(%L)', r2), 'admin_report_done', 'changed', r2, '{"already": true}')) v(q, action, did, id, facts) loop
    select coalesce(max(id), 0) into i0 from private.admin_audit;
    j := pg_temp.pr_call(cl_own, r.q);
    select count(*), max(to_jsonb(a)::text)::jsonb into n, x from private.admin_audit a where a.id > i0;
    if n = 1 and x - 'id' - 'at' = jsonb_build_object('actor', own, 'action', r.action, 'args', r.facts, 'did', r.did, 'page', 'reports', 'thing', 'report', 'thing_id', r.id)
      and x::text !~* 'zz58r|@|example' then ok := ok + 1; else problems := problems || format('the line of %s: %s rows, %s', left(r.q, 40), n, x); end if;
  end loop;
  begin
    select coalesce(max(id), 0) into i0 from private.admin_audit;
    j := pg_temp.pr_call(cl_own, 'public.admin_reports_open_count()'); perform pg_temp.pr_call(cl_sta, 'public.admin_reports_page()'); perform pg_temp.pr_call(cl_own, format('public.admin_report_open(%L)', gen_random_uuid()));
    if jsonb_typeof(j) = 'number' and not exists (select 1 from private.admin_audit where id > i0) then ok := ok + 1; else problems := problems || 'the count or a refused call writes a line'::text; end if;
    alter table private.admin_audit add constraint zz58r_shut check (action is null) not valid;
    foreach k in array array['public.admin_reports_page()', format('public.admin_report_open(%L)', r3), format('public.admin_report_done(%L)', r3)] loop
      j := pg_temp.pr_call(cl_own, k);
      if j ->> 'code' = '23514' then ok := ok + 1; else problems := problems || format('went on without its line: %s', left(k, 40)); end if;
    end loop;
    alter table private.admin_audit drop constraint zz58r_shut;
    if exists (select 1 from private.person_reports where id = r3 and first_opened_at is null and done_at is null) then ok := ok + 1; else problems := problems || 'a call without its line changed the report'::text; end if;
  exception when others then problems := problems || ('the log: ' || sqlerrm); end;

  -- 5. Kit sees no difference ------------------------------------------------------------------------------------
  begin
    delete from private.person_blocks where blocked in (ana, kit) and blocker in (ana, kit, leo, bea);
    x := pg_temp.pr_seen(kit, ana, code_);
    for r in select key, value from jsonb_each(base) loop
      if to_regprocedure('public.member_report(uuid,uuid,text,text)') is not null and x -> r.key = r.value then ok := ok + 1; else problems := problems || format('Kit sees a difference in %s: %s, before %s', r.key, left((x -> r.key)::text, 80), left(r.value::text, 80)); end if;
    end loop;
    if not exists (select 1 from public.notifications where profile_id in (kit, ana) and created_at >= now()) and exists (select 1 from public.connections where requester = ana and addressee = kit and status = 'accepted')
    then ok := ok + 1; else problems := problems || 'a report made a notice, or ended the connection'::text; end if;
  exception when others then problems := problems || ('Kit: ' || sqlerrm); end;

  -- 6. accounts deleted ------------------------------------------------------------------------------------------
  begin
    delete from auth.users where id = ana;
    j := pg_temp.pr_call(cl_own, format('public.admin_report_open(%L)', r1));
    if j ->> 'from' = '' and j ->> 'from_first' = '' and j ->> 'about' = 'Zz58rkit Zzmember' and (j ->> 'reported')::int = 3 then ok := ok + 1; else problems := problems || format('after the sender''s account went: %s', left(j::text, 200)); end if;
    x := pg_temp.pr_call(cl_own, 'public.admin_reports_page(''all'', p_limit => 200)');
    if exists (select 1 from jsonb_array_elements(x -> 'rows') e where e ->> 'id' = r1::text and e ->> 'from' = '') then ok := ok + 1; else problems := problems || 'the list, after the sender''s account went'::text; end if;
    delete from auth.users where id = kit;
    if not exists (select 1 from private.person_reports where about = kit or id in (r1, r2, r3)) then ok := ok + 1; else problems := problems || 'reports about a deleted account stay'::text; end if;
    j := pg_temp.pr_call(cl_own, format('public.admin_report_open(%L)', r1));
    if j ->> 'code' = 'P0002' then ok := ok + 1; else problems := problems || format('opening one that went: %s', left(j::text, 90)); end if;
  exception when others then problems := problems || ('deleting: ' || sqlerrm); end;
