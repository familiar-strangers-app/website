-- Checks for 20261207032415_wire_weekly_switch.sql: off by default, off means nothing weekly happens, super admin only, on starts next Monday.
-- declare: sup uuid; sa uuid; mem uuid; c_sup text; c_sa text; c_mem text; cur date; nxt date; sun timestamptz; j jsonb; n int; n2 int; nc int;
  cur := private.wire_cover_week(now()); nxt := cur + 7;
  sun := private.wire_akl(nxt - 1) + interval '19 hours';   -- Sunday 7 pm before next Monday: Sunday's reminder is due
  select user_id into sup from private.admins where kind = 'super' order by user_id limit 1;
  select p.id into mem from public.profiles p where not p.backoffice and p.deleting_at is null
    and not exists (select 1 from private.admins a where a.user_id = p.id) limit 1;
  if sup is null or mem is null then problems := problems || 'no super admin or member to test with'::text; end if;
  c_sup := json_build_object('sub', sup, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  c_mem := json_build_object('sub', mem, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;

  -- 1. Off, and Admin sees it. The migration leaves it off; a re-run can't count on the live setting (Tim may have
  --    turned it on), so the block sets it off itself first (rolled back with everything else).
  update public.wire_settings set weekly_on = false, weekly_from = null where id;
  if not (select weekly_on from public.wire_settings where id) and (select weekly_from from public.wire_settings where id) is null then ok := ok + 1;
  else problems := problems || 'weekly issue not off after applying'::text; end if;
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  j := public.admin_wire_counts();
  if j -> 'weekly' ->> 'on' = 'false' and (public.admin_wire_cover() -> 'weekly' ->> 'on') = 'false' then ok := ok + 1; else problems := problems || ('counts or cover page: ' || coalesce(j ->> 'weekly', 'null')); end if;
  -- picking a cover by hand is refused while off
  begin perform public.admin_wire_cover_set(nxt, gen_random_uuid(), null); problems := problems || 'cover picked while off'::text;
  exception when others then if sqlerrm like '%weekly%' then ok := ok + 1; else problems := problems || ('cover set while off: ' || sqlerrm); end if; end;
  reset role;

  -- 2. Off: the job does nothing, even at Sunday 7 pm and on Monday
  select count(*) into n from public.wire_cover_reminders; select count(*) into nc from public.wire_covers;
  j := private.wire_cover_tick(sun);
  j := private.wire_cover_tick(private.wire_akl(cur) + interval '1 hour');
  select count(*) into n2 from public.wire_cover_reminders;
  if n2 = n and (select count(*) from public.wire_covers) = nc and (j ->> 'weekly') = 'false' then ok := ok + 1;
  else problems := problems || 'job picked or reminded while off'::text; end if;
  -- Everything shows no cover
  perform set_config('request.jwt.claims', c_mem, true); set local role authenticated;
  if public.wire_cover_now() is null then ok := ok + 1; else problems := problems || 'cover shown while off'::text; end if;

  -- 3. Only a super admin can switch it: a member and a staff admin are refused
  begin perform public.admin_wire_set_weekly(true); problems := problems || 'member switched the weekly issue'::text;
  exception when others then ok := ok + 1; end;
  reset role;
  sa := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', sa, 'authenticated', 'authenticated', 'weekly-staff-admin@example.test', now(), '{}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name, searchable, locale)
  values (sa, 'weekly_sa_' || substr(replace(sa::text, '-', ''), 1, 8), 'Staff', 'Admin', false, 'en');
  insert into private.admins (user_id, kind) values (sa, 'staff');
  c_sa := json_build_object('sub', sa, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  perform set_config('request.jwt.claims', c_sa, true); set local role authenticated;
  begin perform public.admin_wire_set_weekly(true); problems := problems || 'staff admin switched the weekly issue'::text;
  exception when others then ok := ok + 1; end;
  reset role;
  if not has_function_privilege('anon', 'public.admin_wire_set_weekly(boolean)', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_weekly_active(date)', 'execute') then ok := ok + 1;
  else problems := problems || 'switch open to strangers, or helper open to members'::text; end if;

  -- 4. The super admin turns it on: from next Monday, who and when kept, logged
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  j := public.admin_wire_set_weekly(true);
  reset role;
  if (j ->> 'on') = 'true' and (j ->> 'from')::date = nxt
     and (select weekly_by from public.wire_settings where id) = sup and (select weekly_at from public.wire_settings where id) > now() - interval '1 minute' then ok := ok + 1;
  else problems := problems || ('turning on: ' || j::text); end if;
  if exists (select 1 from public.wire_audit where action = 'weekly_on' and actor = sup and at > now() - interval '1 minute') then ok := ok + 1;
  else problems := problems || 'turning on not logged'::text; end if;
  -- no back-fill: this week stays off, next week is on
  if not private.wire_weekly_active(cur) and private.wire_weekly_active(nxt) then ok := ok + 1; else problems := problems || 'wrong weeks covered'::text; end if;
  select count(*) into nc from public.wire_covers where week = cur;
  j := private.wire_cover_tick(private.wire_akl(cur) + interval '1 hour');
  if (select count(*) from public.wire_covers where week = cur) = nc then ok := ok + 1; else problems := problems || 'this week back-filled'::text; end if;
  -- Sunday 7 pm: the reminder for next Monday goes to the admins
  delete from public.wire_covers where week = nxt;
  j := private.wire_cover_tick(sun);
  if (j ->> 'reminded')::int > 0 and exists (select 1 from public.wire_cover_reminders where week = nxt and profile_id = sup) then ok := ok + 1;
  else problems := problems || ('no reminder once on: ' || j::text); end if;

  -- 5. Off again: waiting reminder emails are dropped, the switch keeps who and when
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  j := public.admin_wire_set_weekly(false);
  reset role;
  if (j ->> 'on') = 'false' and j ->> 'from' is null and (select weekly_by from public.wire_settings where id) = sup then ok := ok + 1;
  else problems := problems || ('turning off: ' || j::text); end if;
  update public.wire_cover_reminders set email_due_at = now() - interval '1 minute', created_at = now() where week = nxt and email_sent_at is null;
  -- the queue was dropped by ticket 60 (20261216150000_cover_queue_functions_dropped.sql): skipped where it's gone
  if to_regprocedure('public.wire_cover_reminders_due(integer)') is null then
    skipped := skipped || 'reminder emails dropped when off (the cover queue is gone, ticket 60)'::text;
  else
    execute 'select public.wire_cover_reminders_due(50)' into j;
    if not exists (select 1 from jsonb_array_elements(j) e where (e ->> 'week')::date = nxt)
       and not exists (select 1 from public.wire_cover_reminders where week = nxt and email_sent_at is null) then ok := ok + 1;
    else problems := problems || 'reminder email still sent after turning off'::text; end if;
  end if;
  perform set_config('request.jwt.claims', null, true);
