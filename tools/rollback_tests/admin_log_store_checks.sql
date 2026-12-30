-- Checks for the admin_log_store migration (new-look 126 part 2): the admin log's columns, its one writer, the line each
-- App admin function writes, and the nightly delete.
-- The cast: Mem, a member; Sta, a staff admin; Sup, a super admin; Tea, on the team of Zzlog Records; Adt, a staff admin
-- who is on that team too; the office account. Every name, address, title, tag, handle and search here has "zzlog" in it,
-- so a stored line that holds one shows.
-- zzlog_case holds one line per call: who makes it, what it is, and the one row it should leave ($M, $S … are ids).
--   0. a name, a phone number and a long text sent where the page sends a choice, a count or a city: the answers there were
--      before the migration, and none of it in a row
--   1. the store: the columns, who may touch it, and that nothing but the writer and the nightly delete does
--   2. the writer: refuses anyone but an admin with the code, and anything that isn't an id or a plain fact
--   3. every call, as a stranger, a member with a code, an admin without the code (and a staff admin, and a super admin who
--      isn't the office account, where it isn't theirs): refused, and no row
--   4. every call when the row can't be written: no answer, and nothing changed
--   5. every call by the one it is for: one row, saying the right thing, with ids and plain facts only
--   6. calls that write nothing: a team in its own wire pages, an admin on that team too, a change that changes nothing,
--      Jobs; and a wire decision, which is in the wire's own record
--   7. rows from before: their words as they were, the new columns from the action's name; an unknown action still shows
--   8. thirteen months, in both tables, and the run on Jobs and emails
-- Nothing here is kept.
-- declare: mem uuid; sta uuid; sup uuid; tea uuid; adt uuid; off uuid := gen_random_uuid(); own uuid; biz uuid; promo uuid; prm2 uuid; fb uuid; tg uuid; tg2 uuid; evt uuid; s1 uuid; s2 uuid; s3 uuid; akey text; cl_any text := '{"role":"anon"}'; cl_mem text; cl_sta text; cl_sup text; cl_non text; cl_tea text; cl_adt text; cl_off text; c record; who record; r record; x text; y text; src text; n int; n0 bigint; j jsonb;

