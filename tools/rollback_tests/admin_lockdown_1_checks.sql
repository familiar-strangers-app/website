-- Checks for 20261207023022_admin_lockdown_1.sql. Acts as the current admin, a member and a made-up office account; everything rolls back.
-- declare: sa uuid; sl uuid; fn record; res text; c_sa text; c_sl text; tim uuid; mem uuid; bo uuid; j jsonb; n int; n2 int; c_aal1 text; c_ok text; c_old text; c_otp text; c_mem text; bo_handle text; bo_email text := 'lockdown-office@example.test';
  select user_id into tim from private.admins order by user_id limit 1;
  select p.id into mem from public.profiles p where p.id <> tim and not exists (select 1 from private.admins a where a.user_id = p.id) and p.deleting_at is null limit 1;
  c_aal1 := json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal1', 'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text;
  c_ok   := json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint), json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint - 600)))::text;
  c_old  := json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint - 13 * 3600)))::text;
  c_otp  := json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text;
  c_mem  := json_build_object('sub', mem, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  if tim is null or mem is null then problems := problems || 'no admin or member to test with'::text; end if;

  -- 1. The admin without the code isn't admin; with a fresh code they are; an old code or no authenticator isn't enough.
  perform set_config('request.jwt.claims', c_aal1, true); set local role authenticated;
  if not public.am_i_admin() then ok := ok + 1; else problems := problems || 'admin without the code is admin'::text; end if;
  j := public.admin_status();
  if (j->>'listed')::boolean and not (j->>'unlocked')::boolean then ok := ok + 1; else problems := problems || 'admin_status without the code: ' || j::text; end if;
  begin perform public.admin_signups(); problems := problems || 'admin_signups ran without the code'::text;
  exception when others then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', c_old, true); set local role authenticated;
  if not public.am_i_admin() then ok := ok + 1; else problems := problems || 'a 13-hour-old code still counts'::text; end if;
  reset role;
  perform set_config('request.jwt.claims', c_otp, true); set local role authenticated;
  if not public.am_i_admin() then ok := ok + 1; else problems := problems || 'aal2 without an authenticator counts'::text; end if;
  reset role;
  select count(*) into n from private.admin_audit;
  perform set_config('request.jwt.claims', c_ok, true); set local role authenticated;
  if public.am_i_admin() and (public.admin_status()->>'unlocked')::boolean then ok := ok + 1; else problems := problems || 'admin with a fresh code is not admin'::text; end if;

  -- 2. Every wrapped function still answers, and the readers write the audit log, its own reader too.
  begin
    perform public.admin_signups();
    perform public.admin_feedback();
    perform public.admin_wire_pen('drafts');
    perform public.admin_wire_claims();
    perform public.admin_taste_makers();
    perform public.admin_member_roles('a');
    perform public.admin_email_blocks();
    j := public.admin_audit();
    ok := ok + 1;
  exception when others then problems := problems || ('wrapped admin function failed: ' || sqlerrm); end;
  reset role;
  select count(*) into n2 from private.admin_audit;
  if n2 - n = 8 then ok := ok + 1; else problems := problems || ('audit rows written: ' || (n2 - n)); end if;
  if exists (select 1 from private.admin_audit where actor = tim and action = 'admin_member_roles' and args = '{}'::jsonb) then ok := ok + 1;
  else problems := problems || 'member roles search words logged, or no row'::text; end if;

  -- 3. A member, even with a code, isn't admin; can't read the log or reach the inner functions; nothing is logged for them.
  select count(*) into n from private.admin_audit;
  perform set_config('request.jwt.claims', c_mem, true); set local role authenticated;
  if not public.am_i_admin() and not (public.admin_status()->>'listed')::boolean then ok := ok + 1; else problems := problems || 'member counted as admin'::text; end if;
  begin perform public.admin_audit(); problems := problems || 'member read the audit log'::text;
  exception when others then ok := ok + 1; end;
  begin perform public.admin_signups(); problems := problems || 'member ran admin_signups'::text;
  exception when others then ok := ok + 1; end;
  begin perform private.admin_signups_inner(); problems := problems || 'member reached admin_signups_inner'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin update public.profiles set backoffice = true where id = mem; problems := problems || 'member set backoffice'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  select count(*) into n2 from private.admin_audit;
  if n2 = n then ok := ok + 1; else problems := problems || 'audit row written for a member'::text; end if;
  if not has_function_privilege('authenticated', 'private.admin_audit_add(text, jsonb)', 'execute')
     and not has_function_privilege('authenticated', 'private.make_backoffice_admin(uuid, uuid)', 'execute')
     and not has_function_privilege('anon', 'public.admin_status()', 'execute') then ok := ok + 1;
  else problems := problems || 'helper functions open to members or strangers'::text; end if;

  -- 4. The office account: made by user id, takes over admin, has no card, and can't be found or reached.
  perform set_config('request.jwt.claims', null, true);
  bo := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', bo, 'authenticated', 'authenticated', bo_email, now(), '{}', '{}', now(), now());
  begin perform private.make_backoffice_admin(mem, tim); problems := problems || 'a member account was made the office'::text;
  exception when others then ok := ok + 1; end;
  perform private.make_backoffice_admin(bo, tim);
  if exists (select 1 from private.admins where user_id = bo) and not exists (select 1 from private.admins where user_id = tim) then ok := ok + 1;
  else problems := problems || 'admin not moved'::text; end if;
  if exists (select 1 from public.profiles where id = bo and backoffice and first_name = 'Familiar' and last_name = 'Strangers' and not searchable and not pass_on) then ok := ok + 1;
  else problems := problems || 'office profile wrong'::text; end if;
  select handle into bo_handle from public.profiles where id = bo;
  insert into public.work_emails (profile_id, email) values (bo, 'office-face@example.test');
  if not exists (select 1 from public.cards where profile_id = bo) and not exists (select 1 from public.work_emails where profile_id = bo) then ok := ok + 1;
  else problems := problems || 'office account got a card or a face'::text; end if;
  update public.profiles set searchable = true where id = bo;
  if not (select searchable from public.profiles where id = bo) then ok := ok + 1; else problems := problems || 'office account made searchable'::text; end if;
  -- the old admin, with a code, is no longer admin
  perform set_config('request.jwt.claims', c_ok, true); set local role authenticated;
  if not public.am_i_admin() then ok := ok + 1; else problems := problems || 'old admin still admin after the move'::text; end if;
  reset role;
  -- a member can't find it by handle or by email, connect with it or follow it
  perform set_config('request.jwt.claims', c_mem, true); set local role authenticated;
  if not exists (select 1 from public.find_member('@' || bo_handle)) and not exists (select 1 from public.find_member(bo_email)) then ok := ok + 1;
  else problems := problems || 'find_member found the office account'::text; end if;
  begin insert into public.connections (requester, addressee, status, source) values (mem, bo, 'pending', 'search'); problems := problems || 'member connected with the office account'::text;
  exception when others then ok := ok + 1; end;
  begin insert into public.person_follows (follower, followed) values (mem, bo); problems := problems || 'member followed the office account'::text;
  exception when others then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
  begin insert into public.business_members (business_id, profile_id, role) select id, bo, 'member' from public.businesses limit 1;
    problems := problems || 'office account added to a business team'::text;
  exception when others then ok := ok + 1; end;

  -- 5. Admin types. Before the move, today's admin is a super admin and can read the audit log.
  --    (The move above made the office account super; check that, then add a staff admin and a staff-level member.)
  if (select kind from private.admins where user_id = bo) = 'super' then ok := ok + 1; else problems := problems || 'office account not super'::text; end if;
  -- two throwaway members (staging may have no spare ones)
  sa := gen_random_uuid(); sl := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', sa, 'authenticated', 'authenticated', 'lockdown-staff-admin@example.test', now(), '{}', '{}', now(), now()),
         ('00000000-0000-0000-0000-000000000000', sl, 'authenticated', 'authenticated', 'lockdown-staff-level@example.test', now(), '{}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name, searchable, locale)
  values (sa, 'lockdown_sa_' || substr(replace(sa::text, '-', ''), 1, 8), 'Staff', 'Admin', false, 'en'),
         (sl, 'lockdown_sl_' || substr(replace(sl::text, '-', ''), 1, 8), 'Staff', 'Level', false, 'en')
  on conflict (id) do nothing;
  insert into private.admins (user_id, kind) values (sa, 'staff');
  insert into public.member_roles (profile_id, role, granted_by) values (sl, 'staff', tim) on conflict do nothing;
  c_sa := json_build_object('sub', sa, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  c_sl := json_build_object('sub', sl, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  -- staff admin: the day-to-day works
  perform set_config('request.jwt.claims', c_sa, true); set local role authenticated;
  begin
    perform public.admin_signups(); perform public.admin_feedback(); perform public.admin_wire_pen('drafts'); perform public.admin_taste_makers();
    perform public.admin_set_role(mem, 'moderator', true); perform public.admin_set_role(mem, 'moderator', false);
    if public.am_i_admin() and (public.admin_status()->>'kind') = 'staff' then ok := ok + 1; else problems := problems || 'staff admin status wrong'::text; end if;
  exception when others then problems := problems || ('staff admin refused the day-to-day: ' || sqlerrm); end;
  -- ...but not the super admin's things
  begin perform public.admin_audit(); problems := problems || 'staff admin read the audit log'::text; exception when others then ok := ok + 1; end;
  begin perform public.admin_wire_set_auto_publish(true); problems := problems || 'staff admin changed auto-publish'::text; exception when others then ok := ok + 1; end;
  begin perform public.admin_email_block_clear('nobody@example.test'); problems := problems || 'staff admin unblocked'::text; exception when others then ok := ok + 1; end;
  begin perform public.admin_set_role(mem, 'staff', true); problems := problems || 'staff admin gave the staff level'::text; exception when others then ok := ok + 1; end;
  reset role;
  if not private.is_super_admin() then ok := ok + 1; else problems := problems || 'is_super_admin true with no session'::text; end if;
  -- super admin (the office account, with a code) can
  perform set_config('request.jwt.claims', json_build_object('sub', bo, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  begin perform public.admin_audit(); perform public.admin_set_role(mem, 'staff', true); perform public.admin_set_role(mem, 'staff', false); ok := ok + 1;
  exception when others then problems := problems || ('super admin refused: ' || sqlerrm); end;
  reset role;
  -- the staff level (board moderation) never reaches Admin data: every admin function refuses or returns nothing
  perform set_config('request.jwt.claims', c_sl, true); set local role authenticated;
  for fn in select p.proname, p.proretset, (select string_agg('null::' || format_type(t, null), ', ') from unnest(p.proargtypes::oid[]) t) args
            from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'admin\_%' or p.proname = 'am_i_admin') and p.proname <> 'admin_status' loop
    begin
      if fn.proretset then execute format('select count(*)::text from public.%I(%s)', fn.proname, coalesce(fn.args, '')) into res;
      else execute format('select public.%I(%s)::text', fn.proname, coalesce(fn.args, '')) into res; end if;
      if res is null or res in ('0', 'false', '[]', '{}', '') then ok := ok + 1;
      else problems := problems || ('staff level reached ' || fn.proname || ': ' || left(res, 60)); end if;
    exception when others then ok := ok + 1; end;
  end loop;
  reset role;
  perform set_config('request.jwt.claims', null, true);
