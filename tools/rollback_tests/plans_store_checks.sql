-- Checks for the plans_store migration (new look, ticket 81): the plans, their limits, a plan given by hand, and the
-- question asked before something new is started.
-- The cast: Mia and Max, members; Sue, a super admin; Stan, a staff admin; Fay, a former member; the office account.
-- Holds on a database that already has the migration. A limit somebody has changed since is skipped, never a failure.
-- Nothing here is kept.
-- declare: mia uuid; max_ uuid; sue uuid; stan uuid; fay uuid; bo uuid; cl_mia text; cl_max text; cl_sue text; cl_stan text; cl_stan_old text; r record; x jsonb; y jsonb; n int; n2 int; a0 bigint; m0 bigint; txt text; before_rows text; w text; bid uuid; first_seeded timestamptz; lim record;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- one call as someone (cl null is a stranger): its answer, or {"refused": <message>}
  create or replace function pg_temp.zz81_call(cl text, q text) returns jsonb language plpgsql as $zz$
  declare r jsonb;
  begin
    begin
      perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
      if cl is null then set local role anon; else set local role authenticated; end if;
      execute 'select to_jsonb(' || q || ')' into r;
      reset role;
    exception when raise_exception or insufficient_privilege or invalid_parameter_value or check_violation then
      r := jsonb_build_object('refused', sqlerrm);
    end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return r;
  end $zz$;
  -- claims: signed in, with an authenticator code or without
  create or replace function pg_temp.zz81_claims(who uuid, coded boolean) returns text language sql as $zz$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', case when coded then 'aal2' else 'aal1' end,
      'amr', json_build_array(json_build_object('method', case when coded then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text $zz$;

  mia := pg_temp.test_member('zz81.mia', 'Mia', 'Zzplans');
  max_ := pg_temp.test_member('zz81.max', 'Max', 'Zzplans');
  sue := pg_temp.test_member('zz81.sue', 'Sue', 'Zzplans');
  stan := pg_temp.test_member('zz81.stan', 'Stan', 'Zzplans');
  fay := pg_temp.test_member('zz81.fay', 'Fay', 'Zzplans');
  insert into private.admins (user_id, kind) values (sue, 'super'), (stan, 'staff');
  delete from auth.users where id = fay;
  bo := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', bo, 'authenticated', 'authenticated', 'zz81.office@example.test', now(), '{}', '{}', now(), now());
  perform private.make_backoffice_admin(bo);
  cl_mia := pg_temp.zz81_claims(mia, true);   -- with a code, so only the admin list keeps her out
  cl_max := pg_temp.zz81_claims(max_, false);
  cl_sue := pg_temp.zz81_claims(sue, true);
  cl_stan := pg_temp.zz81_claims(stan, true);
  cl_stan_old := pg_temp.zz81_claims(stan, false);

  -- 1. the five plans and every limit
  begin
    select string_agg(key, ' ' order by sort) into txt from private.plans where key in ('free', 'tier1', 'tier2', 'tier3', 'team');
    if txt = 'free tier1 tier2 tier3 team' then ok := ok + 1; else problems := problems || ('the plans: ' || coalesce(txt, 'none')); end if;
    if (select count(*) from private.plans where is_default) = 1 and (select is_default from private.plans where key = 'tier1') then ok := ok + 1;
    else problems := problems || 'the default plan isn''t tier1 alone'::text; end if;
    begin
      insert into private.plans (key, sort, is_default) values ('zz81', 99, true);
      problems := problems || 'a second default plan was taken'::text;
    exception when unique_violation then ok := ok + 1; end;
    select count(*) into n from private.plan_limits where plan_key in ('free', 'tier1', 'tier2', 'tier3', 'team')
      and limit_key in ('businesses', 'team_places', 'groups', 'events', 'boards', 'wires', 'series_repeat', 'named_invites_out',
                        'contacts_off_app', 'lists', 'connect_any', 'read_all_wires', 'sell_tickets');
    if n = 65 then ok := ok + 1; else problems := problems || format('%s of 65 limits are there', n); end if;
    select min(updated_at) into first_seeded from private.plan_limits;
    -- n / yes / period of each, '-' where empty
    for r in select * from (values
      ('businesses',        '0/-/-',   '2/-/-',     '5/-/-',    '-/-/-', '-/-/-'),
      ('team_places',       '0/-/-',   '2/-/-',     '3/-/-',    '5/-/-', '5/-/-'),
      ('groups',            '0/-/-',   '1/-/-',     '3/-/-',    '5/-/-', '-/-/-'),
      ('events',            '0/-/-',   '2/-/-',     '5/-/-',    '-/-/-', '-/-/-'),
      ('boards',            '0/-/-',   '2/-/-',     '5/-/-',    '-/-/-', '-/-/-'),
      ('wires',             '0/-/-',   '1/-/month', '1/-/week', '-/-/-', '-/-/-'),
      ('series_repeat',     '-/no/-',  '-/yes/month', '-/yes/-', '-/yes/-', '-/yes/-'),
      ('named_invites_out', '10/-/-',  '-/-/-',     '-/-/-',    '-/-/-', '-/-/-'),
      ('contacts_off_app',  '-/no/-',  '-/yes/-',   '-/yes/-',  '-/yes/-', '-/yes/-'),
      ('lists',             '-/no/-',  '-/yes/-',   '-/yes/-',  '-/yes/-', '-/yes/-'),
      ('connect_any',       '-/no/-',  '-/yes/-',   '-/yes/-',  '-/yes/-', '-/yes/-'),
      ('read_all_wires',    '-/no/-',  '-/yes/-',   '-/yes/-',  '-/yes/-', '-/yes/-'),
      ('sell_tickets',      '-/no/-',  '-/yes/-',   '-/yes/-',  '-/yes/-', '-/yes/-')) v (k, free, tier1, tier2, tier3, team) loop
      select count(*) filter (where l.updated_at = first_seeded), count(*) filter (where l.updated_at = first_seeded and
          concat_ws('/', coalesce(l.n::text, '-'), case l.yes when true then 'yes' when false then 'no' else '-' end, coalesce(l.period, '-')) = to_jsonb(r) ->> l.plan_key)
        into n, n2 from private.plan_limits l where l.limit_key = r.k and l.plan_key in ('free', 'tier1', 'tier2', 'tier3', 'team');
      if n < 5 then skipped := skipped || (r.k || ': ' || (5 - n) || ' changed since'); end if;
      if n2 = n then ok := ok + 1; else problems := problems || format('%s: %s of %s are as seeded', r.k, n2, n); end if;
    end loop;
    n := 0;
    foreach w in array array['(''tier1'', ''zz81'', null, true, ''day'')', '(''tier1'', ''zz81'', 1, true, null)', '(''tier1'', ''zz81'', null, null, ''week'')',
                             '(''tier1'', ''zz81'', null, false, ''week'')', '(''tier1'', ''zz81'', -1, null, null)'] loop
      begin execute 'insert into private.plan_limits (plan_key, limit_key, n, yes, period) values ' || w; n := n + 1;
      exception when check_violation then null; end;
    end loop;
    if n = 0 then ok := ok + 1; else problems := problems || format('%s misshapen limits were taken', n); end if;
  exception when others then problems := problems || ('the plans and limits: ' || sqlerrm); end;

  -- 2. nobody reads or writes the tables or runs the private functions
  begin
    select string_agg(who || ' ' || p || ' ' || t, ', ') into txt from unnest(array['anon', 'authenticated']) who,
      unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) p,
      unnest(array['private.plans', 'private.plan_limits', 'private.member_plans']) t
    where has_table_privilege(who, t, p) or (p in ('SELECT', 'INSERT', 'UPDATE', 'REFERENCES') and has_any_column_privilege(who, t, p));
    if txt is null then ok := ok + 1; else problems := problems || ('table grants: ' || txt); end if;
    select count(*) into n from pg_class c where c.oid in ('private.plans'::regclass, 'private.plan_limits'::regclass, 'private.member_plans'::regclass)
      and c.relrowsecurity and not exists (select 1 from pg_policy p where p.polrelid = c.oid);
    if n = 3 then ok := ok + 1; else problems := problems || format('row security with no policy on %s of 3 tables', n); end if;
    select string_agg(who || ' ' || f, ', ') into txt from unnest(array['anon', 'authenticated']) who,
      unnest(array['private.may_start(uuid, text, uuid)', 'private.plan_of(uuid)', 'private.member_plan_newest(uuid)', 'private.member_plan_line(uuid)',
                   'private.member_plan_hold(uuid)']) f where has_function_privilege(who, f, 'execute');
    if txt is null then ok := ok + 1; else problems := problems || ('private functions open: ' || txt); end if;
    select string_agg(f, ', ') into txt from unnest(array['public.my_plan()', 'public.may_start(text, uuid)', 'public.admin_plans(uuid[])',
        'public.admin_plan_set(uuid, text, timestamp with time zone)', 'public.admin_plan_extra_set(uuid, integer, integer)',
        'public.admin_plan_limit_set(text, text, integer, boolean, text)']) f
      where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute');
    if txt is null then ok := ok + 1; else problems := problems || ('public functions, wrong grants: ' || txt); end if;
    if has_function_privilege('authenticated', 'private.may_make_business(uuid)', 'execute')
       and not has_function_privilege('anon', 'private.may_make_business(uuid)', 'execute')
    then ok := ok + 1; else problems := problems || 'may_make_business lost its grants'::text; end if;
    -- and tried for real, as a member and as a stranger
    n := 0; n2 := 0;
    foreach txt in array array[cl_max, null] loop
      foreach w in array array['select 1 from private.plans', 'select 1 from private.plan_limits', 'select 1 from private.member_plans',
          'insert into private.plans (key, sort) values (''zz81m'', 9)', 'insert into private.plan_limits (plan_key, limit_key, n) values (''free'', ''zz81m'', 9)',
          format('insert into private.member_plans (profile_id, plan_key, how) values (%L, ''tier3'', ''comp'')', max_),
          'update private.plans set sort = 9 where key = ''free''', 'update private.plan_limits set n = 9 where plan_key = ''free''',
          'update private.member_plans set until = null where id > 0', 'delete from private.plans where key = ''free''',
          'delete from private.plan_limits where plan_key = ''free''', 'delete from private.member_plans where id > 0',
          format('select private.may_start(%L, ''event'', null)', max_), format('select private.plan_of(%L)', max_)] loop
        n := n + 1;
        begin
          perform set_config('request.jwt.claims', coalesce(txt, '{"role":"anon"}'), true);
          if txt is null then set local role anon; else set local role authenticated; end if;
          execute w;
          reset role; problems := problems || (case when txt is null then 'a stranger: ' else 'a member: ' end || w);
        exception when insufficient_privilege then n2 := n2 + 1; end;
        reset role;
      end loop;
    end loop;
    if n = 28 and n2 = n then ok := ok + 1; else problems := problems || format('%s of %s direct tries were refused', n2, n); end if;
    perform set_config('request.jwt.claims', '{}', true);
  exception when others then reset role; problems := problems || ('who may: ' || sqlerrm); end;

  -- 3. nobody has a plan set by hand: no line, and the default
  begin
    select count(*) into n from private.member_plans where profile_id in (mia, max_, sue, stan, fay, bo);
    if n = 0 and pg_temp.zz81_call(cl_mia, 'public.my_plan()') is null and pg_temp.zz81_call(cl_max, 'public.my_plan()') is null then ok := ok + 1;
    else problems := problems || 'a new member has a plan row or a plan line'::text; end if;
    if private.plan_of(mia) = 'tier1' then ok := ok + 1; else problems := problems || ('no row counts as ' || coalesce(private.plan_of(mia), 'nothing')); end if;
  exception when others then problems := problems || ('no row: ' || sqlerrm); end;

  -- 4. refusals: nothing added, nothing logged
  begin
    select count(*) into m0 from private.member_plans;
    select count(*) into a0 from private.admin_audit where actor in (mia, max_, sue, stan) and action like 'admin\_plan%';
    for r in select * from (values
      ('a member sets a plan', cl_mia, format('public.admin_plan_set(%L, ''tier3'')', mia), 'admins only'),
      ('a member sets extras', cl_mia, format('public.admin_plan_extra_set(%L, 1, 1)', mia), 'admins only'),
      ('a member reads plans', cl_mia, format('public.admin_plans(array[%L]::uuid[])', max_), 'admins only'),
      ('a member sets a limit', cl_mia, 'public.admin_plan_limit_set(''free'', ''groups'', 9, null, null)', 'super admin only'),
      ('no code: sets a plan', cl_stan_old, format('public.admin_plan_set(%L, ''tier3'')', mia), 'admins only'),
      ('no code: sets extras', cl_stan_old, format('public.admin_plan_extra_set(%L, 1, 1)', mia), 'admins only'),
      ('no code: reads plans', cl_stan_old, format('public.admin_plans(array[%L]::uuid[])', max_), 'admins only'),
      ('staff sets a limit', cl_stan, 'public.admin_plan_limit_set(''free'', ''groups'', 9, null, null)', 'super admin only'),
      ('an unknown plan', cl_stan, format('public.admin_plan_set(%L, ''gold'')', mia), 'unknown plan'),
      ('an end date gone by', cl_stan, format('public.admin_plan_set(%L, ''tier2'', now() - interval ''1 minute'')', mia), 'the end date is in the past'),
      ('an end date with no plan', cl_stan, format('public.admin_plan_set(%L, null, now() + interval ''1 day'')', mia), 'an end date needs a plan'),
      ('a former member', cl_stan, format('public.admin_plan_set(%L, ''tier2'')', fay), 'this account can''t have a plan'),
      ('the office account', cl_stan, format('public.admin_plan_set(%L, ''tier2'')', bo), 'this account can''t have a plan'),
      ('nobody', cl_stan, format('public.admin_plan_set(%L, ''tier2'')', gen_random_uuid()), 'this account can''t have a plan'),
      ('extras for a former member', cl_stan, format('public.admin_plan_extra_set(%L, 1, 1)', fay), 'this account can''t have a plan'),
      ('101 extras', cl_stan, format('public.admin_plan_extra_set(%L, 101, 0)', mia), 'extras are from 0 to 100'),
      ('extras below none', cl_stan, format('public.admin_plan_extra_set(%L, 0, -1)', mia), 'extras are from 0 to 100'),
      ('a stranger sets a plan', null, format('public.admin_plan_set(%L, ''tier3'')', mia), 'permission denied for function admin_plan_set'),
      ('a stranger asks for a plan', null, 'public.my_plan()', 'permission denied for function my_plan'),
      ('a stranger asks may_start', null, 'public.may_start(''event'')', 'permission denied for function may_start')) v (what, cl, q, says) loop
      x := pg_temp.zz81_call(r.cl, r.q);
      if x ->> 'refused' = r.says then ok := ok + 1; else problems := problems || (r.what || ': ' || coalesce(x::text, 'no answer')); end if;
    end loop;
    if (select count(*) from private.member_plans) = m0
       and (select count(*) from private.admin_audit where actor in (mia, max_, sue, stan) and action like 'admin\_plan%') = a0
    then ok := ok + 1; else problems := problems || 'a refused call left a row'::text; end if;
  exception when others then problems := problems || ('refusals: ' || sqlerrm); end;

  -- 5. set by hand: extras first (no plan yet), then a plan with an end, then another, then none. One row and one log
  -- line each, no earlier row changed, and the member's own line follows
  begin
    for r in select * from (values
      (1, cl_stan, format('public.admin_plan_extra_set(%L, 2, 1)', mia), 'admin_plan_extra_set',
        '{"from": {"businesses": 0, "team_places": 0}, "to": {"businesses": 2, "team_places": 1}}'::jsonb, null, null, 2, 1, 'tier1'),
      (2, cl_stan, format('public.admin_plan_set(%L, ''tier2'', %L)', mia, now() + interval '30 days'), 'admin_plan_set',
        jsonb_build_object('from', null, 'to', 'tier2', 'until', now() + interval '30 days'), 'tier2', now() + interval '30 days', 2, 1, 'tier2'),
      (3, cl_sue, format('public.admin_plan_extra_set(%L, 0, 4)', mia), 'admin_plan_extra_set',
        '{"from": {"businesses": 2, "team_places": 1}, "to": {"businesses": 0, "team_places": 4}}'::jsonb, 'tier2', now() + interval '30 days', 0, 4, 'tier2'),
      (4, cl_sue, format('public.admin_plan_set(%L, ''free'')', mia), 'admin_plan_set',
        '{"from": "tier2", "to": "free", "until": null}'::jsonb, 'free', null, 0, 4, 'free'),
      (5, cl_stan, format('public.admin_plan_set(%L, null)', mia), 'admin_plan_set',
        '{"from": "free", "to": null, "until": null}'::jsonb, null, null, 0, 4, 'tier1')) v (step, cl, q, action, args, plan, until, eb, et, counts) order by 1 loop
      select coalesce(string_agg(to_jsonb(m)::text, '|' order by m.id), '') into before_rows from private.member_plans m;
      select count(*) into m0 from private.member_plans;
      select coalesce(max(id), 0) into a0 from private.admin_audit;
      x := pg_temp.zz81_call(r.cl, r.q);
      if x ->> 'plan' is not distinct from r.plan and (x ->> 'until')::timestamptz is not distinct from r.until
         and (x ->> 'extra_businesses')::int = r.eb and (x ->> 'extra_team_places')::int = r.et
         and x ->> 'how' is not distinct from (case when r.plan is not null then 'comp' end)
      then ok := ok + 1; else problems := problems || format('step %s: answered %s', r.step, x); end if;
      if (select count(*) from private.member_plans) = m0 + 1
         and (select string_agg(q.t, '|' order by q.id) from (select m.id, to_jsonb(m)::text as t from private.member_plans m order by m.id limit m0) q)
             is not distinct from nullif(before_rows, '')
      then ok := ok + 1; else problems := problems || format('step %s: not exactly one new row, or an earlier one changed', r.step); end if;
      select count(*), min(a.args::text)::jsonb into n, y from private.admin_audit a
        where a.id > a0 and a.action = r.action and a.actor = (r.cl::jsonb ->> 'sub')::uuid;
      if n = 1 and y ->> 'profile' = mia::text and (y - 'profile' - 'until') = (r.args - 'until')
         and (y ->> 'until')::timestamptz is not distinct from (r.args ->> 'until')::timestamptz
      then ok := ok + 1; else problems := problems || format('step %s: logged %s times, %s', r.step, n, y); end if;
      x := pg_temp.zz81_call(cl_mia, 'public.my_plan()');
      if (r.plan is null and x is null)
         or (array(select jsonb_object_keys(x) order by 1) = array['from', 'how', 'plan', 'until'] and x ->> 'plan' = r.plan and x ->> 'how' = 'comp'
             and (x ->> 'until')::timestamptz is not distinct from r.until and (x ->> 'from')::timestamptz = now())
      then ok := ok + 1; else problems := problems || format('step %s: her own line is %s', r.step, x); end if;
      if private.plan_of(mia) = r.counts then ok := ok + 1; else problems := problems || format('step %s: counts as %s', r.step, private.plan_of(mia)); end if;
      if pg_temp.zz81_call(cl_max, 'public.my_plan()') is null then ok := ok + 1; else problems := problems || format('step %s: Max sees a plan that isn''t his', r.step); end if;
    end loop;
  exception when others then problems := problems || ('set by hand: ' || sqlerrm); end;

  -- 6. a plan whose end has passed: no line, and back to the default. Max's own row beside it
  begin
    insert into private.member_plans (profile_id, plan_key, how, starts_at, until, set_by, set_at)
    values (mia, 'tier3', 'comp', now() - interval '60 days', now() - interval '1 day', sue, clock_timestamp()),
           (max_, 'team', 'comp', now(), null, sue, clock_timestamp());
    if pg_temp.zz81_call(cl_mia, 'public.my_plan()') is null and private.plan_of(mia) = 'tier1' then ok := ok + 1;
    else problems := problems || 'a plan that has ended still counts or shows'::text; end if;
    if pg_temp.zz81_call(cl_max, 'public.my_plan()') ->> 'plan' = 'team' and private.plan_of(max_) = 'team' then ok := ok + 1;
    else problems := problems || 'Max doesn''t see his own plan'::text; end if;
    begin
      insert into private.member_plans (profile_id, plan_key) values (max_, 'tier1');
      problems := problems || 'a plan with no word on how was taken'::text;
    exception when check_violation then ok := ok + 1; end;
  exception when others then problems := problems || ('a plan that has ended: ' || sqlerrm); end;

  -- 7. what an admin reads: the people asked for who have a row, who set it, and who can't be given one
  begin
    select coalesce(max(id), 0) into a0 from private.admin_audit;
    x := pg_temp.zz81_call(cl_stan, format('public.admin_plans(array[%L, %L, %L, %L]::uuid[])', max_, sue, fay, bo));
    if x -> 'plans' @> '["free", "tier1", "tier2", "tier3", "team"]' and x -> 'plans' ->> 0 = 'free' then ok := ok + 1; else problems := problems || ('admin_plans, the plans: ' || x::text); end if;
    if jsonb_array_length(x -> 'people') = 1 and x -> 'people' -> 0 ->> 'profile_id' = max_::text and x -> 'people' -> 0 ->> 'plan' = 'team'
       and x -> 'people' -> 0 -> 'set_by' = '{"first_name": "Sue", "last_name": "Zzplans"}'
    then ok := ok + 1; else problems := problems || ('admin_plans, the people: ' || (x -> 'people')::text); end if;
    if jsonb_array_length(x -> 'none') = 2 and x -> 'none' ? fay::text and x -> 'none' ? bo::text then ok := ok + 1;
    else problems := problems || ('admin_plans, who can''t have one: ' || (x -> 'none')::text); end if;
    if (select count(*) from private.admin_audit where id > a0 and actor = stan and action = 'admin_plans' and args = '{}') = 1 then ok := ok + 1;
    else problems := problems || 'admin_plans isn''t logged once, with nobody named'::text; end if;
  exception when others then problems := problems || ('admin_plans: ' || sqlerrm); end;

  -- 8. a limit, by the super admin: one row, logged with what it was; a count can't become a yes or no
  begin
    select * into lim from private.plan_limits where plan_key = 'tier2' and limit_key = 'wires';
    select coalesce(max(id), 0) into a0 from private.admin_audit;
    x := pg_temp.zz81_call(cl_sue, 'public.admin_plan_limit_set(''tier2'', ''wires'', 7, null, ''month'')');
    if (select count(*) from private.plan_limits l where l.plan_key = 'tier2' and l.limit_key = 'wires' and l.n = 7 and l.yes is null and l.period = 'month') = 1
       and x ->> 'refused' is null
    then ok := ok + 1; else problems := problems || ('the super admin''s limit: ' || coalesce(x::text, 'no answer')); end if;
    select count(*), min(a.args::text)::jsonb into n, y from private.admin_audit a where a.id > a0 and a.actor = sue and a.action = 'admin_plan_limit_set';
    if n = 1 and y = jsonb_build_object('plan', 'tier2', 'limit', 'wires', 'from', jsonb_build_object('n', lim.n, 'yes', lim.yes, 'period', lim.period),
                                        'to', jsonb_build_object('n', 7, 'yes', null, 'period', 'month'))
    then ok := ok + 1; else problems := problems || format('the limit: logged %s times, %s', n, y); end if;
    x := pg_temp.zz81_call(cl_sue, 'public.admin_plan_limit_set(''tier2'', ''wires'', null, true, null)');
    y := pg_temp.zz81_call(cl_sue, 'public.admin_plan_limit_set(''tier2'', ''zz81'', 1, null, null)');
    if x ->> 'refused' = 'this limit is a count' and y ->> 'refused' = 'unknown plan or limit' then ok := ok + 1;
    else problems := problems || format('a wrong limit: %s, %s', x, y); end if;
  exception when others then problems := problems || ('a limit: ' || sqlerrm); end;
-- migration again
  begin
    if (select l.n from private.plan_limits l where l.plan_key = 'tier2' and l.limit_key = 'wires') = 7 then ok := ok + 1;
    else problems := problems || 'a second run put a changed limit back'::text; end if;
  exception when others then problems := problems || ('the second run: ' || sqlerrm); end;

  -- 8b. when an account is deleted: the plan they were given goes, one they set for someone else stays
  if (select string_agg(fr.col || ' ' || fr.action, ', ' order by fr.col) from private.former_member_rules fr where fr.tbl = 'private.member_plans')
     = 'profile_id delete, set_by keep' then ok := ok + 1;
  else problems := problems || 'former_member_rules: the two rules for member_plans are missing or changed'::text; end if;

  -- 9. may this member start it: yes to each, with a business and without; a word it doesn't know is an error
  begin
    bid := gen_random_uuid();
    foreach w in array array['business', 'office', 'event', 'series', 'board', 'group', 'team_invite', 'event_invite', 'list', 'contact', 'wire', 'organizer'] loop
      if pg_temp.zz81_call(cl_max, format('public.may_start(%L)', w)) = '{"ok": true}'
         and pg_temp.zz81_call(cl_max, format('public.may_start(%L, %L)', w, bid)) = '{"ok": true}'
      then ok := ok + 1; else problems := problems || ('may_start: ' || w); end if;
    end loop;
    if pg_temp.zz81_call(cl_max, 'public.may_start(''rsvp'')') ->> 'refused' like 'may_start: unknown%'
       and pg_temp.zz81_call(cl_max, 'public.may_start(null)') ->> 'refused' like 'may_start: unknown%'
    then ok := ok + 1; else problems := problems || 'may_start answered a word it doesn''t know'::text; end if;
  exception when others then problems := problems || ('may_start: ' || sqlerrm); end;

  -- 10. a member still makes a business and an office through the insert policy, and only in their own name
  begin
    perform set_config('request.jwt.claims', cl_max, true);
    set local role authenticated;
    insert into public.businesses (name, handle, created_by) values ('Zz81 Records', 'zz81' || substr(md5(random()::text), 1, 10), max_) returning id into bid;
    insert into public.businesses (name, handle, parent_id, created_by) values ('Zz81 Office', 'zz81' || substr(md5(random()::text), 1, 10), bid, max_);
    ok := ok + 1;
    begin
      insert into public.businesses (name, handle, created_by) values ('Zz81 Not his', 'zz81' || substr(md5(random()::text), 1, 10), mia);
      problems := problems || 'a business was made in someone else''s name'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if private.may_make_business(max_) and not private.may_make_business(null) and not private.may_make_business(gen_random_uuid()) then ok := ok + 1;
    else problems := problems || 'may_make_business: not as it was'::text; end if;
  exception when others then reset role; problems := problems || ('making a business: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