-- before:
  create or replace function pg_temp.zzlog_claims(who uuid, code boolean, out cl text) language sql as $zz$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', case when code then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text $zz$;
  -- one call as the app makes it: 'ok <answer>' or 'err <state> <message>'. An error undoes it; p_undo undoes an answer too
  create or replace function pg_temp.zzlog_call(cl text, stmt text, p_undo boolean default false) returns text language plpgsql as $zz$
  declare v text; res text;
  begin
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl like '%"anon"%' then set local role anon; else set local role authenticated; end if;
      execute 'select (' || stmt || ')::text' into v;
      if p_undo then raise exception using message = 'zzlog ok ' || coalesce(v, 'null'); end if;
      res := 'ok ' || coalesce(v, 'null');
    exception when others then
      res := case when sqlerrm like 'zzlog ok %' then substr(sqlerrm, 7) else 'err ' || sqlstate || ' ' || sqlerrm end;
    end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return res;
  end $zz$;
  -- one call and the facts of the rows it left, both undone
  create or replace function pg_temp.zzlog_sent(cl text, stmt text, out answer text, out facts text) language plpgsql as $zz$
  declare i0 bigint;
  begin
    begin
      select coalesce(max(id), 0) into i0 from private.admin_audit;
      answer := pg_temp.zzlog_call(cl, stmt);
      select string_agg(a.args::text, ' ') into facts from private.admin_audit a where a.id > i0;
      raise exception 'zzlog undo';
    exception when others then if sqlerrm <> 'zzlog undo' then raise; end if; end;
  end $zz$;
  -- what a super admin may send straight to the API where the page sends one of a few choices, a count or a city: a name, a
  -- phone number, a long text. Asked here of the functions as they were, and after the migration for the same answers.
  -- facts: what the row must have in it; none: a call that may leave no row
  create temp table zzlog_odd (nr serial, stmt text, facts text, v text, cl text, answer text);
  create temp table zzlog_odd_cast as select pg_temp.test_member('zzlog.odd', 'Zzlogodd', 'Zzlogfamily', p_business => 'Zzlog Odds') as own, pg_temp.test_member('zzlog.ods', 'Zzlogods', 'Zzlogfamily') as sup,
    gen_random_uuid() as promo, gen_random_uuid() as fb, gen_random_uuid() as tag, gen_random_uuid() as tag2;
  perform set_config('request.jwt.claims', '{}', true);
  insert into private.admins (user_id, kind) select k.sup, 'super' from zzlog_odd_cast k;
  insert into public.wire_promos (id, business_id, state, title, audience, published_at) select k.promo, b.id, 'published', 'Zzlog odd wire', 'open', now() - interval '1 day' from zzlog_odd_cast k join public.businesses b on b.created_by = k.own;
  insert into public.wire_reactions (promo_id, profile_id, reaction) select k.promo, k.sup, 'into_it' from zzlog_odd_cast k;
  insert into public.feedback (id, profile_id, body) select k.fb, k.own, 'Zzlog odd message' from zzlog_odd_cast k;
  insert into public.feedback_tags (id, name, kind) select k.tag, 'Zzlog odd tag', 'subject' from zzlog_odd_cast k union all select k.tag2, 'Zzlog odd tag two', 'subject' from zzlog_odd_cast k;
  insert into zzlog_odd (stmt, facts, v, cl)
  select replace(replace(replace(replace(replace(replace(q.stmt, '$V', quote_literal(w.v)), '$P', quote_literal(k.promo)), '$F', quote_literal(k.fb)), '$T', quote_literal(k.tag)), '$U', quote_literal(k.tag2)), '$M', quote_literal(k.own)),
    q.facts, w.v, pg_temp.zzlog_claims(k.sup, true)
  from zzlog_odd_cast k cross join (values
      ('select public.admin_feedback_page(p_source => $V)', '"source": "other"'), ('select public.admin_feedback_page($V)', null),
      ('select public.admin_feedback($V)', '"status": "other"'), ('select public.admin_feedback(p_source => $V)', '"source": "other"'),
      ('select public.admin_feedback_set($F, $V)', null), ('select public.admin_feedback_tag($F, ''Zzlog odd tag'', $V)', '"on": true'),
      ('select public.admin_feedback_tag_edit($T, $U, $V)', '"kind": "other"'), ('select public.admin_feedback_tag_edit($T, null, $V)', null),
      ('select public.admin_taste_makers(p_filter => $V)', '"filter": "other"'), ('select public.admin_wire_claims($V)', '"status": "other"'),
      ('select public.admin_wire_claims_page($V)', null), ('select public.admin_wire_pen($V)', null), ('select public.admin_wire_pen_page($V)', null),
      ('select public.admin_signups_page($V)', null), ('select public.admin_signups_page(''all'', p_via => $V, p_city => $V)', '"status": "all"'), ('select public.admin_email_blocks_page($V)', null),
      ('select public.admin_signup_decide(array[$F]::uuid[], $V)', null), ('select public.admin_set_role($M, $V, true)', null), ('select public.admin_set_role($M, $V, false)', null),
      ('select public.admin_plan_set($M, $V)', null), ('select public.admin_plan_limit_set($V, ''boards'', 1, null, null)', null), ('select public.admin_plan_limit_set(''free'', $V, 1, null, null)', null),
      ('select public.admin_plan_limit_set(''free'', ''boards'', 1, null, $V)', null), ('select public.wire_promo_people($P, $V)', '"kind": "other"'),
      ('select public.wire_stats_export((select w.business_id from public.wire_promos w where w.id = $P), $V)', null),
      ('select public.admin_stats(''2026-12-01'', ''2026-12-29'', $V)', '"city": true'), ('select public.admin_stats_file(''2026-12-01'', ''2026-12-29'', $V)', '"city": true')) q(stmt, facts)
    cross join (values ('zzlogada'), ('Zzlogada'), ('2012345678'), (repeat('Zzlogada, zzlogada@example.test. ', 20))) w(v)
  union all select replace(q.stmt, '$M', quote_literal(k.own)), q.facts, '2012345678', pg_temp.zzlog_claims(k.sup, true) from zzlog_odd_cast k cross join (values
      ('select public.admin_signups_page(p_offset => 2012345678)', '"offset": "other"'), ('select public.admin_signups_page(p_offset => -2012345678)', '"offset": "other"'),
      ('select public.admin_taste_makers(2012345678)', '"days": "other"'), ('select public.admin_plan_limit_set(''free'', ''boards'', 2012345678, null, null)', '"n": "other"'),
      ('select public.admin_plan_extra_set($M, 2012345678, 0)', null),
      ('select public.admin_stats_file(''0044-03-15 BC'', ''2026-12-29'')', '0044-03-15 BC'), ('select public.admin_wire_covers_past(''10000-01-01'')', '10000-01-01'),
      ('select public.admin_wire_covers_past(''-infinity'')', '-infinity'), ('select public.admin_wire_covers_past(''infinity'')', '"infinity"'),
      ('select public.admin_plan_set($M, ''tier2'', ''10000-01-01'')', '10000-01-01'), ('select public.admin_plan_set($M, ''tier2'', ''infinity'')', '"infinity"')) q(stmt, facts);
  update zzlog_odd o set answer = (pg_temp.zzlog_sent(o.cl, o.stmt)).answer where true;
  -- rows as they were written before: one for each action name, and one no list knows
  create temp table zzlog_old (action text, args jsonb, did text, page text, thing text, thing_id text, actor uuid default gen_random_uuid(), at timestamptz default now() - interval '3 days');
  insert into zzlog_old (action, args, did, page, thing, thing_id) values
    ('admin_signups', '{}', 'opened', 'join_requests', 'signup', null),
    ('admin_signups_page', '{"status": "waiting", "q": true, "offset": 0}', 'opened', 'join_requests', 'signup', null),
    ('admin_signup_decide', '{"decision": "approve", "ids": ["00000000-0000-4000-8000-0000000000a1"]}', 'changed', 'join_requests', 'signup', '00000000-0000-4000-8000-0000000000a1'),
    ('admin_signup_decide', '{"decision": "decline", "ids": ["00000000-0000-4000-8000-0000000000a1", "00000000-0000-4000-8000-0000000000a2"]}', 'changed', 'join_requests', 'signup', null),
    ('admin_signup_decide', '{"decision": "undo", "ids": []}', 'changed', 'join_requests', 'signup', null),
    ('admin_request_flags', '{}', 'opened', 'directory_requests', 'member', null),
    ('admin_email_blocks', '{}', 'opened', 'blocked_addresses', 'address', null),
    ('admin_email_blocks_page', '{"status": "all", "q": false}', 'opened', 'blocked_addresses', 'address', null),
    ('event_open', '{"event": "00000000-0000-4000-8000-0000000000b1"}', 'opened', 'private_events', 'event', '00000000-0000-4000-8000-0000000000b1'),
    ('admin_member_roles', '{}', 'opened', 'member_roles', 'member', null),
    ('admin_plans', '{}', 'opened', 'member_roles', 'member', null),
    ('admin_plan_set', '{"profile": "00000000-0000-4000-8000-0000000000c1", "from": null, "to": "tier3", "until": null}', 'changed', 'member_roles', 'member', '00000000-0000-4000-8000-0000000000c1'),
    ('admin_plan_extra_set', '{"profile": "00000000-0000-4000-8000-0000000000c1"}', 'changed', 'member_roles', 'member', '00000000-0000-4000-8000-0000000000c1'),
    ('admin_plan_limit_set', '{"plan": "free", "limit": "boards"}', 'changed', 'plan_limits', 'plan_limit', null),
    ('admin_feedback', '{"status": "open"}', 'opened', 'support', 'message', null),
    ('admin_feedback_page', '{"status": "open", "q": false}', 'opened', 'support', 'message', null),
    ('admin_wire_pen', '{"tab": "drafts"}', 'opened', 'wires_in', 'wire_email', null),
    ('admin_wire_pen_page', '{"tab": "drafts", "q": false}', 'opened', 'wires_in', 'wire_email', null),
    ('admin_wire_item', '{"id": "00000000-0000-4000-8000-0000000000d1"}', 'opened', 'wires_in', 'wire_email', '00000000-0000-4000-8000-0000000000d1'),
    ('admin_wire_raw_path', '{"id": "00000000-0000-4000-8000-0000000000d1"}', 'opened', 'wires_in', 'wire_email', '00000000-0000-4000-8000-0000000000d1'),
    ('admin_wire_claims', '{"status": "waiting"}', 'opened', 'claims', 'claim', null),
    ('admin_wire_claims_page', '{"status": "waiting", "q": false}', 'opened', 'claims', 'claim', null),
    ('admin_taste_makers', '{"days": 90, "filter": "all"}', 'opened', 'taste_makers', 'member', null),
    ('wire_promo_people', '{"promo": "00000000-0000-4000-8000-0000000000e1", "kind": "notes"}', 'opened', 'business_wires', 'wire', '00000000-0000-4000-8000-0000000000e1'),
    ('wire_stats_export', '{"business": "00000000-0000-4000-8000-0000000000f1", "kind": "summary", "promo": null}', 'downloaded', 'business_wires', 'business', '00000000-0000-4000-8000-0000000000f1'),
    ('stats_download', '{"from": "2026-12-01", "to": "2026-12-29", "city": "Lima"}', 'downloaded', 'stats', 'stats', null),
    ('zzlog_unknown', '{"id": "00000000-0000-4000-8000-0000000000d1"}', null, null, null, null);
  insert into private.admin_audit (actor, action, args, at) select o.actor, o.action, o.args, o.at from zzlog_old o;
