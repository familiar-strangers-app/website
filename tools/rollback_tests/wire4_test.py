#!/usr/bin/env python3
# Rolled-back test for 20261206060357_wire_4_following.sql and my_issue_for_everyone, which replaces three of its
# functions (needs W1–W3). Without --no-migration it loads only my_issue_for_everyone: the two December files name
# tables that lists_old_names_gone has since renamed, so they can't run again on a built database.
# Run from the repo root:
#   python3 tools/rollback_tests/wire4_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It applies the migration inside a DO block, runs the checks and ends with an exception, so nothing is kept.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (staging, after applying it).
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('my_issue_for_everyone')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; v uuid; biz uuid; biz2 uuid; snd uuid; st timestamptz; r jsonb; n int; c record;
  pa uuid; pb uuid; pc uuid;
  wk date;
begin
  MIGRATION
  select a.user_id into tim from private.admins a join public.business_members m on m.profile_id = a.user_id and m.role = 'admin' limit 1;
  select p.id into v from public.profiles p where p.id <> tim and not exists (select 1 from private.admins where user_id = p.id) limit 1;
  if v is null then   -- production has no other member yet: a throwaway one, gone with the rollback
    v := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', v, 'authenticated', 'authenticated', 'w4-test-' || v || '@example.test', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());
    insert into public.profiles (id, handle, first_name, last_name) values (v, 'w4t' || substr(md5(v::text), 1, 8), 'W4', 'Test') on conflict (id) do nothing;
  end if;
  -- two fresh businesses, both with tim on the team, so real promos never count
  insert into public.businesses (name, handle, created_by) values ('W4 Test One', 'w4testa' || substr(md5(random()::text), 1, 6), tim) returning id into biz;
  insert into public.businesses (name, handle, created_by) values ('W4 Test Two', 'w4testb' || substr(md5(random()::text), 1, 6), tim) returning id into biz2;
  insert into public.business_members (business_id, profile_id, role) values (biz, tim, 'admin'), (biz2, tim, 'admin')
    on conflict (business_id, profile_id) do update set role = 'admin';  -- making a business may already add its creator
  insert into public.wire_senders (address, domain, profile_id, business_id, status) values ('w4test@w4.test', 'w4.test', tim, biz, 'remembered') returning id into snd;
  -- the member starts with no follows, mutes, filters or kept issues
  delete from public.business_follows where profile_id = v; delete from public.person_follows where follower = v;
  delete from public.hear_from where profile_id = v; delete from public.wire_prefs where profile_id = v; delete from public.wire_issue_items where profile_id = v;
  delete from public.list_members where profile_id = v;
  st := private.wire_issue_start(v);
  insert into public.wire_promos (business_id, sender_id, state, title, audience, published_at) values (biz, snd, 'published', 'From biz', 'open', st - interval '1 hour') returning id into pa;
  insert into public.wire_promos (business_id, sender_id, state, title, audience, published_at) values (biz2, snd, 'published', 'From biz2', 'open', st - interval '2 hours') returning id into pb;
  insert into public.wire_promos (state, title, audience, published_at) values ('unclaimed', 'Unclaimed', 'open', st - interval '3 hours') returning id into pc;
  update public.wire_promos set dup_group_id = id where id in (pa, pb, pc);
  insert into public.wire_promo_tags (promo_id, facet, value) values (pa, 'genre', 'folk');
  insert into public.business_follows (business_id, profile_id) values (biz, v);
  insert into public.person_follows (follower, followed) values (v, tim);

  -- grants
  if not has_table_privilege('authenticated', 'public.business_follows', 'update') and not has_column_privilege('authenticated', 'public.business_follows', 'promos', 'update')
     and has_column_privilege('authenticated', 'public.business_follows', 'news', 'update') and has_column_privilege('authenticated', 'public.business_follows', 'business_id', 'update') and has_column_privilege('authenticated', 'public.business_follows', 'business_id', 'insert')
     and not has_column_privilege('authenticated', 'public.business_follows', 'promos', 'insert') and has_column_privilege('authenticated', 'public.business_follows', 'promos', 'select')
     and has_column_privilege('authenticated', 'public.person_follows', 'promos_from', 'select') and not has_column_privilege('authenticated', 'public.person_follows', 'promos_from', 'update')
  then ok := ok + 1; else bad := bad || 'follow grants'::text; end if;
  select count(*) into n from information_schema.role_table_grants where table_schema = 'public' and table_name in ('wire_prefs', 'wire_following_log') and grantee in ('anon', 'authenticated');
  if n = 0 and (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relrowsecurity and relname in ('wire_prefs', 'wire_following_log')) = 2
  then ok := ok + 1; else bad := bad || 'new tables locked'::text; end if;
  if has_function_privilege('authenticated', 'public.wire_follow_set(text, uuid, text, uuid, text)', 'execute') and not has_function_privilege('anon', 'public.wire_prefs_get()', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_muted(uuid, uuid)', 'execute') then ok := ok + 1; else bad := bad || 'function grants'::text; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- following the business (everything) and the person (wherever)
  reset role; select * into c from private.wire_route(pa, v); set local role authenticated;
  if c.via = 'business_follow' then ok := ok + 1; else bad := bad || ('route pa ' || coalesce(c.via, 'null')); end if;
  reset role; select * into c from private.wire_route(pb, v); set local role authenticated;
  if c.via = 'person_follow' and c.via_ref = tim then ok := ok + 1; else bad := bad || ('route pb ' || coalesce(c.via, 'null')); end if;
  r := public.wire_issue(null);
  if (select count(*) from jsonb_array_elements(r->'items') e where (e->>'id')::uuid in (pa, pb, pc)) = 2 and r::text not like '%Unclaimed%' and not (r->>'off')::boolean then ok := ok + 1; else bad := bad || ('issue: follows only ' || left(r::text, 300)); end if;
  r := public.wire_feed(null);
  if (select count(*) from jsonb_array_elements(r) e where (e->>'id')::uuid in (pa, pb, pc)) = 3 then ok := ok + 1; else bad := bad || ('feed has all ' || jsonb_array_length(r)); end if;
  -- the person, only from biz: the biz2 promo no longer comes through them
  perform public.wire_follow_set('person', tim, 'only', biz, 'sheet');
  reset role; select * into c from private.wire_route(pb, v); set local role authenticated;
  if c.via in ('newcomer', 'everything') then ok := ok + 1; else bad := bad || ('scope ' || coalesce(c.via, 'null')); end if;
  begin perform public.wire_follow_set('person', tim, 'only', gen_random_uuid(), 'sheet'); bad := bad || 'scope to a stranger business'::text; exception when others then ok := ok + 1; end;
  perform public.wire_follow_set('person', tim, 'everywhere', null, 'sheet');
  -- the business through filters (without the person follow, which comes first)
  reset role; delete from public.person_follows where follower = v; set local role authenticated;
  perform public.wire_follow_set('business', biz, 'filters', null, 'sheet');
  perform public.wire_prefs_set(null, null, array['jazz'], null, 'settings');
  reset role; select * into c from private.wire_route(pa, v); set local role authenticated;
  if c.via is distinct from 'business_follow' and c.via is distinct from 'filter' then ok := ok + 1; else bad := bad || ('filtered out ' || coalesce(c.via, 'null')); end if;
  perform public.wire_prefs_set(null, null, array['folk', 'jazz'], null, 'settings');
  reset role; select * into c from private.wire_route(pa, v); set local role authenticated;
  if c.via = 'filter' and c.via_ref = biz then ok := ok + 1; else bad := bad || ('filter route ' || coalesce(c.via, 'null')); end if;
  begin perform public.wire_prefs_set(null, null, array['nope'], null, 'settings'); bad := bad || 'bad genre accepted'::text; exception when others then ok := ok + 1; end;
  begin perform public.wire_prefs_set(null, array['spaceship'], null, null, 'settings'); bad := bad || 'bad type accepted'::text; exception when others then ok := ok + 1; end;
  reset role; insert into public.person_follows (follower, followed) values (v, tim); delete from public.wire_issue_items where profile_id = v; set local role authenticated;
  perform public.wire_follow_set('business', biz, 'everything', null, 'sheet');
  -- mute the business: gone from the feed and the issue, still opens from a link
  perform public.wire_follow_set('business', biz, 'off', null, 'sheet');
  r := public.wire_feed(null);
  if r::text not like '%From biz"%' and (select count(*) from jsonb_array_elements(r) e where (e->>'id')::uuid in (pa, pb, pc)) = 2 then ok := ok + 1; else bad := bad || ('muted in feed ' || left(r::text, 200)); end if;
  r := public.wire_issue(null);
  if r::text not like '%From biz"%' then ok := ok + 1; else bad := bad || 'muted in issue'::text; end if;
  if public.wire_promo(pa, 'link', null)->>'title' = 'From biz' then ok := ok + 1; else bad := bad || 'muted promo opens from a link'::text; end if;
  -- the email list doesn't call it muted, and emails still go
  if not exists (select 1 from jsonb_array_elements(public.my_email_prefs()->'senders') s where (s->>'sender_id')::uuid = biz and (s->>'muted')::boolean)
     then ok := ok + 1; else bad := bad || 'promos mute touched emails'::text; end if;
  reset role;
  if not private.sender_on(v, 'business', biz, 'invites') then bad := bad || 'promos mute stopped emails'::text; end if;
  set local role authenticated;
  perform public.wire_follow_set('business', biz, 'everything', null, 'sheet');
  r := public.wire_feed(null);
  if (select count(*) from jsonb_array_elements(r) e where (e->>'id')::uuid in (pa, pb, pc)) = 3 then ok := ok + 1; else bad := bad || 'unmuted'::text; end if;
  -- mute a business you don't follow (from a person's sheet), and the person
  perform public.wire_follow_set('business', biz2, 'off', null, 'sheet');
  r := public.my_wire_following();
  if exists (select 1 from jsonb_array_elements(r->'businesses') b where (b->>'id')::uuid = biz2 and (b->>'muted')::boolean and not (b->>'follows')::boolean)
     and exists (select 1 from jsonb_array_elements(r->'businesses') b where (b->>'id')::uuid = biz and b->>'mode' = 'everything')
     and exists (select 1 from jsonb_array_elements(r->'people') p, jsonb_array_elements(p->'businesses') q where (p->>'id')::uuid = tim and (q->>'id')::uuid = biz2 and (q->>'muted')::boolean)
  then ok := ok + 1; else bad := bad || ('my_wire_following ' || left(r::text, 400)); end if;
  if not exists (select 1 from jsonb_array_elements(public.my_email_prefs()->'senders') s where (s->>'sender_id')::uuid = biz2) then ok := ok + 1; else bad := bad || 'wire mute listed in emails'::text; end if;
  perform public.wire_follow_set('person', tim, 'off', null, 'sheet');
  r := public.wire_feed(null);
  if (select count(*) from jsonb_array_elements(r) e where (e->>'id')::uuid in (pa, pb, pc)) = 1 and r::text like '%Unclaimed%' then ok := ok + 1; else bad := bad || ('person muted ' || left(r::text, 200)); end if;
  perform public.wire_follow_set('person', tim, 'everywhere', null, 'sheet');
  perform public.wire_follow_set('business', biz2, 'everything', null, 'sheet');
  -- My issue is on for everyone (new-look 88): an old copy of the app sending "off" changes nothing
  reset role; delete from public.wire_issue_items where profile_id = v; set local role authenticated;
  perform public.wire_prefs_set(false, null, null, null, 'settings');
  r := public.wire_issue(null);
  wk := (r->>'week')::date;
  if (select count(*) from jsonb_array_elements(r->'items') e where (e->>'id')::uuid in (pa, pb, pc)) = 2 and (r->'off') = 'false'::jsonb then ok := ok + 1; else bad := bad || ('issue after an old off: ' || left(r::text, 200)); end if;
  if (select count(*) from jsonb_array_elements(public.wire_feed(null)) e where (e->>'id')::uuid in (pa, pb, pc)) = 3 then ok := ok + 1; else bad := bad || 'Everything after an old off'::text; end if;
  r := public.wire_prefs_get();
  if (r->'issue_on') = 'true'::jsonb and r->'genres' = '["folk", "jazz"]'::jsonb and jsonb_array_length(r->'choices'->'genres') >= 20 and jsonb_array_length(r->'choices'->'types') = 11
  then ok := ok + 1; else bad := bad || ('prefs ' || left(r::text, 200)); end if;
  perform public.wire_prefs_set(true, null, null, null, 'settings');
  -- the business page
  r := public.business_wire_summary(biz);
  if (r->>'count')::int = 1 and r->'latest'->>'title' = 'From biz' then ok := ok + 1; else bad := bad || ('summary ' || r::text); end if;
  r := public.wire_business_promos(biz, null);
  if jsonb_array_length(r) = 1 then ok := ok + 1; else bad := bad || 'business promos'::text; end if;
  -- can't write the follow's mode directly
  begin update public.business_follows set promos = 'filters' where business_id = biz and profile_id = v; bad := bad || 'direct mode update'::text; exception when insufficient_privilege then ok := ok + 1; end;
  update public.business_follows set news = true where business_id = biz and profile_id = v;
  if found then ok := ok + 1; else bad := bad || 'member can still change their follow switches'::text; end if;
  reset role;
  if exists (select 1 from public.wire_issue_items where profile_id = v and week = wk) then ok := ok + 1; else bad := bad || 'issue not kept after an old off'::text; end if;
  -- every change logged, with where it came from
  if (select count(*) from public.wire_following_log where profile_id = v and what = 'mute') = 6 and (select count(*) from public.wire_following_log where profile_id = v and what = 'person_scope') = 2
     and (select count(*) from public.wire_following_log where profile_id = v and what = 'business_mode') = 2 and not exists (select 1 from public.wire_following_log where profile_id = v and what = 'issue')
     and (select count(*) from public.wire_following_log where profile_id = v and what = 'filters') = 2
  then ok := ok + 1; else bad := bad || ('log ' || (select string_agg(x.what || ':' || x.k, ',') from (select what, count(*) k from public.wire_following_log where profile_id = v group by what) x)); end if;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.my_wire_following(); bad := bad || 'anon following'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
body = tests.replace('  MIGRATION\n', '' if '--no-migration' in sys.argv else '  execute $mig$ ' + mig + ' $mig$;\n')
print("do $wrap$" + body + "$wrap$;")
