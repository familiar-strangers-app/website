-- Checks for the admin_own_ability migration (new-look 126 part 1): every App admin function asks for its own ability.
-- The cast: Mem, a member; Sta, a staff admin; Sup, a super admin; Kit, an admin of a kind made for this test, which has
-- one ability at a time; Rol, a member with the `staff` member role; Own, who runs Zz126 Records; Tea, on its team; Rea,
-- who reacted to its wire and whom none of them may see in full.
-- zz126_case holds one line per call: the function it proves, the ability, how it is called (api: as the app does, as
-- `authenticated` or `anon`; in: an inner function, run by the block's owner with the caller's claims, as the function in
-- front of it does), what a refusal looks like for that function, and what somebody let in gets. An empty answer is an
-- answer: only the function's own refusal counts as one.
-- Every call is undone before the next, so one never changes another. Holds on a database that already has the migration:
-- a function that asks an ability and has no line here stops the quick check on its own branch
-- (tools/admin_ability_check.py); this test, which may run on a database ahead of its branch, names it under "skipped".
-- Run again when a kind of admin is added. Nothing here is kept.
-- declare: mem uuid; sta uuid; sup uuid; kit uuid; rol uuid; own uuid; tea uuid; rea uuid; biz uuid; promo uuid; fb uuid; brd uuid; c record; who record; a text; x text; y text; src text; rule text; cur date; f date; j jsonb; cl_mem text; cl_sta text; cl_sup text; cl_kit text; cl_off text; cl_rol text; cl_tea text; cl_any text := '{"role":"anon"}'; keep text[]; asked text[]; n int; pass boolean;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- one call, undone whatever it answers: 'ok <answer>' (ok null for none) or 'err <state> <message>'
  create or replace function pg_temp.zz126_call(cl text, how text, stmt text, out res text) language plpgsql as $zz$
  declare v text;
  begin
    begin
      perform set_config('request.jwt.claims', cl, true);
      if how = 'api' and cl like '%"anon"%' then set local role anon; elsif how = 'api' then set local role authenticated; end if;
      execute stmt into v;
      raise exception using message = 'zz126 ok ' || coalesce(v, 'null');
    exception when others then
      res := case when sqlerrm like 'zz126 ok %' then substr(sqlerrm, 7) else 'err ' || sqlstate || ' ' || sqlerrm end;
    end;
  end $zz$;
  create or replace function pg_temp.zz126_claims(who uuid, code boolean, out cl text) language sql as $zz$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', case when code then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text $zz$;

  mem := pg_temp.test_member('zz126.mem', 'Mem');
  sta := pg_temp.test_member('zz126.sta', 'Sta');
  sup := pg_temp.test_member('zz126.sup', 'Sup');
  kit := pg_temp.test_member('zz126.kit', 'Kit');
  rol := pg_temp.test_member('zz126.rol', 'Rol');
  own := pg_temp.test_member('zz126.own', 'Own', p_business => 'Zz126 Records');
  tea := pg_temp.test_member('zz126.tea', 'Tea');
  rea := pg_temp.test_member('zz126.rea', 'Rea');
  perform set_config('request.jwt.claims', '{}', true);
  update public.profiles set find_level = 'exact' where id = rea;
  select id into biz from public.businesses where created_by = own;
  insert into public.business_members (business_id, profile_id, role) values (biz, tea, 'team');
  insert into public.wire_promos (business_id, state, title, audience, published_at) values (biz, 'published', 'Zz126 wire', 'open', now() - interval '1 day') returning id into promo;
  insert into public.wire_reactions (promo_id, profile_id, reaction) values (promo, rea, 'into_it');
  insert into public.feedback (profile_id, body) values (mem, 'Zz126 message') returning id into fb;
  insert into public.boards (slug, name, visibility, created_by) values ('zz126-board', 'Zz126 board', 'private', own) returning id into brd;
  insert into public.member_roles (profile_id, role) values (rol, 'staff');
  insert into private.admin_kinds (kind, label) values ('zz_onetwosix', 'Zz126');
  insert into private.admin_kind_can (kind, can) values ('zz_onetwosix', 'zz126_made_up');
  insert into private.admins (user_id, kind) values (sta, 'staff'), (sup, 'super'), (kit, 'zz_onetwosix');
  cl_mem := pg_temp.zz126_claims(mem, true);   -- a member may have an authenticator too
  cl_sta := pg_temp.zz126_claims(sta, true); cl_sup := pg_temp.zz126_claims(sup, true); cl_kit := pg_temp.zz126_claims(kit, true);
  cl_off := pg_temp.zz126_claims(sta, false); cl_rol := pg_temp.zz126_claims(rol, false); cl_tea := pg_temp.zz126_claims(tea, false);

  -- fn: the function whose gate this proves; staff: whether a staff admin is let in (super always is)
  create temp table zz126_case (fn text, can text, how text, stmt text, refused text, let_in text, staff boolean default true);
  insert into zz126_case (fn, can, how, stmt, refused, let_in) values
    ('public.admin_stats(date,date,text)', 'stats', 'api', 'public.admin_stats(current_date - 7, current_date)', 'err P0001 admins only', '^ok .*"tiles"'),
    ('public.admin_email_blocks_page(text,text,text,text,integer,integer)', 'block', 'api', 'public.admin_email_blocks_page()', 'err P0001 admins only', '^ok .*"counts"'),
    ('public.admin_request_flags()', 'directory', 'api', 'public.admin_request_flags()', 'err 42501 not allowed', '^ok .*"rules"'),
    ('public.admin_jobs()', 'jobs', 'api', 'public.admin_jobs()', 'err 42501 not allowed', '^ok .*"jobs"'),
    ('public.admin_feedback_set(uuid,text,boolean,boolean)', 'feedback', 'api', 'public.admin_feedback_set($F, ''done'')', 'err P0001 admins only', '^ok $'),
    ('public.admin_feedback_tag(uuid,text,text,boolean)', 'feedback', 'api', 'public.admin_feedback_tag($F, ''Zz126 tag'')', 'err P0001 admins only', '^ok [0-9a-f-]{36}$'),
    ('public.admin_feedback_tag_edit(uuid,uuid,text)', 'feedback', 'api', 'public.admin_feedback_tag_edit($N, null, ''subject'')', 'err P0001 admins only', '^ok $'),
    ('public.admin_clear_photo(uuid)', 'photos', 'api', 'public.admin_clear_photo($M)', 'err P0001 not allowed', '^ok $'),
    ('public.admin_wire_counts()', 'wire', 'api', 'public.admin_wire_counts()', 'err P0001 admins only', '^ok .*"failed_check"'),
    ('public.admin_wire_decide(uuid,text,uuid)', 'wire', 'api', 'public.admin_wire_decide($N, ''reject'')', 'err P0001 admins only', '^err P0001 not in the holding pen$'),
    ('public.admin_wire_publish(uuid)', 'wire', 'api', 'public.admin_wire_publish($N)', 'err P0001 admins only', '^err P0001 not a draft$'),
    ('public.admin_wire_take_down(uuid,text)', 'wire', 'api', 'public.admin_wire_take_down($P, ''zz126'')', 'err P0001 admins only', '^ok $'),
    ('public.admin_wire_business_suggest(uuid,text)', 'wire', 'api', 'public.admin_wire_business_suggest($N, ''Zz126'')', 'err P0001 admins only', '^ok .*Zz126 Records'),
    ('public.admin_wire_cover(text,text)', 'wire', 'api', 'public.admin_wire_cover()', 'err P0001 admins only', '^ok .*"candidates"'),
    ('public.admin_wire_cover_set(date,uuid,text)', 'wire', 'api', 'public.admin_wire_cover_set(null, null)', 'err P0001 admins only', '^err P0001 bad week$'),
    ('public.admin_wire_covers_past(date)', 'wire', 'api', 'public.admin_wire_covers_past()', 'err P0001 admins only', '^ok \['),
    ('public.admin_wire_settings()', 'wire', 'api', 'public.admin_wire_settings()', 'err P0001 admins only', '^ok .*"auto_publish"'),
    -- inner functions, each through the public one in front of it, then by itself
    ('private.admin_stats_inner(date,date,text)', 'stats', 'in', 'private.admin_stats_inner(current_date - 7, current_date)', 'err P0001 admins only', '^ok .*"tiles"'),
    ('private.admin_signups_inner()', 'signups', 'api', '(select count(*) from public.admin_signups())', 'err P0001 not allowed', '^ok [1-9]'),
    ('private.admin_signups_inner()', 'signups', 'in', '(select count(*) from private.admin_signups_inner())', 'err P0001 not allowed', '^ok [1-9]'),
    ('private.admin_feedback_inner(text,text,uuid)', 'feedback', 'api', 'public.admin_feedback()', 'err P0001 admins only', '^ok .*Zz126 message'),
    ('private.admin_feedback_inner(text,text,uuid)', 'feedback', 'in', 'private.admin_feedback_inner()', 'err P0001 admins only', '^ok .*Zz126 message'),
    ('private.admin_member_roles_inner(text)', 'roles', 'api', 'public.admin_member_roles(''Zzmember'')', 'err P0001 admins only', '^ok .*Zzmember'),
    ('private.admin_member_roles_inner(text)', 'roles', 'in', 'private.admin_member_roles_inner(''Zzmember'')', 'err P0001 admins only', '^ok .*Zzmember'),
    ('private.admin_email_blocks_inner()', 'block', 'api', 'public.admin_email_blocks()', 'err P0001 admins only', '^ok \['),
    ('private.admin_email_blocks_inner()', 'block', 'in', 'private.admin_email_blocks_inner()', 'err P0001 admins only', '^ok \['),
    ('private.admin_wire_claims_inner(text,timestamptz)', 'claims', 'api', 'public.admin_wire_claims()', 'err P0001 admins only', '^ok .*"needs_admin"'),
    ('private.admin_wire_claims_inner(text,timestamptz)', 'claims', 'in', 'private.admin_wire_claims_inner()', 'err P0001 admins only', '^ok .*"needs_admin"'),
    ('private.admin_wire_pen_inner(text,timestamptz)', 'wire', 'api', 'public.admin_wire_pen(''drafts'')', 'err P0001 admins only', '^ok \['),
    ('private.admin_wire_pen_inner(text,timestamptz)', 'wire', 'in', 'private.admin_wire_pen_inner(''drafts'')', 'err P0001 admins only', '^ok \['),
    ('private.admin_wire_item_inner(uuid)', 'wire', 'api', 'public.admin_wire_item($N)', 'err P0001 admins only', '^ok null$'),
    ('private.admin_wire_item_inner(uuid)', 'wire', 'in', 'private.admin_wire_item_inner($N)', 'err P0001 admins only', '^ok null$'),
    ('private.admin_wire_raw_path_inner(uuid)', 'wire', 'api', 'public.admin_wire_raw_path($N)', 'err P0001 admins only', '^ok null$'),
    ('private.admin_wire_raw_path_inner(uuid)', 'wire', 'in', 'private.admin_wire_raw_path_inner($N)', 'err P0001 admins only', '^ok null$'),
    ('private.admin_taste_makers_inner(integer,text,text,text,integer,integer)', 'wire', 'api', 'public.admin_taste_makers()', 'err P0001 admins only', '^ok .*"untagged"'),
    ('private.admin_taste_makers_inner(integer,text,text,text,integer,integer)', 'wire', 'in', 'private.admin_taste_makers_inner()', 'err P0001 admins only', '^ok .*"untagged"'),
    -- a business's wire pages, for someone who isn't on its team
    ('private.wire_promo_people_inner(uuid,text,integer,integer)', 'wire', 'api', 'public.wire_promo_people($P)', 'err P0001 team only', '^ok .*"handle": "zz126_rea'),
    ('private.wire_promo_people_inner(uuid,text,integer,integer)', 'wire', 'in', 'private.wire_promo_people_inner($P)', 'err P0001 team only', '^ok .*"handle": "zz126_rea'),
    ('private.wire_stats_export_inner(uuid,text,timestamptz,timestamptz,uuid)', 'wire', 'api', 'public.wire_stats_export($B, ''reactions'')', 'err P0001 team only', '^ok .*"handle": "zz126_rea'),
    ('private.wire_stats_export_inner(uuid,text,timestamptz,timestamptz,uuid)', 'wire', 'in', 'private.wire_stats_export_inner($B, ''reactions'')', 'err P0001 team only', '^ok .*"handle": "zz126_rea'),
    ('public.wire_sender_stats(uuid,timestamptz,timestamptz,text,text,integer,integer,jsonb)', 'wire', 'api', 'public.wire_sender_stats($B)', 'err P0001 team only', '^ok .*Zz126 wire'),
    ('public.wire_promo_stats(uuid)', 'wire', 'api', 'public.wire_promo_stats($P)', 'err P0001 team only', '^ok .*"numbers"'),
    -- yes or no
    ('private.is_staff()', 'boards', 'api', 'private.is_staff()', 'ok false', '^ok true$'),
    ('public.can_create_board()', 'boards', 'api', 'public.can_create_board()', 'ok false', '^ok true$'),
    ('private.may_remove_photos()', 'photos', 'api', 'private.may_remove_photos()', 'ok false', '^ok true$'),
    ('public.may_answer_signups()', 'signups', 'api', 'public.may_answer_signups()', 'ok false', '^ok true$'),
    -- two whose public function asks first
    ('private.admin_set_role_inner(uuid,text,boolean)', 'roles', 'api', 'public.admin_set_role($M, ''moderator'', true)', 'err P0001 admins only', '^ok $'),
    ('private.admin_set_role_inner(uuid,text,boolean)', 'roles', 'in', 'private.admin_set_role_inner($M, ''moderator'', true)', 'err P0001 admins only', '^ok $'),
    ('private.admin_wire_claim_decide_inner(uuid,boolean,text)', 'claims', 'api', 'public.admin_wire_claim_decide($N, false)', 'err P0001 admins only', '^err P0001 no claim$'),
    ('private.admin_wire_claim_decide_inner(uuid,boolean,text)', 'claims', 'in', 'private.admin_wire_claim_decide_inner($N, false)', 'err P0001 admins only', '^err P0001 no claim$');
  -- and those that are the super admin's
  insert into zz126_case (fn, can, how, stmt, refused, let_in, staff) values
    ('private.admin_email_block_clear_inner(text)', 'unblock', 'api', 'public.admin_email_block_clear(''zz126'')', 'err P0001 super admin only', '^ok $', false),
    ('private.admin_email_block_clear_inner(text)', 'unblock', 'in', 'private.admin_email_block_clear_inner(''zz126'')', 'err P0001 admins only', '^ok $', false),
    ('private.admin_wire_set_auto_publish_inner(boolean)', 'settings', 'api', 'public.admin_wire_set_auto_publish(false)', 'err P0001 super admin only', '^ok $', false),
    ('private.admin_wire_set_auto_publish_inner(boolean)', 'settings', 'in', 'private.admin_wire_set_auto_publish_inner(false)', 'err P0001 admins only', '^ok $', false),
    -- the reports about people
    ('public.admin_reports_page(text,text,text,integer,integer)', 'reports', 'api', 'public.admin_reports_page()', 'err P0001 admins only', '^ok .*"counts"', false),
    ('public.admin_report_open(uuid)', 'reports', 'api', 'public.admin_report_open($N)', 'err P0001 admins only', '^err P0002 no such report$', false),
    ('public.admin_report_done(uuid)', 'reports', 'api', 'public.admin_report_done($N)', 'err P0001 admins only', '^err P0002 no such report$', false),
    ('public.admin_hold_put(uuid,uuid,text)', 'reports', 'api', 'public.admin_hold_put($N, null, null)', 'err P0001 admins only', '^err P0002 no such member$', false),
    ('public.admin_hold_end(uuid)', 'reports', 'api', 'public.admin_hold_end($N)', 'err P0001 admins only', '^err P0002 no such member$', false),
    ('public.admin_account_close(uuid,text)', 'reports', 'api', 'public.admin_account_close($N, ''x'')', 'err P0001 admins only', '^err P0002 no such member$', false),
    ('public.admin_report_reply(uuid,uuid,text)', 'reports', 'api', 'public.admin_report_reply($N, $N, ''x'')', 'err P0001 admins only', '^err P0002 no such report$', false),
    ('public.admin_kept_hold_end(uuid)', 'reports', 'api', 'public.admin_kept_hold_end($N)', 'err P0001 admins only', '^ok .*"off_hold"', false),
    ('public.admin_reports_open_count()', 'reports', 'api', 'public.admin_reports_open_count()', 'ok null', '^ok [0-9]+$', false);
  update zz126_case set stmt = 'select (' || replace(replace(replace(replace(replace(stmt, '$M', quote_literal(mem)), '$B', quote_literal(biz)),
    '$P', quote_literal(promo)), '$F', quote_literal(fb)), '$N', quote_literal(gen_random_uuid())) || ')::text';

  -- 1. who is let in, for every line
  for c in select * from zz126_case loop
    for who in select * from (values ('a stranger', cl_any, false), ('a member', cl_mem, false), ('a listed admin without the code', cl_off, false),
        ('a staff admin', cl_sta, c.staff), ('the super admin', cl_sup, true), ('a kind with a made-up ability', cl_kit, false)) v(name, cl, let_in) loop
      x := pg_temp.zz126_call(who.cl, c.how, c.stmt);
      pass := case when who.let_in then x ~ c.let_in
                   when who.cl = cl_any and c.how = 'api' then x like 'err 42501 permission denied%'
                   else x = c.refused end;
      if pass then ok := ok + 1;
      else problems := problems || (who.name || ', ' || c.fn || ' (' || c.how || '): ' || left(x, 90)); end if;
    end loop;
  end loop;

  -- 2. a kind with one real ability gets that one and no other
  for a in select distinct can from zz126_case order by 1 loop
    update private.admin_kind_can set can = a where kind = 'zz_onetwosix';
    for c in select * from zz126_case loop
      x := pg_temp.zz126_call(cl_kit, c.how, c.stmt);
      pass := case when c.can = a then x ~ c.let_in else x = c.refused end;
      if pass then ok := ok + 1;
      else problems := problems || ('a kind with ' || a || ', ' || c.fn || ' (' || c.how || '): ' || left(x, 90)); end if;
    end loop;
  end loop;
  update private.admin_kind_can set can = 'zz126_made_up' where kind = 'zz_onetwosix';

  -- 3. the lines and the catalogue agree: each function is there, asks its ability, and nothing but the short list asks
  --    only whether the caller is an admin
  for c in select distinct fn, can from zz126_case order by 1 loop
    src := regexp_replace((select prosrc from pg_proc where oid = to_regprocedure(c.fn)), '--[^\n]*', '', 'g');
    if src is null then problems := problems || (c.fn || ' is not there');
    elsif position('private.admin_can(''' || c.can || ''')' in src) > 0 and src !~ '\mis_admin\s*\(' then ok := ok + 1;
    else problems := problems || (c.fn || ' does not ask ' || c.can || ', or asks is_admin too'); end if;
  end loop;
  keep := array['private.is_admin', 'private.admin_can', 'private.admin_kind_has', 'private.is_super_admin', 'private.admin_audit_add', 'private.admin_log',
    'private.make_backoffice_admin', 'public.admin_status', 'public.am_i_admin', 'public.admin_hidden_events', 'public.admin_event_open'];
  select string_agg(p.name, ', ' order by p.name) into x from (
    select n.nspname || '.' || q.proname as name, regexp_replace(regexp_replace(q.prosrc, '--[^\n]*', '', 'g'), '/\*.*?\*/', '', 'g') as body
    from pg_proc q join pg_namespace n on n.oid = q.pronamespace where n.nspname in ('public', 'private') and q.prokind = 'f') p
  where (p.body ~* '\m(is_admin|am_i_admin)\s*\(' or (p.body ~* '\mprivate\s*\.\s*admins\M' and p.body !~* 'private\.admin_kind_has\(\w+\.user_id,'))
    and not p.name = any (keep);
  if x is null then ok := ok + 1; else problems := problems || ('ask only whether the caller is an admin: ' || x); end if;
  select string_agg(schemaname || '.' || tablename || ' ' || policyname, ', ') into x from pg_policies
  where coalesce(qual, '') || coalesce(with_check, '') ~* '\m(is_admin|am_i_admin)\s*\(|\mprivate\.admins\M';
  if x is null then ok := ok + 1; else problems := problems || ('rules that ask only whether the caller is an admin: ' || x); end if;

  -- 4. the ones that asked an ability, the super kind or the office account already: the made-up kind is refused by each
  asked := array['admin_audit', 'admin_event_open', 'admin_feedback_page', 'admin_hidden_events', 'admin_plan_extra_set', 'admin_plan_limit_set',
    'admin_plan_set', 'admin_plans', 'admin_rename_business', 'admin_set_approved', 'admin_signup_decide', 'admin_signups_page', 'admin_stats_file',
    'admin_wire_claims_page', 'admin_wire_pen_page', 'admin_wire_set_weekly'];
  for c in select p.proname, (select string_agg('null::' || format_type(t, null), ', ') from unnest(p.proargtypes::oid[]) t) as args
           from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = any (asked) order by 1 loop
    x := pg_temp.zz126_call(cl_kit, 'api', format('select public.%I(%s)::text', c.proname, coalesce(c.args, '')));
    if x ~ '^err (P0001|42501) (super admin only|admins only|not allowed)$' then ok := ok + 1;
    else problems := problems || ('a kind with a made-up ability, ' || c.proname || ': ' || left(x, 90)); end if;
  end loop;
  select string_agg(v.name, ', ' order by v.name) into x
  from unnest(asked || array['admin_set_role', 'admin_wire_claim_decide', 'admin_email_block_clear', 'admin_wire_set_auto_publish']) v(name)
  where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = v.name);
  if x is null then ok := ok + 1; else problems := problems || ('listed here and not there: ' || x); end if;
  select string_agg(n.nspname || '.' || p.proname, ', ' order by p.proname) into x from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private') and p.prosrc ~ 'private\.(admin_can|is_super_admin)\s*\('
    and not (n.nspname = 'public' and p.proname = any (asked)) and not (n.nspname || '.' || p.proname) = any (keep)
    and not (n.nspname || '.' || p.proname) = any (array['public.admin_set_role', 'public.admin_wire_claim_decide', 'public.admin_email_block_clear', 'public.admin_wire_set_auto_publish'])
    and not exists (select 1 from zz126_case k where to_regprocedure(k.fn) = p.oid);
  if x is not null then skipped := skipped || ('no line yet for ' || x); end if;

  -- 5. the team's own way into its wire pages; the people list gives an admin of another kind who is on the team what it
  --    gives the rest of the team: a name, and no handle for someone they may not see in full
  begin
    for c in select * from zz126_case where fn like '%.wire\_%' and how = 'api' loop
      x := pg_temp.zz126_call(cl_tea, 'api', c.stmt);
      if x like 'ok %' and x not like '%zz126_rea%' then ok := ok + 1; else problems := problems || ('the team, ' || c.fn || ': ' || left(x, 90)); end if;
      insert into public.business_members (business_id, profile_id, role) values (biz, kit, 'team') on conflict do nothing;
      y := pg_temp.zz126_call(cl_kit, 'api', c.stmt);
      if y = x then ok := ok + 1; else problems := problems || ('a made-up kind on the team, ' || c.fn || ', differs from the team: ' || left(y, 90)); end if;
      delete from public.business_members where business_id = biz and profile_id = kit;
    end loop;
  exception when others then problems := problems || ('team: ' || sqlerrm); end;

  -- 6. boards: the `staff` member role still opens and looks after every board; an admin's kind needs `boards`
  begin
    for who in select * from (values ('the staff member role', cl_rol, 'ok true'), ('a staff admin', cl_sta, 'ok true'), ('the super admin', cl_sup, 'ok true'),
        ('a member', cl_mem, 'ok false'), ('a staff admin without the code', cl_off, 'ok false'), ('a kind with a made-up ability', cl_kit, 'ok false')) v(name, cl, want) loop
      foreach a in array array['private.in_board(%L)', 'private.can_moderate(%L)', 'public.can_create_board()'] loop
        x := pg_temp.zz126_call(who.cl, 'api', format('select ' || a || '::text', brd));
        if x = who.want then ok := ok + 1; else problems := problems || (who.name || ', ' || a || ': ' || left(x, 90)); end if;
      end loop;
    end loop;
    y := pg_temp.zz126_call(cl_mem, 'api', format('select public.board_view(%L)::text', brd));   -- what a member who isn't on it sees
    x := pg_temp.zz126_call(cl_rol, 'api', format('select public.board_view(%L)::text', brd));
    if x like '%Zz126 board%' and x <> y then ok := ok + 1; else problems := problems || ('the staff member role can''t open a board: ' || left(x, 90)); end if;
    update private.admin_kind_can set can = 'boards' where kind = 'zz_onetwosix';
    x := pg_temp.zz126_call(cl_kit, 'api', format('select public.board_view(%L)::text', brd));
    if x like '%Zz126 board%' and x <> y then ok := ok + 1; else problems := problems || ('a kind with boards can''t open a board: ' || left(x, 90)); end if;
    update private.admin_kind_can set can = 'zz126_made_up' where kind = 'zz_onetwosix';
  exception when others then problems := problems || ('boards: ' || sqlerrm); end;

  -- 7. the rule on removing pictures, run as the member it is run for: your own, yes; anyone else's needs `photos`
  begin
    select p.qual into rule from pg_policies p where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname = 'members remove their pictures'
      and p.cmd = 'DELETE' and p.roles = '{authenticated}';
    if rule ~ 'may_remove_photos\(\)' and rule ~ 'can_write_media\(name\)' then ok := ok + 1; else problems := problems || ('the rule on pictures: ' || coalesce(rule, 'none')); end if;
    for who in select * from (values ('a member, their own', cl_mem, mem, 'media', 'ok true'), ('a member, someone else''s', cl_mem, own, 'media', 'ok false'),
        ('a staff admin without the code, someone else''s', cl_off, own, 'media', 'ok false'), ('a staff admin, someone else''s', cl_sta, own, 'media', 'ok true'),
        ('the super admin, someone else''s', cl_sup, own, 'media', 'ok true'), ('the super admin, another bucket', cl_sup, own, 'zz126', 'ok false'),
        ('a kind with a made-up ability, someone else''s', cl_kit, own, 'media', 'ok false'), ('a kind with a made-up ability, their own', cl_kit, kit, 'media', 'ok true')) v(name, cl, folder, bucket, want) loop
      x := pg_temp.zz126_call(who.cl, 'api', format('select (%s)::text from (select %L::text as bucket_id, %L::text as name) o', rule, who.bucket, 'u/' || who.folder || '/zz126.jpg'));
      if x = who.want then ok := ok + 1; else problems := problems || ('pictures, ' || who.name || ': ' || left(x, 90)); end if;
    end loop;
  exception when others then problems := problems || ('pictures: ' || sqlerrm); end;

  -- 8. a wire's download links: an admin whose kind has the wire; the team; nobody else
  begin
    for who in select * from (values ('a staff admin', sta, true), ('the super admin', sup, true), ('the team', tea, true), ('a member', mem, false),
        ('a kind with a made-up ability', kit, false), ('nobody', null::uuid, false)) v(name, id, want) loop
      if private.wire_downloads_ok(promo, who.id) is not distinct from who.want then ok := ok + 1; else problems := problems || ('download links, ' || who.name); end if;
    end loop;
    x := pg_temp.zz126_call(cl_off, 'api', format('select public.wire_promo(%L)::text', promo));
    if x like 'ok %Zz126 wire%' and x like '%"downloads": true%' then ok := ok + 1; else problems := problems || ('a wire opened by a staff admin: ' || left(x, 90)); end if;
    update private.admin_kind_can set can = 'wire' where kind = 'zz_onetwosix';
    if private.wire_downloads_ok(promo, kit) then ok := ok + 1; else problems := problems || 'download links, a kind with the wire'::text; end if;
    update private.admin_kind_can set can = 'zz126_made_up' where kind = 'zz_onetwosix';
  exception when others then problems := problems || ('download links: ' || sqlerrm); end;

  -- 9. the reminder to pick the cover, ten weeks ahead with the weekly issue on: the kinds that have the wire
  begin
    cur := private.wire_cover_week(now()); f := cur + 70;
    update public.wire_settings set weekly_on = true, weekly_from = cur - 7 where id;
    j := private.wire_cover_tick(private.wire_akl(f - 2) + interval '10 hours 5 minutes');
    select count(*) into n from public.wire_cover_reminders where week = f and kind = 'saturday' and profile_id in (sta, sup);
    if n = 2 then ok := ok + 1; else problems := problems || ('Saturday''s cover reminder reached ' || n || ' of staff and super: ' || j::text); end if;
    if not exists (select 1 from public.wire_cover_reminders where week = f and profile_id in (kit, mem)) then ok := ok + 1;
    else problems := problems || 'the cover reminder went to a kind without the wire, or to a member'::text; end if;
    update private.admin_kind_can set can = 'wire' where kind = 'zz_onetwosix';
    j := private.wire_cover_tick(private.wire_akl(f - 1) + interval '18 hours 5 minutes');
    if exists (select 1 from public.notifications where profile_id = kit and kind = 'wire_cover_due') then ok := ok + 1;
    else problems := problems || ('Sunday''s cover reminder missed a kind with the wire: ' || j::text); end if;
    update private.admin_kind_can set can = 'zz126_made_up' where kind = 'zz_onetwosix';
  exception when others then problems := problems || ('cover reminder: ' || sqlerrm); end;

  -- 10. who may run what, and what staff admins have
  begin
    select string_agg(v.fn || ' ' || v.r, ', ') into x from (values
      ('private.admin_kind_has(uuid, text)', 'anon', false), ('private.admin_kind_has(uuid, text)', 'authenticated', false), ('private.admin_can(text)', 'authenticated', false),
      ('private.may_remove_photos()', 'anon', false), ('private.may_remove_photos()', 'authenticated', true),
      ('public.may_answer_signups()', 'anon', false), ('public.may_answer_signups()', 'authenticated', true), ('public.am_i_admin()', 'authenticated', true)) v(fn, r, may)
    where has_function_privilege(v.r, v.fn, 'execute') <> v.may;
    if x is null then ok := ok + 1; else problems := problems || ('open or closed to the wrong people: ' || x); end if;
    select string_agg(v.can, ', ') into x from unnest(array['signups', 'directory', 'block', 'jobs', 'roles', 'feedback', 'stats', 'photos', 'boards', 'wire', 'claims']) v(can)
    where not private.admin_kind_has(sta, v.can);
    if x is null then ok := ok + 1; else problems := problems || ('staff admins don''t have: ' || x); end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