-- end before
-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- 0. what was sent before, sent again, with nothing else changed since
  for c in select * from zzlog_odd order by nr loop
    select * into r from pg_temp.zzlog_sent(c.cl, c.stmt);
    -- a plan's set_at is the clock at the save, so it's left out
    if regexp_replace(r.answer, '"set_at": "[^"]*"', '') = regexp_replace(c.answer, '"set_at": "[^"]*"', '') then ok := ok + 1;
    else problems := problems || format('%s answered %s, before %s', left(c.stmt, 90), left(r.answer, 60), left(c.answer, 60)); end if;
    if r.facts ~* 'zzlogada|2012345678|example' then problems := problems || format('%s is stored: %s', left(c.stmt, 90), left(r.facts, 120));
    elsif c.facts is not null and (r.answer not like 'ok %' or position(c.facts in coalesce(r.facts, '')) = 0) then problems := problems || format('%s left %s, not %s', left(c.stmt, 90), coalesce(left(r.facts, 120), 'no row, ' || left(r.answer, 60)), c.facts);
    else ok := ok + 1; end if;
  end loop;

  mem := pg_temp.test_member('zzlog.mem', 'Zzlogmem', 'Zzlogfamily');
  sta := pg_temp.test_member('zzlog.sta', 'Zzlogsta', 'Zzlogfamily');
  sup := pg_temp.test_member('zzlog.sup', 'Zzlogsup', 'Zzlogfamily');
  own := pg_temp.test_member('zzlog.own', 'Zzlogown', 'Zzlogfamily', p_business => 'Zzlog Records');
  tea := pg_temp.test_member('zzlog.tea', 'Zzlogtea', 'Zzlogfamily');
  adt := pg_temp.test_member('zzlog.adt', 'Zzlogadt', 'Zzlogfamily');
  perform set_config('request.jwt.claims', '{}', true);
  select id into biz from public.businesses where created_by = own;
  insert into public.business_members (business_id, profile_id, role) values (biz, tea, 'team'), (biz, adt, 'team');
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', off, 'authenticated', 'authenticated', 'zzlog.office@example.test', now(), '{}', '{}', now(), now());
  perform private.make_backoffice_admin(off);
  insert into private.admins (user_id, kind) values (sta, 'staff'), (sup, 'super'), (adt, 'staff');
  update public.profiles set avatar_path = 'u/' || id || '/zzlog.jpg' where id = mem;
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (biz, 'published', 'Zzlog wire', 'open', now() - interval '1 day') returning id into promo;
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (biz, 'published', 'Zzlog second wire', 'open', now() - interval '1 day') returning id into prm2;
  insert into public.wire_reactions (promo_id, profile_id, reaction) values (promo, mem, 'into_it');
  insert into public.feedback (profile_id, body) values (mem, 'Zzlog message') returning id into fb;
  insert into public.feedback_tags (name, kind) values ('Zzlog first tag', 'subject') returning id into tg;
  insert into public.feedback_tags (name, kind) values ('Zzlog second tag', 'subject') returning id into tg2;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
    values (own, biz, 'Zzlog Lanternfish dinner', now() + interval '400 days', 'UTC', 'Lima', 'hidden') returning id into evt;
  insert into public.email_blocks (email, reason) values ('zzlog.gone@example.test', 'bounced');
  akey := md5('zzlog.gone@example.test');
  insert into public.signups (email, first_name, last_name, city, consent, consent_text) values ('zzlog.s1@example.test', 'Zzlogone', 'Zzlogfamily', 'Lima', true, 't') returning id into s1;
  insert into public.signups (email, first_name, last_name, city, consent, consent_text) values ('zzlog.s2@example.test', 'Zzlogtwo', 'Zzlogfamily', 'Lima', true, 't') returning id into s2;
  insert into public.signups (email, first_name, last_name, city, consent, consent_text) values ('zzlog.s3@example.test', 'Zzlogthree', 'Zzlogfamily', 'Lima', true, 't') returning id into s3;
  cl_mem := pg_temp.zzlog_claims(mem, true);   -- a member may have an authenticator too
  cl_sta := pg_temp.zzlog_claims(sta, true); cl_sup := pg_temp.zzlog_claims(sup, true); cl_non := pg_temp.zzlog_claims(sup, false);
  cl_tea := pg_temp.zzlog_claims(tea, false); cl_adt := pg_temp.zzlog_claims(adt, true); cl_off := pg_temp.zzlog_claims(off, true);

  -- 1. the store ------------------------------------------------------------------------------------------------
  select string_agg(a.attname || ' ' || format_type(a.atttypid, null) || case when a.attnotnull then ' not null' else '' end, ', ' order by a.attname) into x
  from pg_attribute a where a.attrelid = 'private.admin_audit'::regclass and a.attname in ('did', 'page', 'thing', 'thing_id') and not a.attisdropped;
  if x = 'did text, page text, thing text, thing_id text' then ok := ok + 1; else problems := problems || ('the columns: ' || coalesce(x, 'none')); end if;
  for who in select * from (values ('a stranger', cl_any), ('a member', cl_mem), ('a staff admin', cl_sta), ('a super admin', cl_sup), ('the office account', cl_off)) v(name, cl) loop
    foreach x in array array['select 1 from private.admin_audit limit 1', 'insert into private.admin_audit (actor, action, args) values (gen_random_uuid(), ''zzlog'', ''{}'')',
        'update private.admin_audit set action = ''zzlog''', 'delete from private.admin_audit', 'truncate private.admin_audit',
        'select private.admin_log(''zzlog'', ''opened'', ''stats'', ''stats'')', 'select private.admin_audit_add(''zzlog'', ''{}'')',
        'select private.admin_log_prune()', 'select private.admin_stats_inner(current_date, current_date)'] loop
      y := 'done';
      begin
        perform set_config('request.jwt.claims', who.cl, true);
        if who.cl = cl_any then set local role anon; else set local role authenticated; end if;
        execute x;
        raise exception 'zzlog undo';
      exception when insufficient_privilege then y := 'refused'; when others then y := sqlerrm; end;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if y = 'refused' then ok := ok + 1; else problems := problems || (who.name || ' could: ' || x || ' (' || y || ')'); end if;
    end loop;
  end loop;
  select string_agg(f.fn || ' ' || ro.r, ', ') into x
  from unnest(array['private.admin_log(text,text,text,text,text,jsonb)', 'private.admin_log_names(text,jsonb)', 'private.admin_audit_add(text,jsonb)', 'private.admin_log_prune()',
      'private.wire_line_by_owner(text,uuid,jsonb)', 'private.admin_stats_inner(date,date,text)', 'private.admin_log_one_of(text,text[])', 'private.admin_log_count(integer,integer)']) f(fn) cross join unnest(array['anon', 'authenticated', 'service_role']) ro(r)
  where to_regprocedure(f.fn) is null or has_function_privilege(ro.r, to_regprocedure(f.fn)::oid, 'execute');
  if x is null then ok := ok + 1; else problems := problems || ('missing, or somebody may run it: ' || x); end if;
  select string_agg(p.oid::regprocedure::text, ', ') into x from pg_proc p join pg_namespace s on s.oid = p.pronamespace
  where s.nspname in ('public', 'private') and p.prokind = 'f'
    and (p.prosrc ~* 'insert\s+into\s+private\.admin_audit\M' and p.proname <> 'admin_log'
      or p.prosrc ~* '(delete\s+from|truncate)\s+(table\s+)?private\.admin_audit\M' and p.proname <> 'admin_log_prune'
      or p.prosrc ~* 'update\s+private\.admin_audit\M');
  if x is null then ok := ok + 1; else problems := problems || ('also writes to the log, or changes it: ' || x); end if;
  -- one that writes a line may write; and no policy or view runs one
  select string_agg(p.oid::regprocedure::text, ', ') into x from pg_proc p join pg_namespace s on s.oid = p.pronamespace
  where s.nspname in ('public', 'private') and p.prokind = 'f' and p.prosrc ~ 'private\.admin_log\s*\(' and p.provolatile <> 'v';
  if x is null then ok := ok + 1; else problems := problems || ('writes a line and isn''t volatile: ' || x); end if;
  select string_agg(q.what, ', ') into x from (
      select schemaname || '.' || tablename || ' ' || policyname as what, coalesce(qual, '') || coalesce(with_check, '') as body from pg_policies
      union all select schemaname || '.' || viewname, definition from pg_views where schemaname in ('public', 'private')) q
  where exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public', 'private') and p.prosrc ~ 'private\.admin_log\s*\(' and q.body ~ ('\m' || p.proname || '\('));
  if x is null then ok := ok + 1; else problems := problems || ('a rule or view runs a function that writes a line: ' || x); end if;

  -- 2. the writer -----------------------------------------------------------------------------------------------
  select count(*) into n0 from private.admin_audit;
  for who in select * from (values ('nobody', '{}'), ('a stranger', cl_any), ('a member', cl_mem), ('an admin without the code', cl_non)) v(name, cl) loop
    perform set_config('request.jwt.claims', who.cl, true);
    begin perform private.admin_log('zzlog', 'opened', 'stats', 'stats'); problems := problems || ('the writer wrote for ' || who.name);
    exception when raise_exception then ok := ok + 1; end;
    begin perform private.admin_audit_add('admin_signups', '{}'); problems := problems || ('the old name wrote for ' || who.name);
    exception when raise_exception then ok := ok + 1; end;
  end loop;
  perform set_config('request.jwt.claims', cl_sta, true);
  for r in select * from (values ('a name', null, '{"a": "Ada Lovelace"}'), ('one name', null, '{"a": "Ada"}'), ('an address', null, '{"a": "ada@example.test"}'), ('a name in a list', null, '{"a": ["ada lovelace"]}'),
      ('a name deeper', null, '{"a": {"b": {"c": "Ada L"}}}'), ('a sentence', null, '{"a": "a few words"}'), ('Japanese', null, '{"a": "山田"}'), ('a city', null, '{"city": "São Paulo"}'),
      ('a list for facts', null, '["a"]'), ('an id that is a name', 'Ada', '{}'), ('an id that is an address', 'ada@example.test', '{}')) v(what, id, facts) loop
    begin perform private.admin_log('zzlog', 'opened', 'stats', 'stats', r.id, r.facts::jsonb); problems := problems || ('the writer took ' || r.what);
    exception when invalid_parameter_value then ok := ok + 1; end;
  end loop;
  begin perform private.admin_log('zzlog', 'looked', 'stats', 'stats'); problems := problems || 'the writer took another word for what was done'::text;
  exception when check_violation then ok := ok + 1; end;
  select count(*) into n from private.admin_audit;
  if n = n0 then ok := ok + 1; else problems := problems || 'a refusal left a row'::text; end if;
  perform private.admin_log('zzlog', 'changed', 'stats', 'stats', mem::text, jsonb_build_object('a', mem, 'b', 3, 'c', true, 'd', null, 'e', current_date, 'f', now(), 'g', 'tier_1',
       'h', jsonb_build_object('i', jsonb_build_array(sta, 'x')), 'city', true, 'j', '-infinity'::date, 'k', '0044-03-15 BC'::timestamptz));
  if exists (select 1 from private.admin_audit a where a.actor = sta and a.action = 'zzlog' and a.did = 'changed' and a.thing_id = mem::text and a.args -> 'city' = 'true') then ok := ok + 1;
  else problems := problems || 'the writer didn''t keep ids and plain facts'::text; end if;
  perform private.admin_audit_add('admin_wire_item', jsonb_build_object('id', promo));   -- the name it had, for a function that still uses it
  perform private.admin_audit_add('zzlog_new', '{}');
  if exists (select 1 from private.admin_audit a where a.actor = sta and a.action = 'admin_wire_item' and a.did = 'opened' and a.page = 'wires_in' and a.thing = 'wire_email' and a.thing_id = promo::text)
     and exists (select 1 from private.admin_audit a where a.actor = sta and a.action = 'zzlog_new' and a.did is null) then ok := ok + 1;
  else problems := problems || 'the old name doesn''t write through the new one'::text; end if;
  perform set_config('request.jwt.claims', '{}', true);

  -- the calls ---------------------------------------------------------------------------------------------------
  create temp table zzlog_case (nr serial, kind text, stmt text, action text, did text, page text, thing text, thing_id text, facts jsonb);
  insert into zzlog_case (kind, stmt, action, did, page, thing, thing_id, facts) values
    ('staff', 'select public.admin_signups_page(''all'', ''zzlog'')', 'admin_signups_page', 'opened', 'join_requests', 'signup', null, '{"status": "all", "q": true, "offset": 0}'),
    ('staff', 'select count(*) from public.admin_signups()', 'admin_signups', 'opened', 'join_requests', 'signup', null, '{}'),
    ('staff', 'select public.admin_signup_decide(array[$1]::uuid[], ''approve'')', 'admin_signup_decide', 'changed', 'join_requests', 'signup', '$1', '{"decision": "approve", "ids": ["$1"]}'),
    ('staff', 'select public.admin_signup_decide(array[$2, $3]::uuid[], ''decline'')', 'admin_signup_decide', 'changed', 'join_requests', 'signup', null, null),
    ('staff', 'select public.admin_set_approved($2, true)', 'admin_set_approved', 'changed', 'join_requests', 'signup', '$2', '{"decision": "approve"}'),
    ('staff', 'select public.admin_request_flags()', 'admin_request_flags', 'opened', 'directory_requests', 'member', null, '{}'),
    ('staff', 'select public.admin_email_blocks_page(''all'', ''zzlog.gone@example.test'')', 'admin_email_blocks_page', 'opened', 'blocked_addresses', 'address', null, '{"status": "all", "q": true}'),
    ('staff', 'select public.admin_email_blocks()', 'admin_email_blocks', 'opened', 'blocked_addresses', 'address', null, '{}'),
    ('super', 'select public.admin_email_block_clear($K)', 'admin_email_block_clear', 'changed', 'blocked_addresses', 'address', '$K', '{}'),
    ('office', 'select public.admin_hidden_events()', 'admin_hidden_events', 'opened', 'private_events', 'event', null, '{}'),
    ('office', 'select public.admin_event_open($E)', 'event_open', 'opened', 'private_events', 'event', '$E', '{"event": "$E"}'),
    ('staff', 'select public.admin_member_roles(''zzlogmem'')', 'admin_member_roles', 'opened', 'member_roles', 'member', null, '{}'),
    ('staff', 'select public.admin_set_role($M, ''moderator'', true)', 'admin_set_role', 'changed', 'member_roles', 'member', '$M', '{"role": "moderator", "on": true}'),
    ('super', 'select public.admin_set_role($M, ''staff'', true)', 'admin_set_role', 'changed', 'member_roles', 'member', '$M', '{"role": "staff", "on": true}'),
    ('staff', 'select public.admin_set_role($O, ''taste_maker'', false)', 'admin_set_role', 'changed', 'member_roles', 'member', '$O', '{"role": "taste_maker", "on": false}'),
    ('staff', 'select public.admin_plans(array[$M]::uuid[])', 'admin_plans', 'opened', 'member_roles', 'member', '$M', '{}'),
    ('staff', 'select public.admin_plans(array[$M, $O]::uuid[])', 'admin_plans', 'opened', 'member_roles', 'member', null, '{}'),
    ('staff', 'select public.admin_plan_set($M, ''tier3'', now() + interval ''30 days'')', 'admin_plan_set', 'changed', 'member_roles', 'member', '$M', null),
    ('staff', 'select public.admin_plan_extra_set($M, 1, 2)', 'admin_plan_extra_set', 'changed', 'member_roles', 'member', '$M', null),
    ('super', 'select public.admin_plan_limit_set(''free'', ''boards'', 2, null, ''month'')', 'admin_plan_limit_set', 'changed', 'plan_limits', 'plan_limit', null, null),
    ('staff', 'select public.admin_clear_photo($M)', 'admin_clear_photo', 'changed', 'member', 'member', '$M', '{}'),
    ('super', 'select public.admin_rename_business($B, ''zzlog_renamed'')', 'admin_rename_business', 'changed', 'business', 'business', '$B', '{}'),
    ('staff', 'select public.admin_feedback_page(''all'', p_q => ''Zzlog message'')', 'admin_feedback_page', 'opened', 'support', 'message', null, '{"status": "all", "source": null, "tag": null, "q": true}'),
    ('staff', 'select public.admin_feedback()', 'admin_feedback', 'opened', 'support', 'message', null, null),
    ('staff', 'select public.admin_feedback_set($F, ''planned'', true)', 'admin_feedback_set', 'changed', 'support', 'message', '$F', '{"status": "planned", "read": true, "replied": null}'),
    ('staff', 'select public.admin_feedback_tag($F, ''Zzlog first tag'')', 'admin_feedback_tag', 'changed', 'support', 'message', '$F', '{"tag": "$T", "on": true}'),
    ('staff', 'select public.admin_feedback_tag($F, ''Zzlog third tag'')', 'admin_feedback_tag', 'changed', 'support', 'message', '$F', null),
    ('staff', 'select public.admin_feedback_tag_edit($T, null, ''feature'')', 'admin_feedback_tag_edit', 'changed', 'support', 'tag', '$T', '{"into": null, "kind": "feature"}'),
    ('staff', 'select public.admin_feedback_tag_edit($T, $U)', 'admin_feedback_tag_edit', 'changed', 'support', 'tag', '$T', '{"into": "$U", "kind": null}'),
    ('staff', 'select public.admin_wire_pen_page(''drafts'', ''zzlog'')', 'admin_wire_pen_page', 'opened', 'wires_in', 'wire_email', null, '{"tab": "drafts", "q": true}'),
    ('staff', 'select public.admin_wire_pen(''drafts'')', 'admin_wire_pen', 'opened', 'wires_in', 'wire_email', null, '{"tab": "drafts"}'),
    ('staff', 'select public.admin_wire_item($P)', 'admin_wire_item', 'opened', 'wires_in', 'wire_email', '$P', '{"id": "$P"}'),
    ('staff', 'select public.admin_wire_raw_path($P)', 'admin_wire_raw_path', 'opened', 'wires_in', 'wire_email', '$P', '{"id": "$P"}'),
    ('staff', 'select public.admin_wire_business_suggest($P, ''Zzlog'')', 'admin_wire_business_suggest', 'opened', 'wires_in', 'business', null, '{"sender": "$P", "q": true}'),
    ('staff', 'select public.admin_wire_claims()', 'admin_wire_claims', 'opened', 'claims', 'claim', null, '{"status": "needs_admin"}'),
    ('staff', 'select public.admin_wire_claims_page(''all'', ''zzlog'')', 'admin_wire_claims_page', 'opened', 'claims', 'claim', null, '{"status": "all", "q": true}'),
    ('staff', 'select public.admin_wire_cover(''newest'', ''Zzlog wire'')', 'admin_wire_cover', 'opened', 'cover', 'wire', null, '{"q": true}'),
    ('staff', 'select public.admin_wire_covers_past()', 'admin_wire_covers_past', 'opened', 'cover', 'wire', null, '{"before": null}'),
    ('staff', 'select public.admin_taste_makers()', 'admin_taste_makers', 'opened', 'taste_makers', 'member', null, '{"days": 90, "filter": "untagged"}'),
    ('staff', 'select public.wire_sender_stats($B)', 'wire_sender_stats', 'opened', 'business_wires', 'business', '$B', '{}'),
    ('staff', 'select public.wire_promo_stats($P)', 'wire_promo_stats', 'opened', 'business_wires', 'wire', '$P', '{"business": "$B"}'),
    ('staff', 'select public.wire_promo_people($P)', 'wire_promo_people', 'opened', 'business_wires', 'wire', '$P', '{"promo": "$P", "kind": "into_it"}'),
    ('staff', 'select public.wire_stats_export($B, ''reactions'')', 'wire_stats_export', 'downloaded', 'business_wires', 'business', '$B', '{"business": "$B", "kind": "reactions", "promo": null}'),
    ('staff', 'select public.admin_stats(''2026-12-01'', ''2026-12-29'', '' Lima '')', 'admin_stats', 'opened', 'stats', 'stats', null, '{"from": "2026-12-01", "to": "2026-12-29", "city": true}'),
    ('super', 'select public.admin_stats_file(''2026-12-01'', ''2026-12-29'')', 'stats_download', 'downloaded', 'stats', 'stats', null, '{"from": "2026-12-01", "to": "2026-12-29", "city": null}'),
    ('super', 'select public.admin_audit()', 'admin_audit', 'opened', 'admin_log', 'log_line', null, '{}');
  update zzlog_case k set thing_id = (select v.id from (values ('$1', s1::text), ('$2', s2::text), ('$K', akey), ('$E', evt::text), ('$M', mem::text), ('$O', own::text), ('$B', biz::text), ('$F', fb::text),
      ('$T', tg::text), ('$P', promo::text)) v(k, id) where v.k = k.thing_id) where k.thing_id is not null;
  for r in select * from (values ('$1', s1::text), ('$2', s2::text), ('$3', s3::text), ('$K', akey), ('$E', evt::text), ('$M', mem::text), ('$O', own::text), ('$B', biz::text), ('$F', fb::text),
      ('$T', tg::text), ('$U', tg2::text), ('$P', promo::text)) v(k, id) loop
    update zzlog_case set stmt = replace(stmt, r.k, quote_literal(r.id)), facts = replace(facts::text, r.k, r.id)::jsonb where true;
  end loop;
  insert into public.member_roles (profile_id, role) values (own, 'taste_maker');

  -- 3. refused, and no row --------------------------------------------------------------------------------------
  select count(*) into n0 from private.admin_audit;
  for c in select * from zzlog_case order by nr loop
    for who in select * from (values ('a stranger', cl_any, true), ('a member', cl_mem, true), ('an admin without the code', cl_non, true), ('a staff admin', cl_sta, c.kind <> 'staff'),
        ('a super admin who isn''t the office account', cl_sup, c.kind = 'office')) v(name, cl, tried) where v.tried loop
      x := pg_temp.zzlog_call(who.cl, c.stmt);
      if x ~ '^err (42501 permission denied|(P0001|42501) (admins only|super admin only|team only|not allowed)$)' then ok := ok + 1;
      else problems := problems || (who.name || ' wasn''t refused by ' || c.stmt || ': ' || left(x, 90)); end if;
    end loop;
  end loop;
  select count(*) into n from private.admin_audit;
  if n = n0 then ok := ok + 1; else problems := problems || format('the refused calls left %s rows', n - n0); end if;

  -- 4. no row, no answer and no change --------------------------------------------------------------------------
  alter table private.admin_audit add constraint zzlog_shut check (action is null) not valid;
  for c in select * from zzlog_case order by nr loop
    x := pg_temp.zzlog_call(case c.kind when 'staff' then cl_sta when 'super' then cl_sup else cl_off end, c.stmt, true);
    if x like 'err 23514 %zzlog_shut%' then ok := ok + 1; else problems := problems || ('went on without its row: ' || c.stmt || ': ' || left(x, 90)); end if;
  end loop;
  alter table private.admin_audit drop constraint zzlog_shut;

  -- 5. one row each, and what is in it --------------------------------------------------------------------------
  for c in select * from zzlog_case order by nr loop
    select coalesce(max(id), 0) into n0 from private.admin_audit;
    x := pg_temp.zzlog_call(case c.kind when 'staff' then cl_sta when 'super' then cl_sup else cl_off end, c.stmt);
    select count(*) into n from private.admin_audit where id > n0;
    if x not like 'ok %' or n <> 1 then problems := problems || format('%s left %s rows: %s', c.stmt, n, left(x, 90)); continue; end if;
    select * into r from private.admin_audit where id > n0;
    if (r.actor, r.action, r.did, r.page, r.thing) = (case c.kind when 'staff' then sta when 'super' then sup else off end, c.action, c.did, c.page, c.thing)
       and r.thing_id is not distinct from c.thing_id and (c.facts is null or r.args = c.facts) then ok := ok + 1;
    else problems := problems || format('%s left the wrong row: %s', c.stmt, to_jsonb(r)); end if;
    if to_jsonb(r)::text !~* 'zzlog|@|example' and not exists (select 1 from jsonb_path_query(r.args, 'strict $.** ? (@.type() == "string")') v
         where v #>> '{}' !~ '^([a-z0-9_]+|[0-9a-f-]{36}|\d{4}-\d\d-\d\d(T.*)?)$') then ok := ok + 1;
    else problems := problems || format('%s left more than ids: %s', c.stmt, to_jsonb(r)); end if;
    -- an action name the list for older rows knows says the same there
    select * into who from private.admin_log_names(r.action, r.args);
    if who.did is null or (who.did, who.page, who.thing) = (r.did, r.page, r.thing) then ok := ok + 1;
    else problems := problems || (r.action || ' says something else in private.admin_log_names'); end if;
  end loop;
  -- what those calls did is done
  if (select s.approved from public.signups s where s.id = s1) and exists (select 1 from public.member_roles where profile_id = mem and role = 'staff')
     and not exists (select 1 from public.member_roles where profile_id = own and role = 'taste_maker') and (select cleared_by = sup from public.email_blocks where md5(email) = akey)
     and (select avatar_path is null from public.profiles where id = mem) and (select handle = 'zzlog_renamed' from public.businesses where id = biz)
     and (select status = 'planned' from public.feedback where id = fb) and not exists (select 1 from public.feedback_tags where id = tg) then ok := ok + 1;
  else problems := problems || 'a change with its row wasn''t made'::text; end if;

  -- 6. no row ---------------------------------------------------------------------------------------------------
  for r in select * from (values
      ('the team', cl_tea, 'select public.wire_sender_stats($B)'), ('the team', cl_tea, 'select public.wire_promo_stats($P)'), ('the team', cl_tea, 'select public.wire_promo_people($P)'),
      ('the team', cl_tea, 'select public.wire_stats_export($B, ''reactions'')'),
      ('an admin on the team', cl_adt, 'select public.wire_sender_stats($B)'), ('an admin on the team', cl_adt, 'select public.wire_promo_stats($P)'),
      ('an admin on the team', cl_adt, 'select public.wire_promo_people($P)'), ('an admin on the team', cl_adt, 'select public.wire_stats_export($B, ''reactions'')'),
      ('a role they have', cl_sta, 'select public.admin_set_role($M, ''moderator'', true)'), ('a role they don''t have', cl_sta, 'select public.admin_set_role($M, ''taste_maker'', false)'),
      ('an address cleared already', cl_sup, 'select public.admin_email_block_clear($K)'), ('a message that isn''t there', cl_sta, 'select public.admin_feedback_set($N, ''done'')'),
      ('a tag that isn''t there', cl_sta, 'select public.admin_feedback_tag_edit($N, null, ''subject'')'), ('a person who isn''t there', cl_sta, 'select public.admin_clear_photo($N)'),
      ('Jobs', cl_sta, 'select public.admin_jobs()'), ('the wire''s counts', cl_sta, 'select public.admin_wire_counts()'), ('a missing private event', cl_off, 'select public.admin_event_open($N)')) v(what, cl, stmt) loop
    select count(*) into n0 from private.admin_audit;
    x := pg_temp.zzlog_call(r.cl, replace(replace(replace(replace(replace(r.stmt, '$B', quote_literal(biz)), '$P', quote_literal(promo)), '$M', quote_literal(mem)), '$K', quote_literal(akey)), '$N', quote_literal(gen_random_uuid())));
    select count(*) into n from private.admin_audit;
    if x like 'ok %' and n = n0 then ok := ok + 1; else problems := problems || format('%s, %s: %s rows, %s', r.what, r.stmt, n - n0, left(x, 90)); end if;
  end loop;
  select count(*) into n0 from private.admin_audit;
  x := pg_temp.zzlog_call(cl_sta, format('select public.admin_wire_take_down(%L, ''-'')', prm2));
  if x like 'ok %' and (select count(*) from private.admin_audit) = n0 and exists (select 1 from public.wire_audit where actor = sta and action = 'take_down' and target_id = prm2) then ok := ok + 1;
  else problems := problems || ('a wire decision: ' || left(x, 90)); end if;

  -- 7. rows from before -----------------------------------------------------------------------------------------
  select string_agg(o.action, ', ') into x from zzlog_old o where not exists (select 1 from private.admin_audit a where a.actor = o.actor and a.action = o.action and a.args = o.args and a.at = o.at
    and a.did is not distinct from o.did and a.page is not distinct from o.page and a.thing is not distinct from o.thing and a.thing_id is not distinct from o.thing_id);
  if x is null and (select count(*) from zzlog_old) = 27 then ok := ok + 1; else problems := problems || ('rows from before, wrong or changed: ' || coalesce(x, 'not seeded')); end if;
  perform set_config('request.jwt.claims', cl_sup, true); set local role authenticated;
  j := public.admin_audit(null, 500);
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if j @> '[{"action": "zzlog_unknown"}, {"action": "event_open"}, {"action": "admin_set_role"}]' then ok := ok + 1; else problems := problems || 'the log''s reader leaves out an action'::text; end if;

  -- 8. thirteen months ------------------------------------------------------------------------------------------
  insert into private.admin_audit (actor, action, args, at) values (sta, 'zzlog_old', '{}', now() - interval '13 months' - interval '1 day'), (sta, 'zzlog_kept', '{}', now() - interval '12 months');
  create temp table zzlog_wire (action text, by_who uuid, detail jsonb, goes boolean);
  insert into zzlog_wire values ('publish', sta, null, true), ('publish', null, null, true), ('publish', tea, '{"by": "business"}', false), ('publish', adt, '{"by": "business"}', false),
    ('take_down', sta, '{"reason": "-"}', true), ('take_down', tea, '{"by": "business", "was": "draft"}', false), ('claim_approved', sta, '{}', true), ('claim_approved', null, '{}', false),
    ('claim_turned_down', sta, '{}', true), ('cover_set', sta, '{}', true), ('cover_auto', null, '{}', false), ('attach_business', sta, '{}', true), ('approve_once', sta, '{}', true),
    ('approve_remember', sta, '{}', true), ('reject', sta, '{}', true), ('reject_block', sta, '{}', true), ('auto_publish_on', sup, null, true), ('auto_publish_off', sup, null, true), ('weekly_on', sup, null, true),
    ('weekly_off', sup, null, true), ('auto_published', null, '{}', false), ('claim_start', mem, '{}', false), ('claim_vouched', adt, '{}', false), ('claim_refused', adt, '{}', false), ('claim_confirmed', null, '{}', false),
    ('sender_not_us', null, null, false), ('create', tea, '{}', false), ('edit', adt, '{}', false), ('look', adt, '{}', false), ('types', tea, '{}', false), ('downloads_on', tea, null, false), ('address_new', tea, '{}', false);
  insert into public.wire_audit (actor, action, target_kind, target_id, detail, at)
    select w.by_who, w.action, 'zzlog', gen_random_uuid(), w.detail, d.at from zzlog_wire w cross join (values (now() - interval '13 months' - interval '1 day'), (now() - interval '12 months')) d(at);
  -- a run that fails: every line stays, and Jobs and emails says so
  create or replace function pg_temp.zzlog_stop() returns trigger language plpgsql as $zz$ begin raise exception 'zzlog stop'; end $zz$;
  create trigger zzlog_stop before delete on public.wire_audit for each row execute function pg_temp.zzlog_stop();
  perform private.admin_log_prune();
  drop trigger zzlog_stop on public.wire_audit;
  x := pg_temp.zzlog_call(cl_sta, 'select public.admin_jobs()');
  if exists (select 1 from private.admin_audit where action = 'zzlog_old') and (select count(*) from public.wire_audit where target_kind = 'zzlog') = 2 * (select count(*) from zzlog_wire)
     and exists (select 1 from jsonb_array_elements(substr(x, 4)::jsonb -> 'jobs') v where v ->> 'job' = 'admin-log-prune' and v -> 'ok' = 'false'::jsonb and v ->> 'problem' like 'old lines not deleted%') then ok := ok + 1;
  else problems := problems || ('a run that failed: ' || left(x, 200)); end if;
  n := private.admin_log_prune();
  if not exists (select 1 from private.admin_audit where action = 'zzlog_old') and exists (select 1 from private.admin_audit where action = 'zzlog_kept')
     and not exists (select 1 from private.admin_audit where at < now() - interval '13 months') and n >= 1 + (select count(*) from zzlog_wire where goes) then ok := ok + 1;
  else problems := problems || format('the log after the nightly delete (%s went)', n); end if;
  select string_agg(w.action || case when w.goes then ' stayed' else ' went' end, ', ') into x from zzlog_wire w
  where w.goes = exists (select 1 from public.wire_audit a where a.target_kind = 'zzlog' and a.action = w.action and a.actor is not distinct from w.by_who and a.detail is not distinct from w.detail and a.at < now() - interval '13 months');
  if x is null then ok := ok + 1; else problems := problems || ('the wire''s old lines: ' || x); end if;
  if (select count(*) from public.wire_audit where target_kind = 'zzlog' and at > now() - interval '13 months') = (select count(*) from zzlog_wire) then ok := ok + 1;
  else problems := problems || 'a wire line of twelve months went'::text; end if;
  x := pg_temp.zzlog_call(cl_sta, 'select public.admin_jobs()');
  if exists (select 1 from jsonb_array_elements(substr(x, 4)::jsonb -> 'jobs') v where v ->> 'job' = 'admin-log-prune' and v -> 'ok' = 'true'::jsonb) then ok := ok + 1;
  else problems := problems || ('the run isn''t on Jobs and emails: ' || left(x, 200)); end if;
  -- the job, once somebody has turned it on
  if not exists (select 1 from cron.job where command ~ 'admin_log_prune' and not (jobname = 'admin-log-prune' and schedule = '33 15 * * *' and btrim(command, ' ;') = 'select private.admin_log_prune()')) then ok := ok + 1;
  else problems := problems || 'the nightly job isn''t as agreed'::text; end if;
