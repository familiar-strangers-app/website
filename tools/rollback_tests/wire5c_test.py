#!/usr/bin/env python3
# Rolled-back test for 20261207005203_wire_5c_cover_tastemakers.sql (needs W5b). Run from the repo root:
#   python3 tools/rollback_tests/wire5c_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (after applying it).
# The timed parts (reminders, the automatic pick) run on a week ten weeks ahead, so no real week is touched.
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_5c_cover_tastemakers')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; other uuid; a uuid; s1 uuid; cur date; f date; nadm int;
  p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid; p6 uuid; j jsonb; n int; e text; cover_off boolean; cover_gone boolean; skipped text[] := '{}';
begin
  MIGRATION
  select a2.user_id into tim from private.admins a2 join public.profiles p on p.id = a2.user_id limit 1;
  select p.id into other from public.profiles p where not exists (select 1 from private.admins x where x.user_id = p.id) and p.deleting_at is null limit 1;
  select count(*) into nadm from private.admins a2 join public.profiles p on p.id = a2.user_id where p.deleting_at is null;
  cur := private.wire_cover_week(now()); f := cur + 70;
  -- the weekly issue has had an off switch since wire_weekly_switch (off by default): on for this test, rolled back
  update public.wire_settings set weekly_on = true, weekly_from = cur - 7 where id;

  -- the cover queue (wire_cover_reminders_due, _sent, _retry) was dropped by ticket 60
  -- (20261216150000_cover_queue_functions_dropped.sql): its checks are skipped where it's gone
  cover_gone := to_regprocedure('public.wire_cover_reminders_due(integer)') is null;
  -- grants
  if has_function_privilege('authenticated', 'public.admin_wire_cover(text, text)', 'execute') and not has_function_privilege('anon', 'public.admin_wire_cover(text, text)', 'execute')
     and has_function_privilege('authenticated', 'public.wire_cover_now()', 'execute') and not has_function_privilege('anon', 'public.wire_cover_now()', 'execute')
     and has_function_privilege('authenticated', 'public.admin_taste_makers(integer, text, text, text, integer, integer)', 'execute')
     and (cover_gone or (not has_function_privilege('authenticated', 'public.wire_cover_reminders_due(integer)', 'execute')
          and has_function_privilege('service_role', 'public.wire_cover_reminders_due(integer)', 'execute')))
     and not has_function_privilege('authenticated', 'private.wire_cover_tick(timestamptz)', 'execute')
     and not has_table_privilege('authenticated', 'public.wire_covers', 'select') and not has_table_privilege('anon', 'public.wire_cover_reminders', 'select')
  then ok := ok + 1; else bad := bad || 'grants'::text; end if;
  if exists (select 1 from cron.job where jobname = 'wire-cover' and command like '%wire_cover_tick%') then ok := ok + 1; else bad := bad || 'cron job'::text; end if;
  if extract(isodow from cur) = 1 and private.wire_akl(cur) <= now() and private.wire_akl(cur + 7) > now() then ok := ok + 1; else bad := bad || 'week maths'::text; end if;

  insert into public.businesses (name, handle, created_by) values ('W5c Test', 'w5ct' || substr(md5(random()::text), 1, 6), tim) returning id into a;
  insert into public.wire_senders (address, domain, display_name, status, business_id) values ('news@w5c.test', 'w5c.test', 'W5c Label', 'remembered', a) returning id into s1;
  -- for week f: p1 (two into it), p2 (none), p3 limited, p4 taken down, p5 the week before (not a candidate)
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at) values (s1, a, 'published', 'Salt Lines', 'open', private.wire_akl(f - 3)) returning id into p1;
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at) values (s1, a, 'published', 'Low Tide', 'open', private.wire_akl(f - 4)) returning id into p2;
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at) values (s1, a, 'published', 'Limited one', 'limited', private.wire_akl(f - 2)) returning id into p3;
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at, taken_down_at) values (s1, a, 'taken_down', 'Gone', 'open', private.wire_akl(f - 2), now()) returning id into p4;
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at) values (s1, a, 'published', 'Old one', 'open', private.wire_akl(f - 9)) returning id into p5;
  insert into public.wire_reactions (promo_id, profile_id, reaction) values (p1, tim, 'into_it'), (p4, tim, 'into_it'), (p3, tim, 'into_it');
  if other is not null then insert into public.wire_reactions (promo_id, profile_id, reaction) values (p1, other, 'into_it'); end if;

  select count(*) into n from private.wire_cover_candidates(f);
  if n = 2 then ok := ok + 1; else bad := bad || ('candidates: ' || n)::text; end if;
  if private.wire_cover_auto(f) = p1 then ok := ok + 1; else bad := bad || 'auto pick'::text; end if;

  -- Saturday 9 am: nothing yet. 10:05: one reminder per admin, in Updates too. Again: no doubles.
  j := private.wire_cover_tick(private.wire_akl(f - 2) + interval '9 hours');
  if (j->>'reminded')::int = 0 and not exists (select 1 from public.wire_cover_reminders where week = f) then ok := ok + 1; else bad := bad || ('saturday 9am: ' || j::text); end if;
  j := private.wire_cover_tick(private.wire_akl(f - 2) + interval '10 hours 5 minutes');
  select count(*) into n from public.wire_cover_reminders where week = f and kind = 'saturday';
  if n = nadm and (j->>'reminded')::int = nadm and exists (select 1 from public.notifications where profile_id = tim and kind = 'wire_cover_due' and created_at = private.wire_akl(f - 2) + interval '10 hours 5 minutes')
  then ok := ok + 1; else bad := bad || ('saturday 10am: ' || j::text); end if;
  j := private.wire_cover_tick(private.wire_akl(f - 2) + interval '10 hours 20 minutes');
  select count(*) into n from public.wire_cover_reminders where week = f;
  if n = nadm and (j->>'reminded')::int = 0 then ok := ok + 1; else bad := bad || 'saturday twice'::text; end if;
  -- Sunday 6:05 pm: the second one
  j := private.wire_cover_tick(private.wire_akl(f - 1) + interval '18 hours 5 minutes');
  select count(*) into n from public.wire_cover_reminders where week = f and kind = 'sunday';
  if n = nadm then ok := ok + 1; else bad := bad || 'sunday reminder'::text; end if;
  -- Monday 00:05: nobody picked, so the one most people were into goes up, marked automatic, and audited
  j := private.wire_cover_tick(private.wire_akl(f) + interval '5 minutes');
  if exists (select 1 from public.wire_covers where week = f and promo_id = p1 and automatic and picked_by is null)
     and exists (select 1 from public.wire_audit where action = 'cover_auto' and target_id = p1) and (j->>'auto')::boolean
  then ok := ok + 1; else bad := bad || ('monday auto: ' || j::text); end if;
  -- a picked week gets no reminders: week f+7 picked before Saturday
  insert into public.wire_covers (week, promo_id, automatic) values (f + 7, p2, false);
  j := private.wire_cover_tick(private.wire_akl(f + 5) + interval '11 hours');
  if not exists (select 1 from public.wire_cover_reminders where week = f + 7) then ok := ok + 1; else bad := bad || 'reminded a picked week'::text; end if;
  -- started late (Sunday evening): only Sunday's goes, never both
  j := private.wire_cover_tick(private.wire_akl(f + 13) + interval '19 hours');
  if (select count(*) from public.wire_cover_reminders where week = f + 14 and kind = 'saturday') = 0
     and (select count(*) from public.wire_cover_reminders where week = f + 14 and kind = 'sunday') = nadm then ok := ok + 1; else bad := bad || 'late start'::text; end if;

  -- the reminder emails: due once, with the address; retry puts it back; sent keeps it sent; picked weeks are skipped
  update public.wire_cover_reminders set created_at = now(), email_due_at = now() where week in (f, f + 14) and profile_id = tim;
  delete from public.wire_covers where week = f;
  -- since tries_forget_cover_in_app (ticket 56) the reminder is in the app only: the queue hands out nothing and lets
  -- what waited go (read from the queue itself: the retired one no longer reads an address)
  cover_off := position('auth.users' in (select prosrc from pg_proc where oid = to_regprocedure('public.wire_cover_reminders_due(integer)'))) = 0;
  if cover_gone then
    skipped := skipped || 'cover queue grants, hand-out and picked weeks (the queue is gone, ticket 60)'::text;
  elsif cover_off then
    execute 'select public.wire_cover_reminders_due(50)' into j;
    if jsonb_array_length(j) = 0 and not exists (select 1 from public.wire_cover_reminders where week in (f, f + 14) and email_sent_at is null)
    then ok := ok + 1; else bad := bad || 'the retired cover queue handed out or kept a row'::text; end if;
  else
    j := public.wire_cover_reminders_due(50);
    if exists (select 1 from jsonb_array_elements(j) x where (x->>'profile_id')::uuid = tim and (x->>'week')::date = f and x->>'email' like '%@%') then ok := ok + 1; else bad := bad || 'reminders due'::text; end if;
    if jsonb_array_length(public.wire_cover_reminders_due(50)) = 0 then ok := ok + 1; else bad := bad || 'claimed reminder came back'::text; end if;
    perform public.wire_cover_reminder_retry(f, 'saturday', tim);
    update public.wire_cover_reminders set email_due_at = now() where week = f and kind = 'saturday' and profile_id = tim;
    -- since emails_retried_jobs_kept a failed send waits (1 minute after the first): that wait is over here
    if to_regclass('private.email_tries') is not null then
      execute 'update private.email_tries set next_try_at = now() where kind = $1 and ref = private.email_ref($1, $2)'
        using 'cover_reminder', jsonb_build_object('p_week', f, 'p_kind', 'saturday', 'p_profile', tim);
    end if;
    perform public.wire_cover_reminder_sent(f, 'sunday', tim, 're_test');
    j := public.wire_cover_reminders_due(50);
    if exists (select 1 from jsonb_array_elements(j) x where (x->>'week')::date = f and x->>'kind' = 'saturday')
       and not exists (select 1 from jsonb_array_elements(j) x where (x->>'week')::date = f and x->>'kind' = 'sunday') then ok := ok + 1; else bad := bad || 'retry and sent'::text; end if;
  end if;
  insert into public.wire_covers (week, promo_id) values (f + 14, p2);
  if not cover_gone then
    update public.wire_cover_reminders set email_due_at = now() where week = f + 14;
    execute 'select public.wire_cover_reminders_due(50)';
    if not exists (select 1 from public.wire_cover_reminders where week = f + 14 and (email_id is distinct from 'not-needed')) then ok := ok + 1; else bad := bad || 'picked week still emailed'::text; end if;
  end if;

  -- picking, as an admin: this week or next only, open live promos only, line up to 200 characters
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at) values (s1, a, 'published', 'This week', 'open', now() - interval '1 minute') returning id into p6;
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  j := public.admin_wire_cover_set(cur + 7, p6, '  Good timing for summer briefs.  ');
  if (j->'promo'->>'id')::uuid = p6 and j->>'line' = 'Good timing for summer briefs.' and not (j->>'automatic')::boolean and j->>'picked_by' is not null then ok := ok + 1; else bad := bad || ('set: ' || j::text); end if;
  begin perform public.admin_wire_cover_set(f, p6, null); bad := bad || 'set a far week'::text; exception when others then if sqlerrm = 'bad week' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;
  begin perform public.admin_wire_cover_set(cur + 7, p3, null); bad := bad || 'set a limited promo'::text; exception when others then if sqlerrm = 'bad promo' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;
  begin perform public.admin_wire_cover_set(cur + 7, p6, repeat('x', 201)); bad := bad || 'long line'::text; exception when others then if sqlerrm = 'bad line' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;
  j := public.admin_wire_cover('into_it', null);
  if (j->>'week')::date = cur + 7 and (j->'next'->'promo'->>'id')::uuid = p6 and jsonb_typeof(j->'candidates') = 'array'
     and exists (select 1 from jsonb_array_elements(j->'candidates') x where (x->>'id')::uuid = p6) and j->'results' = 'null'::jsonb then ok := ok + 1; else bad := bad || 'cover page'::text; end if;
  j := public.admin_wire_cover('newest', 'this wee');
  if exists (select 1 from jsonb_array_elements(j->'results') x where (x->>'id')::uuid = p6) then ok := ok + 1; else bad := bad || 'find another promo'::text; end if;
  j := public.admin_wire_cover('into_it', '%');
  if jsonb_typeof(j->'results') = 'array' and not exists (select 1 from jsonb_array_elements(j->'results') x where x->>'title' not like '%\%%') then ok := ok + 1; else bad := bad || 'search % is literal'::text; end if;
  -- this week's cover, as the member sees it in Everything: counts as reach
  perform public.admin_wire_cover_set(cur, p6, 'Line');
  j := public.wire_cover_now();
  if (j->'promo'->>'id')::uuid = p6 and j->>'line' = 'Line' then ok := ok + 1; else bad := bad || ('cover now: ' || coalesce(j::text, 'null'))::text; end if;
  j := public.admin_wire_covers_past(null);
  if exists (select 1 from jsonb_array_elements(j) x where (x->>'week')::date = cur) and not exists (select 1 from jsonb_array_elements(j) x where (x->>'week')::date > cur) then ok := ok + 1; else bad := bad || 'past covers'::text; end if;
  reset role;
  if exists (select 1 from public.wire_reach where promo_id = p6 and profile_id = tim and shown_in = 'feed') then ok := ok + 1; else bad := bad || 'cover not counted as reach'::text; end if;
  update public.wire_promos set state = 'taken_down', taken_down_at = now() where id = p6;
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  if public.wire_cover_now() is null then ok := ok + 1; else bad := bad || 'taken-down cover still shows'::text; end if;

  -- taste makers: reach, reacted, notes over the window; untagged / taste makers / all
  j := public.admin_taste_makers(90, 'all', 'reach', 'desc', 50, 0);
  if exists (select 1 from jsonb_array_elements(j->'rows') x where (x->>'id')::uuid = tim and (x->>'reacted')::int >= 3 and (x->>'reach')::int >= 1) then ok := ok + 1; else bad := bad || ('taste makers all: ' || left(j::text, 300))::text; end if;
  j := public.admin_taste_makers(30, 'taste_makers', 'name', 'asc', 50, 0);
  if not exists (select 1 from jsonb_array_elements(j->'rows') x where (x->>'id')::uuid = tim and not (x->'member_roles') ? 'taste_maker') then ok := ok + 1; else bad := bad || 'taste maker filter'::text; end if;
  perform public.admin_taste_makers(90, 'nonsense', 'drop table', 'sideways', 99999, -5);
  ok := ok + 1;
  reset role;

  -- not an admin: refused everywhere
  if other is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', other, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin perform public.admin_wire_cover(null, null); bad := bad || 'member saw the cover page'::text; exception when others then if sqlerrm = 'admins only' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;
    begin perform public.admin_taste_makers(); bad := bad || 'member saw taste makers'::text; exception when others then if sqlerrm = 'admins only' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;
    begin perform public.admin_wire_cover_set(cur + 7, p1, null); bad := bad || 'member set the cover'::text; exception when others then if sqlerrm = 'admins only' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;
    reset role;
  end if;
  -- a stranger
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  begin perform public.wire_cover_now(); bad := bad || 'stranger got the cover'::text; exception when others then if sqlerrm = 'not signed in' then ok := ok + 1; else bad := bad || sqlerrm; end if; end;

  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end
    || case when cardinality(skipped) = 0 then '' else ' skipped=' || array_to_string(skipped, '; ') end;
end
"""
body = tests.replace('  MIGRATION\n', '' if '--no-migration' in sys.argv else '  execute $mig$ ' + mig + ' $mig$;\n')
print("do $wrap$" + body + "$wrap$;")
